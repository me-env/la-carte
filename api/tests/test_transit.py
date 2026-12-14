"""Spec 039a: transit networks, station notes and their angle cards."""

import json
import re
from datetime import UTC, datetime, timedelta

import pytest
from conftest import USER, mcp_client, tiny_network
from sqlmodel import Session, select

from la_carte_api import deck, transit
from la_carte_api.mcp_server import INSTRUCTIONS
from la_carte_api.models import (
    Card,
    CardState,
    NetworkData,
    NetworkImport,
    Note,
    NoteCreate,
    NoteType,
    Rating,
    ReviewLog,
    TransitNetwork,
)

NOW = datetime(2026, 12, 2, 9, 0, tzinfo=UTC)
BOTH = ["neighbours", "lines"]
TINY = "Testville metro"
PARIS = "Paris metro"


@pytest.fixture
def strips(monkeypatch):
    """Paris as before spec 049 (no map data): its `neighbours` cards are strips."""
    monkeypatch.setattr(transit, "MAPPED", frozenset())


def add(session, network=TINY, angles=BOTH, lines=None, data=None, now=NOW):
    if data is None and network == TINY:
        data = tiny_network()
    request = NetworkImport(network=network, angles=angles, lines=lines, data=data)
    return deck.add_network(session, USER, request, now=now)[0]


def cards_by_station(session) -> dict[str, dict[tuple, Card]]:
    rows = session.exec(select(Card, Note).join(Note, Note.id == Card.note_id))
    found: dict[str, dict[tuple, Card]] = {}
    for card, note in rows:
        found.setdefault(note.fields["name"], {})[tuple(card.prompt)] = card
    return found


def card_of(session, station: str, prompt: list[str]):
    card = cards_by_station(session)[station][tuple(prompt)]
    return deck.get_card(session, USER, card.id)


def expected_counts(data: NetworkData, lines: list[str] | None = None) -> tuple[int, int, int]:
    """(stations, neighbours cards, lines cards) the data implies, computed independently."""
    serving: dict[str, set[str]] = {}
    for line in data.lines:
        for path in line.paths:
            for name in path:
                serving.setdefault(name, set()).add(line.line)
    chosen = {s: ls for s, ls in serving.items() if lines is None or ls & set(lines)}
    neighbours = sum(len(ls if lines is None else ls & set(lines)) for ls in chosen.values())
    return len(chosen), neighbours, sum(len(ls) >= 2 for ls in chosen.values())


# --- AC 1: listing ------------------------------------------------------------------------------


def test_lists_every_bundled_network_then_the_decks(session):  # AC 1
    networks = deck.list_networks(session, USER)
    assert [n.name for n in networks] == list(transit.BUNDLE)
    paris = networks[0]
    assert (paris.bundled, paris.in_deck, paris.id, paris.angles, paris.cards) == (
        True, False, None, None, 0,
    )  # fmt: skip
    assert paris.city == "Paris" and paris.source.startswith("http") and paris.licence
    assert paris.attribution.startswith("Contains data from Île-de-France Mobilités")
    assert paris.lines[0].line == "1" and paris.lines[0].stations > 20
    assert paris.lines[0].color.startswith("#") and paris.lines[0].text_color.startswith("#")
    assert paris.stations == len(transit.bundle()[PARIS].stations)

    add(session, PARIS, ["lines"], lines=["1"])
    add(session)
    networks = deck.list_networks(session, USER)
    assert [n.name for n in networks] == [*transit.BUNDLE, TINY]
    paris, tiny = networks[0], networks[-1]
    assert paris.in_deck and paris.id and paris.angles == ["lines"]
    assert paris.lines_chosen == ["1"] and paris.cards > 0
    assert (tiny.bundled, tiny.in_deck, tiny.cards) == (False, True, 11)


def test_rest_lists_networks(client):  # AC 1
    networks = client.get("/networks").json()
    assert [n["name"] for n in networks] == list(transit.BUNDLE)
    assert set(networks[0]) == {
        "id", "name", "city", "bundled", "in_deck", "source", "licence", "attribution",
        "stations", "lines", "angles", "lines_chosen", "cards", "map",
    }  # fmt: skip
    assert set(networks[0]["lines"][0]) == {"line", "color", "text_color", "stations"}


