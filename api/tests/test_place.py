"""Spec 051a: the `place` angle and the whole network's map (`GET /networks/{id}/map`)."""

import gzip
import json
import math
import os
import subprocess
import sys
from datetime import UTC, datetime, timedelta
from pathlib import Path
from uuid import UUID, uuid4

import pytest
from conftest import USER, add_user, mcp_client, tiny_network
from sqlmodel import Session, select

from la_carte_api import deck, transit
from la_carte_api.mcp_server import INSTRUCTIONS, LEARN_TRANSIT
from la_carte_api.models import (
    Card,
    CardState,
    NetworkImport,
    Note,
    NoteType,
    Rating,
    ReviewLog,
    TransitNetwork,
)

NOW = datetime(2026, 12, 14, 9, 0, tzinfo=UTC)
PARIS = "Paris metro"
ALL = ["neighbours", "lines", "place"]
FIXTURES = Path(__file__).parent / "fixtures" / "place"
ATTRIBUTION = (
    "Map data © OpenStreetMap contributors (ODbL). Stations and lines: Île-de-France Mobilités "
    "(ODbL, Licence Ouverte 2.0)"
)
UNMAPPED = (
    "'place' needs our map data: Lyon metro has none (list_networks shows map: true where it does)."
)
WITH_DATA = (
    "'place' needs our map data, and data you send never has it: import without data, or drop "
    "place."
)


def add(session, network=PARIS, angles=ALL, lines=None, data=None, now=NOW, user=USER):
    request = NetworkImport(network=network, angles=angles, lines=lines, data=data)
    return deck.add_network(session, user, request, now=now)[0]


def paris():
    return transit.bundle()[PARIS]


def cards_by_station(session, user=USER) -> dict[str, dict[tuple, Card]]:
    rows = session.exec(
        select(Card, Note).join(Note, Note.id == Card.note_id).where(Note.user_id == user)
    )
    found: dict[str, dict[tuple, Card]] = {}
    for card, note in rows:
        found.setdefault(note.fields["name"], {})[tuple(card.prompt)] = card
    return found


def place_card(session, station: str):
    return deck.get_card(session, USER, cards_by_station(session)[station][("place",)].id)


def network_id(session, name=PARIS) -> UUID:
    return session.exec(select(TransitNetwork).where(TransitNetwork.name == name)).one().id


def network_map():
    return transit.network_map(PARIS)


# --- AC 1-3: what an import makes ---------------------------------------------------------------


def test_place_alone_is_one_card_per_station(session):  # AC 1
    reply = add(session, angles=["place"])
    assert reply.cards_added == reply.notes_added == len(paris().stations) == 321
    prompts = {prompt for cards in cards_by_station(session).values() for prompt in cards}
    assert prompts == {("place",)}
    assert reply.network.angles == ["place"]


def test_place_for_one_line(session):  # AC 1
    reply = add(session, angles=["place"], lines=["1"])
    line1 = {name for path in paris().lines[0].paths for name in path}
    assert set(cards_by_station(session)) == line1
    assert reply.cards_added == len(line1)


def test_place_card_comes_after_the_station_other_cards(session):  # AC 1, teaching order
    add(session)
    found = cards_by_station(session)
    line1 = paris().lines[0].paths[0]
    i = line1.index("Châtelet")
    chatelet = found["Châtelet"]
    assert set(chatelet) == {("map",), ("lines",), ("place",)}
    single = found[line1[i - 1]]  # Louvre–Rivoli: line 1 only, no lines card
    assert set(single) == {("map",), ("place",)}
    assert (
        single[("map",)].created_at
        < single[("place",)].created_at
        < chatelet[("map",)].created_at
        < chatelet[("lines",)].created_at
        < chatelet[("place",)].created_at
        < found[line1[i + 1]][("map",)].created_at
    )


