# /// script
# requires-python = ">=3.13"
# dependencies = ["osmium>=4", "shapely>=2.1"]
# ///
"""Build the base map of a mapped network (spec 049) from an OpenStreetMap extract.

Run by hand from the repo root with a downloaded .osm.pbf extract (Geofabrik's Île-de-France one
for Paris; big downloads go to the external SSD, `<ssd>/osm/`), then run scripts/api-test.sh,
review the diff and commit the output (never the extract):

    curl -LO https://download.geofabrik.de/europe/france/ile-de-france-latest.osm.pbf
    uv run api/scripts/build_basemap.py <ssd>/osm/ile-de-france-YYMMDD.osm.pbf
    uv run api/scripts/build_basemap.py EXTRACT --check   # rebuild, compare with the committed file

Writes `api/src/la_carte_api/networks/paris-metro.basemap.json`: water, parks, major roads (no
names), the curated landmarks below (English names, positions from OSM) and per (line, station
pair) the polyline of the line's `route=subway` ways between the two stations. Prints the share
of pairs matched to a track and lists the others (they are drawn as straight chords). Station
and line names never come from OSM. Never runs in CI or tests (the extract is ~350 MB); the
byte-for-byte check runs in pytest only when `LA_CARTE_OSM_EXTRACT` names the extract.
"""

import argparse
import heapq
import json
import math
import sys
from collections.abc import Iterable
from pathlib import Path

import osmium
import shapely
from shapely.geometry import (
    LineString,
    MultiLineString,
    MultiPoint,
    MultiPolygon,
    Point,
    Polygon,
    box,
)
from shapely.ops import linemerge, unary_union

OUT_DIR = Path(__file__).resolve().parents[1] / "src" / "la_carte_api" / "networks"
SLUG = "paris-metro"

# Local equirectangular projection (km) around central Paris, used for every measure here.
LAT0, LON0 = 48.8566, 2.3522
KX, KY = 111.32 * math.cos(math.radians(LAT0)), 111.32

AOI_KM = 2.5 * 1.14  # the largest window (r max) plus its fade band, around every station
# Spec 051's network frame (unit = half the stations' box's longer side x 1.05): a fitted view
# shows -1..1 on its shorter axis and up to 1.6 units on its longer one (a tall phone or a wide
# desktop frame), so the area also holds a cross over the box centre, with margin.
PLACE_MARGIN, PLACE_LONG, PLACE_SHORT = 1.05, 1.7, 1.1
# Away from every station window (only in that frame): coarser, fewer small shapes.
FAR_SIMPLIFY_KM, FAR_WATER_MIN_HA, FAR_PARK_MIN_HA, FAR_ROAD_KM = 0.01, 2.0, 10.0, 0.3
SIMPLIFY_KM = 0.005  # ~5 m
WATER_MIN_HA = 0.5
PARK_MIN_HA = 3.0
ROAD_MIN_KM = 0.1
TRACK_NEAR_KM = 0.25  # a station farther than this from its line's ways gets a chord
TRACK_SIDE_KM = 0.03  # also join tracks this close to the nearest one (two-track lines)
TRACK_FACTOR, TRACK_SLACK_KM = 2.2, 0.3  # a path longer than factor x chord + slack is refused
MATCH_BAR = 0.95

ROADS = {"motorway", "trunk", "primary"}
PARKS = {("leisure", "park"), ("leisure", "garden"), ("landuse", "cemetery")}

