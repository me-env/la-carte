# /// script
# requires-python = ">=3.13"
# dependencies = ["httpx>=0.28"]
# ///
"""Build the bundled metro networks (spec 039) from official open data.

Run by hand from the repo root when a network changes, then review the diff and commit:

    uv run api/scripts/build_networks.py                 # all six networks
    uv run api/scripts/build_networks.py --only paris-metro --cache /some/dir

Writes `api/src/la_carte_api/networks/<slug>.json` and updates `SOURCES.md` next to them.
Never runs in CI or tests. Raw downloads go to `--cache` (default: a fresh temp dir).

Method: GTFS feeds (Marseille, Lille, Toulouse, Rennes): metro routes, stop patterns mapped to
parent stations. Paris and Lyon publish open shapes + stations instead of an ODbL-compatible
GTFS: stations are ordered by projecting them onto each shape. Either way every line yields
candidate patterns; short turns (patterns inside a longer one) are dropped and the rest are
oriented to start at one shared terminus. A self-check applies the server's rules before
anything is written.
"""

import argparse
import collections
import csv
import io
import json
import math
import re
import statistics
import sys
import tempfile
import zipfile
from collections.abc import Callable, Iterable
from datetime import UTC, date, datetime
from pathlib import Path
from typing import Any

import httpx

OUT_DIR = Path(__file__).resolve().parents[1] / "src" / "la_carte_api" / "networks"
USER_AGENT = "la-carte-network-builder"
MAX_STATION_TO_SHAPE_M = 150.0
TODAY = date.today()

Coord = tuple[float, float]  # (lon, lat)
Pattern = tuple[tuple[str, ...], int]  # station names, how often it runs

IDFM = "https://data.iledefrance-mobilites.fr/api/explore/v2.1/catalog/datasets"
IDFM_PAGE = "https://data.iledefrance-mobilites.fr/explore/dataset"
GRANDLYON_WFS = (
    "https://data.grandlyon.com/geoserver/sytral/ows?SERVICE=WFS&VERSION=2.0.0"
    "&request=GetFeature&typename=sytral:{layer}&outputFormat=application/json&SRSNAME=EPSG:4326"
)
DATAGOUV = "https://www.data.gouv.fr"
TRANSPORT = "https://transport.data.gouv.fr"

ATTRIBUTION = {
    "paris-metro": "Contains data from Île-de-France Mobilités (ODbL, Licence Ouverte 2.0)",
    "lyon-metro": "Contains data from SYTRAL Mobilités / data.grandlyon.com (Licence Ouverte 2.0)",
    "marseille-metro": (
        "Contains data from Métropole Aix-Marseille-Provence / RTM (Licence Ouverte 2.0)"
    ),
    "lille-metro": (
        "Contains data from Métropole Européenne de Lille / Ilévia (Licence Ouverte 2.0)"
    ),
    "toulouse-metro": "Contains data from Tisséo (ODbL)",
    "rennes-metro": "Contains data from STAR / Rennes Métropole (ODbL)",
}

# Paris: per line, the shared first station and the terminuses a full path ends at, main trunk
# first. Names must match the stations dataset; patterns ending elsewhere are short turns.
PARIS_TERMINI: dict[str, tuple[str, tuple[str, ...]]] = {
    "1": ("La Défense", ("Château de Vincennes",)),
    "2": ("Porte Dauphine", ("Nation",)),
    "3": ("Pont de Levallois", ("Gallieni",)),
    "3bis": ("Gambetta", ("Porte des Lilas",)),
    "4": ("Porte de Clignancourt", ("Bagneux - Lucie Aubrac",)),
    "5": ("Bobigny Pablo Picasso", ("Place d'Italie",)),
    "6": ("Charles De Gaulle-Étoile", ("Nation",)),
    "7": ("La Courneuve 8 Mai 1945", ("Villejuif - Louis Aragon", "Mairie d'Ivry")),
    "7bis": ("Louis Blanc", ("Pré Saint-Gervais",)),
    "8": ("Balard", ("Créteil - Pointe du Lac",)),
    "9": ("Pont de Sèvres", ("Mairie de Montreuil",)),
    "10": ("Gare d'Austerlitz", ("Boulogne - Pont de Saint-Cloud",)),
    "11": ("Châtelet", ("Rosny-Bois-Perrier",)),
    "12": ("Mairie d'Aubervilliers", ("Mairie d'Issy",)),
    "13": ("Châtillon-Montrouge", ("Saint-Denis - Université", "Les Courtilles")),
    "14": ("Saint-Denis Pleyel", ("Aéroport d’Orly",)),
}

