"""Spec 052a: a map card says where its window sits on the network's map (`transit.map.zoom`)."""

from datetime import UTC, datetime

import pytest
from conftest import USER
from sqlmodel import select

from la_carte_api import deck, transit
from la_carte_api.models import Card, NetworkImport, Note, TransitNetwork

NOW = datetime(2026, 12, 15, 9, 0, tzinfo=UTC)
PARIS = "Paris metro"


def add(session, angles=("neighbours", "lines")):
    request = NetworkImport(network=PARIS, angles=list(angles), lines=None, data=None)
    deck.add_network(session, USER, request, now=NOW)


def card(session, station: str, prompt: list[str]):
    rows = session.exec(
        select(Card, Note).join(Note, Note.id == Card.note_id).where(Note.user_id == USER)
    )
    found = next(c for c, n in rows if n.fields["name"] == station and c.prompt == prompt)
    return deck.get_card(session, USER, found.id)


def network_id(session):
    return session.exec(select(TransitNetwork).where(TransitNetwork.name == PARIS)).one().id


@pytest.mark.parametrize(("station", "r"), [("Châtelet", 1.2), ("La Défense", 2.5)])
def test_map_card_zoom(session, station, r):  # AC 1
    add(session)
    zoom = card(session, station, ["map"]).transit.map.zoom
    whole = transit.network_map(PARIS)
    assert (zoom.network_id, zoom.version) == (network_id(session), whole.version)
    assert zoom.half_width * whole.km_per_unit == pytest.approx(r, rel=0.01)
    assert zoom.half_width == round(zoom.half_width, 4)


def test_hidden_places(session):  # AC 2, as 051 decision 10
    add(session)
    assert "Louvre" in card(session, "Louvre–Rivoli", ["map"]).transit.map.zoom.hidden_places
    assert "Louvre" not in card(session, "Châtelet", ["map"]).transit.map.zoom.hidden_places


def test_hidden_places_match_the_place_card(session):  # AC 2: one rule for both
    add(session, angles=("neighbours", "place"))
    for station in ("Louvre–Rivoli", "Châtelet", "Concorde"):
        zoom = card(session, station, ["map"]).transit.map.zoom
        place = card(session, station, ["place"]).transit.place
        assert (zoom.network_id, zoom.version, zoom.hidden_places) == (
            place.network_id, place.version, place.hidden_places,
        )  # fmt: skip


def test_lines_card_has_no_zoom(session):  # AC 3
    add(session)
    lines = card(session, "Châtelet", ["lines"]).transit.map
    assert lines.ask == "lines" and lines.zoom is None
    assert lines.model_dump(exclude={"zoom"}) == transit.map_view(
        transit.bundle()[PARIS], transit.mapped_base(PARIS), "Châtelet", "lines"
    ).model_dump(exclude={"zoom"})


def test_window_is_unchanged(session):  # AC 3: the 049 window payload is the fallback
    add(session)
    window = card(session, "Châtelet", ["map"]).transit.map
    alone = transit.map_view(
        transit.bundle()[PARIS], transit.mapped_base(PARIS), "Châtelet", "station"
    )
    assert alone.zoom is None
    assert window.model_dump(exclude={"zoom"}) == alone.model_dump(exclude={"zoom"})


def test_place_card_carries_no_map(session):  # AC 3: place cards unchanged
    add(session, angles=("place",))
    assert card(session, "Châtelet", ["place"]).transit.map is None


def test_map_card_json(client):  # AC 1, 3: contract
    reply = client.post("/networks", json={"network": PARIS, "angles": ["neighbours", "lines"]})
    real_id = reply.json()["network"]["id"]
    cards = client.get("/cards", params={"query": "Châtelet"}).json()
    by_prompt = {tuple(c["prompt"]): c for c in cards if c["fields"]["name"] == "Châtelet"}
    zoom = by_prompt[("map",)]["transit"]["map"]["zoom"]
    assert set(zoom) == {"network_id", "version", "half_width", "hidden_places"}
    assert zoom["network_id"] == real_id
    assert by_prompt[("lines",)]["transit"]["map"]["zoom"] is None
    whole = client.get(f"/networks/{real_id}/map")  # a deck with map cards, no place card
    assert whole.status_code == 200 and whole.json()["version"] == zoom["version"]
