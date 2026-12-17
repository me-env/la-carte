"""Spec 056a: `location` notes, their cards' `geo`, and the area maps (`GET /maps/{id}`)."""

import gzip
import json
import math
import os
import subprocess
import sys
from datetime import UTC, datetime, timedelta
from pathlib import Path
from random import Random
from uuid import UUID

import pytest
from conftest import USER, mcp_client
from fastapi.testclient import TestClient
from sqlmodel import Session, select, update

from la_carte_api import deck, geo, transit
from la_carte_api.app import create_app
from la_carte_api.config import Settings
from la_carte_api.mcp_server import ADD_PLACES, INSTRUCTIONS
from la_carte_api.models import (
    Card,
    Direction,
    Note,
    NoteCreate,
    NoteType,
    NoteUpdate,
    Rating,
)

pytestmark = pytest.mark.anyio

NOW = datetime(2026, 12, 16, 9, 0, tzinfo=UTC)
FIXTURES = Path(__file__).parent / "fixtures" / "geo"
PLACE, NAME = ["name"], ["position"]

LYON = {"name": "Lyon", "position": "45.764,4.8357", "map": "france"}
# The clients' fixture cards (spec "Fixtures"), in this order: (slug, fields, prompt).
FIXTURE_CARDS = [
    ("lyon-place", {"name": "Lyon", "position": "45.7640, 4.8357", "map": "france"}, PLACE),
    ("brest-name", {"name": "Brest", "position": "48.3904, -4.4861", "map": "france"}, NAME),
    ("eiffel-place", {"name": "Eiffel Tower", "position": "48.8584, 2.2945", "map": "paris"},
     PLACE),
    ("arc-name", {"name": "Arc de Triomphe", "position": "48.8738, 2.2950", "map": "paris"}, NAME),
    ("tokyo-place", {"name": "Tokyo", "position": "35.6762, 139.6503", "map": "world"}, PLACE),
]  # fmt: skip

FORMAT = 'Field \'position\' must be "lat, lon" in decimal degrees, e.g. "45.7640, 4.8357".'
RANGE = "Field 'position' is not a point on Earth: lat -90 to 90, lon -180 to 180."
MAP = "Field 'map' must be one of: paris, france, world."
PROMPT = (
    "Direction map -> (nothing): a location's prompt is name (place it on the map) or position "
    "(name it)."
)


@pytest.fixture
def anyio_backend():
    return "asyncio"


def location(fields: dict, prompts: list[list[str]] | None = None) -> NoteCreate:
    directions = None if prompts is None else [Direction(prompt=p) for p in prompts]
    return NoteCreate(type=NoteType.location, fields=fields, directions=directions)


def add(session, fields: dict, prompts=None, skip=True):
    return deck.add_notes(session, USER, [location(fields, prompts)], NOW, skip_duplicates=skip)


def card_of(session, note_id: UUID, prompt: list[str]):
    note = deck.get_note(session, USER, note_id, NOW)
    card_id = next(c.id for c in note.cards if c.prompt == prompt)
    return deck.get_card(session, USER, card_id)


# --- AC 1-3: notes ------------------------------------------------------------------------------


def test_location_note_and_its_two_cards(session):  # AC 1
    [note] = add(session, LYON).added
    assert note.type == NoteType.location
    assert note.fields == {"name": "Lyon", "position": "45.7640, 4.8357", "map": "france"}
    assert [(c.prompt, c.answer) for c in note.cards] == [
        (["name"], ["position", "map"]),
        (["position"], ["name", "map"]),
    ]


def test_one_direction(session):  # AC 1
    [note] = add(session, LYON, [NAME]).added
    assert [(c.prompt, c.answer) for c in note.cards] == [(["position"], ["name", "map"])]


def test_map_and_position_are_normalised(session):
    fields = {"name": "Quito", "position": " -0.18 , -78.4678 ", "map": " World "}
    [note] = add(session, fields).added
    assert note.fields["position"] == "-0.1800, -78.4678" and note.fields["map"] == "world"
    [note] = add(session, {"name": "Null Island", "position": "-0.00001, 0", "map": "world"}).added
    assert note.fields["position"] == "0.0000, 0.0000"