# --- AC 2-4: importing --------------------------------------------------------------------------


def test_importing_paris_creates_what_the_bundle_implies(session, strips):  # AC 2
    stations, neighbours, lines = expected_counts(transit.bundle()[PARIS])
    reply = add(session, PARIS)
    assert reply.notes_added == stations
    assert reply.cards_added == neighbours + lines
    assert reply.new == neighbours + lines
    assert (reply.notes_removed, reply.cards_removed, reply.warnings) == (0, 0, [])
    found = cards_by_station(session)
    assert len(found) == stations
    assert sum(p[0] == "neighbours" for c in found.values() for p in c) == neighbours
    assert sum(p == ("lines",) for c in found.values() for p in c) == lines
    notes = session.exec(select(Note).where(Note.type == NoteType.station)).all()
    assert {n.fields["network"] for n in notes} == {PARIS}
    assert all(set(n.fields) == {"name", "network"} for n in notes)


def test_tiny_network_cards(session):  # AC 2 (by hand)
    reply = add(session)
    assert (reply.notes_added, reply.cards_added, reply.new) == (9, 11, 11)
    found = cards_by_station(session)
    assert set(found["C"]) == {("neighbours", "1"), ("neighbours", "2"), ("lines",)}
    assert set(found["I"]) == {("neighbours", "2")}
    assert all(card.answer == [] for cards in found.values() for card in cards.values())


def test_some_lines_only(session, strips):  # AC 3
    stations, neighbours, lines = expected_counts(transit.bundle()[PARIS], ["1"])
    reply = add(session, PARIS, lines=["1"])
    assert (reply.notes_added, reply.cards_added) == (stations, neighbours + lines)
    found = cards_by_station(session)
    assert all(p == ("lines",) or p == ("neighbours", "1") for c in found.values() for p in c)
    chatelet = card_of(session, "Châtelet", ["lines"])
    assert [line.line for line in chatelet.transit.lines] == ["1", "4", "7", "11", "14"]


def test_reimport_keeps_schedules_and_syncs(session):  # AC 4
    add(session)
    kept = cards_by_station(session)["A"][("neighbours", "1")]
    deck.review_card(session, USER, kept.id, Rating.good, now=NOW)
    dropped = cards_by_station(session)["G"][("neighbours", "2")]
    deck.review_card(session, USER, dropped.id, Rating.good, now=NOW)
    before = deck.get_card(session, USER, kept.id)
    deck.delete_note(session, USER, session.exec(
        select(Note).where(Note.fields["name"].as_string() == "B")).one().id)  # fmt: skip

    reply = add(session, angles=["neighbours"], lines=["1"], now=NOW + timedelta(days=1))
    # B comes back (1 note, 1 card); G, H, I go; C loses neighbours 2 and lines.
    assert (reply.notes_added, reply.cards_added) == (1, 1)
    assert (reply.notes_removed, reply.cards_removed) == (3, 5)
    found = cards_by_station(session)
    assert set(found) == set("ABCDEF")
    after = deck.get_card(session, USER, kept.id)
    assert (after.id, after.state, after.due) == (before.id, before.state, before.due)
    assert found["B"][("neighbours", "1")].last_review is None
    assert session.exec(select(ReviewLog).where(ReviewLog.card_id == dropped.id)).one()

    reply = add(session, now=NOW + timedelta(days=2))  # everything again
    assert (reply.notes_added, reply.cards_added, reply.cards_removed) == (3, 5, 0)
    new = deck.get_card(session, USER, cards_by_station(session)["G"][("neighbours", "2")].id)
    assert new.state == CardState.new and new.id != dropped.id
    row = session.exec(select(TransitNetwork)).one()
    assert (row.angles, row.lines_chosen) == (BOTH, None)


def test_reimport_without_data_uses_the_stored_data(session):  # decision 6
    add(session)
    request = NetworkImport(network="testville METRO", angles=["lines"])
    imported, created = deck.add_network(session, USER, request, now=NOW)
    assert not created and imported.network.name == TINY and imported.cards_removed == 10