def test_adding_and_dropping_place_keeps_the_other_cards(session):  # AC 2
    add(session, angles=["neighbours", "lines"], lines=["1", "4"])
    before = cards_by_station(session)
    reviewed = [before["Châtelet"][("map",)], before["Bastille"][("lines",)]]
    for i, card in enumerate(reviewed):
        deck.review_card(session, USER, card.id, Rating.good, now=NOW + timedelta(minutes=i))
    kept = {
        (station, prompt): (card.id, card.due, card.stability)
        for station, cards in cards_by_station(session).items()
        for prompt, card in cards.items()
    }

    reply = add(session, angles=ALL, lines=["1", "4"], now=NOW + timedelta(hours=1))
    stations = len(cards_by_station(session))
    assert (reply.cards_added, reply.cards_removed, reply.notes_added) == (stations, 0, 0)
    after = cards_by_station(session)
    assert {
        (station, prompt): (card.id, card.due, card.stability)
        for station, cards in after.items()
        for prompt, card in cards.items()
        if prompt != ("place",)
    } == kept
    assert all(("place",) in cards for cards in after.values())

    place = after["Châtelet"][("place",)]
    deck.review_card(session, USER, place.id, Rating.again, now=NOW + timedelta(hours=2))
    reply = add(session, angles=["neighbours", "lines"], lines=["1", "4"])
    assert (reply.cards_added, reply.cards_removed) == (0, stations)
    final = cards_by_station(session)
    assert not any(("place",) in cards for cards in final.values())
    assert {
        (station, prompt): card.id
        for station, cards in final.items()
        for prompt, card in cards.items()
    } == {key: value[0] for key, value in kept.items()}
    logs = session.exec(select(ReviewLog).where(ReviewLog.card_id == place.id)).all()
    assert len(logs) == 1


def test_place_on_an_unmapped_network_is_refused(session, client):  # AC 3
    with pytest.raises(transit.InvalidNetwork) as error:
        add(session, network="Lyon metro", angles=["lines", "place"])
    assert str(error.value) == UNMAPPED
    with pytest.raises(transit.InvalidNetwork) as error:
        add(session, angles=["place"], data=tiny_network())
    assert str(error.value) == WITH_DATA
    assert session.exec(select(TransitNetwork)).all() == []
    assert session.exec(select(Note)).all() == []

    response = client.post("/networks", json={"network": "Lyon metro", "angles": ["place"]})
    assert response.status_code == 422 and response.json()["detail"] == UNMAPPED
    body = {"network": PARIS, "angles": ["neighbours", "place"], "data": tiny_network()}
    response = client.post("/networks", json=body)
    assert response.status_code == 422 and response.json()["detail"] == WITH_DATA
    assert client.get("/cards").json() == []


def test_unknown_angle_text(session):  # AC 3
    with pytest.raises(transit.InvalidNetwork) as error:
        add(session, angles=["places"])
    assert str(error.value) == (
        "Unknown angle 'places': use neighbours (drawn as a map on networks with map data), "
        "lines, place (networks with map data only)."
    )


@pytest.mark.anyio
async def test_place_refusals_over_mcp(engine):  # AC 3
    async with mcp_client(engine) as client:
        bad = await client.call_tool("add_network", {"network": "Lyon metro", "angles": ["place"]})
        assert bad.is_error and bad.content[0].text.endswith(UNMAPPED)
        bad = await client.call_tool(
            "add_network", {"network": PARIS, "angles": ["place"], "data": tiny_network()}
        )
        assert bad.is_error and bad.content[0].text.endswith(WITH_DATA)
        ok = await client.call_tool(
            "add_network", {"network": PARIS, "angles": ["place"], "lines": ["14"]}
        )
        assert not ok.is_error and ok.structured_content["cards_added"] > 0
    with Session(engine) as session:
        assert {tuple(card.prompt) for card in session.exec(select(Card))} == {("place",)}


# --- AC 4-5: the card ---------------------------------------------------------------------------


def test_place_card_transit(session):  # AC 4
    add(session)
    card = place_card(session, "Châtelet")
    t = card.transit
    assert (t.angle, t.network, t.line, t.stops, t.hidden, t.from_, t.to, t.map) == (
        "place", PARIS, None, [], None, None, None, None,
    )  # fmt: skip
    assert [line.model_dump() for line in t.lines] == [
        transit.line_view(line).model_dump()
        for line in paris().lines
        if line.line in ("1", "4", "7", "11", "14")
    ]
    assert t.place.model_dump() == {
        "network_id": network_id(session),
        "version": network_map().version,
        "station": "Châtelet",
        "hidden_places": [],
    }
    assert card.answer == [] and card.prompt == ["place"]
    louvre = place_card(session, "Louvre–Rivoli").transit.place
    assert "Louvre" in louvre.hidden_places


def test_place_card_json(client):  # AC 4, contract
    client.post("/networks", json={"network": PARIS, "angles": ["place"], "lines": ["1"]})
    [card] = client.get("/cards", params={"query": "Châtelet"}).json()
    assert set(card["transit"]) == {
        "angle", "network", "line", "stops", "hidden", "from", "to", "lines", "map", "place",
    }  # fmt: skip
    assert set(card["transit"]["place"]) == {"network_id", "version", "station", "hidden_places"}