# Paris one-way loops whose tracks pass right by the other side's stations, so projection alone
# can't tell which side serves them: station -> the only direction serving it ("out" = from the
# first station towards the terminus). Checked against the IDFM GTFS stop patterns (not a source).
PARIS_ONE_WAY: dict[str, dict[str, str]] = {
    "10": {
        "Église d'Auteuil": "out",
        "Michel Ange-Auteuil": "out",
        "Porte d'Auteuil": "out",
        "Mirabeau": "back",
        "Chardon Lagache": "back",
        "Michel Ange-Molitor": "back",
    },
}

# Paris branch stations the other branch's track passes close by: station -> the terminus of the
# only branch serving it. Checked against the IDFM GTFS stop patterns (not a source).
PARIS_BRANCH_ONLY: dict[str, dict[str, str]] = {"7": {"Porte d'Italie": "Mairie d'Ivry"}}

# Reviewed fix-ups for the sources' abbreviations and capitals (source name -> full name).
LYON_NAMES = {
    "Gare de Vaise-G.Collomb": "Gare de Vaise - Gérard Collomb",
    "Hôtel de Ville L. Pradel": "Hôtel de Ville - Louis Pradel",
    "Gare Part-Dieu V.Merle": "Gare Part-Dieu - Vivier Merle",
    "Vieux Lyon Cat. St-Jean": "Vieux Lyon - Cathédrale Saint-Jean",
    "St-Genis-Laval Hôp. Sud": "Saint-Genis-Laval Hôpital Sud",
}
LILLE_NAMES = {
    "Chu - Eurasanté": "CHU - Eurasanté",
    "Chu - Centre O. Lambret": "CHU - Centre Oscar Lambret",
    "Cité Scientifique Pr. Gabillard": "Cité Scientifique Professeur Gabillard",
}
TOULOUSE_NAMES = {"St-Michel - Marcel Langer": "Saint-Michel - Marcel Langer"}

# GTFS networks: transport.data.gouv.fr dataset id, resource title, metro route short names.
GTFS_NETWORKS: dict[str, dict[str, Any]] = {
    "marseille-metro": {
        "city": "Marseille",
        "dataset": "5b3b3de988ee38708ada1789",
        "resource": "GTFS RTM",
        "label": "GTFS RTM",
        "routes": ["M1", "M2"],
        "licence": "Licence Ouverte 2.0",
        "names": {},
    },
    "lille-metro": {
        "city": "Lille",
        "dataset": "665fe73f1da7949369f23bb5",
        "resource": None,  # the dataset's only GTFS resource
        "label": "Ilévia GTFS",
        "routes": ["M1", "M2"],
        "licence": "Licence Ouverte 2.0",
        "names": LILLE_NAMES,
    },
    "toulouse-metro": {
        "city": "Toulouse",
        "dataset": "56b0c2fba3a7294d39b88a86",
        "resource": "Tisseo_GTFS.zip",
        "label": "Tisséo GTFS",
        "routes": ["A", "B"],
        "licence": "ODbL 1.0",
        "names": TOULOUSE_NAMES,
    },
    "rennes-metro": {
        "city": "Rennes",
        "dataset": "580defb1a3a7292dcfa9d33f",
        "resource": "GTFS (Version en cours)",
        "label": "STAR GTFS, version en cours",
        "routes": ["a", "b"],
        "licence": "ODbL 1.0",
        "names": {},
    },
}
SLUGS = ["paris-metro", "lyon-metro", *GTFS_NETWORKS]


# --- Downloads -----------------------------------------------------------------------------