# English label, OSM `name`s tried in order, and a rough (lat, lon) only to pick the right
# object (several squares share a name): the position used is OSM's, of the largest object of
# that name within PLACE_NEAR_KM of the hint. A label equal to or containing a station name is
# refused (spec 049 AC 16); left out on purpose: landmarks named like a station (Invalides,
# Bastille, Concorde, Tuileries, Père Lachaise, Bercy) and those sitting on a station without
# sharing a word with it (July Column on Bastille, Grande Arche on La Défense): the per-card
# word filter couldn't hide them and they would give the answer away.
PLACES = [
    ("Eiffel Tower", ["Tour Eiffel"], (48.858, 2.295)),
    ("Louvre", ["Musée du Louvre", "Palais du Louvre"], (48.861, 2.337)),
    ("Notre-Dame", ["Cathédrale Notre-Dame de Paris", "Notre-Dame de Paris"], (48.853, 2.350)),
    ("Sacré-Cœur", ["Basilique du Sacré-Cœur", "Basilique du Sacré-Cœur de Montmartre"],
     (48.887, 2.343)),
    ("Arc de Triomphe", ["Arc de Triomphe de l'Étoile", "Arc de Triomphe"], (48.874, 2.295)),
    ("Panthéon", ["Panthéon"], (48.846, 2.346)),
    ("Pompidou Centre", ["Centre Pompidou", "Centre national d'art et de culture Georges-Pompidou"],
     (48.861, 2.352)),
    ("Palais Garnier", ["Palais Garnier", "Opéra Garnier"], (48.872, 2.332)),
    ("Musée d'Orsay", ["Musée d'Orsay"], (48.860, 2.327)),
    ("Luxembourg Gardens", ["Jardin du Luxembourg"], (48.846, 2.337)),
    ("Montparnasse Tower", ["Tour Montparnasse"], (48.842, 2.322)),
    ("Sainte-Chapelle", ["Sainte-Chapelle"], (48.855, 2.345)),
    ("Place des Vosges", ["Place des Vosges"], (48.856, 2.366)),
    ("Canal Saint-Martin", ["Canal Saint-Martin"], (48.871, 2.365)),
    ("Champ de Mars", ["Champ-de-Mars", "Champ de Mars"], (48.856, 2.299)),
    ("Grand Palais", ["Grand Palais"], (48.866, 2.313)),
    ("Luxor Obelisk", ["Obélisque de Louxor"], (48.866, 2.321)),
    ("Place Vendôme", ["Place Vendôme"], (48.868, 2.329)),
    ("Buttes-Chaumont Park", ["Parc des Buttes-Chaumont"], (48.881, 2.383)),
    ("Jardin des Plantes", ["Jardin des Plantes"], (48.844, 2.359)),
    ("La Villette Park", ["Parc de la Villette"], (48.894, 2.391)),
    ("Palais de Chaillot", ["Palais de Chaillot"], (48.862, 2.288)),
    ("Moulin Rouge", ["Moulin Rouge"], (48.884, 2.332)),
    ("Montsouris Park", ["Parc Montsouris"], (48.822, 2.338)),
    ("Catacombs", ["Catacombes de Paris"], (48.834, 2.332)),
    ("Stade de France", ["Stade de France"], (48.924, 2.360)),
    ("Bois de Boulogne", ["Bois de Boulogne"], (48.862, 2.249)),
    ("Bois de Vincennes", ["Bois de Vincennes"], (48.833, 2.433)),
    ("Parc des Princes", ["Parc des Princes"], (48.841, 2.253)),
    ("Basilica of Saint-Denis", ["Basilique Cathédrale de Saint-Denis", "Basilique de Saint-Denis"],
     (48.936, 2.360)),
]  # fmt: skip
PLACE_NEAR_KM = 1.5

Km = tuple[float, float]  # (x east, y north)


def km(lat: float, lon: float) -> Km:
    return ((lon - LON0) * KX, (lat - LAT0) * KY)


def latlon(x: float, y: float) -> tuple[float, float]:
    return (round(LAT0 + y / KY, 5), round(LON0 + x / KX, 5))


# --- Reading the extract -----------------------------------------------------------------------


def subway_ways(extract: str, labels: set[str]) -> dict[str, set[int]]:
    """line label -> ids of the track ways of its `route=subway` relations."""
    ways: dict[str, set[int]] = {}
    relations = osmium.FileProcessor(extract, osmium.osm.RELATION).with_filter(
        osmium.filter.TagFilter(("route", "subway"))
    )
    for rel in relations:
        ref = rel.tags.get("ref", "")
        if ref not in labels:
            continue
        for member in rel.members:
            if member.type == "w" and member.role in ("", "forward", "backward"):
                ways.setdefault(ref, set()).add(member.ref)
    return ways


