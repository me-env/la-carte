"""Spec 049a: station map cards on mapped networks (Paris), the base map and its builder."""

import gzip
import json
import logging
import math
import os
import subprocess
from datetime import UTC, datetime, timedelta
from itertools import pairwise
from pathlib import Path

import pytest
from conftest import USER, add_user, mcp_client, tiny_network
from fastapi.testclient import TestClient
from sqlmodel import Session, select

from la_carte_api import deck, transit
from la_carte_api.app import create_app
from la_carte_api.config import Settings
from la_carte_api.mcp_server import INSTRUCTIONS, LEARN_TRANSIT
from la_carte_api.models import (
    Card,
    CardState,
    MapAsk,
    NetworkData,
    NetworkImport,
    Note,
    NoteType,
    Rating,
    ReviewLog,
    TransitNetwork,
)

NOW = datetime(2026, 12, 6, 9, 0, tzinfo=UTC)
PARIS = "Paris metro"
BOTH = ["neighbours", "lines"]
ROOT = Path(__file__).resolve().parents[2]
FIXTURES = Path(__file__).parent / "fixtures" / "station-map"
CREDIT = "© OpenStreetMap · IDFM"
ATTRIBUTION = (
    "Map data © OpenStreetMap contributors (ODbL). Stations and lines: Île-de-France Mobilités "
    "(ODbL, Licence Ouverte 2.0)"
)


def add(session, network=PARIS, angles=BOTH, lines=None, data=None, now=NOW, user=USER):
    request = NetworkImport(network=network, angles=angles, lines=lines, data=data)
    return deck.add_network(session, user, request, now=now)[0]


def paris() -> NetworkData:
    return transit.bundle()[PARIS]


def paris_data() -> dict:
    return json.loads((transit.BUNDLE_DIR / transit.BUNDLE[PARIS]).read_text())


def cards_by_station(session, user=USER) -> dict[str, dict[tuple, Card]]:
    rows = session.exec(
        select(Card, Note).join(Note, Note.id == Card.note_id).where(Note.user_id == user)
    )
    found: dict[str, dict[tuple, Card]] = {}
    for card, note in rows:
        found.setdefault(note.fields["name"], {})[tuple(card.prompt)] = card
    return found


def card_of(session, station: str, prompt: list[str]):
    card = cards_by_station(session)[station][tuple(prompt)]
    return deck.get_card(session, USER, card.id)


def view(station: str, ask: MapAsk = "station"):
    return transit.map_view(paris(), transit.mapped_base(PARIS), station, ask)


def km_from(origin: str, other: str) -> float:
    where = {s.name: s for s in paris().stations}
    a, b = where[origin], where[other]
    kx = 111.32 * math.cos(math.radians(a.lat))
    return math.hypot((b.lon - a.lon) * kx, (b.lat - a.lat) * 111.32)


def empty_base() -> transit.Basemap:
    return transit.Basemap(
        bundle=PARIS,
        credit=CREDIT,
        attribution=ATTRIBUTION,
        water=[],
        parks=[],
        roads=[],
        places=[],
        tracks={},
    )


def synthetic(stations: dict[str, tuple[float, float]], lines: dict[str, list[str]]):
    """A network from km offsets (x east, y north) around 48.85, 2.35."""
    kx = 111.32 * math.cos(math.radians(48.85))
    return NetworkData.model_validate(
        {
            "city": "Synthville",
            "source": "https://example.org",
            "licence": "ODbL 1.0",
            "attribution": "Synth",
            "lines": [
                {"line": label, "color": "#123456", "text_color": "#FFFFFF", "paths": [path]}
                for label, path in lines.items()
            ],
            "stations": [
                {"name": name, "lat": 48.85 + y / 111.32, "lon": 2.35 + x / kx}
                for name, (x, y) in stations.items()
            ],
        }
    )


@pytest.fixture
def strips(monkeypatch):
    """Paris without map data (as before spec 049)."""
    monkeypatch.setattr(transit, "MAPPED", frozenset())


# --- AC 1: Network.map -----------------------------------------------------------------------


def test_only_bundled_paris_is_mapped(session, client):  # AC 1
    networks = {n.name: n.map for n in deck.list_networks(session, USER)}
    assert networks == {name: name == PARIS for name in transit.BUNDLE}
    assert {n["name"]: n["map"] for n in client.get("/networks").json()}[PARIS] is True

    add(session, angles=["lines"], lines=["1"])
    assert next(n for n in deck.list_networks(session, USER) if n.name == PARIS).map
    for name in ("X", PARIS, "Lyon metro"):
        imported = add(session, name, ["lines"], data=tiny_network())
        assert imported.network.map is False
    assert not any(n.map for n in deck.list_networks(session, USER))


# --- AC 2-5: what an import makes ---------------------------------------------------------------