def fetch(url: str, path: Path) -> Path:
    """Download `url` to `path` once (a cached file is reused). Never logs the URL."""
    if path.exists():
        return path
    path.parent.mkdir(parents=True, exist_ok=True)
    headers = {"User-Agent": USER_AGENT}
    with httpx.stream("GET", url, headers=headers, follow_redirects=True, timeout=180) as r:
        r.raise_for_status()
        with path.open("wb") as f:
            for chunk in r.iter_bytes():
                f.write(chunk)
    return path


def fetch_json(url: str, path: Path) -> Any:
    return json.loads(fetch(url, path).read_text(encoding="utf-8"))


# --- Geometry ------------------------------------------------------------------------------


def metres(a: Coord, b: Coord) -> float:
    """Equirectangular distance; fine at city scale."""
    k = math.cos(math.radians((a[1] + b[1]) / 2))
    return math.hypot((a[0] - b[0]) * k * 111_320, (a[1] - b[1]) * 110_574)


def project(point: Coord, line: list[Coord]) -> tuple[float, float]:
    """(distance from `point` to the polyline, distance along it to the nearest spot), metres."""
    best, best_along, along = math.inf, 0.0, 0.0
    for a, b in zip(line, line[1:], strict=False):
        seg = metres(a, b)
        k = math.cos(math.radians(a[1]))
        ax, ay = (b[0] - a[0]) * k * 111_320, (b[1] - a[1]) * 110_574
        px, py = (point[0] - a[0]) * k * 111_320, (point[1] - a[1]) * 110_574
        t = 0.0 if seg == 0 else max(0.0, min(1.0, (px * ax + py * ay) / (seg * seg)))
        d = math.hypot(px - t * ax, py - t * ay)
        if d < best:
            best, best_along = d, along + t * seg
        along += seg
    return best, best_along


def order_along(shape: list[Coord], stations: dict[str, Coord]) -> tuple[str, ...]:
    """Stations within reach of `shape`, in the order the shape passes them."""
    hits = []
    for name, coord in stations.items():
        dist, along = project(coord, shape)
        if dist <= MAX_STATION_TO_SHAPE_M:
            hits.append((along, name))
    return tuple(name for _, name in sorted(hits))


def warn_spread(slug: str, coords: dict[str, list[Coord]], limit_m: float = 400) -> None:
    """Stops merged by name should be one place; say so if they're far apart."""
    for name, cs in coords.items():
        centre = mean_coord(cs)
        if max(metres(c, centre) for c in cs) > limit_m:
            print(f"  {slug}: stops named '{name}' are over {limit_m:.0f} m apart", file=sys.stderr)


def mean_coord(coords: Iterable[Coord]) -> Coord:
    cs = list(coords)
    return (statistics.fmean(c[0] for c in cs), statistics.fmean(c[1] for c in cs))


# --- Paths from patterns -------------------------------------------------------------------


def contains(longer: tuple[str, ...], shorter: tuple[str, ...]) -> bool:
    """True if `shorter` runs inside `longer` as a contiguous stretch, either way round."""
    n = len(shorter)
    for seq in (longer, longer[::-1]):
        if any(seq[i : i + n] == shorter for i in range(len(seq) - n + 1)):
            return True
    return False


def derive_paths(
    patterns: list[Pattern], start: str | None = None, ends: tuple[str, ...] = ()
) -> list[list[str]]:
    """Full-length paths of one line, all starting at `start` (default: first pattern's start).

    Patterns inside a longer one are short turns and dropped; the rest are oriented to begin at
    `start`. With `ends`, only paths ending at one of them are kept, ordered as `ends` (trunk
    first); paths sharing an end (one-way loops): the side run from `start` first.
    """
    patterns = [p for p in patterns if len(p[0]) >= 2]
    if not patterns:
        return []
    start = start or patterns[0][0][0]
    kept: list[tuple[str, ...]] = []
    for seq, _ in sorted(patterns, key=lambda p: p[0][0] != start):
        if any(len(other) > len(seq) and contains(other, seq) for other, _ in patterns):
            continue
        oriented = seq if seq[0] == start else seq[::-1] if seq[-1] == start else None
        if oriented is None or oriented in kept:
            continue
        if ends and oriented[-1] not in ends:
            continue
        kept.append(oriented)
    if ends:
        kept.sort(key=lambda p: ends.index(p[-1]))
    return [list(p) for p in kept]