def read_extract(extract: str, labels: set[str], aoi: Polygon) -> dict:
    """Everything the base map needs, in km, from one pass over the extract."""
    track_ids = subway_ways(extract, labels)
    wanted_track = {way for ids in track_ids.values() for way in ids}
    names = {name for _, candidates, _ in PLACES for name in candidates}
    aoi_box = box(*aoi.bounds)
    found: dict = {"water": [], "parks": [], "roads": [], "tracks": {}, "named": []}
    processor = (
        osmium.FileProcessor(extract)
        .with_locations()
        .with_areas()
        .with_filter(
            osmium.filter.KeyFilter(
                "natural", "waterway", "leisure", "landuse", "highway", "name", "railway"
            )
        )
    )
    tracks: dict[int, list[Km]] = {}
    for obj in processor:
        if obj.is_way() and obj.id in wanted_track:
            tracks[obj.id] = [km(n.lat, n.lon) for n in obj.nodes if n.location.valid()]
        if obj.is_area():
            _read_area(obj, found, names, aoi_box)
        elif obj.is_way():
            _read_way(obj, found, names, aoi_box)
        elif obj.is_node() and obj.tags.get("name") in names:
            found["named"].append((obj.tags["name"], 0.0, Point(km(obj.lat, obj.lon))))
    found["tracks"] = {
        line: [tracks[i] for i in sorted(ids) if len(tracks.get(i, [])) > 1]
        for line, ids in track_ids.items()
    }
    return found


def _polygon(area) -> MultiPolygon | None:
    polys = []
    for outer in area.outer_rings():
        shell = [km(n.lat, n.lon) for n in outer]
        holes = [[km(n.lat, n.lon) for n in inner] for inner in area.inner_rings(outer)]
        if len(shell) >= 4:
            polys.append(Polygon(shell, [h for h in holes if len(h) >= 4]))
    if not polys:
        return None
    shape = shapely.make_valid(MultiPolygon(polys))
    return shape if not shape.is_empty else None


def _read_area(area, found: dict, names: set[str], aoi_box: Polygon) -> None:
    tags = area.tags
    is_water = tags.get("natural") == "water" or tags.get("waterway") == "riverbank"
    is_park = any(tags.get(k) == v for k, v in PARKS)
    name = tags.get("name")
    if not (is_water or is_park or name in names):
        return
    try:
        shape = _polygon(area)
    except (RuntimeError, ValueError):  # broken ring in the extract
        return
    if shape is None:
        return
    if name in names:
        found["named"].append((name, shape.area, shape))
    if not shape.intersects(aoi_box):
        return
    hectares = shape.area * 100
    if is_water and hectares >= WATER_MIN_HA:
        found["water"].append(shape)
    elif is_park and hectares >= PARK_MIN_HA:
        found["parks"].append(shape)


def _read_way(way, found: dict, names: set[str], aoi_box: Polygon) -> None:
    tags = way.tags
    road = tags.get("highway") in ROADS
    name = tags.get("name")
    if not road and name not in names:
        return
    points = [km(n.lat, n.lon) for n in way.nodes if n.location.valid()]
    if len(points) < 2:
        return
    line = LineString(points)
    if road and line.intersects(aoi_box):
        found["roads"].append(line)
    if name in names and not way.is_closed():
        found["named"].append((name, 0.0, line.interpolate(0.5, normalized=True)))


# --- Layers ------------------------------------------------------------------------------------


def windows(stations: Iterable[Km]) -> Polygon:
    """Every station's window (spec 049) with its fade band."""
    return unary_union([box(x - AOI_KM, y - AOI_KM, x + AOI_KM, y + AOI_KM) for x, y in stations])


def frame(stations: Iterable[Km]) -> Polygon:
    """The network frame's fitted views (spec 051): a cross over the stations' box centre."""
    x0, y0, x1, y1 = MultiPoint(list(stations)).bounds
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    unit = max(x1 - x0, y1 - y0) / 2 * PLACE_MARGIN
    long, short = PLACE_LONG * unit, PLACE_SHORT * unit
    return box(cx - long, cy - short, cx + long, cy + short).union(
        box(cx - short, cy - long, cx + short, cy + long)
    )


def polygons(shapes: list, aoi: Polygon, near: Polygon, far_min_ha: float) -> list:
    """Unioned, clipped to the area, simplified; each polygon as rings of flat lat, lon. Parts
    away from every station window (`near`) only show in the whole-network frame (spec 051):
    coarser and bigger, to keep the file small."""
    merged = unary_union(shapes).intersection(aoi).simplify(SIMPLIFY_KM)
    parts = [g for g in getattr(merged, "geoms", [merged]) if g.geom_type == "Polygon"]
    parts = [p if p.intersects(near) else p.simplify(FAR_SIMPLIFY_KM) for p in parts]
    out = []
    for poly in sorted(parts, key=lambda p: (-p.area, p.bounds)):
        if poly.area * 100 < (WATER_MIN_HA if poly.intersects(near) else far_min_ha):
            continue
        rings = [poly.exterior, *poly.interiors]
        out.append([_flat(ring.coords) for ring in rings if len(ring.coords) >= 4])
    return out


