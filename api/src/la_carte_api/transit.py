"""Transit networks (spec 039): the bundle, validation, and what a station's cards show.

A network is lines of ordered paths over named stations (`NetworkData`). Every adjacency comes
from one path, so symmetry and "each line is one chain" hold by construction; a station's
neighbours, lines and strips are read from the paths here, never stored. On a mapped network
(spec 049) the cards are drawn on a small map the server cuts around the station (`map_view`),
and `place` cards (spec 051) are answered on the whole network's map (`network_map`).
"""

import hashlib
import json
import math
import re
import statistics
import unicodedata
from collections.abc import Iterator
from dataclasses import dataclass
from functools import cache
from pathlib import Path
from urllib.parse import urlsplit
from uuid import UUID

from la_carte_api.models import (
    MapAsk,
    MapBase,
    MapEdge,
    MapPlace,
    MapStation,
    NetworkData,
    NetworkLineData,
    NetworkMap,
    NetworkMapStation,
    Position,
    Station,
    StationData,
    StationNeighbour,
    Transit,
    TransitLine,
    TransitMap,
    TransitMapZoom,
    TransitPlace,
)

NEIGHBOURS = "neighbours"
LINES = "lines"
PLACE = "place"  # spec 051: find the station on the whole network's map, mapped networks only
ANGLES = (NEIGHBOURS, LINES, PLACE)
MAP = "map"  # the `neighbours` angle's card on a mapped network: prompt ["map"]
MAPPED = frozenset({"Paris metro"})  # bundles drawn on a map (spec 049 decision 3)

STATION_NOTES = "Station notes come from a network: use add_network."

# Bundle order (list_networks shows them in it): name -> file in `networks/`.
BUNDLE = {
    "Paris metro": "paris-metro.json",
    "Lyon metro": "lyon-metro.json",
    "Marseille metro": "marseille-metro.json",
    "Lille metro": "lille-metro.json",
    "Toulouse metro": "toulouse-metro.json",
    "Rennes metro": "rennes-metro.json",
}
BUNDLE_DIR = Path(__file__).parent / "networks"

MAX_NAME = 60
MAX_LINES = 60
MAX_LINE_LABEL = 12
MAX_PATHS = 4
MAX_PATH = 200
MAX_STATION_NAME = 80
MAX_STATIONS = 1500
LONG_HOP_KM = 3.0  # W1: a hop longer than this and LONG_HOP_FACTOR x the line's median
LONG_HOP_FACTOR = 4
STRIP_SIDE = 2  # stations shown on each side of the hidden one

_HEX = re.compile(r"^#[0-9A-Fa-f]{6}$")


class InvalidNetwork(ValueError):
    """Network data or an import's choice breaks a rule (spec 039 V1-V12). The message names the
    network, line or station, never invents a fix."""


@cache
def bundle() -> dict[str, NetworkData]:
    """The bundled networks, by name, in bundle order (read once; validated by the tests)."""
    return {
        name: NetworkData.model_validate(json.loads((BUNDLE_DIR / file).read_text()))
        for name, file in BUNDLE.items()
    }


def bundled_name(name: str) -> str | None:
    """The bundled network called `name` (any case), or None."""
    key = name.strip().casefold()
    return next((b for b in BUNDLE if b.casefold() == key), None)


# --- Validation --------------------------------------------------------------------------------


def check_name(name: str) -> str:
    name = name.strip()
    if not name:
        raise InvalidNetwork("network is required")
    if len(name) > MAX_NAME:
        raise InvalidNetwork(f"network is at most {MAX_NAME} characters.")
    return name


def validate(data: NetworkData) -> tuple[NetworkData, list[str]]:
    """`data` trimmed, colours uppercased and `text_color` filled in, plus its warnings (W1).
    `InvalidNetwork` on the first broken rule (V1-V11)."""
    for field in ("city", "licence", "attribution"):
        if not getattr(data, field).strip():
            raise InvalidNetwork(f"{field} is required")
    if not _is_http_url(data.source.strip()):
        raise InvalidNetwork("source must be the dataset's http(s) URL")
    if len(data.stations) > MAX_STATIONS:
        raise InvalidNetwork(f"A network has at most {MAX_STATIONS} stations.")
    if not 1 <= len(data.lines) <= MAX_LINES:
        raise InvalidNetwork(f"A network has 1 to {MAX_LINES} lines.")
    lines = [_clean_line(line) for line in data.lines]
    seen: set[str] = set()
    for line in lines:
        if line.line.casefold() in seen:
            raise InvalidNetwork(f"Line '{line.line}' appears twice.")
        seen.add(line.line.casefold())
    stations = _clean_stations(data)
    on_a_line: set[str] = set()
    for line in lines:
        for path in line.paths:
            for name in path:
                if name not in stations:
                    raise InvalidNetwork(f"Line {line.line}: '{name}' isn't in stations.")
                on_a_line.add(name)
    for name in stations:
        if name not in on_a_line:
            raise InvalidNetwork(f"'{name}' is on no line.")
    clean = NetworkData(
        city=data.city.strip(),
        source=data.source.strip(),
        licence=data.licence.strip(),
        attribution=data.attribution.strip(),
        lines=lines,
        stations=list(stations.values()),
    )
    return clean, long_hops(clean)