# --- Output --------------------------------------------------------------------------------


def text_color_for(hex_color: str) -> str:
    r, g, b = (int(hex_color[i : i + 2], 16) for i in (1, 3, 5))
    return "#000000" if 0.299 * r + 0.587 * g + 0.114 * b > 150 else "#FFFFFF"


def hex_color(value: str | None) -> str | None:
    if not value:
        return None
    value = value.strip().lstrip("#").upper()
    return f"#{value}" if re.fullmatch(r"[0-9A-F]{6}", value) else None


def line_entry(label: str, color: str | None, text: str | None, paths: list[list[str]]) -> dict:
    color = hex_color(color) or "#888888"
    return {
        "line": label,
        "color": color,
        "text_color": hex_color(text) or text_color_for(color),
        "paths": paths,
    }


def network(
    city: str,
    source: str,
    licence: str,
    slug: str,
    lines: list[dict],
    coords: dict[str, Coord],
) -> dict:
    used = {s for line in lines for path in line["paths"] for s in path}
    stations = [
        {"name": n, "lat": round(coords[n][1], 5), "lon": round(coords[n][0], 5)}
        for n in sorted(used, key=str.casefold)
    ]
    return {
        "city": city,
        "source": source,
        "licence": licence,
        "attribution": ATTRIBUTION[slug],
        "lines": lines,
        "stations": stations,
    }


def dump(data: dict) -> str:
    """Compact JSON, one line per line object and per station."""

    def one(v: Any) -> str:
        return json.dumps(v, ensure_ascii=False, separators=(",", ":"))

    head = ",\n".join(f"{one(k)}:{one(data[k])}" for k in ("city", "source", "licence"))
    lines = ",\n".join(one(line) for line in data["lines"])
    stations = ",\n".join(one(s) for s in data["stations"])
    return (
        f"{{{head},\n{one('attribution')}:{one(data['attribution'])},\n"
        f'"lines":[\n{lines}],\n"stations":[\n{stations}]}}\n'
    )


# --- Self-check (the server's validation rules) --------------------------------------------


def check(data: dict) -> list[str]:
    """Every rule the server applies to a bundled network; an empty list means clean."""
    problems: list[str] = []
    names = [s["name"] for s in data["stations"]]
    folded = [n.strip().casefold() for n in names]
    for n in {n for n in folded if folded.count(n) > 1}:
        problems.append(f"Two stations named '{n}'.")
    for s in data["stations"]:
        if not 1 <= len(s["name"]) <= 80:
            problems.append(f"'{s['name']}': name must be 1-80 chars.")
        if not (-90 <= s["lat"] <= 90 and -180 <= s["lon"] <= 180):
            problems.append(f"'{s['name']}': lat/lon out of range.")
    coords = {s["name"]: (s["lon"], s["lat"]) for s in data["stations"]}
    on_a_line: set[str] = set()
    labels = [line["line"].casefold() for line in data["lines"]]
    if not 1 <= len(labels) <= 60 or len(set(labels)) != len(labels):
        problems.append("Lines must be 1-60, labels unique.")
    for line in data["lines"]:
        problems += check_line(line, coords)
        on_a_line |= {s for path in line["paths"] for s in path}
    problems += [f"'{n}' is on no line." for n in names if n not in on_a_line]
    if len(names) > 1500:
        problems.append("A network has at most 1500 stations.")
    return problems