def test_paris_neighbours_is_one_map_card_per_station(session):  # AC 2
    reply = add(session, angles=["neighbours"])
    assert reply.cards_added == len(paris().stations) == 321
    found = cards_by_station(session)
    assert all(set(cards) == {("map",)} for cards in found.values())
    assert all(card.answer == [] for cards in found.values() for card in cards.values())


def test_paris_map_cards_for_some_lines(session):  # AC 2
    reply = add(session, angles=["neighbours"], lines=["1"])
    line1 = paris().lines[0].paths[0]
    assert reply.cards_added == len(line1)
    assert set(cards_by_station(session)) == set(line1)


def test_unmapped_bundle_is_unchanged(session):  # AC 3
    add(session, "Lyon metro")
    found = cards_by_station(session)
    prompts = {p for cards in found.values() for p in cards}
    assert ("map",) not in prompts and any(p[0] == "neighbours" for p in prompts)
    lines = next(cards for cards in found.values() if ("lines",) in cards)
    card = deck.get_card(session, USER, lines[("lines",)].id)
    assert card.transit.angle == "lines" and card.transit.map is None
    strip = deck.get_card(session, USER, next(iter(found.values()))[next(iter(
        p for p in next(iter(found.values())) if p[0] == "neighbours"))].id)  # fmt: skip
    assert strip.transit.angle == "neighbours" and strip.transit.map is None


def test_map_angle_is_refused(session, client):  # AC 4
    message = (
        "Unknown angle 'map': use neighbours (drawn as a map on networks with map data), lines, "
        "place (networks with map data only)."
    )
    with pytest.raises(transit.InvalidNetwork) as error:
        add(session, angles=["map"])
    assert str(error.value) == message
    assert session.exec(select(TransitNetwork)).all() == []
    response = client.post("/networks", json={"network": PARIS, "angles": ["map"]})
    assert response.status_code == 422 and response.json()["detail"] == message


@pytest.mark.anyio
async def test_map_angle_is_refused_over_mcp(engine):  # AC 4
    async with mcp_client(engine) as client:
        bad = await client.call_tool("add_network", {"network": PARIS, "angles": ["map"]})
        assert bad.is_error and "drawn as a map on networks with map data" in bad.content[0].text
    with Session(engine) as session:
        assert session.exec(select(Card)).all() == []


def test_teaching_order(session):  # AC 5
    add(session)
    line1 = paris().lines[0].paths[0]
    due = deck.due_cards(session, USER, limit=3, now=NOW)
    assert (due[0].fields["name"], due[0].prompt) == (line1[0], ["map"])
    found = cards_by_station(session)
    i = line1.index("Châtelet")
    before, after = found[line1[i - 1]][("map",)], found[line1[i + 1]][("map",)]
    chatelet = found["Châtelet"]
    assert before.created_at < chatelet[("map",)].created_at < chatelet[("lines",)].created_at
    assert chatelet[("lines",)].created_at < after.created_at


# --- AC 6-9: the window -------------------------------------------------------------------------


def test_map_card_transit(session):  # AC 6
    add(session)
    card = card_of(session, "Châtelet", ["map"])
    t = card.transit
    assert (t.angle, t.network, t.line, t.stops, t.hidden, t.from_, t.to, t.lines) == (
        "map", PARIS, None, [], None, None, None, [],
    )  # fmt: skip
    m = t.map
    assert (m.ask, m.credit, m.attribution) == ("station", CREDIT, ATTRIBUTION)
    assert m.stations[0].model_dump() == {"name": "Châtelet", "x": 0.0, "y": 0.0, "inside": True}


@pytest.mark.parametrize(("station", "r"), [("Châtelet", 1.2), ("La Défense", 2.5)])
def test_window_radius(station, r):  # AC 6, decision 5
    distances = [km_from(station, s.name) for s in paris().stations if s.name != station]
    assert transit.window_radius(distances) == r
    m = view(station)
    near = next(s for s in m.stations[1:] if s.name)
    assert km_from(station, near.name) / math.hypot(near.x, near.y) == pytest.approx(r, rel=0.01)


def test_window_radius_with_few_stations():  # AC 6: fewer than 8 others -> the farthest
    data = synthetic({n: (0.4 * i, 0.0) for i, n in enumerate("ABCDE")}, {"1": list("ABCDE")})
    m = transit.map_view(data, empty_base(), "A", "station")
    e = next(s for s in m.stations if s.x == pytest.approx(1 / 1.1, abs=0.001))
    assert e.inside and m.stations[0].name == "A"
    assert transit.window_radius([0.2]) == 1.2 and transit.window_radius([9.0]) == 2.5