def _is_http_url(value: str) -> bool:
    try:
        parts = urlsplit(value)
        return parts.scheme in ("http", "https") and bool(parts.hostname)
    except ValueError:
        return False


def _clean_line(line: NetworkLineData) -> NetworkLineData:
    """One line checked (V2-V7), trimmed."""
    label = line.line.strip()
    if not 1 <= len(label) <= MAX_LINE_LABEL:
        raise InvalidNetwork(f"Line '{label}': a line's name is 1 to {MAX_LINE_LABEL} characters.")
    color = line.color.strip()
    text_color = (line.text_color or "").strip() or None
    if not _HEX.match(color) or (text_color is not None and not _HEX.match(text_color)):
        raise InvalidNetwork(f"Line {label}: color must be #RRGGBB.")
    if not 1 <= len(line.paths) <= MAX_PATHS:
        raise InvalidNetwork(f"Line {label}: a line has 1 to {MAX_PATHS} paths.")
    paths = [[name.strip() for name in path] for path in line.paths]
    for path in paths:
        if len(path) < 2:
            raise InvalidNetwork(f"Line {label}: a path needs at least 2 stations.")
        if len(path) > MAX_PATH:
            raise InvalidNetwork(f"Line {label}: a path has at most {MAX_PATH} stations.")
        seen: set[str] = set()
        for name in path:
            if name.casefold() in seen:
                raise InvalidNetwork(
                    f"Line {label}: a path visits '{name}' twice; circular lines aren't supported."
                )
            seen.add(name.casefold())
    first = paths[0][0]
    if any(path[0] != first for path in paths):
        raise InvalidNetwork(
            f"Line {label}: every path must start at the same terminus ('{first}')."
        )
    for i, path in enumerate(paths):
        if any(path in (other, other[::-1]) for other in paths[:i]):
            raise InvalidNetwork(f"Line {label}: two paths are the same.")
    return NetworkLineData(
        line=label,
        color=color.upper(),
        text_color=(text_color or _contrasting(color)).upper(),
        paths=paths,
    )


def _contrasting(color: str) -> str:
    """Black or white, whichever reads better on `color` (WCAG relative luminance)."""

    def channel(hex_pair: str) -> float:
        c = int(hex_pair, 16) / 255
        return c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4

    r, g, b = (channel(color[i : i + 2]) for i in (1, 3, 5))
    luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
    return "#000000" if (luminance + 0.05) / 0.05 >= 1.05 / (luminance + 0.05) else "#FFFFFF"


def _clean_stations(data: NetworkData) -> dict[str, StationData]:
    """name -> station, trimmed, checked (V9 names, V10)."""
    stations: dict[str, StationData] = {}
    keys: set[str] = set()
    for station in data.stations:
        name = station.name.strip()
        if not 1 <= len(name) <= MAX_STATION_NAME:
            raise InvalidNetwork(f"Station '{name}': a name is 1 to {MAX_STATION_NAME} characters.")
        if name.casefold() in keys:
            raise InvalidNetwork(f"Two stations named '{name}'.")
        keys.add(name.casefold())
        if not (-90 <= station.lat <= 90 and -180 <= station.lon <= 180):
            raise InvalidNetwork(f"'{name}': lat/lon out of range.")
        stations[name] = station.model_copy(update={"name": name})
    return stations


def check_choice(
    network: str,
    data: NetworkData,
    angles: list[str],
    lines: list[str] | None,
    mapped: bool,
    sent_data: bool = False,
) -> list[str] | None:
    """V12: `angles` a non-empty subset of ANGLES (`place` only when `mapped`, never with data the
    caller sent: spec 051), `lines` (when given) lines of the network. Returns the chosen lines as
    the network names them (None = all)."""
    if not angles:
        raise InvalidNetwork(f"Choose at least one angle: {', '.join(ANGLES)}.")
    for angle in angles:
        if angle not in ANGLES:
            raise InvalidNetwork(
                f"Unknown angle '{angle}': use neighbours (drawn as a map on networks with map "
                "data), lines, place (networks with map data only)."
            )
    if PLACE in angles and sent_data:
        raise InvalidNetwork(
            "'place' needs our map data, and data you send never has it: import without data, "
            "or drop place."
        )
    if PLACE in angles and not mapped:
        raise InvalidNetwork(
            f"'place' needs our map data: {network} has none (list_networks shows map: true "
            "where it does)."
        )
    if lines is None:
        return None
    if not lines:
        raise InvalidNetwork("lines is null (every line) or names at least one line.")
    by_key = {line.line.casefold(): line.line for line in data.lines}
    chosen: list[str] = []
    for line in lines:
        if (label := by_key.get(line.strip().casefold())) is None:
            raise InvalidNetwork(f"Line '{line}' isn't in {network}.")
        if label not in chosen:
            chosen.append(label)
    return [line.line for line in data.lines if line.line in chosen]  # network order