def test_place_text(session):  # AC 5; spec 064 AC 1
    add(session)
    card = place_card(session, "Châtelet")
    assert card.front == "Place on the map: Châtelet (line 1 and other lines)"
    near = ", ".join(transit.neighbours(paris(), "Châtelet"))
    assert card.back == f"Next to {near}; lines 1 · 4 · 7 · 11 · 14"
    assert card.back.startswith("Next to Louvre–Rivoli, Hôtel de Ville, Les Halles, Cité")
    single = place_card(session, "Pont Neuf")
    assert single.front == "Place on the map: Pont Neuf (line 7)"
    assert single.back == "Next to " + ", ".join(transit.neighbours(paris(), "Pont Neuf"))
    assert "; lines" not in single.back


def test_place_instructions_name_one_line():  # spec 064 AC 3
    text = " ".join(INSTRUCTIONS.split())
    assert "one of its lines (and whether it has others)" in text
    assert "shows its name and lines" not in text


# --- AC 6-8: the network map --------------------------------------------------------------------


def decimals(value: float) -> int:
    text = repr(value)
    return len(text.split(".")[1]) if "." in text else 0


def test_network_map(client):  # AC 6
    reply = client.post("/networks", json={"network": PARIS, "angles": ["place"]}).json()
    response = client.get(f"/networks/{reply['network']['id']}/map")
    assert response.status_code == 200
    body = response.json()
    stations = body["stations"]
    assert [s["name"] for s in stations] == [s.name for s in paris().stations]
    assert len(stations) == 321 and body["network"] == PARIS
    assert all(-1 <= s["x"] <= 1 and -1 <= s["y"] <= 1 for s in stations)
    assert all(decimals(s[axis]) <= 4 for s in stations for axis in ("x", "y"))
    by_name = {s["name"]: s for s in stations}
    assert by_name["Porte d'Orléans"]["y"] > by_name["Porte de Clignancourt"]["y"]  # y down
    assert by_name["Château de Vincennes"]["x"] > by_name["La Défense"]["x"]  # x east
    index = {s["name"]: i for i, s in enumerate(stations)}

    def edge(a: str, b: str) -> dict:
        return next(e for e in body["edges"] if {e["a"], e["b"]} == {index[a], index[b]})

    assert edge("Richelieu–Drouot", "Grands Boulevards")["lines"] == ["8", "9"]
    assert len(edge("Châtelet", "Pont Neuf")["points"]) >= 2
    assert all(decimals(v) <= 4 for e in body["edges"] for v in e["points"])
    assert [line["line"] for line in body["lines"]] == [line.line for line in paris().lines]
    assert len(body["lines"]) == 16
    base = body["base"]
    assert base["water"] and base["roads"] and base["parks"]
    assert [p["name"] for p in base["places"]] == [p[0] for p in transit.basemap(PARIS).places]
    flat = [
        v for layer in ("water", "parks") for poly in base[layer] for ring in poly for v in ring
    ]
    flat += [v for road in base["roads"] for v in road]
    assert all(abs(v) <= 1.6 and decimals(v) <= 4 for v in flat)
    assert body["attribution"] == ATTRIBUTION
    card = client.get("/cards", params={"query": "Châtelet"}).json()[0]
    assert body["version"] == card["transit"]["place"]["version"]
    assert (
        client.get(f"/networks/{reply['network']['id']}/map").json()["version"] == body["version"]
    )


def test_base_map_covers_tall_and_wide_fitted_frames():  # decision 5
    """A fitted 342x480 phone frame shows y to +-1.4 units, a 1.6:1 desktop frame x to +-1.6:
    the base map reaches those edges (no straight cut inside the frame)."""
    roads = [v for road in network_map().base.roads for v in road]
    xs, ys = roads[::2], roads[1::2]
    assert min(xs) <= -1.55 and max(xs) >= 1.55
    assert min(ys) <= -1.55 and max(ys) >= 1.55


def turn(p: tuple[float, float], q: tuple[float, float], r: tuple[float, float]) -> float:
    """The change of heading at q, in degrees."""
    a = math.atan2(q[1] - p[1], q[0] - p[0])
    b = math.atan2(r[1] - q[1], r[0] - q[0])
    return abs(math.degrees((b - a + math.pi) % (2 * math.pi) - math.pi))