def test_rest_add_network_201_then_200(client):  # AC 2, decision 6
    body = {"network": TINY, "angles": BOTH, "data": tiny_network()}
    first = client.post("/networks", json=body)
    assert first.status_code == 201, first.text
    assert set(first.json()) == {
        "network", "notes_added", "notes_removed", "cards_added", "cards_removed", "new",
        "warnings",
    }  # fmt: skip
    again = client.post("/networks", json=body)
    assert again.status_code == 200 and again.json()["cards_added"] == 0


# --- AC 5-7: what cards and notes show ------------------------------------------------------------


def strip(card) -> tuple:
    t = card.transit
    return t.line.line, t.stops, t.hidden, t.from_, t.to


def test_neighbours_strip_tiny(session):  # AC 5
    add(session)
    assert strip(card_of(session, "C", ["neighbours", "1"])) == (
        "1", list("ABCDE"), 2, None, "F",
    )  # fmt: skip
    assert strip(card_of(session, "D", ["neighbours", "1"])) == ("1", list("BCDEF"), 2, "A", None)
    assert strip(card_of(session, "A", ["neighbours", "1"])) == ("1", list("ABC"), 0, None, "F")
    assert strip(card_of(session, "B", ["neighbours", "1"])) == ("1", list("ABCD"), 1, None, "F")
    assert strip(card_of(session, "F", ["neighbours", "1"])) == ("1", list("DEF"), 2, "A", None)
    # Trunk station of a fork: the first path. Branch-only station: its own path.
    assert strip(card_of(session, "C", ["neighbours", "2"])) == ("2", list("GCH"), 1, None, None)
    assert strip(card_of(session, "I", ["neighbours", "2"])) == ("2", list("GCI"), 2, None, None)
    card = card_of(session, "C", ["neighbours", "1"])
    assert (card.front, card.back) == ("Line 1: B · ? · D", "C")
    assert card.transit.line.model_dump() == {"line": "1", "color": "#FFCD00",
                                              "text_color": "#000000"}  # fmt: skip
    assert card_of(session, "A", ["neighbours", "1"]).front == "Line 1: ? · B"


def test_neighbours_strip_paris(session, strips):  # AC 5
    add(session, PARIS, ["neighbours"])
    paris = transit.bundle()[PARIS]
    line1 = paris.lines[0].paths[0]
    i = line1.index("Châtelet")
    chatelet = card_of(session, "Châtelet", ["neighbours", "1"])
    assert strip(chatelet) == ("1", line1[i - 2 : i + 3], 2, line1[0], line1[-1])
    assert (line1[0], line1[-1]) == ("La Défense", "Château de Vincennes")
    assert chatelet.front == f"Line 1: {line1[i - 1]} · ? · {line1[i + 1]}"
    assert chatelet.back == "Châtelet"

    terminus = card_of(session, "La Défense", ["neighbours", "1"])
    assert strip(terminus) == ("1", line1[:3], 0, None, "Château de Vincennes")
    second = card_of(session, line1[1], ["neighbours", "1"])
    assert strip(second) == ("1", line1[:4], 1, None, "Château de Vincennes")

    seven = next(line for line in paris.lines if line.line == "7")
    assert len(seven.paths) == 2 and seven.paths[0][-1].startswith("Villejuif")
    ivry = seven.paths[1]
    assert ivry[-1] == "Mairie d'Ivry" and "Mairie d'Ivry" not in seven.paths[0]
    branch = card_of(session, "Mairie d'Ivry", ["neighbours", "7"])
    assert strip(branch) == ("7", ivry[-3:], 2, ivry[0], None)
    trunk = card_of(session, "Maison Blanche", ["neighbours", "7"])
    j = seven.paths[0].index("Maison Blanche")
    assert trunk.transit.stops == seven.paths[0][j - 2 : j + 3]
    assert trunk.transit.to == seven.paths[0][-1]


