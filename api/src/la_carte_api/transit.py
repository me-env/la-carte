"""Transit networks (spec 039): the bundle, validation, and what a station's cards show.

A network is lines of ordered paths over named stations (`NetworkData`). Every adjacency comes
from one path, so symmetry and "each line is one chain" hold by construction; a station's
neighbours, lines and strips are read from the paths here, never stored.
"""

import json
import math
import re
import statistics
from collections.abc import Iterator
from functools import cache
from pathlib import Path
from urllib.parse import urlsplit

from la_carte_api.models import (
    NetworkData,
    NetworkLineData,
    Position,
    Station,
    StationData,
    StationNeighbour,
    Transit,
    TransitLine,
)

NEIGHBOURS = "neighbours"
LINES = "lines"
ANGLES = (NEIGHBOURS, LINES)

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
    network: str, data: NetworkData, angles: list[str], lines: list[str] | None
) -> list[str] | None:
    """V12: `angles` a non-empty subset of ANGLES, `lines` (when given) lines of the network.
    Returns the chosen lines as the network names them (None = all)."""
    if not angles:
        raise InvalidNetwork(f"Choose at least one angle: {', '.join(ANGLES)}.")
    for angle in angles:
        if angle not in ANGLES:
            raise InvalidNetwork(f"Unknown angle '{angle}': use {', '.join(ANGLES)}.")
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


def _pairs(path: list[str]) -> Iterator[tuple[str, str]]:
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
    data: NetworkData, angles: list[str], lines: list[str] | None
) -> dict[str, list[list[str]]]:
    """What an import creates: station -> its card prompts, in teaching order (decision 8).
    Line by line (network order), each path from its first station, each station once: its
    `neighbours` card per chosen line, its `lines` card right after its first card. A station
    with no card (single-line station, `lines` angle only) gets no note."""
    serving = station_lines(data)
    stations: dict[str, list[list[str]]] = {}
    for line in data.lines:
        if lines is not None and line.line not in lines:
            continue
        for path in line.paths:
            for name in path:
                prompts = stations.setdefault(name, [])
                if NEIGHBOURS in angles and [NEIGHBOURS, line.line] not in prompts:
                    prompts.append([NEIGHBOURS, line.line])
                if LINES in angles and len(serving[name]) >= 2 and [LINES] not in prompts:
                    prompts.append([LINES])
    return {name: prompts for name, prompts in stations.items() if prompts}


def station_lines(data: NetworkData) -> dict[str, list[NetworkLineData]]:
    """station -> the lines serving it, in network line order."""
    serving: dict[str, list[NetworkLineData]] = {s.name: [] for s in data.stations}
    for line in data.lines:
        for name in dict.fromkeys(name for path in line.paths for name in path):
            serving[name].append(line)
    return serving


def line_view(line: NetworkLineData) -> TransitLine:
    return TransitLine(line=line.line, color=line.color, text_color=line.text_color or "#000000")


def card_view(
    network: str, data: NetworkData, station: str, prompt: list[str]
) -> tuple[Transit, str, str] | None:
    """A station card's `transit` and its text `front` / `back` (decision 9); None when the
    station or line is no longer in the data."""
    serving = station_lines(data).get(station)
    if not serving:
        return None
    if prompt == [LINES]:
        views = [line_view(line) for line in serving]
        transit = Transit(
            angle=LINES, network=network, line=None, stops=[], hidden=None, from_=None, to=None,
            lines=views,
        )  # fmt: skip
        return transit, f"{station}: which lines?", " · ".join(v.line for v in views)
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