def test_window_content_on_a_synthetic_network():  # AC 7
    data = synthetic(
        {
            "O": (0, 0), "N": (0, 0.5), "F": (0, 3.0),  # line 1: O - N - F (F outside)
            "W": (-3.0, 0.2), "E": (3.0, 0.2),  # line 2 crosses the square, both ends outside
            "P": (5.0, 5.0), "Q": (6.0, 5.0),  # line 3 wholly outside
            **{f"S{i}": (4.0 + i, -4.0) for i in range(6)},  # far stations: r stays at 1.2
        },
        {"1": ["O", "N", "F"], "2": ["W", "E"], "3": ["P", "Q", *(f"S{i}" for i in range(6))]},
    )  # fmt: skip
    m = transit.map_view(data, empty_base(), "O", "station")
    assert len(m.stations) == 5  # O, N, F, W, E; P, Q and S* are not there
    assert m.stations[0].name == "O" and m.stations[1].name == "N" and m.stations[1].inside
    outside = m.stations[2:]
    assert not any(s.inside for s in outside) and all(s.name is None for s in outside)
    assert all(max(abs(s.x), abs(s.y)) > 1 for s in outside)  # F, W, E
    assert sorted(e.lines for e in m.edges) == [["1"], ["1"], ["2"]]  # O-N, N-F, W-E
    crossing = next(e for e in m.edges if e.lines == ["2"])
    assert not m.stations[crossing.a].inside and not m.stations[crossing.b].inside
    assert all(e.points == [] for e in m.edges)  # no track: chords


def test_shared_pair_is_one_edge():  # AC 7: Paris 8 + 9
    m = view("Grands Boulevards")
    names = [s.name for s in m.stations]
    a, b = names.index("Richelieu–Drouot"), names.index("Grands Boulevards")
    shared = [e for e in m.edges if {e.a, e.b} == {a, b}]
    assert len(shared) == 1 and shared[0].lines == ["8", "9"]
    assert len({(e.a, e.b) for e in m.edges}) == len(m.edges)


def test_every_inside_station_is_a_dot():  # AC 7
    m = view("Châtelet")
    r = radius("Châtelet")
    inside = {s.name for s in paris().stations if max_offset("Châtelet", s.name) <= r}
    assert len(inside) > 10
    assert {(s.x, s.y) for s in m.stations if s.inside} == {at("Châtelet", n, r) for n in inside}
    assert sum(s.inside for s in m.stations) == len(inside)
    for e in m.edges:
        assert m.stations[e.a].inside or m.stations[e.b].inside or e.points


def radius(station: str) -> float:
    """The station's own window half-width, km (decision 5)."""
    return transit.window_radius(
        [km_from(station, s.name) for s in paris().stations if s.name != station]
    )


def at(origin: str, other: str, r: float) -> tuple[float, float]:
    """`other`'s window coordinates around `origin` (x east, y down), as `map_view` rounds them."""
    where = {s.name: s for s in paris().stations}
    a, b = where[origin], where[other]
    kx = 111.32 * math.cos(math.radians(a.lat))
    x, y = (b.lon - a.lon) * kx / r, -(b.lat - a.lat) * 111.32 / r
    return round(x, 3) + 0.0, round(y, 3) + 0.0


def max_offset(origin: str, other: str) -> float:
    where = {s.name: s for s in paris().stations}
    a, b = where[origin], where[other]
    kx = 111.32 * math.cos(math.radians(a.lat))
    return max(abs((b.lon - a.lon) * kx), abs((b.lat - a.lat) * 111.32))


def test_labels_are_the_station_and_its_neighbours_inside():  # AC 8
    for station in ("Châtelet", "La Défense", "Grands Boulevards", "République"):
        m = view(station)
        expected = {station} | {
            n
            for n in [
                *transit.neighbours(paris(), station),
                *transit.beyond_neighbours(paris(), station),
            ]
            if max_offset(station, n) <= radius(station)
        }
        named = {s.name for s in m.stations if s.name}
        assert named <= expected and station in named
        inside_neighbours = {
            s.name for s in m.stations if s.inside and s.name and s.name != station
        }
        assert all(s.name is None for s in m.stations if not s.inside)
        assert inside_neighbours == named - {station}
    m = view("Châtelet")
    assert {s.name for s in m.stations if s.name} >= {"Châtelet", "Pont Neuf", "Les Halles"}
    order = [line.line for line in paris().lines]
    used = {line for e in m.edges for line in e.lines}
    assert [v.line for v in m.lines] == [line for line in order if line in used]
    seven = next(v for v in m.lines if v.line == "7")
    assert seven.color.startswith("#") and seven.text_color in ("#000000", "#FFFFFF")


def named_besides_target(station: str) -> list[str]:
    return [s.name for s in view(station).stations[1:] if s.name]


def test_thin_windows_also_name_the_stations_beyond():  # AC 8: fewer than 3 neighbours named
    names = named_besides_target("Grands Boulevards")
    assert set(names) == {
        "Bonne Nouvelle",
        "Richelieu–Drouot",
        "Strasbourg–Saint-Denis",
        "Chaussée d'Antin–La Fayette",
        "Opéra",
    }
    assert "Grands Boulevards" not in names
    assert view("Grands Boulevards").stations[0].name == "Grands Boulevards"