REFUSALS = [
    ({**LYON, "position": "Lyon"}, None, FORMAT),
    ({**LYON, "position": "45.7640"}, None, FORMAT),
    ({**LYON, "position": "45.7640, 4.8357, 3"}, None, FORMAT),
    ({**LYON, "position": "nan, 4"}, None, FORMAT),
    ({**LYON, "position": "95, 4.8357"}, None, RANGE),
    ({**LYON, "position": "45.7640, -181"}, None, RANGE),
    ({**LYON, "map": "paris"}, None,
     "Field 'position' is outside the paris map (Paris and its inner suburbs)."),
    ({"name": "Fort-de-France", "position": "14.6161, -61.0588", "map": "france"}, None,
     "Field 'position' is outside the france map (mainland France and Corsica)."),
    ({"name": "McMurdo", "position": "-77.8419, 166.6863", "map": "world"}, None,
     "Field 'position' is outside the world map (latitudes 60°S to 85°N)."),
    ({**LYON, "map": "mars"}, None, MAP),
    ({"name": "Lyon", "position": "45.7640, 4.8357"}, None,
     "A location note needs the field 'map'."),
    ({"name": "Lyon", "map": "france"}, None, "A location note needs the field 'position'."),
    (LYON, [["map"]], PROMPT),
]  # fmt: skip


@pytest.mark.parametrize(("fields", "prompts", "message"), REFUSALS)
def test_refused_with_the_spec_texts(session, fields, prompts, message):  # AC 2
    with pytest.raises(deck.InvalidNote) as error:
        add(session, fields, prompts)
    assert str(error.value) == message
    assert session.exec(select(Note)).all() == []


def test_refusals_are_all_or_nothing(session):  # AC 2
    paris = {"name": "Paris", "position": "48.8566, 2.3522", "map": "france"}
    with pytest.raises(deck.InvalidNote) as error:
        deck.add_notes(session, USER, [location(paris), location({**LYON, "map": "mars"})], NOW)
    assert str(error.value) == f"Note 2: {MAP}"
    assert session.exec(select(Note)).all() == []


def test_refusals_over_rest_and_mcp_status(client):  # AC 2: REST 422
    reply = client.post("/notes", json={"type": "location", "fields": {**LYON, "map": "paris"}})
    assert reply.status_code == 422
    assert "outside the paris map" in reply.text
    reply = client.post(
        "/notes", json={"type": "location", "fields": LYON, "directions": [{"prompt": ["map"]}]}
    )
    assert reply.status_code == 422 and reply.json()["detail"] == PROMPT
    assert client.get("/notes").json() == []


async def test_refusals_over_mcp(engine):  # AC 2: MCP ToolError
    async with mcp_client(engine) as client:
        bad = await client.call_tool(
            "add_notes", {"notes": [{"type": "location", "fields": {**LYON, "position": "x"}}]}
        )
        assert bad.is_error and bad.content[0].text.endswith(FORMAT)
        ok = await client.call_tool("add_notes", {"notes": [{"type": "location", "fields": LYON}]})
        assert not ok.is_error and ok.structured_content["new"] == 2


def test_duplicates_are_name_and_map(session):  # AC 3
    [lyon] = add(session, LYON).added
    again = add(session, {**LYON, "name": " lyon ", "position": "45.75, 4.85"})
    assert again.added == [] and [n.id for n in again.skipped] == [lyon.id]
    [world] = add(session, {**LYON, "map": "world"}).added
    assert world.id != lyon.id
    assert deck.NOTE_TYPES[NoteType.location].key == ("name", "map")
    assert deck.NOTE_TYPES[NoteType.basic].key == ("front",)


