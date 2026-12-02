"""Spec 037a: study latency. `Server-Timing` on every response, the per-request log line,
`review_rated.duration_ms`, and `study_latency` activity events forwarded to PostHog (API AC 1-5
and 13 in comments). Every app gets `conftest.RecordingClient` and an in-memory log exporter: no
test reaches PostHog. `phc_test` is the only key used."""

import json
import logging
import re
from datetime import UTC, datetime
from uuid import uuid4

import pytest
from conftest import USER, bearer
from sqlmodel import select
from test_analytics import (  # noqa: F401 (`log_exporter` is a fixture)
    _card_of,
    _events,
    _exported,
    _mcp,
    _on,
    _user_id,
    log_exporter,
)
from test_oauth import MCP_HEADERS, _app, _ios_tokens

from la_carte_api import analytics, deck
from la_carte_api.models import ActivityEvent, ActivityEventIn

TIMING = re.compile(r"^app;dur=\d+(\.\d)?$")
LATENCY = {"outcome": "next_card", "total_ms": 412, "request_ms": 380, "review_ms": 380,
           "refill_ms": None, "server_ms": 18, "render_ms": 32}  # fmt: skip
AT = "2026-12-02T09:14:03.120+01:00"


def _latency(data: dict | None = None, **changes) -> dict:
    """A `study_latency` activity event as the app sends it (spec 037 contract), its `data`
    updated with `data`, then the event with `changes`."""
    return {
        "id": str(uuid4()),
        "kind": "study_latency",
        "at": AT,
        "tz": "Europe/Paris",
        "session": str(uuid4()),
        "app_version": "1.0.4",
        "build": "57",
        "os": "iOS 26.1",
        "card_id": None,
        "data": LATENCY | (data or {}),
    } | changes


def _http_records(caplog) -> list[logging.LogRecord]:
    return [record for record in caplog.records if record.name == "la_carte_api.http"]


# --- AC 1: Server-Timing on every response -----------------------------------------------------


def test_every_response_carries_server_timing():  # AC 1
    with _app() as client:
        token = _ios_tokens(client)["access_token"]
        mcp = {"jsonrpc": "2.0", "id": 1, "method": "tools/list", "params": {}}
        responses = {
            "health": client.get("/health"),
            "due": client.get("/cards/due", headers=bearer(token)),
            "404": client.get("/no/such/page"),
            "401": client.get("/cards/due"),
            "mcp": client.post("/mcp", json=mcp, headers=MCP_HEADERS | bearer(token)),
            "mcp 401": client.post("/mcp", json=mcp, headers=MCP_HEADERS),
        }
    statuses = {name: response.status_code for name, response in responses.items()}
    assert statuses == {"health": 200, "due": 200, "404": 404, "401": 401, "mcp": 200,
                        "mcp 401": 401}  # fmt: skip
    for name, response in responses.items():
        assert TIMING.match(response.headers["server-timing"]), name


# --- AC 2: one log line per request ------------------------------------------------------------


def test_one_log_line_per_request_with_route_templates(caplog):  # AC 2
    with _app() as client, caplog.at_level(logging.INFO, "la_carte_api.http"):
        token = _ios_tokens(client)["access_token"]
        card = _card_of(client, token)
        caplog.clear()
        client.get("/cards/due", headers=bearer(token))
        due = _http_records(caplog)
        caplog.clear()
        client.post(f"/cards/{card}/review", json={"rating": "good"}, headers=bearer(token))
        review = _http_records(caplog)
        caplog.clear()
        client.get("/health")
        health = _http_records(caplog)
        caplog.clear()
        client.get(f"/no/such/{card}")
        _mcp(client, token, "find_notes", {})
        other = _http_records(caplog)
    assert len(due) == 1 and due[0].levelno == logging.INFO
    assert re.fullmatch(r"GET /cards/due 200 \d+\.\dms", due[0].getMessage())
    attributes = vars(due[0])
    assert attributes["http.method"] == "GET"
    assert attributes["http.route"] == "/cards/due"
    assert attributes["http.status_code"] == 200
    assert isinstance(attributes["duration_ms"], float) and attributes["duration_ms"] >= 0
    assert len(review) == 1 and vars(review[0])["http.route"] == "/cards/{card_id}/review"
    assert review[0].getMessage().startswith("POST /cards/{card_id}/review 200 ")
    assert card not in json.dumps(vars(review[0]), default=str)
    assert health == []
    assert [vars(r)["http.route"] for r in other] == ["unmatched", "/mcp"]
    assert card not in other[0].getMessage()


