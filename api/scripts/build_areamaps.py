"""Build the `france` and `world` base maps of location cards (spec 056) from Natural Earth.

Natural Earth is public domain. Run by hand from `api/` with the GeoJSON files downloaded into a
folder (about 32 MB; never committed), then run scripts/api-test.sh, review the diff and commit
the output and `maps/SOURCES.md`:

    B=https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson
    for f in ne_10m_admin_0_countries ne_10m_lakes ne_10m_rivers_lake_centerlines \\
             ne_10m_rivers_europe ne_10m_admin_0_boundary_lines_land ne_50m_admin_0_countries \\
             ne_50m_lakes ne_50m_admin_0_boundary_lines_land; do curl -sfLO "$B/$f.geojson"; done
    uv run --with 'shapely>=2.1' scripts/build_areamaps.py NE_DIR

Writes `src/la_carte_api/maps/{france,world}.json`: the layers of `AreaMap` (land, water, rivers,
borders, attribution), projected with `geo.MAPS` (so the frame is defined once), clipped to
+/-1.6, simplified and rounded to 4 decimals. Land is one polygon per land mass (countries
dissolved: the coast is drawn from it, see `land_layer`). Borders are clipped to land: Natural
Earth's "land" boundary file also holds disputed lines drawn across straits (Hokkaido-Kunashir).
Rivers are joined end to end first (Natural Earth splits them into pieces), then rounded off
(Chaikin) so its 2-4 km segments don't show as straight runs when zoomed in. Never any name.
Prints each file's size.
"""

import gzip
import json
import sys
from dataclasses import dataclass
from pathlib import Path

import numpy as np
import shapely
from shapely.geometry import LineString, Polygon, box, shape

from la_carte_api import geo

OUT_DIR = Path(geo.__file__).parent / "maps"
BAND = 1.6  # base layers reach past the frame (-1..1) so panning to its edge never runs out
DIGITS = 4
ATTRIBUTION = "Made with Natural Earth."


@dataclass(frozen=True)
class Build:
    scale: str  # Natural Earth scale: "10m" or "50m"
    simplify: float  # Douglas-Peucker tolerance, frame units
    min_land: float  # smaller land polygons are dropped (frame units squared)
    min_lake: float
    river_rank: int | None  # rivers with scalerank <= this; None = no rivers
    river_names: tuple[str, ...] = ()  # also these, any rank (main + europe files)
    min_river: float = 0.0  # shorter rivers (after joining their pieces) are dropped (frame units)
    smooth: int = 0  # Chaikin passes on rivers


BUILDS = {
    # 1 unit = 598 km: 0.0008 is about 0.5 km, under a point at the start zoom (3x)
    # Saône: Natural Earth's main file has only its last stretch ("Sane", mangled) below the
    # Doubs, which carries it down to Lyon; the upper Saône is in the europe file.
    "france": Build(
        "10m", 0.0008, 0.000002, 0.00002, 6, ("Sane", "Saône", "Doubs", "Dordogne"), 0.01, 2
    ),
    # 1 unit = 20,000 km: 0.0004 is about 8 km
    "world": Build("50m", 0.0004, 0.000004, 0.00003, None),
}


def read(folder: Path, name: str) -> list[dict]:
    return json.loads((folder / f"ne_{name}.geojson").read_text())["features"]


def projected(m: geo.GeoMap, geometry):
    """The geometry in the map's frame, clipped to the band."""

    def to_frame(coords: np.ndarray) -> np.ndarray:  # GeoJSON order: lon, lat
        return np.column_stack(geo.project(m, coords[:, 1], coords[:, 0]))

    return shapely.transform(geometry, to_frame).intersection(box(-BAND, -BAND, BAND, BAND))


def polygons(geometry) -> list[Polygon]:
    if isinstance(geometry, Polygon):
        return [geometry]
    if hasattr(geometry, "geoms"):
        return [p for g in geometry.geoms for p in polygons(g)]
    return []


def lines(geometry) -> list[LineString]:
    if isinstance(geometry, LineString):
        return [geometry]
    if hasattr(geometry, "geoms"):
        return [p for g in geometry.geoms for p in lines(g)]
    return []


def flat(coords) -> list[float]:
    """Flat x, y rounded, without repeated points."""
    out: list[float] = []
    for x, y in coords:
        p = [round(x, DIGITS) + 0.0, round(y, DIGITS) + 0.0]
        if out[-2:] != p:
            out.extend(p)
    return out


def ring(coords) -> list[float]:
    points = flat(list(coords)[:-1])  # closed in shapely, open in AreaMap (as 049's MapBase)
    return points if len(points) >= 6 else []


def polygon_layer(m: geo.GeoMap, features: list[dict], tolerance: float, min_area: float):
    out = []
    for feature in features:
        clipped = projected(m, shape(feature["geometry"]))
        for polygon in polygons(clipped.simplify(tolerance, preserve_topology=True)):
            if polygon.area < min_area:
                continue
            outer = ring(polygon.exterior.coords)
            holes = [r for r in (ring(h.coords) for h in polygon.interiors) if r]
            if outer:
                out.append([outer, *holes])
    return out