def long_hops(data: NetworkData) -> list[str]:
    """W1: hops longer than LONG_HOP_KM and LONG_HOP_FACTOR x their line's median hop."""
    where = {s.name: (s.lat, s.lon) for s in data.stations}
    warnings: list[str] = []
    for line in data.lines:
        hops = {(a, b): _km(where[a], where[b]) for path in line.paths for a, b in _pairs(path)}
        median = statistics.median(hops.values())
        for (a, b), km in hops.items():
            if km > LONG_HOP_KM and km > LONG_HOP_FACTOR * median:
                warnings.append(
                    f"Line {line.line}: {a} → {b} is {km:.1f} km, far longer than the line's "
                    "other hops: check the order."
                )
    return warnings


def _pairs[T](path: list[T]) -> Iterator[tuple[T, T]]:
    return zip(path, path[1:], strict=False)


def _km(a: tuple[float, float], b: tuple[float, float]) -> float:
    """Great-circle distance (haversine)."""
    lat1, lon1, lat2, lon2 = map(math.radians, (*a, *b))
    h = (
        math.sin((lat2 - lat1) / 2) ** 2
        + math.cos(lat1) * math.cos(lat2) * math.sin((lon2 - lon1) / 2) ** 2
    )
    return 2 * 6371.0088 * math.asin(math.sqrt(h))


# --- Reading a network -------------------------------------------------------------------------


def plan(
    data: NetworkData, angles: list[str], lines: list[str] | None, mapped: bool
) -> list[tuple[str, list[str]]]:
    """What an import creates: (station, card prompt) pairs in teaching order (decision 8).
    Line by line (network order), each path from its first station: a station's `neighbours`
    card for a line when that line is walked (mapped, spec 049: its one `map` card, when its
    first chosen line is walked), its `lines` card right after its first card, then its `place`
    card (spec 051; `check_choice` allows it on mapped networks only). A station with no card
    (single-line station, `lines` angle only) gets no note."""
    serving = station_lines(data)
    pairs: list[tuple[str, list[str]]] = []
    for line in data.lines:
        if lines is not None and line.line not in lines:
            continue
        for path in line.paths:
            for name in path:
                where = [MAP] if mapped else [NEIGHBOURS, line.line]
                if NEIGHBOURS in angles and (name, where) not in pairs:
                    pairs.append((name, where))
                if LINES in angles and len(serving[name]) >= 2 and (name, [LINES]) not in pairs:
                    pairs.append((name, [LINES]))
                if PLACE in angles and (name, [PLACE]) not in pairs:
                    pairs.append((name, [PLACE]))
    return pairs


def station_lines(data: NetworkData) -> dict[str, list[NetworkLineData]]:
    """station -> the lines serving it, in network line order."""
    serving: dict[str, list[NetworkLineData]] = {s.name: [] for s in data.stations}
    for line in data.lines:
        for name in dict.fromkeys(name for path in line.paths for name in path):
            serving[name].append(line)
    return serving


def line_view(line: NetworkLineData) -> TransitLine:
    return TransitLine(line=line.line, color=line.color, text_color=line.text_color)


def card_view(
    network: str,
    data: NetworkData,
    station: str,
    prompt: list[str],
    base: "Basemap | None" = None,
    network_id: UUID | None = None,
) -> tuple[Transit, str, str] | None:
    """A station card's `transit` and its text `front` / `back` (decision 9); None when the
    station or line is no longer in the data. `base` set: the network is mapped (spec 049), so
    `map` and `lines` cards carry the window around the station, and `place` cards (spec 051)
    point at the network's map (`network_id`: the deck's network); without `base` a `place` card
    has no view."""
    serving = station_lines(data).get(station)
    if not serving:
        return None
    views = [line_view(line) for line in serving]
    if prompt == [PLACE]:
        if base is None or network_id is None:
            return None
        return _place_view(network, data, station, views, base, network_id)
    if prompt == [LINES]:
        transit = Transit(
            angle=MAP if base else LINES, network=network, line=None, stops=[], hidden=None,
            from_=None, to=None, lines=views,
            map=map_view(data, base, station, "lines") if base else None,
        )  # fmt: skip
        return transit, f"{station}: which lines?", " · ".join(v.line for v in views)
    if prompt == [MAP]:
        if base is None:
            return None
        window = map_view(data, base, station, "station", network_id)
        transit = Transit(
            angle=MAP, network=network, line=None, stops=[], hidden=None, from_=None, to=None,
            lines=[], map=window,
        )  # fmt: skip
        near = ", ".join(s.name for s in window.stations[1:] if s.name)  # the names the map offers
        return transit, f"Map, lines {' · '.join(v.line for v in views)}: ? next to {near}", station
    if len(prompt) != 2 or prompt[0] != NEIGHBOURS:
        return None
    line = next((line for line in serving if line.line == prompt[1]), None)
    if line is None:
        return None
    path = next(path for path in line.paths if station in path)
    i = path.index(station)
    start = max(0, i - STRIP_SIDE)
    stops = path[start : i + STRIP_SIDE + 1]
    transit = Transit(
        angle=NEIGHBOURS,
        network=network,
        line=line_view(line),
        stops=stops,
        hidden=i - start,
        from_=None if path[0] in stops else path[0],
        to=None if path[-1] in stops else path[-1],
        lines=[],
    )
    near = ["?" if name == station else name for name in path[max(0, i - 1) : i + 2]]
    return transit, f"Line {line.line}: {' · '.join(near)}", station