def test_lines_card(session, strips):  # AC 6
    add(session, PARIS, ["lines"])
    republique = card_of(session, "République", ["lines"])
    t = republique.transit
    assert (t.angle, t.line, t.stops, t.hidden, t.from_, t.to) == (
        "lines", None, [], None, None, None,
    )  # fmt: skip
    assert [line.line for line in t.lines] == ["3", "5", "8", "9", "11"]
    assert republique.front == "République: which lines?"
    assert republique.back == "3 · 5 · 8 · 9 · 11"


def test_transit_json_shape(client):  # AC 5, contract
    client.post("/networks", json={"network": TINY, "angles": BOTH, "data": tiny_network()})
    cards = client.get("/cards", params={"query": "C"}).json()
    neighbours = next(c for c in cards if c["prompt"] == ["neighbours", "1"])
    assert neighbours["type"] == "station" and neighbours["answer"] == []
    assert neighbours["transit"] == {
        "angle": "neighbours", "network": TINY,
        "line": {"line": "1", "color": "#FFCD00", "text_color": "#000000"},
        "stops": ["A", "B", "C", "D", "E"], "hidden": 2, "from": None, "to": "F", "lines": [],
        "map": None, "place": None,
    }  # fmt: skip
    basic = client.post("/cards", json={"front": "chat", "back": "cat"}).json()
    assert basic["transit"] is None


def test_station_note(session, client):  # AC 7
    add(session)
    [note] = deck.list_notes(session, USER, "C", NoteType.station)
    assert note.fields == {"name": "C", "network": TINY}
    station = note.station
    assert station.network == TINY and [line.line for line in station.lines] == ["1", "2"]
    assert station.position.lat == pytest.approx(48.818)
    assert [(n.line, n.toward, n.station) for n in station.neighbours] == [
        ("1", "A", "B"), ("1", "F", "D"), ("2", "G", "G"), ("2", "H", "H"), ("2", "I", "I"),
    ]  # fmt: skip
    assert [c.prompt for c in note.cards] == [["neighbours", "1"], ["lines"], ["neighbours", "2"]]

    client.post("/networks", json={"network": TINY, "angles": BOTH, "data": tiny_network()})
    rest = client.get("/notes", params={"type": "station", "query": "A"}).json()[0]
    assert set(rest["station"]) == {"network", "attribution", "lines", "position", "neighbours"}
    assert rest["station"]["attribution"] == "Testville Transit"
    assert rest["station"]["neighbours"] == [{"line": "1", "toward": "F", "station": "B"}]
    basic = client.post("/notes", json={"type": "basic", "fields": {"front": "a", "back": "b"}})
    assert basic.json()["station"] is None


# --- AC 8: station notes are not edited by hand -------------------------------------------------


def test_station_notes_are_read_only(client):  # AC 8
    client.post("/networks", json={"network": TINY, "angles": BOTH, "data": tiny_network()})
    note = client.get("/notes", params={"type": "station", "query": "C"}).json()[0]
    message = {"detail": "Station notes come from a network: use add_network."}
    station = {"type": "station", "fields": {"name": "X", "network": TINY}}
    created = client.post("/notes", json=station)
    assert (created.status_code, created.json()) == (422, message)
    patched = client.patch(f"/notes/{note['id']}", json={"fields": {"name": "Y"}})
    assert (patched.status_code, patched.json()) == (422, message)
    card = client.patch(f"/cards/{note['cards'][0]['id']}", json={"back": "Y"})
    assert (card.status_code, card.json()) == (422, message)
    assert client.delete(f"/notes/{note['id']}").status_code == 204
    assert client.get(f"/notes/{note['id']}").status_code == 404


@pytest.mark.anyio
async def test_station_notes_are_read_only_mcp(engine):  # AC 8
    with Session(engine) as session:
        add(session)
        note = deck.list_notes(session, USER, "C", NoteType.station)[0]
    async with mcp_client(engine) as client:
        for tool, args in (
            ("add_notes", {"notes": [{"type": "station", "fields": {"name": "X"}}]}),
            ("update_note", {"note_id": str(note.id), "fields": {"name": "Y"}}),
            ("add_direction", {"note_id": str(note.id), "prompt": ["name"]}),
        ):  # fmt: skip
            result = await client.call_tool(tool, args)
            assert result.is_error, tool
            assert "Station notes come from a network: use add_network." in result.content[0].text
        assert not (await client.call_tool("delete_note", {"note_id": str(note.id)})).is_error


