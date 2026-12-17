"""Places on a map (spec 056): the three fixed maps of `location` notes, their projection, the
validation of a note's position and what a location card shows (`Card.geo`).

Every map is equirectangular: x = (lon - lon0) * cos(lat0) / deg_per_unit, y = (lat0 - lat) /
deg_per_unit (east, down). The clients draw `GET /maps/{id}` (`area_map`) with the same formula.
"""

import hashlib
import json
import math
import re
from dataclasses import dataclass
from datetime import UTC
from decimal import ROUND_HALF_UP, Decimal
from functools import cache
from pathlib import Path
from typing import Literal

from la_carte_api import transit
from la_carte_api.models import AreaMap, AreaTrack, Card, Geo, GeoStart, Note

MAPS_DIR = Path(__file__).parent / "maps"
EARTH_KM = 6371.0088  # mean Earth radius (haversine)
KM_PER_DEGREE = 111.195  # EARTH_KM * pi / 180, rounded
RIGHT, CLOSE = 0.1, 0.3  # right_km / close_km as shares of start_km (decision 4)
START_NEAR, START_FAR = 0.3, 0.6  # a place card's target sits this far from its start centre
DIGITS = 6  # of a card's `start`
POSITION = re.compile(r"\s*([+-]?(?:\d+\.?\d*|\.\d+))\s*,\s*([+-]?(?:\d+\.?\d*|\.\d+))\s*")
PARIS_NETWORK = "Paris metro"  # the paris map is this bundle's network frame (decision 5)

Box = tuple[float, float, float, float]  # min lat, min lon, max lat, max lon
XY = tuple[float, float]


@dataclass(frozen=True)
class GeoMap:
    id: str
    name: str  # display name
    extent: str  # where a position must be, in words (validation text)
    box: Box | None  # a position must be in it (None: anywhere) and in the frame (-1..1)
    lat0: float
    lon0: float
    deg_per_unit: float
    start_km: float
    max_zoom: int

    @property
    def km_per_unit(self) -> float:
        return self.deg_per_unit * KM_PER_DEGREE

    @property
    def right_km(self) -> float:
        return round(self.start_km * RIGHT, 6)

    @property
    def close_km(self) -> float:
        return round(self.start_km * CLOSE, 6)


def _box_map(id: str, name: str, extent: str, box: Box, start_km: float, max_zoom: int) -> GeoMap:
    """A map framed on its extent box: centred on it, unit = half its longer side x 1.05."""
    lat0, lon0 = round((box[0] + box[2]) / 2, 4), round((box[1] + box[3]) / 2, 4)
    side = max((box[3] - box[1]) * math.cos(math.radians(lat0)), box[2] - box[0])
    return GeoMap(id, name, extent, box, lat0, lon0, round(side / 2 * 1.05, 4), start_km, max_zoom)


def _paris() -> GeoMap:
    """051's Paris network frame, so a station projects onto its `NetworkMap` position."""
    lat0, lon0, km_per_unit = transit.place_frame(PARIS_NETWORK)
    dpu = km_per_unit / transit.KM_PER_DEGREE
    return GeoMap("paris", "Paris", "Paris and its inner suburbs", None, lat0, lon0, dpu, 3, 16)


MAPS: dict[str, GeoMap] = {
    "paris": _paris(),
    "france": _box_map(
        "france", "France", "mainland France and Corsica", (41.3, -5.2, 51.1, 9.6), 200, 24
    ),
    "world": GeoMap(
        "world", "World", "latitudes 60°S to 85°N", (-60, -180, 85, 180), 0, 0, 180, 2000, 128
    ),  # fmt: skip
}


# --- Projection and distances (the clients' GeoMath does the same, AC 22) -----------------------


def project(m: GeoMap, lat: float, lon: float) -> XY:
    k = m.deg_per_unit
    return (lon - m.lon0) * math.cos(math.radians(m.lat0)) / k, (m.lat0 - lat) / k


# --- Reference implementation: the API never calls the functions below. The shared client
# fixtures (taps.json) are built from them, so the iOS and web GeoMath match these exactly. ------


def unproject(m: GeoMap, x: float, y: float) -> tuple[float, float]:
    k = m.deg_per_unit
    return m.lat0 - y * k, m.lon0 + x * k / math.cos(math.radians(m.lat0))