def _place_view(
    network: str,
    data: NetworkData,
    station: str,
    views: list[TransitLine],
    base: "Basemap",
    network_id: UUID,
) -> tuple[Transit, str, str]:
    """A place card (spec 051 decisions 9, 10): the network's map version and the places that
    would give the station away; the text asks where it is (one line, spec 064) and answers with its
    neighbours, then every line when it has more than one."""
    whole, hidden = _network_ref(base, station)
    transit = Transit(
        angle=PLACE, network=network, line=None, stops=[], hidden=None, from_=None, to=None,
        lines=views, map=None,
        place=TransitPlace(
            network_id=network_id, version=whole.version, station=station, hidden_places=hidden
        ),
    )  # fmt: skip
    others = " and other lines" if len(views) > 1 else ""  # spec 064: one line, never a count
    front = f"Place on the map: {station} (line {views[0].line}{others})"
    back = f"Next to {', '.join(neighbours(data, station))}"
    if len(views) > 1:
        back += f"; lines {' · '.join(v.line for v in views)}"
    return transit, front, back


def neighbours(data: NetworkData, station: str) -> list[str]:
    """The station's direct neighbours on any line: network line order, then path order."""
    found: dict[str, None] = {}
    for line in data.lines:
        for path in line.paths:
            if station in path:
                i = path.index(station)
                for j in (i - 1, i + 1):
                    if 0 <= j < len(path):
                        found[path[j]] = None
    return list(found)


def beyond_neighbours(data: NetworkData, station: str) -> list[str]:
    """The next station beyond each direct neighbour on the same line path (never the station)."""
    found: dict[str, None] = {}
    for line in data.lines:
        for path in line.paths:
            if station in path:
                i = path.index(station)
                for j in (i - 2, i + 2):
                    if 0 <= j < len(path) and path[j] != station:
                        found[path[j]] = None
    return list(found)


def station_view(network: str, data: NetworkData, station: str) -> Station | None:
    """A station note's `station` (lines, position, neighbours per line and direction)."""
    serving = station_lines(data).get(station)
    if not serving:
        return None
    where = next(s for s in data.stations if s.name == station)
    neighbours: list[StationNeighbour] = []
    for line in serving:
        for path in line.paths:
            if station not in path:
                continue
            i = path.index(station)
            for toward, j in ((path[0], i - 1), (path[-1], i + 1)):
                if 0 <= j < len(path):
                    entry = StationNeighbour(line=line.line, toward=toward, station=path[j])
                    if entry not in neighbours:
                        neighbours.append(entry)
    return Station(
        network=network,
        attribution=data.attribution,
        lines=[line_view(line) for line in serving],
        position=Position(lat=where.lat, lon=where.lon),
        neighbours=neighbours,
    )


# --- Station map (spec 049) --------------------------------------------------------------------

MAP_MIN_NAMES = 3  # fewer named neighbours: also name the stations one beyond them (decision 6),
MAP_MAX_BEYOND = 3  # at most this many, nearest first
MAP_K = 8  # the window reaches past the station's 8th-nearest station (decision 5)
MAP_FACTOR = 1.1
MAP_MIN_KM, MAP_MAX_KM = 1.2, 2.5
MAP_BAND = 1.14  # base shapes are clipped here: the window (+/-1) plus the clients' fade band
# An edge with no end inside the window is kept only when its drawn line reaches more than one
# stroke (5 pt of the clients' 150 pt unit) inside: less only shows in the fade band (decision 6).
MAP_EDGE_DEPTH = 1 - 5 / 150
MAP_SIMPLIFY = 0.005  # normalised units, under 1 pt on the clients' 300 pt window
MAP_ROAD_SIMPLIFY = 0.012  # roads are 4 pt strokes: under 2 pt is invisible
MAP_MIN_ROAD = 0.1  # a road piece shorter than this (15 pt) is dropped
MAP_MIN_AREA = 0.002  # a polygon smaller than this (normalised units squared) is dropped
KM_PER_DEGREE = 111.32
# Words of a place's name that don't give a station away (decision 15), accents folded.
GENERIC_WORDS = frozenset(
    "place gare porte pont musee jardin parc tour rue saint sainte palais grand canal".split()
)


@dataclass(frozen=True)
class Cut:
    """How base layers are cut into a frame: a station window (spec 049, the defaults) or the
    whole network (spec 051, `PLACE_CUT`)."""

    band: float = MAP_BAND  # clipped to |x|, |y| <= band
    simplify: float = MAP_SIMPLIFY
    road_simplify: float = MAP_ROAD_SIMPLIFY
    min_road: float = MAP_MIN_ROAD
    min_area: float = MAP_MIN_AREA
    digits: int = 3


WINDOW_CUT = Cut()