def test_update_note_revalidates(session):  # AC 3
    [lyon] = add(session, LYON).added
    for changes, message in (
        ({"map": "paris"}, "Field 'position' is outside the paris map (Paris and its inner "
         "suburbs)."),
        ({"position": "45.7640"}, FORMAT),
        ({"map": "mars"}, MAP),
    ):  # fmt: skip
        with pytest.raises(deck.InvalidNote) as error:
            deck.update_note(session, USER, lyon.id, NoteUpdate(fields=changes), NOW)
        assert str(error.value) == message
    moved = deck.update_note(session, USER, lyon.id, NoteUpdate(fields={"position": "45.75,4.85"}))
    assert moved.fields["position"] == "45.7500, 4.8500"


def test_directions_work_as_on_any_note(session):
    [lyon] = add(session, LYON, [PLACE]).added
    note = deck.add_direction(session, USER, lyon.id, Direction(prompt=NAME))
    assert [c.prompt for c in note.cards] == [PLACE, NAME]
    with pytest.raises(deck.InvalidNote) as error:
        deck.add_direction(session, USER, lyon.id, Direction(prompt=["map"]))
    assert str(error.value) == PROMPT
    note = deck.remove_direction(session, USER, note.cards[0].id)
    assert [c.prompt for c in note.cards] == [NAME]
    deck.delete_note(session, USER, lyon.id)
    assert session.exec(select(Card)).all() == []


# --- AC 4, 5, 9: the card -----------------------------------------------------------------------


def test_card_geo(session):  # AC 4
    [lyon] = add(session, LYON).added
    place, name = card_of(session, lyon.id, PLACE), card_of(session, lyon.id, NAME)
    version = geo.area_map("france").version
    for card, angle in ((place, "place"), (name, "name")):
        assert card.geo is not None and card.transit is None
        assert (card.geo.angle, card.geo.map, card.geo.version) == (angle, "france", version)
        assert (card.geo.lat, card.geo.lon) == (45.764, 4.8357)
    assert name.geo.start.half_width == place.geo.start.half_width == 0.334444
    [basic] = deck.add_notes(
        session, USER, [NoteCreate(type=NoteType.basic, fields={"front": "a", "back": "b"})], NOW
    ).added
    assert all(c.geo is None for c in deck.list_cards(session, USER) if c.note_id == basic.id)


def test_card_geo_json(client):  # AC 4, contract
    client.post("/notes", json={"type": "location", "fields": LYON})
    cards = client.get("/cards").json()
    assert {c["geo"]["angle"] for c in cards} == {"place", "name"}
    assert set(cards[0]["geo"]) == {"angle", "map", "version", "lat", "lon", "start"}
    assert set(cards[0]["geo"]["start"]) == {"x", "y", "half_width"}
    client.post("/notes", json={"type": "basic", "fields": {"front": "a", "back": "b"}})
    assert client.get("/cards", params={"query": "a"}).json()[0]["geo"] is None


def check_start(start, m: geo.GeoMap, target: tuple[float, float]) -> None:
    hw = start.half_width
    assert -1 <= start.x <= 1 and -1 <= start.y <= 1
    distance = math.dist((start.x, start.y), target)
    assert 0.3 * hw - 1e-5 <= distance <= 0.6 * hw + 1e-5, (m.id, target, start)


EDGES = {  # positions at the frames' edges, where the start centre gets clamped
    "paris": [geo.unproject(geo.MAPS["paris"], x, y) for x, y in ((0.99, 0.99), (-0.99, 0.0))],
    "france": [(41.3, -5.2), (51.1, 9.6), (42.5, 9.5)],
    "world": [(84.9, 179.9), (-59.9, -179.9), (0.0, 0.0)],
}


def test_start_view():  # AC 5
    rng = Random(56)
    for _, fields, _ in FIXTURE_CARDS:
        m = geo.MAPS[fields["map"]]
        points = [geo.parse_position(fields["position"]), *EDGES[m.id]]
        for lat, lon in points:
            target = geo.project(m, lat, lon)
            for _ in range(200):
                card = Card(
                    id=UUID(int=rng.getrandbits(128), version=4), user_id=USER, note_id=USER,
                    prompt=PLACE, answer=["position", "map"], due=NOW,
                )  # fmt: skip
                check_start(geo.start_view(card, m, target), m, target)
                card.last_review = NOW
                check_start(geo.start_view(card, m, target), m, target)