def roads(lines: list[LineString], aoi: Polygon, near: Polygon) -> list[list[float]]:
    merged = linemerge(MultiLineString(lines)).intersection(aoi).simplify(SIMPLIFY_KM)
    parts = [g for g in getattr(merged, "geoms", [merged]) if g.geom_type == "LineString"]
    parts = [g if g.intersects(near) else g.simplify(FAR_SIMPLIFY_KM) for g in parts]
    kept = [g for g in parts if g.length >= (ROAD_MIN_KM if g.intersects(near) else FAR_ROAD_KM)]
    return [_flat(g.coords) for g in sorted(kept, key=lambda g: (-g.length, g.bounds))]


def _flat(coords: Iterable) -> list[float]:
    return [v for x, y in coords for v in latlon(x, y)]


def places(named: list, stations: list[str]) -> tuple[list[dict], list[str]]:
    """The curated landmarks found, and the English names not found."""
    out, missing = [], []
    station_names = [s.casefold() for s in stations]
    for label, candidates, hint in PLACES:
        if any(s in label.casefold() for s in station_names):
            raise SystemExit(f"Landmark '{label}' contains a station name: rename or drop it.")
        near = Point(km(*hint)).buffer(PLACE_NEAR_KM)
        hits = []
        for osm_name in candidates:
            hits = [
                (a, shape)
                for name, a, shape in named
                if name == osm_name and shape.intersects(near)
            ]
            if hits:
                break
        if not hits:
            missing.append(label)
            continue
        _, shape = max(hits, key=lambda h: (h[0], h[1].bounds))
        point = shape.centroid if shape.centroid.within(shape) or shape.area == 0 else None
        point = point or shape.point_on_surface()
        lat, lon = latlon(point.x, point.y)
        out.append({"name": label, "lat": lat, "lon": lon})
    return out, missing


# --- Tracks ------------------------------------------------------------------------------------


def track_graph(ways: list[list[Km]], stations: dict[str, Km]) -> dict:
    """The line's ways as a graph (node = rounded km point), each station joined to its
    projections on the nearby track segments (virtual node `("station", name)`)."""
    graph: dict = {}

    def link(a, b, w: float) -> None:
        graph.setdefault(a, {})[b] = w
        graph.setdefault(b, {})[a] = w

    segments = [(p, q) for way in ways for p, q in zip(way, way[1:], strict=False) if p != q]
    cuts: dict[int, list[tuple[float, Km]]] = {}
    for name, where in stations.items():
        near = [(_dist_to_segment(where, p, q), i) for i, (p, q) in enumerate(segments)]
        if not near:
            continue
        nearest = min(d for d, _ in near)
        if nearest > TRACK_NEAR_KM:
            continue
        for d, i in near:
            if d <= nearest + TRACK_SIDE_KM:
                t, point = _project(where, *segments[i])
                cuts.setdefault(i, []).append((t, point))
                link(("station", name), point, d)
    for i, (p, q) in enumerate(segments):
        chain = [p, *(point for _, point in sorted(cuts.get(i, []))), q]
        for a, b in zip(chain, chain[1:], strict=False):
            link(a, b, math.dist(a, b))
    return graph


def _project(c: Km, p: Km, q: Km) -> tuple[float, Km]:
    dx, dy = q[0] - p[0], q[1] - p[1]
    t = max(0.0, min(1.0, ((c[0] - p[0]) * dx + (c[1] - p[1]) * dy) / (dx * dx + dy * dy)))
    return t, (p[0] + t * dx, p[1] + t * dy)


def _dist_to_segment(c: Km, p: Km, q: Km) -> float:
    return math.dist(c, _project(c, p, q)[1])


def shortest(graph: dict, a, b) -> tuple[float, list] | None:
    dist, prev, heap = {a: 0.0}, {}, [(0.0, 0, a)]
    tick = 0
    while heap:
        d, _, n = heapq.heappop(heap)
        if n == b:
            path = [b]
            while path[-1] != a:
                path.append(prev[path[-1]])
            return d, path[::-1]
        if d > dist[n]:
            continue
        for m, w in sorted(graph[n].items(), key=lambda kv: str(kv[0])):
            if d + w < dist.get(m, math.inf):
                dist[m], prev[m] = d + w, n
                tick += 1
                heapq.heappush(heap, (d + w, tick, m))
    return None