def test_add_notes_refuses_station(session):  # AC 8
    with pytest.raises(deck.InvalidNote, match="use add_network"):
        deck.add_notes(session, USER, [NoteCreate(type="station", fields={"name": "X"})])


# --- AC 9-11: validation ------------------------------------------------------------------------


def broken(change) -> dict:
    data = tiny_network()
    change(data)
    return data


def line(data, i=0) -> dict:
    return data["lines"][i]


RULES = {
    "V1 city": (lambda d: d.update(city=" "), "city is required"),
    "V1 licence": (lambda d: d.pop("licence"), "licence is required"),
    "V1 attribution": (lambda d: d.update(attribution=""), "attribution is required"),
    "V1 source": (lambda d: d.update(source="ftp://x"), "source must be the dataset's http(s) URL"),
    "V2 twice": (lambda d: line(d, 1).update(line=" 1"), "Line '1' appears twice."),
    "V2 none": (lambda d: d.update(lines=[]), "A network has 1 to 60 lines."),
    "V2 long": (lambda d: line(d).update(line="x" * 13), "1 to 12 characters"),
    "V3 color": (lambda d: line(d).update(color="red"), "Line 1: color must be #RRGGBB."),
    "V3 text": (lambda d: line(d).update(text_color="#FFF"), "Line 1: color must be #RRGGBB."),
    "V4 short": (lambda d: line(d).update(paths=[["A"]]),
                 "Line 1: a path needs at least 2 stations."),
    "V4 many": (lambda d: line(d, 1).update(paths=[list("GCH")] * 5), "1 to 4 paths"),
    "V5": (lambda d: line(d).update(paths=[list("ABCDEFA")]),
           "Line 1: a path visits 'A' twice; circular lines aren't supported."),
    "V6": (lambda d: line(d, 1).update(paths=[list("GCH"), list("HCI")]),
           "Line 2: every path must start at the same terminus ('G')."),
    "V7 equal": (lambda d: line(d, 1).update(paths=[list("GCH"), list("GCH")]),
                 "Line 2: two paths are the same."),
    "V7 reversed": (lambda d: line(d).update(paths=[list("ABC"), list("ABCDEF"), list("CBA")]),
                    "Line 1: every path must start"),
    "V8": (lambda d: line(d).update(paths=[list("ABCDEFZ")]), "Line 1: 'Z' isn't in stations."),
    "V9 orphan": (lambda d: d["stations"].append({"name": "Z", "lat": 0, "lon": 0}),
                  "'Z' is on no line."),
    "V9 twice": (lambda d: d["stations"].append({"name": " a ", "lat": 0, "lon": 0}),
                 "Two stations named 'a'."),
    "V9 long": (lambda d: d["stations"].append({"name": "x" * 81, "lat": 0, "lon": 0}),
                "1 to 80 characters"),
    "V10": (lambda d: d["stations"][0].update(lat=91), "'A': lat/lon out of range."),
    "V11": (lambda d: d["stations"].extend({"name": f"S{i}", "lat": 0, "lon": 0}
                                           for i in range(1500)),
            "A network has at most 1500 stations."),
}  # fmt: skip


@pytest.mark.parametrize("rule", RULES)
def test_validation_rules(session, rule):  # AC 9
    change, message = RULES[rule]
    with pytest.raises(transit.InvalidNetwork, match=re.escape(message)):
        add(session, data=broken(change))
    assert session.exec(select(TransitNetwork)).all() == []
    assert session.exec(select(Note)).all() == []