def test_start_view_changes_after_each_review(session):  # AC 5
    [lyon] = add(session, LYON).added
    place, name = card_of(session, lyon.id, PLACE), card_of(session, lyon.id, NAME)
    assert card_of(session, lyon.id, PLACE).geo.start == place.geo.start  # two reads
    target = geo.project(geo.MAPS["france"], 45.764, 4.8357)
    assert (name.geo.start.x, name.geo.start.y) == tuple(round(v, 6) for v in target)
    starts = {(place.geo.start.x, place.geo.start.y)}
    for day in range(1, 4):
        deck.review_card(session, USER, place.id, Rating.good, NOW + timedelta(days=day * 10))
        start = card_of(session, lyon.id, PLACE).geo.start
        check_start(start, geo.MAPS["france"], target)
        starts.add((start.x, start.y))
    assert len(starts) == 4


def test_text_versions(session):  # AC 9
    [lyon] = add(session, LYON).added
    place, name = card_of(session, lyon.id, PLACE), card_of(session, lyon.id, NAME)
    assert (place.front, place.back) == ("Place on the map (France): Lyon", "45.7640, 4.8357")
    assert (name.front, name.back) == ("Name the place at 45.7640, 4.8357 (France)", "Lyon")
    eiffel = {"name": "Eiffel Tower", "position": "48.8584, 2.2945", "map": "paris"}
    [note] = add(session, eiffel, [PLACE]).added
    assert card_of(session, note.id, PLACE).front == "Place on the map (Paris): Eiffel Tower"


# --- AC 6-8: area maps --------------------------------------------------------------------------


def numbers(value) -> list[float]:
    if isinstance(value, list):
        return [n for item in value for n in numbers(item)]
    return [value]


def contains(ring: list[float], x: float, y: float) -> bool:
    """Even-odd point in polygon."""
    xs, ys, inside = ring[::2], ring[1::2], False
    for i in range(len(xs)):
        (x1, y1), (x2, y2) = (xs[i - 1], ys[i - 1]), (xs[i], ys[i])
        if (y1 > y) != (y2 > y) and x < x1 + (y - y1) * (x2 - x1) / (y2 - y1):
            inside = not inside
    return inside


def check_layers(area: dict) -> None:
    layers = [area[k] for k in ("land", "water", "rivers", "borders", "parks", "roads")]
    layers += [[t["points"] for t in area["tracks"]]]
    for n in numbers(layers):
        assert abs(n) <= 1.6 and round(n, 4) == n


def check_size(client, map_id: str, raw: int, zipped: int) -> None:
    reply = client.get(f"/maps/{map_id}", headers={"Accept-Encoding": "identity"})
    assert len(reply.content) <= raw and len(gzip.compress(reply.content)) <= zipped
    assert client.get(f"/maps/{map_id}").headers["content-encoding"] == "gzip"


def test_france_map(client):  # AC 6
    area = client.get("/maps/france").json()
    assert (area["id"], area["name"], area["max_zoom"]) == ("france", "France", 24)
    assert (area["start_km"], area["right_km"], area["close_km"]) == (200, 20, 60)
    assert (area["lat0"], area["lon0"], area["deg_per_unit"]) == (46.2, 2.2, 5.378)
    x, y = geo.project(geo.MAPS["france"], 48.8566, 2.3522)
    assert any(contains(polygon[0], x, y) for polygon in area["land"])
    assert len(area["rivers"]) >= 4 and len(area["borders"]) >= 1 and area["water"]
    assert area["tracks"] == area["parks"] == area["roads"] == area["lines"] == []
    assert area["attribution"] == "Made with Natural Earth."
    check_layers(area)
    check_size(client, "france", 350_000, 120_000)
    assert client.get("/maps/france").json()["version"] == area["version"]
    client.post("/notes", json={"type": "location", "fields": LYON})
    assert {c["geo"]["version"] for c in client.get("/cards").json()} == {area["version"]}