def test_oauth_and_sign_in_routes_log_their_templates(caplog):  # AC 2 (QA 037 bug 1)
    """Plain Starlette routes (`oauth.py`) and mounts don't set `scope["route"]`: still templated.
    `unmatched` stays for a 404 that matches no route."""
    with _app() as client, caplog.at_level(logging.INFO, "la_carte_api.http"):
        client.get("/.well-known/oauth-authorization-server")
        client.get("/.well-known/oauth-protected-resource/mcp")
        client.get("/authorize", params={"client_id": "nobody"})
        client.post("/token", data={"grant_type": "authorization_code", "code": "x?y"})
        client.get("/site/media/no-such-file.png")
        client.get("/no/such/page?q=secret")
        logged = [(r.getMessage().split()[:3]) for r in _http_records(caplog)]
        caplog.clear()
        _ios_tokens(client)  # the whole fake sign-in: /authorize, /oauth/fake/authorize, ...
        sign_in = {vars(r)["http.route"] for r in _http_records(caplog)}
    assert logged == [
        ["GET", "/.well-known/oauth-authorization-server", "200"],
        ["GET", "/.well-known/oauth-protected-resource/mcp", "200"],
        ["GET", "/authorize", "400"],
        ["POST", "/token", "401"],
        ["GET", "/site/media", "404"],
        ["GET", "unmatched", "404"],
    ]
    assert {"/authorize", "/oauth/fake/authorize", "/oauth/callback", "/token"} <= sign_in
    assert "unmatched" not in sign_in


def test_the_access_log_is_not_exported(log_exporter, caplog):  # noqa: F811  QA 037 observation
    """`uvicorn.access` lines hold raw paths (card ids): stdout only. `la_carte_api.http` carries
    the same request as a route template to PostHog Logs."""
    card = str(uuid4())
    with _on() as client, caplog.at_level(logging.INFO, "uvicorn.access"):
        access = logging.getLogger("uvicorn.access")
        access.info('%s - "%s %s HTTP/%s" %d', "127.0.0.1:5", "POST", f"/cards/{card}/review",
                    "1.1", 200)  # fmt: skip
        client.get("/cards/due")
        exported = "\n".join(_exported(client, log_exporter))
    assert any(card in r.getMessage() for r in caplog.records if r.name == "uvicorn.access")
    assert not any(isinstance(h, analytics.ScrubbedHandler) for h in access.handlers)
    assert card not in exported and "127.0.0.1" not in exported
    assert "GET /cards/due 401 " in exported


def test_the_log_line_reaches_posthog_logs(log_exporter):  # noqa: F811  AC 2 (key set)
    with _on() as client:
        client.get("/cards/due", headers=bearer(_ios_tokens(client)["access_token"]))
        records = [json.loads(line) for line in _exported(client, log_exporter)]
    line = next(r for r in records if r["body"].startswith("GET /cards/due 200 "))
    assert line["attributes"]["http.route"] == "/cards/due"
    assert line["attributes"]["http.method"] == "GET"
    assert line["attributes"]["http.status_code"] == 200
    assert isinstance(line["attributes"]["duration_ms"], float)


# --- AC 3: review_rated.duration_ms ------------------------------------------------------------


def test_review_rated_has_an_integer_duration():  # AC 3
    with _on() as client:
        token = _ios_tokens(client)["access_token"]
        card = _card_of(client, token)
        client.post(f"/cards/{card}/review", json={"rating": "good"}, headers=bearer(token))
        _mcp(client, token, "review_card", {"card_id": card, "rating": "again"})
        rated = [event["properties"] for event in _events(client, "review_rated")]
    assert [p["source"] for p in rated] == ["ios", "mcp"]
    for properties in rated:
        assert type(properties["duration_ms"]) is int and properties["duration_ms"] >= 0


# --- AC 4, 5: study_latency to PostHog ---------------------------------------------------------


def test_a_study_latency_event_is_forwarded_anonymized():  # AC 4
    with _on() as client:
        token = _ios_tokens(client)["access_token"]
        user = _user_id(client, "a@example.com")
        event = _latency()
        reply = client.post("/activity", json={"events": [event]}, headers=bearer(token))
        sent = _events(client, "study_latency")
        expected_id = client.app.state.analytics.anonymous_id(user)
    assert reply.json() == {"stored": 1, "duplicates": 0, "rejected": 0}
    assert len(sent) == 1
    [capture] = sent
    assert capture["distinct_id"] == expected_id
    assert capture["timestamp"] == datetime(2026, 12, 2, 8, 14, 3, 120000, tzinfo=UTC)
    assert capture["options"] == {"process_person_profile": False}
    assert capture["properties"] == LATENCY | {
        "refill": False,
        "app_version": "1.0.4",
        "build": "57",
        "os": "iOS 26.1",
        "source": "ios",
        "app": "la-carte",
        "$process_person_profile": False,
    }
    text = json.dumps(capture, default=str)
    for private in (event["id"], event["session"], "Europe/Paris", str(user)):
        assert private not in text