@pytest.mark.parametrize(
    ("angles", "lines", "message"),
    [
        (
            ["map"],
            None,
            "Unknown angle 'map': use neighbours (drawn as a map on networks with map data), "
            "lines, place (networks with map data only).",
        ),
        ([], None, "Choose at least one angle"),
        (BOTH, ["9"], f"Line '9' isn't in {TINY}."),
        (BOTH, [], "names at least one line"),
    ],
)
def test_validation_v12(session, angles, lines, message):  # AC 9, V12
    with pytest.raises(transit.InvalidNetwork, match=re.escape(message)):
        add(session, angles=angles, lines=lines)
    assert session.exec(select(TransitNetwork)).all() == []


def test_v1_network_name(session):  # AC 9, V1
    with pytest.raises(transit.InvalidNetwork, match="network is required"):
        add(session, network=" ", data=tiny_network())
    with pytest.raises(transit.InvalidNetwork, match="at most 60"):
        add(session, network="x" * 61, data=tiny_network())


def test_long_hop_is_a_warning(session):  # AC 10
    def far(data):
        data["lines"][0]["line"] = "7"
        data["stations"][3].update(name="Saint-Lazare", lat=48.818 + 0.055)  # 6.1 km from C
        data["lines"][0]["paths"] = [["A", "B", "C", "Saint-Lazare", "E", "F"]]
        data["lines"][1]["paths"] = [["G", "C", "H"], ["G", "C", "I"]]

    reply = add(session, data=broken(far))
    assert len(reply.warnings) == 2
    assert reply.warnings[0].startswith("Line 7: C → Saint-Lazare is 6.")
    assert reply.warnings[0].endswith("km, far longer than the line's other hops: check the order.")
    assert reply.notes_added == 9  # saved anyway


def test_unknown_network_without_data(session):  # AC 11
    with pytest.raises(transit.InvalidNetwork) as error:
        add(session, network="Berlin U-Bahn")
    assert str(error.value) == (
        "No bundled network named 'Berlin U-Bahn'. Bundled: Paris metro, Lyon metro, Marseille "
        "metro, Lille metro, Toulouse metro, Rennes metro. For another network, pass data built "
        "from official open data."
    )


def test_rest_validation_is_422(client):  # AC 9 over REST
    response = client.post("/networks", json={"network": "Berlin U-Bahn", "angles": BOTH})
    assert response.status_code == 422 and "No bundled network" in response.json()["detail"]


# --- AC 12: removing ----------------------------------------------------------------------------


def test_remove_network(session, client):  # AC 12
    add(session)
    card = cards_by_station(session)["A"][("neighbours", "1")]
    deck.review_card(session, USER, card.id, Rating.good, now=NOW)
    deck.remove_network(session, USER, TINY.upper())
    assert session.exec(select(Note)).all() == [] and session.exec(select(Card)).all() == []
    assert session.exec(select(TransitNetwork)).all() == []
    assert session.exec(select(ReviewLog)).one().card_id == card.id
    with pytest.raises(deck.NotFound, match="No network named 'x' in the deck."):
        deck.remove_network(session, USER, "x")

    created = client.post("/networks", json={"network": TINY, "angles": BOTH,
                                             "data": tiny_network()}).json()  # fmt: skip
    network_id = created["network"]["id"]
    assert client.delete(f"/networks/{network_id}").status_code == 204
    assert client.delete(f"/networks/{network_id}").status_code == 404
    assert client.get("/notes").json() == []


@pytest.mark.anyio
async def test_mcp_network_tools(engine):  # AC 1, 2, 12 over MCP
    async with mcp_client(engine) as client:
        listed = await client.call_tool("list_networks", {})
        assert [n["name"] for n in listed.structured_content["result"]] == list(transit.BUNDLE)
        added = await client.call_tool(
            "add_network", {"network": TINY, "angles": BOTH, "data": tiny_network()}
        )
        assert not added.is_error, added.content
        assert added.structured_content["cards_added"] == 11
        assert added.structured_content["new"] == 11
        due = (await client.call_tool("due_cards", {"limit": 1})).structured_content["result"]
        assert due[0]["transit"]["stops"] == ["A", "B", "C"] and due[0]["transit"]["from"] is None
        removed = await client.call_tool("remove_network", {"network": TINY})
        assert not removed.is_error
        missing = await client.call_tool("remove_network", {"network": TINY})
        assert missing.is_error and "No network named" in missing.content[0].text
        bad = await client.call_tool("add_network", {"network": TINY, "angles": ["map"],
                                                     "data": tiny_network()})  # fmt: skip
        assert bad.is_error and "Unknown angle 'map'" in bad.content[0].text