def haversine_km(a: tuple[float, float], b: tuple[float, float]) -> float:
    """Great-circle distance between two (lat, lon) points."""
    (lat1, lon1), (lat2, lon2) = (tuple(map(math.radians, p)) for p in (a, b))
    h = (
        math.sin((lat2 - lat1) / 2) ** 2
        + math.cos(lat1) * math.cos(lat2) * math.sin((lon2 - lon1) / 2) ** 2
    )
    return 2 * EARTH_KM * math.asin(min(1.0, math.sqrt(h)))


Tier = Literal["right", "close", "far"]


def tier(m: GeoMap, km: float) -> Tier:
    """How far a pin is from the answer (decision 9). The user still rates the card."""
    return "right" if km <= m.right_km else "close" if km <= m.close_km else "far"


def distance_text(km: float) -> str:
    """ "0.4 km" under 10 km, else whole km with a thousands separator ("1,250 km"). Rounds to one
    decimal first, so 9.96 km is "10 km". Halves round up, like the clients' `(km * 10).rounded()`
    / `Math.round(km * 10)` (AC 22): 0.35 is "0.4 km", 12.5 is "13 km" (`round` would give 12)."""
    tenths = int(Decimal(km * 10).quantize(Decimal(1), ROUND_HALF_UP))
    return f"{tenths / 10:.1f} km" if tenths < 100 else f"{(tenths + 5) // 10:,} km"


def verdict(m: GeoMap, km: float) -> str:
    """The result line under the map: "Right", "Close · 34 km away" or "340 km away"."""
    match tier(m, km):
        case "right":
            return "Right"
        case "close":
            return f"Close · {distance_text(km)} away"
        case _:
            return f"{distance_text(km)} away"


# --- Validation (deck calls these; messages name fields, never values) ---------------------------

MAP_TEXT = f"Field 'map' must be one of: {', '.join(MAPS)}."
FORMAT_TEXT = 'Field \'position\' must be "lat, lon" in decimal degrees, e.g. "45.7640, 4.8357".'
RANGE_TEXT = "Field 'position' is not a point on Earth: lat -90 to 90, lon -180 to 180."


def parse_position(value: str) -> tuple[float, float]:
    """(lat, lon) from "lat, lon", rounded to 4 decimals; `ValueError` with the spec's text."""
    found = POSITION.fullmatch(value)
    if found is None:
        raise ValueError(FORMAT_TEXT)
    lat, lon = (round(float(part), 4) + 0.0 for part in found.groups())  # + 0.0: no "-0.0"
    if not (-90 <= lat <= 90 and -180 <= lon <= 180):
        raise ValueError(RANGE_TEXT)
    return lat, lon


def format_position(lat: float, lon: float) -> str:
    return f"{lat:.4f}, {lon:.4f}"


def map_named(map_id: str) -> GeoMap:
    if map_id not in MAPS:
        raise ValueError(MAP_TEXT)
    return MAPS[map_id]


def check_on_map(m: GeoMap, lat: float, lon: float) -> None:
    """`ValueError` unless the point is in the map's extent box and its frame (-1..1)."""
    in_box = m.box is None or (m.box[0] <= lat <= m.box[2] and m.box[1] <= lon <= m.box[3])
    x, y = project(m, lat, lon)
    if not (in_box and abs(x) <= 1 and abs(y) <= 1):
        raise ValueError(f"Field 'position' is outside the {m.id} map ({m.extent}).")


def clean_fields(fields: dict[str, str]) -> dict[str, str]:
    """A location note's fields with `map` lower-cased and `position` normalised, once checked."""
    m = map_named(fields["map"].casefold())
    lat, lon = parse_position(fields["position"])
    check_on_map(m, lat, lon)
    return {**fields, "position": format_position(lat, lon), "map": m.id}


# --- Cards ----------------------------------------------------------------------------------------

PLACE = ["name"]  # the place card's prompt: name -> position + map
NAME = ["position"]  # the name card's prompt: position -> name + map