def test_refill_is_true_when_refill_ms_is_set():  # AC 4
    with _on() as client:
        token = _ios_tokens(client)["access_token"]
        caught_up = _latency({"outcome": "caught_up", "total_ms": 480, "request_ms": 450,
                              "review_ms": 300, "refill_ms": 150, "server_ms": None,
                              "render_ms": 30})  # fmt: skip
        client.post("/activity", json={"events": [caught_up]}, headers=bearer(token))
        [properties] = [event["properties"] for event in _events(client, "study_latency")]
    assert properties["refill"] is True
    assert properties["refill_ms"] == 150 and properties["server_ms"] is None
    assert properties["outcome"] == "caught_up"


def test_only_newly_stored_valid_study_latency_is_forwarded():  # AC 5
    invalid = [
        _latency({"total_ms": -1}),
        _latency({"total_ms": 60001}),
        _latency({"extra": 1}),
        _latency({"outcome": "x"}),
    ]
    rated = _latency(kind="rated", card_id=str(uuid4())) | {"data": {"rating": "good"}}
    other = _latency(kind="app_open", data=LATENCY)  # timing-shaped data under another kind
    with _on() as client:
        token = _ios_tokens(client)["access_token"]
        batch = {"events": [_latency()]}
        client.post("/activity", json=batch, headers=bearer(token))
        again = client.post("/activity", json=batch, headers=bearer(token))
        assert len(_events(client, "study_latency")) == 1  # the first post only
        rest = client.post("/activity", json={"events": [*invalid, rated, other]},
                           headers=bearer(token))  # fmt: skip
        sent = [event["event"] for event in _events(client)]
    assert again.json() == {"stored": 0, "duplicates": 1, "rejected": 0}
    assert rest.json() == {"stored": 6, "duplicates": 0, "rejected": 0}  # stored as sent (029)
    assert sent.count("study_latency") == 1
    assert not {"rated", "app_open"} & set(sent)


def test_without_a_key_nothing_is_forwarded_and_the_event_is_stored():  # AC 5
    with _app() as client:
        token = _ios_tokens(client)["access_token"]
        event = _latency()
        reply = client.post("/activity", json={"events": [event]}, headers=bearer(token))
        assert client.app.state.analytics.client is None
        listed = client.get("/activity", params={"kind": "study_latency"}, headers=bearer(token))
    assert reply.json()["stored"] == 1
    assert [e["data"] for e in listed.json()] == [LATENCY]


def test_store_activity_returns_only_new_events(session):  # AC 5 (deck)
    event = _latency()
    counts, stored = deck.store_activity(session, USER, [event, event])
    assert (counts.stored, counts.duplicates) == (1, 1)
    assert [e.id for e in stored] == [ActivityEventIn.model_validate(event).id]
    counts, stored = deck.store_activity(session, USER, [event, _latency(kind="rated")])
    assert (counts.stored, counts.duplicates, len(stored)) == (1, 1, 1)
    assert stored[0].kind == "rated"
    assert len(session.exec(select(ActivityEvent)).all()) == 2


@pytest.mark.parametrize(
    ("change", "forwarded"),
    [({}, True), ({"refill_ms": 0, "server_ms": 0}, True), ({"total_ms": 60000}, True),
     ({"total_ms": True}, False), ({"total_ms": "412"}, False), ({"total_ms": 412.5}, False),
     ({"render_ms": None}, False)],
)  # fmt: skip
def test_study_latency_data_is_strict(change, forwarded):  # AC 5 (StudyLatencyData)
    event = ActivityEventIn.model_validate(_latency(change))
    assert (analytics.study_latency(event) is not None) is forwarded


def test_study_latency_without_timings_is_not_forwarded():  # AC 5 (StudyLatencyData)
    missing = ActivityEventIn.model_validate(_latency() | {"data": {"outcome": "next_card"}})
    assert analytics.study_latency(missing) is None


# --- AC 13: the privacy page -------------------------------------------------------------------


def test_privacy_page_mentions_study_latency():  # AC 13
    with _app() as client:
        privacy = " ".join(client.get("/privacy").text.split())
    for sentence in (
        "errors, and how long the app took to show the next card after a rating)",
        "how fast the web app loads and how long the iPhone app takes to show the next card "
        "(with the app and iOS version)",
        "and how long the server took to answer",
    ):
        assert sentence in privacy, sentence