def check_line(line: dict, coords: dict[str, Coord]) -> list[str]:
    x, paths, problems = line["line"], line["paths"], []
    if not 1 <= len(x) <= 12:
        problems.append(f"Line '{x}': label must be 1-12 chars.")
    for key in ("color", "text_color"):
        if not re.fullmatch(r"#[0-9A-F]{6}", line.get(key, "")):
            problems.append(f"Line {x}: {key} must be #RRGGBB.")
    if not 1 <= len(paths) <= 4:
        problems.append(f"Line {x}: needs 1-4 paths, has {len(paths)}.")
    for path in paths:
        if not 2 <= len(path) <= 200:
            problems.append(f"Line {x}: a path needs 2-200 stations.")
        problems += [
            f"Line {x}: a path visits '{s}' twice." for s in set(path) if path.count(s) > 1
        ]
        problems += [f"Line {x}: '{s}' isn't in stations." for s in path if s not in coords]
    if len({p[0] for p in paths if p}) > 1:
        problems.append(f"Line {x}: every path must start at the same terminus.")
    seen: list[list[str]] = []
    for path in paths:
        if path in seen or path[::-1] in seen:
            problems.append(f"Line {x}: two paths are the same.")
        seen.append(path)
    hops = [
        (metres(coords[a], coords[b]), a, b)
        for path in paths
        for a, b in zip(path, path[1:], strict=False)
        if a in coords and b in coords
    ]
    if hops:
        median = statistics.median(h for h, _, _ in hops)
        for h, a, b in hops:
            if h > 3000 and h > 4 * median:
                problems.append(f"Line {x}: {a} -> {b} is {h / 1000:.1f} km (warning W1).")
    return problems


# --- Paris (IDFM open data) ----------------------------------------------------------------


def clean(name: str) -> str:
    """Drop invisible characters and stray spaces some sources carry."""
    return re.sub(r"\s+", " ", re.sub(r"[​-‍﻿]", "", name)).strip()


def line_sort_key(label: str) -> tuple[int, str]:
    m = re.match(r"(\d+)(.*)", label)
    return (int(m[1]), m[2]) if m else (10_000, label)


def require_all_placed(where: str, stations: Iterable[str], paths: list[list[str]]) -> None:
    """A station the source puts on a line but no derived path holds means a bad order: stop."""
    missing = set(stations) - {s for p in paths for s in p}
    if missing:
        raise SystemExit(f"{where}: stations on no path: {sorted(missing)}")


def one_way_only(
    seq: tuple[str, ...], label: str, start: str, ends: tuple[str, ...]
) -> tuple[str, ...]:
    """Drop stations of a one-way loop that this pattern's direction doesn't serve."""
    one_way = PARIS_ONE_WAY.get(label, {})
    if not one_way or not seq:
        return seq
    if seq[0] == start or seq[-1] in ends:
        direction = "out"
    elif seq[-1] == start or seq[0] in ends:
        direction = "back"
    else:
        return seq
    return tuple(s for s in seq if one_way.get(s, direction) == direction)


def idfm_export(cache: Path, dataset: str, where: str) -> list[dict]:
    url = f"{IDFM}/{dataset}/exports/json?" + str(httpx.QueryParams(where=where))
    return fetch_json(url, cache / "paris" / f"{dataset}.json")