def start_view(card: Card, m: GeoMap, target: XY) -> GeoStart:
    """Decision 7. Name card: on the target. Place card: near, never on: the target lies 30-60 %
    of the way from the centre to the view's edge, in a direction drawn from the card id and its
    last review (stable between reads, new after each review)."""
    hw = m.start_km / m.km_per_unit
    centre = target
    if card.prompt == PLACE:
        reviewed = card.last_review.astimezone(UTC).isoformat() if card.last_review else ""
        digest = hashlib.sha256(f"{card.id}:{reviewed}".encode()).digest()
        u1, u2 = (int.from_bytes(digest[i : i + 4], "big") / 2**32 for i in (0, 4))
        theta, f = 2 * math.pi * u1, START_NEAR + (START_FAR - START_NEAR) * u2
        candidates = [
            tuple(
                max(-1.0, min(1.0, t - f * hw * d))
                for t, d in zip(target, (math.cos(a), math.sin(a)), strict=True)
            )
            for a in (theta + k * math.pi / 2 for k in range(4))
        ]
        near = [c for c in candidates if START_NEAR * hw <= math.dist(c, target) <= START_FAR * hw]
        centre = (near or candidates)[0]  # one always fits while the target is within -1..1
    x, y = centre
    return GeoStart(
        x=round(x, DIGITS) + 0.0, y=round(y, DIGITS) + 0.0, half_width=round(hw, DIGITS)
    )


def card_geo(card: Card, note: Note) -> Geo | None:
    """What a location card asks; None for a broken note (it was validated when saved)."""
    m = MAPS.get(note.fields.get("map", ""))
    if m is None or card.prompt not in (PLACE, NAME):
        return None
    lat, lon = parse_position(note.fields["position"])
    return Geo(
        angle="place" if card.prompt == PLACE else "name",
        map=m.id,
        version=area_map(m.id).version,
        lat=lat,
        lon=lon,
        start=start_view(card, m, project(m, lat, lon)),
    )


def card_text(card: Card, note: Note) -> tuple[str, str]:
    """A location card's text `front` / `back` (decision 14), for agents and `quiz_me`."""
    name, position = note.fields.get("name", ""), note.fields.get("position", "")
    m = MAPS.get(note.fields.get("map", ""))
    shown = m.name if m else note.fields.get("map", "")
    if card.prompt == NAME:
        return f"Name the place at {position} ({shown})", name
    return f"Place on the map ({shown}): {name}", position


# --- Area maps (GET /maps/{id}) ------------------------------------------------------------------


EMPTY_LAYERS: dict[str, list] = {
    name: [] for name in ("land", "water", "rivers", "borders", "parks", "roads", "tracks", "lines")
}


@cache
def area_map(map_id: str) -> AreaMap:
    """The map's base layers, built once: france / world from `maps/<id>.json` (Natural Earth,
    `api/scripts/build_areamaps.py`), paris from 051's network map without stations or labels.
    `KeyError` for an unknown id. `version` hashes the rest of the content."""
    m = MAPS[map_id]
    if map_id == "paris":
        layers = _paris_layers()
    else:
        layers = json.loads((MAPS_DIR / f"{map_id}.json").read_text())
    unversioned = AreaMap(
        id=m.id,
        version="",
        name=m.name,
        lat0=m.lat0,
        lon0=m.lon0,
        deg_per_unit=m.deg_per_unit,
        max_zoom=m.max_zoom,
        start_km=m.start_km,
        right_km=m.right_km,
        close_km=m.close_km,
        **{**EMPTY_LAYERS, **layers},
    )
    content = unversioned.model_dump_json(exclude={"version"}).encode()
    return unversioned.model_copy(update={"version": hashlib.sha256(content).hexdigest()[:12]})


def _paris_layers() -> dict:
    """Water, parks, roads and the metro tracks (each 051 edge with its stations' points, so
    lines run end to end) of the Paris network map; no station, no landmark."""
    network = transit.network_map(PARIS_NETWORK)
    at = network.stations
    tracks = [
        AreaTrack(lines=e.lines, points=[at[e.a].x, at[e.a].y, *e.points, at[e.b].x, at[e.b].y])
        for e in network.edges
    ]
    base = network.base
    return {
        "water": base.water,
        "parks": base.parks,
        "roads": base.roads,
        "tracks": tracks,
        "lines": network.lines,
        "attribution": network.attribution,
    }