def land_layer(land, tolerance: float, min_area: float):
    """Land as one polygon per land mass (countries dissolved): clients draw the coast by
    stroking every land ring and filling land on top, so a country edge shared by two polygons
    would leak a sliver of coast wherever the two copies differ. Holes smaller than `min_area`
    (gaps where two countries' outlines don't quite meet) are closed."""
    out = []
    for polygon in polygons(land.simplify(tolerance, preserve_topology=True)):
        if polygon.area < min_area:
            continue
        outer = ring(polygon.exterior.coords)
        holes = [ring(h.coords) for h in polygon.interiors if Polygon(h).area >= min_area]
        if outer:
            out.append([outer, *(h for h in holes if h)])
    return out


def border_layer(m: geo.GeoMap, features: list[dict], land, tolerance: float):
    """Borders over land only (`land`: the countries, projected, grown a hair so a border
    reaching the coast keeps its last point); a stub shorter than the tolerance left at a coast
    is dropped."""
    out = []
    for feature in features:
        clipped = projected(m, shape(feature["geometry"])).intersection(land)
        for line in lines(clipped.simplify(tolerance)):
            if line.length >= tolerance and len(points := flat(line.coords)) >= 4:
                out.append(points)
    return out


def chaikin(coords: np.ndarray, passes: int) -> np.ndarray:
    """Corners cut a quarter of the way in, `passes` times; both ends stay put."""
    for _ in range(passes):
        a, b = coords[:-1], coords[1:]
        cut = np.empty((2 * len(a), 2))
        cut[0::2], cut[1::2] = 0.75 * a + 0.25 * b, 0.25 * a + 0.75 * b
        coords = np.vstack([coords[:1], cut[1:-1], coords[-1:]])
    return coords


def close_gaps(pieces: list[LineString], tolerance: float) -> list[LineString]:
    """Pieces whose ends are within `tolerance` of an earlier piece's end start or end exactly
    there (Natural Earth leaves gaps of up to about 750 m between the pieces of a river)."""
    ends: list[np.ndarray] = []

    def snapped(point: np.ndarray) -> np.ndarray:
        near = [e for e in ends if np.hypot(*(e - point)) <= tolerance]
        if near:
            return near[0]
        ends.append(point)
        return point

    out = []
    for piece in pieces:
        coords = np.asarray(piece.coords)
        coords[0], coords[-1] = snapped(coords[0]), snapped(coords[-1])
        out.append(LineString(coords))
    return out


def river_layer(m: geo.GeoMap, features: list[dict], b: Build):
    """Rivers joined end to end across features (a river split in pieces becomes one line, so
    it runs unbroken to its mouth or confluence), simplified, rounded off, and a tributary's end
    moved onto the river it flows into (simplifying both can part them by a few hundred metres)."""
    clipped = [line for f in features for line in lines(projected(m, shape(f["geometry"])))]
    pieces = close_gaps([line for line in clipped if not line.is_empty], b.simplify * 2)
    merged = [
        line
        for line in lines(shapely.line_merge(shapely.MultiLineString(pieces)))
        if line.length >= b.min_river
    ]
    # the curve's near-straight runs need fewer points: drop those within a tenth of the
    # tolerance (about 50 m), invisible even at 10x the start zoom
    curves = [
        np.asarray(
            LineString(chaikin(np.asarray(line.simplify(b.simplify).coords), b.smooth))
            .simplify(b.simplify / 10)
            .coords
        )
        for line in merged
    ]
    for i, coords in enumerate(curves):
        others = [LineString(c) for j, c in enumerate(curves) if j != i]
        for end in (0, -1):
            point = shapely.Point(coords[end])
            near = min(others, key=point.distance, default=None)
            if near is not None and 0 < near.distance(point) <= b.simplify * 2:
                coords[end] = np.asarray(near.interpolate(near.project(point)).coords[0])
    return [points for coords in curves if len(points := flat(coords)) >= 4]


def keep_river(properties: dict, b: Build) -> bool:
    rank = properties.get("scalerank") or 99
    return rank <= (b.river_rank or -1) or properties.get("name") in b.river_names


def build(folder: Path, map_id: str) -> dict:
    m, b = geo.MAPS[map_id], BUILDS[map_id]
    rivers = []
    if b.river_rank is not None:
        features = read(folder, f"{b.scale}_rivers_lake_centerlines")
        if b.river_names:
            features += read(folder, f"{b.scale}_rivers_europe")
        rivers = river_layer(m, [f for f in features if keep_river(f["properties"], b)], b)
    countries = read(folder, f"{b.scale}_admin_0_countries")
    land = shapely.union_all([projected(m, shape(f["geometry"])) for f in countries])
    return {
        "land": land_layer(land, b.simplify, b.min_land),
        "water": polygon_layer(m, read(folder, f"{b.scale}_lakes"), b.simplify, b.min_lake),
        "rivers": rivers,
        "borders": border_layer(
            m,
            read(folder, f"{b.scale}_admin_0_boundary_lines_land"),
            land.buffer(b.simplify / 4),
            b.simplify,
        ),
        "attribution": ATTRIBUTION,
    }


def main() -> None:
    folder = Path(sys.argv[1])
    OUT_DIR.mkdir(exist_ok=True)
    for map_id in BUILDS:
        layers = build(folder, map_id)
        text = json.dumps(layers, separators=(",", ":")) + "\n"
        (OUT_DIR / f"{map_id}.json").write_text(text)
        counts = {k: len(v) for k, v in layers.items() if isinstance(v, list)}
        size, zipped = len(text.encode()), len(gzip.compress(text.encode()))
        print(f"{map_id}: {size / 1000:.0f} KB, {zipped / 1000:.0f} KB gzipped, {counts}")


if __name__ == "__main__":
    main()