def test_edges_run_into_their_stations():  # decision 5, design review
    """Every edge is drawn station a -> points -> station b, so its ends are exactly its
    stations' x, y; its points never repeat a station, and the line runs into the dot rather
    than hanging on a spur at right angles (the station sits off its platform's track)."""
    whole = network_map()
    sharp = []
    for edge in whole.edges:
        a, b = whole.stations[edge.a], whole.stations[edge.b]
        inner = list(zip(edge.points[::2], edge.points[1::2], strict=True))
        line = [(a.x, a.y), *inner, (b.x, b.y)]
        assert all(p != q for p, q in zip(line, line[1:], strict=False)), (a.name, b.name)
        if inner:
            ends = [line[:3], line[-3:]]
            sharp += [(a.name, b.name) for end in ends if len(end) == 3 and turn(*end) > 75]
    assert sharp == []
    at = {s.name: (s.x, s.y) for s in whole.stations}
    index = {s.name: i for i, s in enumerate(whole.stations)}
    edge = next(e for e in whole.edges if {e.a, e.b} == {index["Les Halles"], index["Châtelet"]})
    first = (edge.points[0], edge.points[1]) if edge.a == index["Les Halles"] else edge.points[-2:]
    assert math.dist(first, at["Les Halles"]) > 0.005  # the spur's foot (40 m) is gone


def test_ease_joins_an_off_track_station_along_the_track():
    """A station 0.01 off a straight track: the points within 3 x 0.01 of it give way to the
    point where the track leaves that circle, on the track; at most half the chord is eased."""
    track = [(0.0, 0.01), (0.02, 0.01), (0.05, 0.01), (0.08, 0.01)]
    eased = transit._ease_start((0.0, 0.0), track, cap=1.0)
    assert eased[1:] == track[2:]
    assert math.dist(eased[0], (0.0, 0.0)) == pytest.approx(0.03)
    assert eased[0][1] == pytest.approx(0.01)
    assert transit._ease_start((0.0, 0.0), track, cap=0.015)[1:] == track[1:]
    assert transit._ease(((0.0, 0.0), (1.0, 0.0)), []) == []


def test_network_map_size(client):  # AC 6
    reply = client.post("/networks", json={"network": PARIS, "angles": ["place"]}).json()
    url = f"/networks/{reply['network']['id']}/map"
    raw = client.get(url, headers={"Accept-Encoding": "identity"})
    assert len(raw.content) <= 500_000
    assert len(gzip.compress(raw.content)) <= 160_000
    zipped = client.get(url, headers={"Accept-Encoding": "gzip"})
    assert zipped.headers["content-encoding"] == "gzip"


def test_version_is_a_content_hash_stable_across_restarts():  # AC 6
    whole = network_map()
    assert len(whole.version) == 12 and int(whole.version, 16) >= 0
    transit.network_map.cache_clear()
    assert network_map().version == whole.version
    code = "from la_carte_api import transit; print(transit.network_map('Paris metro').version)"
    other = subprocess.run(
        [sys.executable, "-c", code],
        capture_output=True,
        text=True,
        check=True,
        env={**os.environ, "PYTHONHASHSEED": "12345"},
    )
    assert other.stdout.strip() == whole.version


def test_network_map_not_found(client):  # AC 7
    app_engine = client.app.state.engine
    other = add_user(app_engine, "other@example.com")
    with Session(app_engine) as session:
        theirs = add(session, angles=["place"], lines=["1"], user=other).network.id
    assert client.get(f"/networks/{theirs}/map").status_code == 404
    assert client.get(f"/networks/{uuid4()}/map").status_code == 404
    lyon = client.post("/networks", json={"network": "Lyon metro", "angles": ["lines"]}).json()
    assert client.get(f"/networks/{lyon['network']['id']}/map").status_code == 404
    body = {"network": PARIS, "angles": ["lines"], "data": tiny_network()}
    agent = client.post("/networks", json=body).json()
    assert client.get(f"/networks/{agent['network']['id']}/map").status_code == 404


def test_km_per_unit():  # AC 8
    whole = network_map()
    at = {s.name: (s.x, s.y) for s in whole.stations}
    (x1, y1), (x2, y2) = at["Châtelet"], at["Les Halles"]
    measured = whole.km_per_unit * ((x2 - x1) ** 2 + (y2 - y1) ** 2) ** 0.5
    where = {s.name: (s.lat, s.lon) for s in paris().stations}
    real = transit._km(where["Châtelet"], where["Les Halles"])
    assert measured == pytest.approx(real, rel=0.05)