LatLon = tuple[float, float]
XY = tuple[float, float]
Box = tuple[float, float, float, float]  # min lat, min lon, max lat, max lon


@dataclass(frozen=True)
class Basemap:
    """A bundle's `.basemap.json` (built by `api/scripts/build_basemap.py`), ready to cut."""

    bundle: str  # the bundled network it belongs to
    credit: str
    attribution: str
    water: list[tuple[Box, list[list[LatLon]]]]  # polygons: rings, first outer
    parks: list[tuple[Box, list[list[LatLon]]]]
    roads: list[tuple[Box, list[LatLon]]]
    places: list[tuple[str, LatLon]]
    tracks: dict[tuple[str, str, str], list[LatLon]]  # (line, a, b) -> points between a and b


def basemap_path(bundled: str) -> Path:
    return BUNDLE_DIR / BUNDLE[bundled].replace(".json", ".basemap.json")


@cache
def basemap(bundled: str) -> Basemap | None:
    """The bundled network's base map, None without a file (read once)."""
    path = basemap_path(bundled)
    if not path.exists():
        return None
    raw = json.loads(path.read_text())

    def points(flat: list[float]) -> list[LatLon]:
        return list(zip(flat[::2], flat[1::2], strict=True))

    def polygons(layer: list[list[list[float]]]) -> list[tuple[Box, list[list[LatLon]]]]:
        shapes = [[points(ring)[:-1] for ring in polygon] for polygon in layer]  # rings closed
        return [(_box(rings[0]), rings) for rings in shapes]

    return Basemap(
        bundle=bundled,
        credit=raw["credit"],
        attribution=raw["attribution"],
        water=polygons(raw["water"]),
        parks=polygons(raw["parks"]),
        roads=[(_box(line), line) for line in map(points, raw["roads"])],
        places=[(p["name"], (p["lat"], p["lon"])) for p in raw["places"]],
        tracks={(t["line"], t["a"], t["b"]): points(t["points"]) for t in raw["tracks"]},
    )


def mapped_base(bundled_name: str | None) -> Basemap | None:
    """The base map when a network whose data is the bundle `bundled_name` is mapped (decision
    3: in MAPPED, with a base map file); None for agent data and unmapped bundles."""
    return basemap(bundled_name) if bundled_name in MAPPED else None


def _box(points: list[LatLon]) -> Box:
    lats, lons = [p[0] for p in points], [p[1] for p in points]
    return (min(lats), min(lons), max(lats), max(lons))


def _network_ref(base: Basemap, station: str) -> tuple[NetworkMap, list[str]]:
    """The network's map and the places on it that would give `station` away (051 decision
    10), for place cards and the map cards' zoom (052)."""
    whole = network_map(base.bundle)
    words = _words(station)
    return whole, [p.name for p in whole.base.places if _words(p.name) & words]


def map_view(
    data: NetworkData,
    base: Basemap,
    station: str,
    ask: MapAsk,
    network_id: UUID | None = None,
) -> TransitMap:
    """The window around `station` (decisions 5-7, 16): `ask` "station" (its map card) or
    "lines" (its lines card: same stations and labels, only its own lines' edges). A map card
    with `network_id` (the deck's network) also says where its window sits on the network's
    map (spec 052 `zoom`)."""
    where = {s.name: (s.lat, s.lon) for s in data.stations}
    lat0, lon0 = where[station]
    kx = KM_PER_DEGREE * math.cos(math.radians(lat0))

    def km(p: LatLon) -> XY:
        return ((p[1] - lon0) * kx, (p[0] - lat0) * KM_PER_DEGREE)

    r = window_radius([math.hypot(*km(p)) for name, p in where.items() if name != station])

    def norm(p: LatLon) -> XY:
        x, y = km(p)
        return (x / r, -y / r)

    xy = {name: norm(p) for name, p in where.items()}
    pairs: dict[frozenset[str], tuple[str, str, list[str]]] = {}
    for line in data.lines:
        for path in line.paths:
            for a, b in _pairs(path):
                entry = pairs.setdefault(frozenset((a, b)), (a, b, []))
                if line.line not in entry[2]:
                    entry[2].append(line.line)

    def inside(name: str) -> bool:
        return max(map(abs, xy[name])) <= 1

    kept = []
    for a, b, lines in pairs.values():
        shape = _simplify([xy[a], *[norm(p) for p in _track(base, lines, a, b)], xy[b]])
        deep = any(_clip_segment(p, q, MAP_EDGE_DEPTH) for p, q in _pairs(shape))
        if inside(a) or inside(b) or deep:
            kept.append((a, b, lines, shape))

    def by_distance(names: set[str]) -> list[str]:
        return sorted(names - {station}, key=lambda n: (math.hypot(*xy[n]), n))

    ends = {name for a, b, _, _ in kept for name in (a, b)}
    order = [
        station,
        *by_distance({name for name in where if inside(name)}),
        *by_distance({name for name in ends if not inside(name)}),
    ]
    index = {name: i for i, name in enumerate(order)}
    station_words = _words(station)

    def offered(name: str) -> bool:
        """Inside the window and not giving the answer away (no shared significant word)."""
        return inside(name) and not _words(name) & station_words

    named = [name for name in neighbours(data, station) if offered(name)]
    if len(named) < MAP_MIN_NAMES:
        beyond = {name for name in beyond_neighbours(data, station) if offered(name)}
        named += by_distance(beyond - set(named))[:MAP_MAX_BEYOND]
    labelled = {station, *named}
    stations = [
        MapStation(
            name=name if name in labelled else None,
            x=round(xy[name][0], 3) + 0.0,
            y=round(xy[name][1], 3) + 0.0,
            inside=inside(name),
        )
        for name in order
    ]
    own = {line.line for line in station_lines(data)[station]}
    edges = []
    for a, b, lines, shape in kept:
        shown = [line for line in lines if ask != "lines" or line in own]
        if shown:
            inner = shape[1:-1]
            edges.append(MapEdge(a=index[a], b=index[b], lines=shown, points=_flat(inner)))
    used = {line for edge in edges for line in edge.lines}
    return TransitMap(
        ask=ask,
        stations=stations,
        edges=edges,
        lines=[line_view(line) for line in data.lines if line.line in used],
        base=MapBase(
            water=_cut_polygons(base.water, norm, (lat0, lon0), r, kx),
            parks=_cut_polygons(base.parks, norm, (lat0, lon0), r, kx),
            roads=_cut_roads(base.roads, norm, (lat0, lon0), r, kx),
            places=[
                MapPlace(name=name, x=round(x, 3) + 0.0, y=round(y, 3) + 0.0)
                for name, p in base.places
                for x, y in [norm(p)]
                if max(abs(x), abs(y)) <= 1 and not _words(name) & station_words
            ],
        ),
        credit=base.credit,
        attribution=base.attribution,
        zoom=_zoom(base, station, r, network_id) if ask == "station" and network_id else None,
    )


