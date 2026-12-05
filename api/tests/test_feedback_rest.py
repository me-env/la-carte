"""Spec 046a: the app sends feedback with `POST /feedback` (204) into spec 025's table."""

import pytest
from conftest import USER, USER_EMAIL, add_user, bearer, token_for
from sqlmodel import Session

from la_carte_api import deck
from la_carte_api.models import TokenScope


def _listed(client) -> list:
    with Session(client.app.state.engine) as session:
        return deck.list_feedback(session, USER)


def test_post_stores_open_trimmed_feedback_of_kind_other(client):  # 1
    response = client.post("/feedback", json={"message": "  The widget is late  "})

    assert (response.status_code, response.content) == (204, b"")
    [item] = _listed(client)
    assert (item.kind, item.message, item.status, item.user_email) == (
        "other", "The widget is late", "open", USER_EMAIL,
    )  # fmt: skip


def test_kind_is_stored_and_an_unknown_kind_is_rejected(client):  # 2
    assert client.post("/feedback", json={"message": "x", "kind": "bug"}).status_code == 204
    assert client.post("/feedback", json={"message": "y", "kind": "rant"}).status_code == 422
    assert [(item.kind, item.message) for item in _listed(client)] == [("bug", "x")]


@pytest.mark.parametrize(
    ("message", "detail"),
    [
        ("  ", "`message` is required: what went wrong, or what's missing."),
        ("x" * 2001, "`message` is at most 2000 characters."),
    ],
)
def test_blank_or_too_long_message_is_a_422_naming_message(client, message, detail):  # 3
    response = client.post("/feedback", json={"message": message})

    assert (response.status_code, response.json()) == (422, {"detail": detail})
    assert _listed(client) == []


def test_needs_a_deck_token(client):  # 4
    engine = client.app.state.engine
    stats = token_for(engine, add_user(engine, "widget@example.com"), TokenScope.stats)
    body = {"message": "x"}

    assert client.post("/feedback", json=body, headers={"Authorization": ""}).status_code == 401
    assert client.post("/feedback", json=body, headers=bearer(stats)).status_code == 403
    assert _listed(client) == []


def test_no_rest_listing(client):  # 5
    assert client.get("/feedback").status_code in (404, 405)