def test_beyond_names_are_capped_and_never_the_target():  # AC 8
    data = paris()
    for station in (s.name for s in data.stations):
        names = named_besides_target(station)
        direct = [n for n in names if n in transit.neighbours(data, station)]
        assert station not in names
        assert len(names) - len(direct) <= (transit.MAP_MAX_BEYOND if len(direct) < 3 else 0)


def test_la_defense_does_not_offer_its_own_name():  # AC 8: no answer leak
    m = view("La Défense")
    names = [s.name for s in m.stations]
    assert "Esplanade de La Défense" not in names
    assert named_besides_target("La Défense") == ["Pont de Neuilly"]  # topped up from beyond


def test_no_offered_name_shares_a_word_with_the_target(windows):  # AC 8, every Paris window
    for station, m in windows:
        target = transit._words(station)
        for s in m.stations[1:]:
            assert s.name is None or not transit._words(s.name) & target, (station, s.name)


def reaches(m, e, inset: float) -> bool:
    """The edge's drawn line enters the square |x|, |y| <= inset."""
    a, b = m.stations[e.a], m.stations[e.b]
    shape = [(a.x, a.y), *zip(e.points[::2], e.points[1::2], strict=True), (b.x, b.y)]
    return any(transit._clip_segment(p, q, inset) for p, q in pairwise(shape))


def test_edges_only_in_the_fade_band_are_dropped(windows):  # AC 7
    for station, m in windows:
        for e in m.edges:
            if not m.stations[e.a].inside and not m.stations[e.b].inside:
                assert reaches(m, e, transit.MAP_EDGE_DEPTH + 0.002), (station, e.lines)  # rounding
        used = {line for e in m.edges for line in e.lines}
        assert {v.line for v in m.lines} == used, station


def test_republique_has_no_7bis():  # AC 7: 7bis only cut the top-right corner of the fade band
    m = view("République")
    assert "7bis" not in [v.line for v in m.lines]
    assert all("7bis" not in e.lines for e in m.edges)
    assert {"3", "5", "8", "9", "11"} <= {v.line for v in m.lines}


def test_chatelet_keeps_the_lines_that_reach_the_window():  # AC 7
    m = view("Châtelet")
    assert [v.line for v in m.lines] == ["1", "3", "4", "5", "7", "8", "9", "10", "11", "14"]
    assert all(
        m.stations[e.a].inside or m.stations[e.b].inside or reaches(m, e, 0.97) for e in m.edges
    )


def test_a_corner_cut_in_the_fade_band_is_dropped():  # AC 7, synthetic, r = 1.2 km
    data = synthetic(
        {
            "O": (0, 0),
            **{f"S{i}": (-0.2 - 0.1 * i, -0.3) for i in range(8)},  # 8 near stations: r = 1.2
            "A": (0.79, 1.59), "B": (1.59, 0.79),  # cuts the corner 0.008 (1 pt) inside: dropped
            "C": (0.7, 1.5), "D": (1.5, 0.7),  # cuts it 0.083 (12 pt) inside: kept
        },
        {"1": ["O", *(f"S{i}" for i in range(8))], "2": ["A", "B"], "3": ["C", "D"]},
    )  # fmt: skip
    m = transit.map_view(data, empty_base(), "O", "station")
    assert [v.line for v in m.lines] == ["1", "3"]
    assert len(m.stations) == 11  # O, S0-S7, C, D: A and B went with their edge


@pytest.mark.parametrize("station", ["Châtelet", "République"])
def test_rich_windows_name_only_neighbours(station):  # AC 8: 3+ neighbours, no extra names
    names = named_besides_target(station)
    assert len(names) >= 7
    assert set(names) <= set(transit.neighbours(paris(), station))


def test_coordinates():  # AC 9
    m = view("Châtelet")
    numbers = [v for s in m.stations for v in (s.x, s.y)] + [v for e in m.edges for v in e.points]
    assert all(round(v, 3) == v for v in numbers)
    cite = next(s for s in m.stations if s.name == "Cité")  # south of Châtelet
    assert cite.y > 0
    halles = next(s for s in m.stations if s.name == "Les Halles")  # north
    assert halles.y < 0
    names = [s.name for s in m.stations]
    pont_neuf = next(e for e in m.edges if {names[e.a], names[e.b]} == {"Châtelet", "Pont Neuf"})
    assert "7" in pont_neuf.lines and len(pont_neuf.points) >= 2


# --- AC 10: text versions -----------------------------------------------------------------------


def test_text_versions(session):  # AC 10
    add(session)
    card = card_of(session, "Châtelet", ["map"])
    # Decision 9's rule: the names the map offers, in its order.
    assert card.front == (
        "Map, lines 1 · 4 · 7 · 11 · 14: ? next to Hôtel de Ville, Pont Neuf, Cité, Les Halles, "
        "Louvre–Rivoli, Pont Marie, Pyramides"
    )
    assert card.back == "Châtelet"
    assert (
        card_of(session, "La Défense", ["map"]).front == "Map, lines 1: ? next to Pont de Neuilly"
    )
    lines = card_of(session, "Châtelet", ["lines"])
    assert (lines.front, lines.back) == ("Châtelet: which lines?", "1 · 4 · 7 · 11 · 14")