def km_to_line(line: list[float], lat: float, lon: float) -> float:
    m = geo.MAPS["france"]
    px, py = geo.project(m, lat, lon)
    best = math.inf
    for i in range(0, len(line) - 2, 2):
        (x1, y1, x2, y2), length2 = line[i : i + 4], math.dist(line[i : i + 2], line[i + 2 : i + 4])
        t = 0.0 if not length2 else ((px - x1) * (x2 - x1) + (py - y1) * (y2 - y1)) / length2**2
        t = min(1.0, max(0.0, t))
        best = min(best, math.dist((px, py), (x1 + t * (x2 - x1), y1 + t * (y2 - y1))))
    return best * m.deg_per_unit * 111.195


def test_france_rivers_run_to_their_confluences():  # AC 6, design review: Saône cut short
    rivers, m = geo.area_map("france").rivers, geo.MAPS["france"]
    near = lambda line, lat, lon, km: km_to_line(line, lat, lon) < km  # noqa: E731
    # the Saône (through Chalon and Mâcon) ends in Lyon, on the Rhône (through Valence)
    [saone] = [r for r in rivers if near(r, 46.78, 4.86, 3) and near(r, 46.31, 4.83, 3)]
    [rhone] = [r for r in rivers if near(r, 44.93, 4.88, 3) and near(r, 45.75, 4.83, 3)]
    [end] = [e for e in (saone[:2], saone[-2:]) if near(e * 2, 45.75, 4.83, 3)]
    assert near(rhone, *geo.unproject(m, *end), 0.1)


def test_versions_are_stable_across_restarts():  # AC 6
    versions = {m: geo.area_map(m).version for m in geo.MAPS}
    assert all(len(v) == 12 and int(v, 16) >= 0 for v in versions.values())
    geo.area_map.cache_clear()
    assert {m: geo.area_map(m).version for m in geo.MAPS} == versions
    code = "from la_carte_api import geo; print({m: geo.area_map(m).version for m in geo.MAPS})"
    other = subprocess.run(
        [sys.executable, "-c", code],
        capture_output=True,
        text=True,
        check=True,
        env={**os.environ, "PYTHONHASHSEED": "56"},
    )
    assert other.stdout.strip() == str(versions)


def test_paris_map(client):  # AC 7
    reply = client.get("/maps/paris")
    area = reply.json()
    assert (area["max_zoom"], area["start_km"], area["right_km"], area["close_km"]) == (
        16, 3, 0.3, 0.9,
    )  # fmt: skip
    paris = transit.bundle()[geo.PARIS_NETWORK]
    lines = {line.line: line.color for line in paris.lines}
    assert len(lines) == 16
    assert {line["line"]: line["color"] for line in area["lines"]} == lines
    assert {name for track in area["tracks"] for name in track["lines"]} == set(lines)
    assert area["water"] and area["parks"] and area["roads"] and area["land"] == []
    assert "Châtelet" not in reply.text and "Eiffel" not in reply.text
    assert "Ch\\u00e2telet" not in reply.text
    check_layers(area)
    check_size(client, "paris", 500_000, 160_000)
    network = transit.network_map(geo.PARIS_NETWORK)
    chatelet = next(s for s in paris.stations if s.name == "Châtelet")
    drawn = next(s for s in network.stations if s.name == "Châtelet")
    x, y = geo.project(geo.MAPS["paris"], chatelet.lat, chatelet.lon)
    assert abs(x - drawn.x) <= 0.0002 and abs(y - drawn.y) <= 0.0002


def test_world_map(client):  # AC 8
    area = client.get("/maps/world").json()
    assert len(area["land"]) >= 150 and area["max_zoom"] == 128
    assert (area["lat0"], area["lon0"], area["deg_per_unit"]) == (0, 0, 180)
    assert (area["start_km"], area["right_km"], area["close_km"]) == (2000, 200, 600)
    x, y = geo.project(geo.MAPS["world"], 35.6762, 139.6503)  # Tokyo
    assert any(contains(polygon[0], x, y) for polygon in area["land"])
    check_layers(area)
    check_size(client, "world", 600_000, 200_000)