def tracks(network: dict, ways: dict[str, list[list[Km]]], where: dict[str, Km]) -> tuple:
    """Per (line, pair) the track's inner points as flat lat, lon; and the unmatched pairs."""
    out, unmatched, total = [], [], 0
    for line in network["lines"]:
        pairs = list(
            dict.fromkeys(
                (a, b) for path in line["paths"] for a, b in zip(path, path[1:], strict=False)
            )
        )
        on_line = {name: where[name] for pair in pairs for name in pair}
        graph = track_graph(ways.get(line["line"], []), on_line)
        for a, b in pairs:
            total += 1
            found = None
            if ("station", a) in graph and ("station", b) in graph:
                found = shortest(graph, ("station", a), ("station", b))
            chord = math.dist(where[a], where[b])
            if found is None or found[0] > TRACK_FACTOR * chord + TRACK_SLACK_KM:
                unmatched.append(f"{line['line']}: {a} → {b}")
                continue
            inner = found[1][1:-1]  # the projections and the track between them
            simple = LineString([where[a], *inner, where[b]]).simplify(SIMPLIFY_KM).coords
            out.append({"line": line["line"], "a": a, "b": b, "points": _flat(simple[1:-1])})
    return out, unmatched, total


# --- Build -------------------------------------------------------------------------------------


def build(extract: str) -> tuple[dict, list[str], int, list[str]]:
    network = json.loads((OUT_DIR / f"{SLUG}.json").read_text())
    where = {s["name"]: km(s["lat"], s["lon"]) for s in network["stations"]}
    near = windows(where.values())
    aoi = near.union(frame(where.values()))
    labels = {line["line"] for line in network["lines"]}
    found = read_extract(extract, labels, aoi)
    track_list, unmatched, total = tracks(network, found["tracks"], where)
    place_list, missing = places(found["named"], list(where))
    header = osmium.io.Reader(extract, osmium.osm.NOTHING).header()
    stamp = header.get("osmosis_replication_timestamp") or ""
    basemap = {
        "source": "https://www.openstreetmap.org (Geofabrik extract: île-de-france)",
        "licence": "ODbL 1.0",
        "attribution": "Map data © OpenStreetMap contributors (ODbL). Stations and lines: "
        "Île-de-France Mobilités (ODbL, Licence Ouverte 2.0)",
        "credit": "© OpenStreetMap · IDFM",
        "extracted": stamp[:10],
        "water": polygons(found["water"], aoi, near, FAR_WATER_MIN_HA),
        "parks": polygons(found["parks"], aoi, near, FAR_PARK_MIN_HA),
        "roads": roads(found["roads"], aoi, near),
        "places": place_list,
        "tracks": track_list,
    }
    return basemap, unmatched, total, missing


def dump(basemap: dict) -> str:
    """One layer per line: small diffs, stable bytes."""
    lines = [
        f"  {json.dumps(key)}: {json.dumps(value, ensure_ascii=False, separators=(',', ':'))}"
        for key, value in basemap.items()
    ]
    return "{\n" + ",\n".join(lines) + "\n}\n"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("extract", help="an .osm.pbf extract covering the network")
    parser.add_argument("--check", action="store_true", help="compare, don't write")
    args = parser.parse_args()
    basemap, unmatched, total, missing = build(args.extract)
    share = 1 - len(unmatched) / total
    print(f"tracks: {total - len(unmatched)}/{total} station pairs matched ({share:.1%})")
    for pair in unmatched:
        print(f"  chord: {pair}")
    if missing:
        print(f"landmarks not found: {', '.join(missing)}")
    text = dump(basemap)
    out = OUT_DIR / f"{SLUG}.basemap.json"
    print(f"{out.name}: {len(text.encode()) / 1024:.0f} KB")
    if args.check:
        same = out.exists() and out.read_text() == text
        print("identical" if same else "DIFFERENT from the committed file")
        sys.exit(0 if same else 1)
    out.write_text(text)
    if share < MATCH_BAR:
        sys.exit(f"below the {MATCH_BAR:.0%} bar")


if __name__ == "__main__":
    main()