# --- AC 11-13: switching form -------------------------------------------------------------------


def review(session, card: Card, rating: Rating, when=NOW) -> None:
    deck.review_card(session, USER, card.id, rating, now=when)


def test_strips_become_map_cards(session, monkeypatch):  # AC 11
    monkeypatch.setattr(transit, "MAPPED", frozenset())
    add(session)
    found = cards_by_station(session)
    chatelet = found["Châtelet"]
    review(session, chatelet[("neighbours", "1")], Rating.easy)
    review(session, chatelet[("neighbours", "4")], Rating.again)
    review(session, chatelet[("lines",)], Rating.good)
    strip_ids = {c.id for p, c in chatelet.items() if p[0] == "neighbours"}
    session.expire_all()
    weakest = min(
        (c for p, c in cards_by_station(session)["Châtelet"].items() if p[0] == "neighbours"
         and c.last_review), key=lambda c: c.stability)  # fmt: skip
    assert weakest.id == chatelet[("neighbours", "4")].id
    kept = (weakest.id, weakest.due, weakest.stability)
    lines_before = cards_by_station(session)["Châtelet"][("lines",)]
    lines_kept = (lines_before.id, lines_before.due, lines_before.stability)
    unreviewed = cards_by_station(session)["Bastille"]
    first_line = unreviewed[("neighbours", "1")].id

    monkeypatch.setattr(transit, "MAPPED", frozenset({PARIS}))
    reply = add(session, now=NOW + timedelta(days=1))
    assert reply.cards_added == 0 and reply.notes_added == 0
    session.expire_all()
    after = cards_by_station(session)
    assert all(sum(p == ("map",) for p in cards) == 1 for cards in after.values())
    assert not any(p[0] == "neighbours" for cards in after.values() for p in cards)
    chatelet_map = after["Châtelet"][("map",)]
    assert (chatelet_map.id, chatelet_map.due, chatelet_map.stability) == kept
    assert after["Bastille"][("map",)].id == first_line
    assert after["Bastille"][("map",)].last_review is None
    lines = after["Châtelet"][("lines",)]
    assert (lines.id, lines.due, lines.stability) == lines_kept
    gone = strip_ids - {weakest.id}
    assert session.exec(select(ReviewLog).where(ReviewLog.card_id.in_(gone))).all()  # history
    assert not session.exec(select(Card).where(Card.id.in_(gone))).all()


def test_map_cards_become_strips_with_agent_data(session):  # AC 12
    add(session)
    found = cards_by_station(session)
    review(session, found["Châtelet"][("map",)], Rating.good)
    session.expire_all()
    chatelet = cards_by_station(session)["Châtelet"]
    kept = (chatelet[("map",)].id, chatelet[("map",)].due, chatelet[("map",)].stability)
    lines_id = chatelet[("lines",)].id

    reply = add(session, data=paris_data(), now=NOW + timedelta(days=1))
    assert reply.network.map is False
    session.expire_all()
    after = cards_by_station(session)
    assert not any(p == ("map",) for cards in after.values() for p in cards)
    first = after["Châtelet"][("neighbours", "1")]
    assert (first.id, first.due, first.stability) == kept
    assert after["Châtelet"][("neighbours", "4")].last_review is None
    assert after["Châtelet"][("lines",)].id == lines_id
    card = deck.get_card(session, USER, lines_id)
    assert card.transit.angle == "lines" and card.transit.map is None
    assert not next(n for n in deck.list_networks(session, USER) if n.name == PARIS).map


def deck_state(engine, user=USER) -> set:
    with Session(engine) as session:
        return {(c.id, tuple(c.prompt), c.due) for cards in cards_by_station(session, user).values()
                for c in cards.values()}  # fmt: skip