def build_paris(cache: Path) -> tuple[dict, dict]:
    refs = idfm_export(cache, "referentiel-des-lignes", 'transportmode="metro"')
    shapes = idfm_export(
        cache, "traces-des-lignes-de-transport-en-commun-idfm", 'route_type="Subway"'
    )
    gares = idfm_export(cache, "emplacement-des-gares-idf", 'mode="METRO"')
    active = {r["id_line"]: r for r in refs if r["status"] == "active"}
    shape_by_line = {s["id_ilico"]: s["shape"]["geometry"]["coordinates"] for s in shapes}
    in_service = [
        g
        for g in gares
        if g["idrefligc"] in active
        and g["idrefligc"] in shape_by_line
        and (g["date_mise"] or "0")[:10] <= TODAY.isoformat()
    ]
    # One name per stop area (zda): interchanges share it across lines.
    by_area: dict[int, list[dict]] = collections.defaultdict(list)
    for g in in_service:
        by_area[g["id_ref_zda"]].append(g)
    area_name = {
        area: collections.Counter(clean(g["nom_gares"]) for g in gs).most_common(1)[0][0]
        for area, gs in by_area.items()
    }
    coords = {
        area_name[a]: mean_coord((g["geo_point_2d"]["lon"], g["geo_point_2d"]["lat"]) for g in gs)
        for a, gs in by_area.items()
    }
    lines = []
    labels = {g["idrefligc"]: g["indice_lig"] for g in in_service}
    for line_id, label in sorted(labels.items(), key=lambda kv: line_sort_key(kv[1])):
        stations = {
            area_name[g["id_ref_zda"]]: (g["geo_point_2d"]["lon"], g["geo_point_2d"]["lat"])
            for g in in_service
            if g["idrefligc"] == line_id
        }
        start, ends = PARIS_TERMINI[label]
        patterns = [
            (one_way_only(order_along([tuple(p) for p in part], stations), label, start, ends), 1)
            for part in shape_by_line[line_id]
        ]
        paths = derive_paths(patterns, start, ends)
        branch_only = PARIS_BRANCH_ONLY.get(label, {})
        paths = [[s for s in p if branch_only.get(s, p[-1]) == p[-1]] for p in paths]
        require_all_placed(f"paris-metro {label}", stations, paths)
        ref = active[line_id]
        lines.append(line_entry(label, ref["colourweb_hexa"], ref["textcolourweb_hexa"], paths))
    data = network(
        "Paris",
        f"{IDFM_PAGE}/emplacement-des-gares-idf/",
        "ODbL 1.0",
        "paris-metro",
        lines,
        coords,
    )
    meta = {
        name: fetch_json(f"{IDFM}/{ds}", cache / "paris" / f"meta-{ds}.json")
        for name, ds in [
            (
                "Stations: emplacement-des-gares-idf (Licence Ouverte 2.0)",
                "emplacement-des-gares-idf",
            ),
            (
                "Shapes: traces-des-lignes-de-transport-en-commun-idfm (ODbL)",
                "traces-des-lignes-de-transport-en-commun-idfm",
            ),
            ("Colours: referentiel-des-lignes (ODbL)", "referentiel-des-lignes"),
        ]
    }
    sources = {
        name: (f"{IDFM_PAGE}/{m['dataset_id']}/", m["metas"]["default"]["modified"][:10])
        for name, m in meta.items()
    }
    return data, sources


# --- Lyon (data.grandlyon.com open layers) -------------------------------------------------


def build_lyon(cache: Path) -> tuple[dict, dict]:
    traces = fetch_json(
        GRANDLYON_WFS.format(layer="tcl_sytral.tcllignemf_2_0_0"), cache / "lyon" / "lines.json"
    )["features"]
    stops = fetch_json(
        GRANDLYON_WFS.format(layer="tcl_sytral.tclarret"), cache / "lyon" / "stops.json"
    )["features"]
    metro = sorted(
        (t for t in traces if t["properties"]["famille_transport"] == "MET"),
        key=lambda t: (t["properties"]["ligne"], t["properties"]["sens"] != "Aller"),
    )
    labels = sorted({t["properties"]["ligne"] for t in metro})
    platforms: dict[str, dict[str, list[Coord]]] = {
        x: collections.defaultdict(list) for x in labels
    }
    for stop in stops:
        served = (stop["properties"]["desserte"] or "").split(",")
        for line in {d.split(":")[0] for d in served} & set(labels):
            name = fixed_name(stop["properties"]["nom"], LYON_NAMES)
            platforms[line][name].append(tuple(stop["geometry"]["coordinates"]))
    seen = collections.defaultdict(list)
    for line in labels:
        for name, cs in platforms[line].items():
            seen[name] += cs
    warn_spread("lyon-metro", seen)
    coords = {name: mean_coord(cs) for name, cs in seen.items()}
    lines = []
    for label in labels:
        stations = {n: mean_coord(cs) for n, cs in platforms[label].items()}
        patterns = [
            (
                order_along(
                    [tuple(p) for part in t["geometry"]["coordinates"] for p in part], stations
                ),
                1,
            )
            for t in metro
            if t["properties"]["ligne"] == label
        ]
        color = next(
            t["properties"]["couleur_hex"] for t in metro if t["properties"]["ligne"] == label
        )
        paths = derive_paths(patterns)
        require_all_placed(f"lyon-metro {label}", stations, paths)
        lines.append(line_entry(label, color, None, paths))
    tcl = "du-reseau-transports-en-commun-lyonnais"
    page = f"{DATAGOUV}/datasets/lignes-de-metro-et-funiculaire-{tcl}"
    stops_page = f"{DATAGOUV}/datasets/points-darret-{tcl}"
    sources = {}
    for name, url, key in [
        ("Lines: tcl_sytral.tcllignemf_2_0_0 (Licence Ouverte 2.0)", page, "lines"),
        ("Stops: tcl_sytral.tclarret (Licence Ouverte 2.0)", stops_page, "stops"),
    ]:
        slug = url.rsplit("/", 1)[-1]
        meta = fetch_json(f"{DATAGOUV}/api/1/datasets/{slug}/", cache / "lyon" / f"meta-{key}.json")
        sources[name] = (url, meta["last_update"][:10])
    data = network("Lyon", page, "Licence Ouverte 2.0", "lyon-metro", lines, coords)
    return data, sources