# --- AC 13: the bundle --------------------------------------------------------------------------


@pytest.fixture
def anyio_backend():
    return "asyncio"


@pytest.mark.parametrize("name", list(transit.BUNDLE))
def test_bundled_files_are_valid(name):  # AC 13
    raw = json.loads((transit.BUNDLE_DIR / transit.BUNDLE[name]).read_text())
    data, warnings = transit.validate(NetworkData.model_validate(raw))
    assert warnings == []
    assert data.model_dump() == NetworkData.model_validate(raw).model_dump()  # already clean
    assert data.source.startswith("https://") and data.attribution.startswith("Contains data from")


def test_paris_lines_and_sources():  # AC 13
    paris = transit.bundle()[PARIS]
    expected = ["1", "2", "3", "3bis", "4", "5", "6", "7", "7bis", "8", "9", "10", "11", "12",
                "13", "14"]  # fmt: skip
    assert [line.line for line in paris.lines] == expected
    assert not (transit.BUNDLE_DIR / "rouen-metro.json").exists()
    assert "Rouen" not in {data.city for data in transit.bundle().values()}
    sources = (transit.BUNDLE_DIR / "SOURCES.md").read_text()
    for data in transit.bundle().values():
        assert data.source in sources and data.licence in sources and data.city in sources
    assert "Build date" in sources or "built" in sources.casefold()
    assert (transit.BUNDLE_DIR / "LICENSE.md").read_text().count("ODbL")


# --- AC 14: teaching order ----------------------------------------------------------------------


def test_new_cards_come_in_teaching_order(session, strips):  # AC 14
    add(session, PARIS)
    line1 = transit.bundle()[PARIS].lines[0].paths[0]
    due = deck.due_cards(session, USER, limit=200, now=NOW)
    assert [c.fields["name"] for c in due[:4]] == line1[:4]
    assert due[0].prompt == ["neighbours", "1"]
    created = [c.created_at for c in deck.list_cards(session, USER, limit=500)]
    assert len(set(created)) == len(created)  # strictly increasing, 1 ms apart
    deck.review_card(session, USER, due[0].id, Rating.good, now=NOW)
    nxt = deck.due_cards(session, USER, limit=1, now=NOW + timedelta(seconds=1))[0]
    assert nxt.fields["name"] == line1[1]


def test_lines_card_follows_the_first_neighbours_card(session):  # decision 8
    add(session)
    c = cards_by_station(session)["C"]
    assert c[("neighbours", "1")].created_at < c[("lines",)].created_at
    assert c[("lines",)].created_at < cards_by_station(session)["D"][("neighbours", "1")].created_at
    assert c[("lines",)].created_at < c[("neighbours", "2")].created_at
    d = cards_by_station(session)["D"]
    assert d[("neighbours", "1")].created_at < c[("neighbours", "2")].created_at  # line by line


# --- AC 16: what agents read --------------------------------------------------------------------


@pytest.mark.anyio
async def test_agent_texts(engine):  # AC 16
    assert "station" in INSTRUCTIONS and "add_network" in INSTRUCTIONS
    assert "neighbours" in INSTRUCTIONS and "angles" in INSTRUCTIONS
    async with mcp_client(engine) as client:
        tools = {t.name: t.description or "" for t in (await client.list_tools()).tools}
        assert "official open data" in tools["add_network"]
        assert "never station order or names from memory" in tools["add_network"]
        assert "come back" in tools["add_network"] and "`new`" in tools["add_network"]
        assert "warnings" in tools["add_network"]
        prompt = await client.get_prompt("learn_transit", {"network": PARIS})
        text = prompt.messages[0].content.text
        assert PARIS in text and "list_networks" in text and "never write station order" in text
        assert "Don't add the whole network at once" in text
        assert "a line left out is deleted" in text