@pytest.mark.parametrize("map_id", ["france", "world"])
def test_land_is_dissolved(map_id):  # design notes rev 2: coast = stroke every land ring
    """Countries are merged into one polygon per land mass: no two land polygons share a vertex
    or have vertices one rounding step (0.0001) apart, so no country edge is drawn twice and
    client simplification can't part two copies of it into a sliver of coast."""
    owners: dict[tuple[int, int], int] = {}
    for i, polygon in enumerate(geo.area_map(map_id).land):
        for ring in polygon:
            for x, y in zip(ring[::2], ring[1::2], strict=True):
                owners.setdefault((round(x * 10_000), round(y * 10_000)), i)
    near = [
        (x, y)
        for (x, y), i in owners.items()
        for dx, dy in ((0, 1), (1, 0), (0, -1), (-1, 0))
        if owners.get((x + dx, y + dy), i) != i
    ]
    shared = sum(len(r) // 2 for p in geo.area_map(map_id).land for r in p) - len(owners)
    assert near == [] and shared == 0  # a ring never repeats a vertex (closed implicitly)


def test_unknown_map_and_auth(client):  # AC 8
    assert client.get("/maps/mars").status_code == 404
    settings = Settings(database_url="sqlite://", _env_file=None)
    with TestClient(create_app(settings)) as anonymous:
        assert anonymous.get("/maps/france").status_code == 401


# --- AC 10: filters and agent texts -------------------------------------------------------------


async def test_filter_by_type(client, engine):  # AC 10
    client.post("/notes", json={"type": "location", "fields": LYON})
    client.post("/notes", json={"type": "basic", "fields": {"front": "a", "back": "b"}})
    notes = client.get("/notes", params={"type": "location"}).json()
    assert [n["fields"]["name"] for n in notes] == ["Lyon"]
    async with mcp_client(engine) as mcp:
        await mcp.call_tool("add_notes", {"notes": [{"type": "location", "fields": LYON}]})
        await mcp.call_tool(
            "add_notes", {"notes": [{"type": "basic", "fields": {"front": "a", "back": "b"}}]}
        )
        found = await mcp.call_tool("find_notes", {"type": "location"})
        assert [n["type"] for n in found.structured_content["result"]] == ["location"]


def flat(text: str) -> str:
    return " ".join(text.split())


async def test_agent_texts(engine):  # AC 10
    assert flat(
        '- location: a place to find on a map: name (required), position (required, "lat, lon" '
        'in decimal degrees, e.g. "45.7640, 4.8357"), map (required: paris, france or world). '
        "Directions: name -> position (the app shows the name, the user taps the spot on an "
        "unlabelled map) and position -> name (the app marks the spot, the user names it). No "
        "directions = both. Use coordinates you are sure of (a city's centre, a landmark's own "
        "point); the position must lie on its map (paris: Paris and its inner suburbs; france: "
        "mainland France and Corsica; world: 60°S to 85°N). Duplicate key: name + map."
    ) in flat(INSTRUCTIONS)
    assert "`add_people`, `add_places`," in flat(INSTRUCTIONS)
    fields = NoteCreate.model_fields
    assert fields["type"].description == "basic, person or location."
    assert fields["fields"].description.endswith(
        'location: name, position ("lat, lon"), map (paris, france or world), all required.'
    )
    async with mcp_client(engine) as client:
        tools = {t.name: t for t in (await client.list_tools()).tools}
        assert 'location: fields name, position ("lat, lon"' in flat(tools["add_notes"].description)
        asked = await client.get_prompt("add_places", {"text": "Lyon and Brest", "map": "france"})
        told = await client.get_prompt(
            "add_places", {"text": "the main Paris landmarks", "map": "paris", "directions": "both"}
        )
    expected = (
        "Add location notes on the france map for: Lyon and Brest. Check "
        '`find_notes(type="location")` first. Give each place its public name in English as '
        'commonly written (e.g. "Eiffel Tower", "Lyon") and coordinates you are sure of, to 4 '
        "decimals; skip any you are unsure of and say so. Directions: ask the user: place it, "
        "name it, or both. Add them in one `add_notes` call and tell the user how many new cards "
        "wait (`new`)."
    )
    assert flat(asked.messages[0].content.text) == expected
    assert "Directions: both." in flat(told.messages[0].content.text)
    assert "{" not in ADD_PLACES.replace("{text}", "").replace("{map}", "").replace(
        "{directions}", ""
    )


# --- Distances (decision 9, shared with the clients: AC 16, 22) ---------------------------------


def test_haversine_and_verdicts():
    france, paris = geo.MAPS["france"], geo.MAPS["paris"]
    assert geo.haversine_km((48.8566, 2.3522), (45.7640, 4.8357)) == pytest.approx(391.5, abs=1)
    assert geo.verdict(france, 20) == "Right"
    assert geo.verdict(france, 34.2) == "Close · 34 km away"
    assert geo.verdict(france, 340) == "340 km away"
    assert geo.verdict(paris, 0.29) == "Right"
    assert geo.verdict(paris, 0.4) == "Close · 0.4 km away"
    assert geo.verdict(geo.MAPS["world"], 1250.4) == "1,250 km away"
    assert geo.distance_text(9.96) == "10 km"  # rounded to one decimal first: 10.0 is not < 10
    assert geo.distance_text(9.94) == "9.9 km"
    for m in geo.MAPS.values():
        x, y = geo.project(m, 45.764, 4.8357) if m.id != "paris" else (0.3, -0.2)
        lat, lon = geo.unproject(m, x, y)
        assert geo.project(m, lat, lon) == pytest.approx((x, y), abs=1e-12)


DISTANCES = {  # km -> text; halves round up on every side (AC 22), Python's round() would not
    0.05: "0.1 km",
    0.25: "0.3 km",
    0.35: "0.4 km",
    0.44: "0.4 km",
    1.45: "1.5 km",
    9.94: "9.9 km",
    9.95: "10 km",
    9.96: "10 km",
    10.45: "11 km",  # one decimal first (10.5), then whole km
    12.5: "13 km",
    13.5: "14 km",
    34.4: "34 km",
    1250.2: "1,250 km",
    1250.5: "1,251 km",
}


def test_distance_text_rounds_halves_up():
    rows = [{"km": km, "text": geo.distance_text(km)} for km in DISTANCES]
    assert [row["text"] for row in rows] == list(DISTANCES.values())
    text = json.dumps(rows, ensure_ascii=False, indent=1) + "\n"
    check_fixture(FIXTURES / "distances.json", text)  # the clients' distanceText table


# --- Client fixtures (AC 22, 28) ----------------------------------------------------------------

FRAME = {"w": 342.0, "h": 470.0}  # 054's place-card map frame
FIXED = "00000000-0000-4056-8000-0000000000{:02d}"
FIXED_NOTE = "00000000-0000-4056-8000-0000000001{:02d}"


def check_fixture(path: Path, text: str) -> None:
    if os.environ.get("LA_CARTE_UPDATE_FIXTURES"):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
    assert path.read_text() == text, f"{path.name} is stale: LA_CARTE_UPDATE_FIXTURES=1"


def fixture_cards(client) -> list[dict]:
    """The fixture notes through the API, their card ids fixed (the start view hashes the id)."""
    engine = client.app.state.engine
    cards = []
    for i, (_, fields, prompt) in enumerate(FIXTURE_CARDS):
        body = {"type": "location", "fields": fields, "directions": [{"prompt": prompt}]}
        note = client.post("/notes", json=body).json()
        with Session(engine) as session:
            session.exec(update(Card).where(Card.id == UUID(note["cards"][0]["id"])).values(
                id=UUID(FIXED.format(i))))  # fmt: skip
            session.commit()
        card = client.get(f"/cards/{FIXED.format(i)}").json()
        card["note_id"] = FIXED_NOTE.format(i)
        for field in ("created_at", "updated_at", "due"):
            card[field] = "2026-12-16T09:00:00Z"
        cards.append(card)
    return cards


def tap_row(m: geo.GeoMap, card: dict, viewport: dict, east_km: float, south_km: float) -> dict:
    """A tap `east_km` / `south_km` from the card's target, as seen in `viewport` on FRAME."""
    s = min(FRAME["w"], FRAME["h"]) / 2 * viewport["zoom"]
    tx, ty = geo.project(m, card["geo"]["lat"], card["geo"]["lon"])
    ux, uy = tx + east_km / m.km_per_unit, ty + south_km / m.km_per_unit
    tap = {
        "x": round(FRAME["w"] / 2 + (ux - viewport["x"]) * s, 3),
        "y": round(FRAME["h"] / 2 + (uy - viewport["y"]) * s, 3),
    }
    unit = (
        viewport["x"] + (tap["x"] - FRAME["w"] / 2) / s,
        viewport["y"] + (tap["y"] - FRAME["h"] / 2) / s,
    )
    lat, lon = geo.unproject(m, *unit)
    km = geo.haversine_km((lat, lon), (card["geo"]["lat"], card["geo"]["lon"]))
    return {
        "map": m.id,
        "frame": FRAME,
        "viewport": viewport,
        "target": {"lat": card["geo"]["lat"], "lon": card["geo"]["lon"]},
        "tap": tap,
        "unit": {"x": round(unit[0], 6), "y": round(unit[1], 6)},
        "lat": round(lat, 6),
        "lon": round(lon, 6),
        "km": round(km, 3),
        "verdict": geo.verdict(m, km),
    }


def taps(cards: list[dict]) -> list[dict]:
    rows = []
    offsets = {  # (east, south) km from the target: right, close, far
        "france": [(0, 0), (5, -3), (30, 25), (110, -100), (-600, 500)],
        "paris": [(0, 0), (0.1, 0.1), (0.5, -0.3), (2, 1.5), (-6, 4)],
        "world": [(0, 0), (90, 90), (350, -300), (1200, -900), (-5000, 1000)],
    }
    for card in cards:
        if card["geo"]["angle"] != "place":
            continue
        m = geo.MAPS[card["geo"]["map"]]
        start = card["geo"]["start"]
        viewports = [
            {"x": start["x"], "y": start["y"], "zoom": round(1 / start["half_width"], 6)},
            {"x": 0.0, "y": 0.0, "zoom": 1.0},
        ]
        for viewport in viewports:
            rows += [tap_row(m, card, viewport, e, s) for e, s in offsets[m.id]]
    return [row for row in rows if inside(row["tap"])]


def inside(tap: dict) -> bool:
    return 0 <= tap["x"] <= FRAME["w"] and 0 <= tap["y"] <= FRAME["h"]


def test_client_fixtures_are_current(client):  # AC 22, 28
    """The JSON the clients' decoding, geo-math and mock tests copy (`api/tests/fixtures/geo/`):
    real responses from this API (ids fixed). `LA_CARTE_UPDATE_FIXTURES=1` rewrites them."""
    for map_id in geo.MAPS:
        check_fixture(FIXTURES / f"{map_id}.json", client.get(f"/maps/{map_id}").text + "\n")
    cards = fixture_cards(client)
    check_fixture(FIXTURES / "cards.json", json.dumps(cards, ensure_ascii=False, indent=1) + "\n")
    rows = taps(cards)
    for m in geo.MAPS.values():  # every map has a right, a close and a far tap
        km = [row["km"] for row in rows if row["map"] == m.id]
        assert geo.tier(m, min(km)) == "right" and geo.tier(m, max(km)) == "far"
        assert any(geo.tier(m, d) == "close" for d in km)
    check_fixture(FIXTURES / "taps.json", json.dumps(rows, ensure_ascii=False, indent=1) + "\n")
    assert [c["geo"]["angle"] for c in cards] == ["place", "name", "place", "name", "place"]
    assert all(c["geo"]["version"] == geo.area_map(c["geo"]["map"]).version for c in cards)