def test_sync_station_maps(engine, monkeypatch, caplog):  # AC 13
    other = add_user(engine, "other@example.com")
    agent = add_user(engine, "agent@example.com")
    monkeypatch.setattr(transit, "MAPPED", frozenset())
    with Session(engine) as session:
        add(session, lines=["1", "4"])
        add(session, lines=["1"], user=other)
        add(session, lines=["1"], data=paris_data(), user=agent)  # agent data: never mapped
    agent_before = deck_state(engine, agent)
    monkeypatch.setattr(transit, "MAPPED", frozenset({PARIS}))

    real = deck.add_network

    def failing(session, user_id, request, now=None):
        if user_id == USER:
            raise RuntimeError("boom")
        return real(session, user_id, request, now)

    monkeypatch.setattr(deck, "add_network", failing)
    with caplog.at_level(logging.WARNING, logger="la_carte_api.deck"):
        deck.sync_station_maps(engine)
    assert "network_sync_failed" in caplog.text and "boom" in caplog.text
    assert {p for _, p, _ in deck_state(engine, USER)} >= {("neighbours", "1")}  # skipped
    assert {p for _, p, _ in deck_state(engine, other)} == {("map",), ("lines",)}  # converted

    monkeypatch.setattr(deck, "add_network", real)
    deck.sync_station_maps(engine)
    assert not any(p[0] == "neighbours" for _, p, _ in deck_state(engine, USER))
    once = deck_state(engine, USER), deck_state(engine, other)
    deck.sync_station_maps(engine)  # a second start changes nothing
    assert (deck_state(engine, USER), deck_state(engine, other)) == once
    assert deck_state(engine, agent) == agent_before


def test_sync_survives_a_broken_base_map(engine, monkeypatch, caplog):  # decision 11
    monkeypatch.setattr(transit, "MAPPED", frozenset())
    with Session(engine) as session:
        add(session, lines=["1"])
    before = deck_state(engine, USER)
    monkeypatch.setattr(transit, "MAPPED", frozenset({PARIS}))

    def broken(name):
        raise ValueError("basemap.json is not valid JSON")

    monkeypatch.setattr(transit, "basemap", broken)
    with caplog.at_level(logging.WARNING, logger="la_carte_api.deck"):
        deck.sync_station_maps(engine)  # does not raise
    assert "network_sync_failed" in caplog.text and "not valid JSON" in caplog.text
    assert deck_state(engine, USER) == before


def test_sync_runs_at_start(tmp_path, monkeypatch):  # AC 13, decision 11
    url = f"sqlite:///{tmp_path / 'deck.db'}"
    settings = Settings(database_url=url, owner_email="owner@example.com", _env_file=None)
    monkeypatch.setattr(transit, "MAPPED", frozenset())
    with TestClient(create_app(settings)) as client:
        engine = client.app.state.engine
        add_user(engine, "user@example.com", USER)
        with Session(engine) as session:
            add(session, lines=["1"])
    monkeypatch.setattr(transit, "MAPPED", frozenset({PARIS}))
    with TestClient(create_app(settings)) as client:
        with Session(client.app.state.engine) as session:
            prompts = {p for cards in cards_by_station(session).values() for p in cards}
    assert prompts == {("map",), ("lines",)}


# --- AC 14: size and compression ----------------------------------------------------------------


def all_windows():
    data, base = paris(), transit.mapped_base(PARIS)
    serving = transit.station_lines(data)
    for s in data.stations:
        yield s.name, transit.map_view(data, base, s.name, "station")
        if len(serving[s.name]) >= 2:
            yield s.name, transit.map_view(data, base, s.name, "lines")


@pytest.fixture(scope="module")
def windows():
    return list(all_windows())


def test_every_window_is_at_most_12_kb(windows):  # AC 14
    assert len(windows) > 321
    largest = max(len(m.model_dump_json().encode()) for _, m in windows)
    assert largest <= 12_000


def test_responses_are_gzipped(client):  # AC 14
    client.post("/networks", json={"network": PARIS, "angles": BOTH, "lines": ["1"]})
    response = client.get("/cards/due", headers={"Accept-Encoding": "gzip"})
    assert response.status_code == 200
    assert response.headers["content-encoding"] == "gzip"
    assert response.json()[0]["transit"]["angle"] == "map"
    raw = client.get("/cards/due", headers={"Accept-Encoding": "identity"})
    assert "content-encoding" not in raw.headers
    assert gzip.compress(raw.content)  # the body itself is plain JSON


@pytest.mark.anyio
async def test_agents_get_no_map(client):  # the agent's view is unchanged
    client.post("/networks", json={"network": PARIS, "angles": BOTH, "lines": ["1"]})
    assert all(card["transit"]["map"] for card in client.get("/cards/due").json())  # REST: kept
    async with mcp_client(client.app.state.engine) as client_mcp:
        due = (await client_mcp.call_tool("due_cards", {"limit": 5})).structured_content["result"]
        assert {card["transit"]["angle"] for card in due} == {"map"}
        assert all(card["transit"]["map"] is None for card in due)
        reviewed = await client_mcp.call_tool(
            "review_card", {"card_id": due[0]["id"], "rating": "again"}
        )
        assert reviewed.structured_content["transit"]["map"] is None
        history = await client_mcp.call_tool("review_history", {})
        assert history.structured_content["result"][0]["card"]["transit"]["map"] is None
        struggling = await client_mcp.call_tool("struggling_cards", {})
        assert struggling.structured_content["result"][0]["card"]["transit"]["map"] is None


# --- AC 15: agent texts -------------------------------------------------------------------------


def flat(text: str) -> str:
    return " ".join(text.split())