def _zoom(base: Basemap, station: str, r: float, network_id: UUID) -> TransitMapZoom:
    """Spec 052: the window (radius `r` km) in the network map's units, and its hidden places."""
    whole, hidden = _network_ref(base, station)
    half_width = round(r / whole.km_per_unit, PLACE_DIGITS)
    return TransitMapZoom(
        network_id=network_id, version=whole.version, half_width=half_width, hidden_places=hidden
    )


def window_radius(distances: list[float]) -> float:
    """Decision 5: 1.1 x the distance (km) to the 8th-nearest other station (fewer: the
    farthest), within 1.2-2.5 km."""
    ranked = sorted(distances)
    d8 = ranked[min(MAP_K, len(ranked)) - 1]
    return min(max(MAP_FACTOR * d8, MAP_MIN_KM), MAP_MAX_KM)


# --- Network map (spec 051) ---------------------------------------------------------------------

PLACE_MARGIN = 1.05  # the unit is half the stations' box's longer side x this (decision 5)
PLACE_DIGITS = 4  # 0.0001 unit, about 1.3 m in Paris
PLACE_EASE = 3  # a track joins its station over 3x the station's distance from it (no spur)
PLACE_CUT = Cut(
    band=1.6,  # a fitted 342x480 (or 1.6:1 desktop) frame shows up to 1.4 (1.6) units
    simplify=0.0005,  # about 6 m in Paris, 1.4 pt at 16x in a 342 pt frame
    road_simplify=0.0005,
    min_road=0.002,
    min_area=0.00002,
    digits=PLACE_DIGITS,
)


def place_frame(bundled: str) -> tuple[float, float, float]:
    """(lat0, lon0, km per unit) of the bundle's network frame (decision 5): the centre of the
    stations' box, unit = half the box's longer side x 1.05. Spec 056's `paris` map shares it."""
    lat_min, lon_min, lat_max, lon_max = _box([(s.lat, s.lon) for s in bundle()[bundled].stations])
    lat0, lon0 = (lat_min + lat_max) / 2, (lon_min + lon_max) / 2
    kx = KM_PER_DEGREE * math.cos(math.radians(lat0))
    r = max((lon_max - lon_min) * kx, (lat_max - lat_min) * KM_PER_DEGREE) / 2 * PLACE_MARGIN
    return lat0, lon0, r