# --- AC 9: a place card without map data --------------------------------------------------------


@pytest.mark.anyio
async def test_place_card_without_map_data_has_no_view(client, monkeypatch):  # AC 9
    client.post("/networks", json={"network": PARIS, "angles": ["lines", "place"], "lines": ["1"]})
    monkeypatch.setattr(transit, "MAPPED", frozenset())
    for path in ("/cards/due", "/cards"):
        response = client.get(path)
        assert response.status_code == 200
        places = [c for c in response.json() if c["prompt"] == ["place"]]
        assert places and all(c["transit"] is None for c in places)
    async with mcp_client(client.app.state.engine) as agent:
        due = await agent.call_tool("due_cards", {"limit": 50})
        assert not due.is_error
        places = [c for c in due.structured_content["result"] if c["prompt"] == ["place"]]
        assert places and all(c["transit"] is None for c in places)


# --- AC 10: agent texts -------------------------------------------------------------------------


def flat(text: str) -> str:
    return " ".join(text.split())


@pytest.mark.anyio
async def test_agent_texts(engine):  # AC 10
    assert (
        "`place` (only on networks with `map: true`): one card per station; the app shows its "
        "name and one of its lines (and whether it has others) and the user taps it on a zoomable "
        'map of the whole network (`prompt` ["place"]).'
    ) in flat(INSTRUCTIONS)
    assert (
        "- place (only if the network has `map: true`): find each station on a zoomable map of "
        "the whole network and tap it (one card per station on the chosen lines)."
    ) in flat(LEARN_TRANSIT)
    async with mcp_client(engine) as client:
        tools = {t.name: t for t in (await client.list_tools()).tools}
        assert "map data is ours and comes with the bundle; the `place` angle needs it" in flat(
            tools["list_networks"].description
        )
        assert (
            '"place" = one card per station on the chosen lines: find it on a zoomable map of '
            "the whole network and tap it. Only on `map: true` networks, never with `data` "
            "(refused otherwise)."
        ) in flat(tools["add_network"].description)
        prompt = await client.get_prompt("learn_transit", {"network": PARIS})
        assert "- place (only if the network has `map: true`)" in prompt.messages[0].content.text
    description = NetworkImport.model_fields["angles"].description
    assert (
        description
        == "Any of neighbours, lines, place (ask the user; place only where map is true)."
    )


# --- Client fixtures (AC 22, 25) ----------------------------------------------------------------

FIXTURE_NETWORK = "00000000-0000-4051-8000-000000000000"
FIXTURE_CARDS = {"chatelet-place": "Châtelet", "la-defense-place": "La Défense"}


def check_fixture(path: Path, text: str) -> None:
    if os.environ.get("LA_CARTE_UPDATE_FIXTURES"):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
    assert path.read_text() == text, f"{path.name} is stale: LA_CARTE_UPDATE_FIXTURES=1"


def test_client_fixtures_are_current(client):
    """The JSON the clients' decoding, viewport and mock tests copy: real responses from this
    API (ids fixed). `LA_CARTE_UPDATE_FIXTURES=1` rewrites them."""
    reply = client.post("/networks", json={"network": PARIS, "angles": ["place"]}).json()
    real_id = reply["network"]["id"]
    whole = client.get(f"/networks/{real_id}/map")
    check_fixture(FIXTURES / "paris-network-map.json", whole.text + "\n")
    for i, (slug, station) in enumerate(FIXTURE_CARDS.items()):
        card = client.get("/cards", params={"query": station}).json()
        card = next(c for c in card if c["fields"]["name"] == station)
        assert card["transit"]["place"]["network_id"] == real_id
        card["transit"]["place"]["network_id"] = FIXTURE_NETWORK
        card["id"] = f"00000000-0000-4051-8000-0000000000{i:02d}"
        card["note_id"] = f"00000000-0000-4051-8000-0000000001{i:02d}"
        for field in ("created_at", "updated_at", "due"):
            card[field] = "2026-12-14T09:00:00Z"
        text = json.dumps(card, ensure_ascii=False, indent=1) + "\n"
        check_fixture(FIXTURES / f"{slug}.json", text)
        assert card["transit"]["place"]["version"] == whole.json()["version"]
    assert card["state"] == CardState.new.value and card["type"] == NoteType.station.value