@pytest.mark.anyio
async def test_agent_texts(engine):  # AC 15
    instructions = flat(INSTRUCTIONS)
    assert (
        flat(
            "Its cards are angles, not directions. `neighbours` is where the station sits: on a "
            "bundled network with map data (`list_networks`: `map: true`) one card per station, a "
            'small map of the area with its name hidden (`prompt` ["map"]); on any other network '
            "one card per line serving it, the line strip around it with its name hidden (`prompt` "
            '["neighbours", "<line>"]). A network has one form or the other, never both. '
            '`lines` (stations with 2+ lines: which lines serve it; `prompt` ["lines"]): on a '
            "`map: true` network the app asks it on the same map, station dots without the lines."
        )
        in instructions
    )
    async with mcp_client(engine) as client:
        tools = {t.name: flat(t.description or "") for t in (await client.list_tools()).tools}
        listed = tools["list_networks"]
        assert (
            "`map` (true: both angles are drawn on a map of the area, and `neighbours` is one map "
            "card per station; map data is ours and comes with the bundle; the `place` angle "
            "needs it)"
        ) in listed
        assert (
            "`stations`: how many stations, i.e. strip cards for that line when `map` is false"
            in listed
        )
        added = tools["add_network"]
        assert (
            flat(
                '"neighbours" = where each station sits: on a bundled network with `map: true`, '
                "one map card per station (a small map of the area, its name hidden; strip cards "
                "are then never made); otherwise one card per (station, line): the line strip "
                "around the "
                "station, its name hidden. Map data comes only with the bundle: `data` you pass "
                "always gives strips."
            )
            in added
        )
        assert "On a `map: true` network the app shows it on the map, without the lines." in added
        assert (
            "On a map network this also turns strip cards into map cards (and `data` turns them "
            "back), keeping each station's schedule."
        ) in added
        prompt = await client.get_prompt("learn_transit", {"network": PARIS})
        text = flat(prompt.messages[0].content.text)
    assert (
        flat(
            "- neighbours: where each station sits. If the network has `map: true`: one card per "
            'station, a small map of the area with that station hidden ("?") among its '
            "neighbours' names (about as many cards as stations on the chosen lines). Otherwise: "
            'one card per line serving each station, the line strip with that station hidden ("?") '
            "between its neighbours (as many cards as the lines' station counts added up)."
        )
        in text
    )
    assert (
        "(On a `map: true` network it is asked on the map, station dots without the lines.)" in text
    )
    assert (
        "then call `add_network` with `data`. (Networks you build from data get line strips, "
        "not maps.)" in text
    )
    assert flat(LEARN_TRANSIT.format(network=PARIS)) == text


# --- AC 16: the base map ------------------------------------------------------------------------


def test_chatelet_base_map():  # AC 16
    base = view("Châtelet").base
    assert len(base.water) >= 1 and len(base.roads) >= 1
    places = {p.name for p in base.places}
    assert {"Pompidou Centre", "Notre-Dame"} <= places
    edge = transit.MAP_BAND
    for polygon in base.water + base.parks:
        assert all(abs(v) <= edge + 1e-9 for ring in polygon for v in ring)
        assert all(len(ring) % 2 == 0 and len(ring) >= 6 for ring in polygon)
    assert all(abs(v) <= edge + 1e-9 for road in base.roads for v in road)
    assert all(max(abs(p.x), abs(p.y)) <= 1 for p in base.places)


@pytest.mark.parametrize("station", ["Louvre–Rivoli", "Palais Royal–Musée du Louvre"])
def test_word_filter(station):  # AC 16
    for ask in ("station", "lines"):
        assert "Louvre" not in {p.name for p in view(station, ask).base.places}
    near = [p for p in transit.mapped_base(PARIS).places if p[0] == "Louvre"]
    assert near  # the place exists; only the filter removes it


def test_word_filter_rule():  # decision 15
    assert transit._words("Palais Royal–Musée du Louvre") == {"royal", "louvre"}
    assert transit._words("Notre-Dame-de-Lorette") & transit._words("Notre-Dame")
    assert not transit._words("Bastille") & transit._words("Place des Vosges")
    assert transit._words("Sacré-Cœur") == {"sacre", "coeur"}


def test_no_base_string_names_a_station(windows):  # AC 16
    stations = [s.name.casefold() for s in paris().stations]
    places = {p.name for _, m in windows for p in m.base.places}
    assert places
    assert not [(p, s) for p in places for s in stations if s in p.casefold()]
    # Only places carry text: water, parks and roads are bare numbers.
    for _, m in windows[:20]:
        dumped = m.base.model_dump()
        assert all(isinstance(v, float) for layer in ("water", "parks") for poly in dumped[layer]
                   for ring in poly for v in ring)  # fmt: skip
        assert all(isinstance(v, float) for road in dumped["roads"] for v in road)


# --- AC 17: the lines map -----------------------------------------------------------------------