@cache
def network_map(bundled: str) -> NetworkMap:
    """The whole mapped bundle in one frame (decisions 4, 5): equirectangular at the centre of
    the stations' box, unit = half the box's longer side x 1.05, so every station lies within
    -1..1; x east, y down. Built once; `version` hashes the rest of the content."""
    data, base = bundle()[bundled], basemap(bundled)
    if base is None:
        raise ValueError(f"{bundled} has no base map")
    where = {s.name: (s.lat, s.lon) for s in data.stations}
    lat0, lon0, r = place_frame(bundled)
    kx = KM_PER_DEGREE * math.cos(math.radians(lat0))

    def norm(p: LatLon) -> XY:
        return ((p[1] - lon0) * kx / r, -(p[0] - lat0) * KM_PER_DEGREE / r)

    def at(value: float) -> float:
        return round(value, PLACE_DIGITS) + 0.0

    index = {name: i for i, name in enumerate(where)}
    pairs: dict[frozenset[str], tuple[str, str, list[str]]] = {}
    for line in data.lines:
        for path in line.paths:
            for a, b in _pairs(path):
                entry = pairs.setdefault(frozenset((a, b)), (a, b, []))
                if line.line not in entry[2]:
                    entry[2].append(line.line)
    edges = []
    for a, b, lines in pairs.values():
        ends = norm(where[a]), norm(where[b])
        track = _ease(ends, [norm(p) for p in _track(base, lines, a, b)])
        shape = _simplify([ends[0], *track, ends[1]], PLACE_CUT.simplify)
        points = _flat(shape[1:-1], PLACE_DIGITS)
        edges.append(MapEdge(a=index[a], b=index[b], lines=lines, points=points))
    centre = (lat0, lon0)
    unversioned = NetworkMap(
        version="",
        network=bundled,
        km_per_unit=round(r, 4),
        stations=[
            NetworkMapStation(name=name, x=at(x), y=at(y))
            for name, (x, y) in ((name, norm(p)) for name, p in where.items())
        ],
        edges=edges,
        lines=[line_view(line) for line in data.lines],
        base=MapBase(
            water=_cut_polygons(base.water, norm, centre, r, kx, PLACE_CUT),
            parks=_cut_polygons(base.parks, norm, centre, r, kx, PLACE_CUT),
            roads=_cut_roads(base.roads, norm, centre, r, kx, PLACE_CUT),
            places=[
                MapPlace(name=name, x=at(x), y=at(y))
                for name, p in base.places
                for x, y in [norm(p)]
                if max(abs(x), abs(y)) <= PLACE_CUT.band
            ],
        ),
        attribution=base.attribution,
    )
    content = unversioned.model_dump_json(exclude={"version"}).encode()
    return unversioned.model_copy(update={"version": hashlib.sha256(content).hexdigest()[:12]})


def _track(base: Basemap, lines: list[str], a: str, b: str) -> list[LatLon]:
    """The first of `lines` with a track between a and b, in a -> b order ([] = chord)."""
    for line in lines:
        if (line, a, b) in base.tracks:
            return base.tracks[line, a, b]
        if (line, b, a) in base.tracks:
            return base.tracks[line, b, a][::-1]
    return []


def _ease(ends: tuple[XY, XY], track: list[XY]) -> list[XY]:
    """A track's inner points eased into both stations: a station off its track (a station's
    position is the whole complex's, the track a platform's) would otherwise hang on a spur at
    right angles. Near each end, the points within `PLACE_EASE` x the station's distance from the
    track (at most half the chord) are replaced by the point where the track leaves that
    circle, so the line runs into the dot instead."""
    a, b = ends
    cap = math.dist(a, b) / 2
    track = _ease_start(a, track, cap)
    return _ease_start(b, track[::-1], cap)[::-1]


def _ease_start(station: XY, track: list[XY], cap: float) -> list[XY]:
    if not track:
        return track
    gap = min(
        [math.dist(station, track[0]), *(_to_segment(station, p, q) for p, q in _pairs(track))]
    )
    radius = min(PLACE_EASE * gap, cap)
    inside = 0
    while inside < len(track) and math.dist(station, track[inside]) <= radius:
        inside += 1
    if inside == 0 or inside == len(track):
        return track[inside:]
    return [_exit(station, radius, track[inside - 1], track[inside]), *track[inside:]]


def _exit(c: XY, radius: float, p: XY, q: XY) -> XY:
    """Where segment p -> q (p inside, q outside) crosses the circle around c."""
    dx, dy, ex, ey = q[0] - p[0], q[1] - p[1], p[0] - c[0], p[1] - c[1]
    a, half_b, cc = dx * dx + dy * dy, ex * dx + ey * dy, ex * ex + ey * ey - radius * radius
    t = (-half_b + math.sqrt(half_b * half_b - a * cc)) / a
    return (p[0] + t * dx, p[1] + t * dy)


def _words(name: str) -> set[str]:
    """A name's significant words (decision 15): accents folded, 4+ letters, not generic."""
    folded = unicodedata.normalize("NFKD", name.casefold().replace("œ", "oe"))
    plain = "".join(c for c in folded if not unicodedata.combining(c))  # dashes stay separators
    return {w for w in re.split(r"[^a-z]+", plain) if len(w) >= 4 and w not in GENERIC_WORDS}


def _near(box_: Box, centre: LatLon, r: float, kx: float, band: float = MAP_BAND) -> bool:
    """`box_` overlaps the window plus its band (a cheap pre-filter)."""
    dlat, dlon = band * r / KM_PER_DEGREE, band * r / kx
    return not (
        box_[0] > centre[0] + dlat
        or box_[2] < centre[0] - dlat
        or box_[1] > centre[1] + dlon
        or box_[3] < centre[1] - dlon
    )


def _cut_polygons(
    layer: list[tuple[Box, list[list[LatLon]]]],
    norm,
    centre: LatLon,
    r: float,
    kx: float,
    cut: Cut = WINDOW_CUT,
) -> list[list[list[float]]]:
    out = []
    for box_, rings in layer:
        if not _near(box_, centre, r, kx, cut.band):
            continue
        outer, *holes = (_cut_ring(ring, norm, cut) for ring in rings)
        if len(outer) >= 6 and abs(_area(outer)) >= cut.min_area:
            out.append([outer, *(hole for hole in holes if len(hole) >= 6)])
    return out