def fixed_name(name: str, table: dict[str, str]) -> str:
    name = clean(name)
    return table.get(name, name)


# --- GTFS networks (transport.data.gouv.fr) ------------------------------------------------


def lowercase_particles(name: str) -> str:
    """'Porte De Douai' -> 'Porte de Douai', 'Mairie D'Hellemmes' -> 'Mairie d'Hellemmes'."""
    return re.sub(r"(?<=\s)(De|Des|Du|D')(?=\s|\w)", lambda m: m[1].lower(), name)


def read_csv(archive: zipfile.ZipFile, member: str) -> list[dict[str, str]]:
    with archive.open(member) as f:
        return list(csv.DictReader(io.TextIOWrapper(f, encoding="utf-8-sig")))


def gtfs_resource(cache: Path, slug: str, cfg: dict) -> tuple[str, dict]:
    """The GTFS resource of the dataset, resolved at run time (some URLs carry an API key)."""
    meta = fetch_json(f"{TRANSPORT}/api/datasets/{cfg['dataset']}", cache / slug / "dataset.json")
    gtfs = [r for r in meta["resources"] if r.get("format") == "GTFS"]
    if cfg["resource"]:
        gtfs = [r for r in gtfs if r.get("title") == cfg["resource"]]
    if len(gtfs) != 1:
        raise SystemExit(f"{slug}: expected one GTFS resource, found {len(gtfs)}")
    return meta["page_url"], gtfs[0]


def build_gtfs(cache: Path, slug: str) -> tuple[dict, dict]:
    cfg = GTFS_NETWORKS[slug]
    page, resource = gtfs_resource(cache, slug, cfg)
    archive = zipfile.ZipFile(fetch(resource["url"], cache / slug / "gtfs.zip"))
    names: dict[str, str] = cfg["names"]
    rename: Callable[[str], str] = lambda n: names.get(clean(n), lowercase_particles(clean(n)))  # noqa: E731
    unused = set(names) - {clean(s["stop_name"]) for s in read_csv(archive, "stops.txt")}
    if unused:
        print(f"  {slug}: unused name fix-ups: {sorted(unused)}", file=sys.stderr)
    routes = {
        r["route_id"]: r
        for r in read_csv(archive, "routes.txt")
        if r["route_type"] == "1" and r["route_short_name"] in cfg["routes"]
    }
    trips = {t["trip_id"]: t for t in read_csv(archive, "trips.txt") if t["route_id"] in routes}
    stops = {s["stop_id"]: s for s in read_csv(archive, "stops.txt")}
    visits: dict[str, list[tuple[int, str]]] = collections.defaultdict(list)
    for st in read_csv(archive, "stop_times.txt"):
        if st["trip_id"] in trips:
            visits[st["trip_id"]].append((int(st["stop_sequence"]), st["stop_id"]))

    def station(stop_id: str) -> dict[str, str]:
        stop = stops[stop_id]
        return stops.get(stop["parent_station"], stop) if stop["parent_station"] else stop

    counts: dict[tuple[str, str, tuple[str, ...]], int] = collections.Counter()
    coords_seen: dict[str, list[Coord]] = collections.defaultdict(list)
    for trip_id, seq in visits.items():
        trip = trips[trip_id]
        parents = [station(stop_id) for _, stop_id in sorted(seq)]
        for p in parents:
            coords_seen[rename(p["stop_name"])].append((float(p["stop_lon"]), float(p["stop_lat"])))
        names_seq = tuple(rename(p["stop_name"]) for p in parents)
        counts[(trip["route_id"], trip["direction_id"] or "0", names_seq)] += 1
    warn_spread(slug, coords_seen)
    coords = {n: mean_coord(set(cs)) for n, cs in coords_seen.items()}
    lines = []
    for label in cfg["routes"]:
        route = next(r for r in routes.values() if r["route_short_name"] == label)
        found = [(k, n) for k, n in counts.items() if k[0] == route["route_id"]]
        top = max(n for _, n in found)
        patterns = [
            (seq, n)
            for (_, _, seq), n in sorted(found, key=lambda kn: (kn[0][1], -kn[1]))
            if n >= top / 10  # rare one-off runs (depot moves) aren't the line
        ]
        paths = derive_paths(patterns)
        lines.append(line_entry(label, route["route_color"], route["route_text_color"], paths))
    data = network(cfg["city"], page, cfg["licence"], slug, lines, coords)
    licence = "ODbL" if cfg["licence"].startswith("ODbL") else "Licence Ouverte 2.0"
    sources = {f"{cfg['label']} ({licence})": (page, (resource.get("updated") or "")[:10])}
    return data, sources