def test_lines_map(session):  # AC 17
    add(session)
    card = card_of(session, "Châtelet", ["lines"])
    t = card.transit
    assert (t.angle, t.map.ask) == ("map", "lines")
    own = ["1", "4", "7", "11", "14"]
    assert [v.line for v in t.lines] == own
    assert all(set(e.lines) <= set(own) for e in t.map.edges)
    assert [v.line for v in t.map.lines] == [
        line for line in own if any(line in e.lines for e in t.map.edges)
    ]
    station_map = card_of(session, "Châtelet", ["map"]).transit.map
    assert t.map.stations == station_map.stations
    assert t.map.base == station_map.base
    assert (t.map.credit, t.map.attribution) == (CREDIT, ATTRIBUTION)


# --- AC 18: the builder -------------------------------------------------------------------------


def test_committed_tracks_match_95_percent_of_pairs():  # AC 18
    raw = json.loads(transit.basemap_path(PARIS).read_text())
    pairs = {
        (line.line, frozenset(pair))
        for line in paris().lines
        for path in line.paths
        for pair in zip(path, path[1:], strict=False)
    }
    tracks = {(t["line"], frozenset((t["a"], t["b"]))) for t in raw["tracks"]}
    assert tracks <= pairs
    assert len(tracks) / len(pairs) >= 0.95
    assert raw["licence"] == "ODbL 1.0" and raw["credit"] == CREDIT
    assert raw["attribution"] == ATTRIBUTION and raw["extracted"]
    assert transit.basemap_path(PARIS).stat().st_size <= 500_000


@pytest.mark.skipif(
    not os.environ.get("LA_CARTE_OSM_EXTRACT"),
    reason="set LA_CARTE_OSM_EXTRACT to the .osm.pbf extract the base map was built from",
)
def test_builder_reproduces_the_committed_file():  # AC 18
    extract = os.environ["LA_CARTE_OSM_EXTRACT"]
    result = subprocess.run(
        ["uv", "run", "api/scripts/build_basemap.py", extract, "--check"],
        cwd=ROOT, capture_output=True, text=True, timeout=900,
    )  # fmt: skip
    assert result.returncode == 0, result.stdout + result.stderr
    assert "identical" in result.stdout
    matched = next(line for line in result.stdout.splitlines() if line.startswith("tracks:"))
    share = float(matched.rsplit("(", 1)[1].rstrip("%)")) / 100
    assert share >= 0.95


def test_only_mapped_bundles_have_a_base_map():  # decision 3
    assert transit.mapped_base(PARIS) is not None
    assert transit.mapped_base(None) is None and transit.mapped_base("Lyon metro") is None
    assert all(
        transit.basemap_path(name).exists() == (name in transit.MAPPED) for name in transit.BUNDLE
    )


# --- Shared fixtures for the clients (049b / 049c, AC 24 and 28) -------------------------------

PLACE_MAP = Path(__file__).parent / "fixtures" / "place" / "paris-network-map.json"
PLACE_NETWORK = "00000000-0000-4051-8000-000000000000"  # as test_place.FIXTURE_NETWORK
FIXTURE_CARDS = {
    "chatelet-map": ("Châtelet", ["map"]),
    "chatelet-lines": ("Châtelet", ["lines"]),
    "la-defense-map": ("La Défense", ["map"]),
    "grands-boulevards-map": ("Grands Boulevards", ["map"]),
    "republique-map": ("République", ["map"]),
    "sentier-map": ("Sentier", ["map"]),
    "anvers-map": ("Anvers", ["map"]),
}


def test_client_fixtures_are_current(session):
    """The JSON the clients' decoding and layout tests copy: real cards from this API (ids
    fixed). `LA_CARTE_UPDATE_FIXTURES=1` rewrites them."""
    add(session)
    for i, (slug, (station, prompt)) in enumerate(FIXTURE_CARDS.items()):
        card = card_of(session, station, prompt).model_dump(mode="json")
        zoom = card["transit"]["map"]["zoom"]
        assert (zoom is None) == (prompt == ["lines"])
        if zoom:  # spec 052: the shared 051 network map fixture's id and version
            assert zoom["version"] == json.loads(PLACE_MAP.read_text())["version"]
            zoom["network_id"] = PLACE_NETWORK
        card["id"] = f"00000000-0000-4049-8000-0000000000{i:02d}"
        card["note_id"] = f"00000000-0000-4049-8000-0000000001{i:02d}"
        text = json.dumps(card, ensure_ascii=False, indent=1) + "\n"
        path = FIXTURES / f"{slug}.json"
        if os.environ.get("LA_CARTE_UPDATE_FIXTURES"):
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text)
        assert path.read_text() == text, f"{path.name} is stale: LA_CARTE_UPDATE_FIXTURES=1"
        assert json.loads(text)["transit"]["map"]["stations"][0]["name"] == station
    assert card["state"] == CardState.new.value and card["type"] == NoteType.station.value