def _cut_roads(
    roads: list[tuple[Box, list[LatLon]]],
    norm,
    centre: LatLon,
    r: float,
    kx: float,
    cut: Cut = WINDOW_CUT,
) -> list[list[float]]:
    out = []
    for box_, line in roads:
        if not _near(box_, centre, r, kx, cut.band):
            continue
        simple = _simplify([norm(p) for p in line], cut.road_simplify)
        for run in _clip_line(simple, cut.band):
            if sum(math.dist(p, q) for p, q in _pairs(run)) >= cut.min_road:
                out.append(_flat(run, cut.digits))
    return out


def _cut_ring(ring: list[LatLon], norm, cut: Cut = WINDOW_CUT) -> list[float]:
    """A ring normalised, simplified, clipped to the band, flat (unclosed)."""
    simple = _simplify([*(norm(p) for p in ring), norm(ring[0])], cut.simplify)[:-1]
    return _flat(_clip_ring(simple, cut.band), cut.digits)


def _area(flat: list[float]) -> float:
    xs, ys = flat[::2], flat[1::2]
    return sum(xs[i - 1] * ys[i] - xs[i] * ys[i - 1] for i in range(len(xs))) / 2


def _flat(points: list[XY], digits: int = 3) -> list[float]:
    """Flat x, y rounded to `digits` decimals, without repeated points."""
    out: list[float] = []
    for x, y in points:
        p = (round(x, digits) + 0.0, round(y, digits) + 0.0)  # + 0.0: no "-0.0"
        if out[-2:] != list(p):
            out.extend(p)
    return out


def _simplify(points: list[XY], tolerance: float = MAP_SIMPLIFY) -> list[XY]:
    """Douglas-Peucker: the ends stay."""
    if len(points) < 3:
        return points
    keep = [False] * len(points)
    keep[0] = keep[-1] = True
    stack = [(0, len(points) - 1)]
    while stack:
        i, j = stack.pop()
        far, k = 0.0, 0
        for m in range(i + 1, j):
            d = _to_segment(points[m], points[i], points[j])
            if d > far:
                far, k = d, m
        if far > tolerance:
            keep[k] = True
            stack += [(i, k), (k, j)]
    return [p for p, kept in zip(points, keep, strict=True) if kept]


def _to_segment(c: XY, p: XY, q: XY) -> float:
    dx, dy = q[0] - p[0], q[1] - p[1]
    length = dx * dx + dy * dy
    t = (
        0.0
        if length == 0
        else max(0.0, min(1.0, ((c[0] - p[0]) * dx + (c[1] - p[1]) * dy) / length))
    )
    return math.hypot(c[0] - p[0] - t * dx, c[1] - p[1] - t * dy)


def _clip_segment(p: XY, q: XY, e: float) -> tuple[XY, XY] | None:
    """The part of p-q inside the closed square |x|, |y| <= e (Liang-Barsky), None if none.
    An end inside is returned as is, so consecutive pieces join exactly."""
    t0, t1 = 0.0, 1.0
    dx, dy = q[0] - p[0], q[1] - p[1]
    for d, room in ((-dx, p[0] + e), (dx, e - p[0]), (-dy, p[1] + e), (dy, e - p[1])):
        if d == 0:
            if room < 0:
                return None
        elif d < 0:
            t0 = max(t0, room / d)
        else:
            t1 = min(t1, room / d)
    if t0 > t1:
        return None
    start = p if t0 == 0 else (p[0] + t0 * dx, p[1] + t0 * dy)
    end = q if t1 == 1 else (p[0] + t1 * dx, p[1] + t1 * dy)
    return start, end


def _clip_line(line: list[XY], e: float) -> list[list[XY]]:
    """A polyline's runs inside the square |x|, |y| <= e."""
    runs: list[list[XY]] = []
    for p, q in _pairs(line):
        piece = _clip_segment(p, q, e)
        if piece is None:
            continue
        if runs and runs[-1][-1] == piece[0] and piece[0] == p:
            runs[-1].append(piece[1])
        else:
            runs.append(list(piece))
    return runs


def _clip_ring(ring: list[XY], e: float) -> list[XY]:
    """A polygon ring clipped to the square |x|, |y| <= e (Sutherland-Hodgman)."""
    for axis in (0, 1):
        for sign in (1, -1):
            out: list[XY] = []
            for i, cur in enumerate(ring):
                prev = ring[i - 1]
                cur_in, prev_in = sign * cur[axis] <= e, sign * prev[axis] <= e
                if cur_in != prev_in:
                    t = (sign * e - prev[axis]) / (cur[axis] - prev[axis])
                    out.append((prev[0] + t * (cur[0] - prev[0]), prev[1] + t * (cur[1] - prev[1])))
                if cur_in:
                    out.append(cur)
            ring = out
            if not ring:
                return []
    return ring