# --- SOURCES.md ----------------------------------------------------------------------------


def sources_section(slug: str, data: dict, sources: dict[str, tuple[str, str]]) -> str:
    rows = "\n".join(
        f"| {name} | <{url}> | {updated} |" for name, (url, updated) in sources.items()
    )
    return (
        f"## {slug}\n\n"
        f"- City: {data['city']}; licence of the file: {data['licence']}\n"
        f'- Attribution: "{data["attribution"]}"\n'
        f"- Built: {TODAY.isoformat()}; {len(data['lines'])} lines, "
        f"{len(data['stations'])} stations\n\n"
        "| Dataset | URL | Source updated |\n|---|---|---|\n"
        f"{rows}\n"
    )


SOURCES_HEADER = """# Bundled metro networks: sources

Built by `api/scripts/build_networks.py` from official open data (spec 039). The bundle as a
whole is published under ODbL 1.0 (see `LICENSE.md`); Licence Ouverte 2.0 data is merged into it.
Not used: the IDFM GTFS and the Lyon GTFS (Licence Mobilités, not ODbL-compatible).
"""


def write_sources(sections: dict[str, str]) -> None:
    path = OUT_DIR / "SOURCES.md"
    existing: dict[str, str] = {}
    if path.exists():
        for chunk in path.read_text(encoding="utf-8").split("\n## ")[1:]:
            existing[chunk.split("\n", 1)[0].strip()] = "## " + chunk.rstrip() + "\n"
    existing.update(sections)
    body = "\n".join(existing[s] for s in SLUGS if s in existing)
    path.write_text(SOURCES_HEADER + "\n" + body, encoding="utf-8")


# --- Main ----------------------------------------------------------------------------------


def build(slug: str, cache: Path) -> tuple[dict, dict]:
    if slug == "paris-metro":
        return build_paris(cache)
    if slug == "lyon-metro":
        return build_lyon(cache)
    return build_gtfs(cache, slug)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--only", choices=SLUGS, action="append", help="build only these")
    parser.add_argument("--cache", type=Path, help="download dir (default: a fresh temp dir)")
    args = parser.parse_args()
    cache = args.cache or Path(tempfile.mkdtemp(prefix="la-carte-networks-"))
    print(f"downloads: {cache}")
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    sections, failed = {}, False
    started = datetime.now(UTC)
    for slug in args.only or SLUGS:
        data, sources = build(slug, cache)
        problems = check(data)
        if problems:
            failed = True
            print(f"{slug}: NOT written, {len(problems)} problems:")
            for p in problems:
                print(f"  - {p}")
            continue
        text = dump(data)
        (OUT_DIR / f"{slug}.json").write_text(text, encoding="utf-8")
        sections[slug] = sources_section(slug, data, sources)
        sizes = ", ".join(f"{x['line']}:{len(x['paths'])}" for x in data["lines"])
        print(
            f"{slug}: {len(data['stations'])} stations, lines {sizes}, "
            f"{len(text.encode()) / 1024:.1f} KB"
        )
    if sections:
        write_sources(sections)
    print(f"done in {(datetime.now(UTC) - started).total_seconds():.0f}s")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
