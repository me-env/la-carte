"""Spec 036a: PostHog usage events, MCP tool usage, site page views and log export (AC 1-12 in
comments). Every app here gets `conftest.RecordingClient` and an in-memory log exporter
(`no_posthog`): no test reaches PostHog. `phc_test` is the only key used."""

import hashlib
import json
import logging
import socket
from datetime import UTC, datetime, timedelta
from uuid import UUID, uuid4

import pytest
from conftest import RecordingClient, bearer, token_for
from fastapi.testclient import TestClient
from opentelemetry.sdk._logs.export import InMemoryLogRecordExporter
from sqlmodel import Session, select
from test_oauth import MCP_HEADERS, PUBLIC, _app, _ios_tokens, _tokens
from test_web_session import _signed_in
from test_webapp import CSP

from la_carte_api import analytics
from la_carte_api.analytics import Analytics, Event, ScrubbedHandler, make_client, make_log_exporter
from la_carte_api.app import create_app
from la_carte_api.config import Settings
from la_carte_api.models import User

KEY = "phc_test"
SENTINEL = "ZEBRA-7-SENTINEL"
SENTINEL_EMAIL = "sentinel-user@example.com"


def _on(**settings) -> TestClient:
    """The app with analytics on (the fake recording client)."""
    return _app(posthog_key=KEY, **settings)


def _events(client: TestClient, name: str | None = None) -> list[dict]:
    recorder = client.app.state.analytics.client
    assert isinstance(recorder, RecordingClient)
    return recorder.events if name is None else recorder.named(name)


def _mcp(client, token: str, tool: str, arguments: dict, user_agent: str | None = None):
    body = {"jsonrpc": "2.0", "id": 1, "method": "tools/call",
            "params": {"name": tool, "arguments": arguments}}  # fmt: skip
    headers = MCP_HEADERS | bearer(token) | ({"User-Agent": user_agent} if user_agent else {})
    response = client.post("/mcp", json=body, headers=headers)
    assert response.status_code == 200, response.text
    return response


def _user_id(client, email: str) -> UUID:
    with Session(client.app.state.engine) as session:
        return session.exec(select(User).where(User.email == email)).one().id


def _signed_in_email(client, email: str = "a@example.com") -> str:
    """Signs `email` in (web flow) so the account exists → the email."""
    _signed_in(client, email)
    return email


def _basic(front: str, back: str = "back") -> dict:
    return {"type": "basic", "fields": {"front": front, "back": back}}


def _card_of(client, token: str, front: str = "hello") -> str:
    response = client.post("/notes", json=_basic(front), headers=bearer(token))
    assert response.status_code == 201, response.text
    return response.json()["cards"][0]["id"]


# --- AC 1: no key, nothing at all --------------------------------------------------------------


@pytest.fixture
def no_network(monkeypatch):
    """Any attempt to build a PostHog client or exporter, or to reach a PostHog host, fails."""
    attempts: list[str] = []

    def refuse(*_args, **_kwargs):
        raise AssertionError("PostHog must not be set up without a key")

    monkeypatch.setattr(analytics, "make_client", refuse)
    monkeypatch.setattr(analytics, "make_log_exporter", refuse)
    import posthog

    monkeypatch.setattr(posthog.Posthog, "__init__", refuse)
    connect, create, resolve = socket.socket.connect, socket.create_connection, socket.getaddrinfo

    def guarded(original):
        def call(*args, **kwargs):
            if "posthog" in repr(args).lower():
                attempts.append(repr(args))
                raise AssertionError("network call to PostHog")
            return original(*args, **kwargs)

        return call

    monkeypatch.setattr(socket.socket, "connect", guarded(connect))
    monkeypatch.setattr(socket, "create_connection", guarded(create))
    monkeypatch.setattr(socket, "getaddrinfo", guarded(resolve))
    return attempts


def test_no_key_no_client_no_exporter_no_request(no_network):  # AC 1
    with _app() as client:
        assert client.app.state.analytics.client is None
        assert client.app.state.log_export is None
        for name in analytics.LOGGERS:
            assert not any(isinstance(h, ScrubbedHandler) for h in logging.getLogger(name).handlers)
        assert client.get("/analytics/config").json() == {"posthog": None}
        web = _signed_in(client)  # sign-in (web flow)
        card = _card_of(client, web)  # notes added
        review = client.post(f"/cards/{card}/review", json={"rating": "good"}, headers=bearer(web))
        assert review.status_code == 200
        agent = _tokens(client, email="b@example.com")["access_token"]
        _mcp(client, agent, "add_notes", {"notes": [_basic("x")]})
        _mcp(client, agent, "find_notes", {})
        for path in ("/", "/privacy", "/connect/claude"):
            assert client.get(path).status_code == 200
        ios = _ios_tokens(client, "c@example.com")["access_token"]
        assert client.delete("/me", headers=bearer(ios)).status_code == 204
    assert no_network == []


# --- AC 2: GET /analytics/config ---------------------------------------------------------------


def test_config_with_a_key_is_public_and_cached():  # AC 2
    with _on() as client:
        response = client.get("/analytics/config")
    assert response.status_code == 200
    assert response.json() == {"posthog": {"key": KEY, "host": "https://eu.i.posthog.com"}}
    assert response.headers["cache-control"] == "public, max-age=300"


def test_the_host_can_be_overridden(monkeypatch):  # AC 2
    monkeypatch.setenv("LA_CARTE_POSTHOG_KEY", KEY)
    monkeypatch.setenv("LA_CARTE_POSTHOG_HOST", "https://us.i.posthog.com/")
    settings = Settings(database_url="sqlite://", _env_file=None)
    with TestClient(create_app(settings)) as client:
        config = client.get("/analytics/config").json()
    assert config == {"posthog": {"key": KEY, "host": "https://us.i.posthog.com"}}


def test_an_empty_key_is_unset():  # AC 1 (Docker Compose passes "")
    assert Settings(posthog_key=" ", posthog_host="", _env_file=None).posthog_key is None
    with _app(posthog_key="") as client:
        assert client.app.state.analytics.client is None


def test_the_real_client_and_exporter_target_the_host():  # decision 2, 10
    settings = Settings(posthog_key=KEY, _env_file=None)
    client = make_client(settings)
    try:
        assert (client.api_key, client.host) == (KEY, "https://eu.i.posthog.com")
    finally:
        client.shutdown()
    exporter = make_log_exporter(settings)
    assert exporter._endpoint == "https://eu.i.posthog.com/i/v1/logs"
    exporter.shutdown()


# --- AC 3, 4: ratings and added notes ----------------------------------------------------------


def test_review_rated_by_source():  # AC 3
    with _on() as client:
        ios = _ios_tokens(client)["access_token"]
        pat = token_for(client.app.state.engine, _user_id(client, "a@example.com"))
        card = _card_of(client, ios)
        client.post(f"/cards/{card}/review", json={"rating": "good", "confidence": 0.5},
                    headers=bearer(ios))  # fmt: skip
        _mcp(client, pat, "review_card", {"card_id": card, "rating": "again"})
        client.post(f"/cards/{card}/review", json={"rating": "easy"}, headers=bearer(pat))
        rated = [event["properties"] for event in _events(client, "review_rated")]
    keys = ("rating", "source", "has_confidence")
    assert [tuple(p[k] for k in keys) for p in rated] == [
        ("good", "ios", True), ("again", "mcp", False), ("easy", "token", False),
    ]  # fmt: skip


def test_notes_added_counts_never_content():  # AC 4
    with _on() as client:
        pat = token_for(client.app.state.engine, _user_id(client, _signed_in_email(client)))
        _card_of(client, pat, "one")
        _mcp(client, pat, "add_notes", {"notes": [_basic("one"), _basic("two")]})
        added = [event["properties"] for event in _events(client, "notes_added")]
    common = {"app": "la-carte", "$process_person_profile": False, "types": ["basic"]}
    assert added == [
        common | {"count": 1, "cards": 2, "skipped": 0, "source": "token"},  # REST POST /notes
        common | {"count": 1, "cards": 2, "skipped": 1, "source": "mcp"},  # one duplicate
    ]


# --- AC 5: sign-ins and account deletion -------------------------------------------------------


def test_signed_in_and_account_deleted():  # AC 5
    with _on() as client:
        _signed_in(client)
        _signed_in(client)
        ios = _ios_tokens(client)["access_token"]
        assert client.delete("/me", headers=bearer(ios)).status_code == 204
        signed = [event["properties"] for event in _events(client, "signed_in")]
        deleted = _events(client, "account_deleted")
    picked = [(p["provider"], p["client"], p["new_account"]) for p in signed]
    assert picked == [("fake", "web", True), ("fake", "web", False), ("fake", "ios", False)]
    assert [event["properties"]["provider"] for event in deleted] == ["fake"]
    assert deleted[0]["distinct_id"] == _events(client, "signed_in")[0]["distinct_id"]


# --- AC 6: anonymized ids ----------------------------------------------------------------------


def test_daily_salted_ids():  # AC 6
    now = [datetime(2026, 12, 1, 9, tzinfo=UTC)]
    recorder = RecordingClient()
    usage = Analytics(recorder, clock=lambda: now[0])
    ann, bob = uuid4(), uuid4()
    usage.capture(Event("x", {}), ann)
    now[0] += timedelta(hours=14)  # 23:00, same UTC day
    usage.capture(Event("x", {}), ann)
    usage.capture(Event("x", {}), bob)
    now[0] += timedelta(hours=2)  # the next UTC day: a new salt
    usage.capture(Event("x", {}), ann)
    usage.capture(Event("$pageview", {}))
    usage.capture(Event("$pageview", {}))
    first, same_day, other_user, next_day, view_1, view_2 = (
        event["distinct_id"] for event in recorder.events
    )
    assert first == same_day and len(first) == 32
    assert other_user != first and next_day != first
    for user in (ann, bob):
        for id_ in (first, other_user, next_day):
            assert str(user) not in id_ and user.hex not in id_
            assert id_ not in hashlib.sha256(str(user).encode()).hexdigest()
            assert hashlib.sha256(str(user).encode()).hexdigest()[:32] != id_
    assert view_1 != view_2 and UUID(view_1) and UUID(view_2)
    for event in recorder.events:
        assert event["options"] == {"process_person_profile": False}
        assert event["properties"]["$process_person_profile"] is False
        assert event["properties"]["app"] == "la-carte"


def test_capture_never_raises(caplog):  # decision 5
    class Broken:
        def capture(self, *_, **__):
            raise RuntimeError(SENTINEL)

    with caplog.at_level(logging.WARNING, "la_carte_api"):
        Analytics(Broken()).capture(Event("x", {}), uuid4())
    assert "RuntimeError" in caplog.text and SENTINEL not in caplog.text


# --- AC 7: no card text anywhere ---------------------------------------------------------------


@pytest.fixture
def log_exporter(monkeypatch) -> InMemoryLogRecordExporter:
    """The in-memory exporter the next app passes to `export_logs`."""
    exporter = InMemoryLogRecordExporter()
    monkeypatch.setattr(analytics, "make_log_exporter", lambda settings: exporter)
    return exporter


def _exported(client, exporter: InMemoryLogRecordExporter) -> list[str]:
    client.app.state.log_export.provider.force_flush()
    return [record.to_json(indent=None) for record in exporter.get_finished_logs()]


def test_no_card_text_email_token_or_query_leaves(log_exporter):  # AC 7
    with _on(fake_email=SENTINEL_EMAIL) as client:
        web = _signed_in(client, SENTINEL_EMAIL)
        agent = _tokens(client, email=SENTINEL_EMAIL)
        tokens = [web, agent["access_token"], agent["refresh_token"]]
        pat = client.post("/me/tokens", json={"name": "t"}, headers=bearer(web)).json()["token"]
        tokens.append(pat)
        card = _card_of(client, pat, SENTINEL)
        person = {"type": "person", "directions": [{"prompt": ["name"]}], "fields": {
            "name": f"{SENTINEL} Person", "description": SENTINEL,
            "photo": f"https://example.com/{SENTINEL}.jpg",
        }}  # fmt: skip
        _mcp(client, agent["access_token"], "add_notes", {"notes": [person]})
        client.get("/notes", params={"query": SENTINEL}, headers=bearer(pat))
        _mcp(client, pat, "find_notes", {"query": SENTINEL})
        client.post(f"/cards/{card}/report", json={"reason": "other", "comment": SENTINEL},
                    headers=bearer(pat))  # fmt: skip
        _mcp(client, pat, "send_feedback", {"message": SENTINEL})
        failed = _mcp(client, pat, "add_notes", {"notes": [{"type": SENTINEL, "fields": {}}]})
        assert SENTINEL in failed.text  # the caller still sees its own error
        _mcp(client, pat, "update_note", {"note_id": str(uuid4()), "fields": {SENTINEL: 1}})
        client.post(f"/cards/{card}/review", json={"rating": "good"}, headers=bearer(pat))
        client.get(f"/?q={SENTINEL}", headers={"Referer": f"https://x.example/{SENTINEL}?a=b"})
        try:
            raise ValueError(f"card {SENTINEL} {SENTINEL_EMAIL}")
        except ValueError:
            logging.getLogger("la_carte_api.test").exception("something failed")
        access = logging.getLogger("uvicorn.access")
        access.info('%s - "%s %s HTTP/%s" %d', "127.0.0.1:5", "GET", f"/notes?query={SENTINEL}",
                    "1.1", 200)  # fmt: skip
        events = json.dumps(_events(client), default=str)
        logs = _exported(client, log_exporter)
        assert client.delete("/me", headers=bearer(_ios_tokens(client, SENTINEL_EMAIL)[
            "access_token"])).status_code == 204  # fmt: skip
    assert len(logs) >= 2 and any("something failed" in line for line in logs)
    assert any("/notes" in line for line in logs)
    for text in (events, json.dumps(json.dumps(_events(client), default=str)), *logs):
        assert SENTINEL.casefold() not in text.casefold()
        assert SENTINEL_EMAIL not in text
        for token in tokens:
            assert token not in text
    for event in _events(client):
        assert "?" not in json.dumps(event["properties"])
    for line in logs:
        assert "?" not in line
        assert "127.0.0.1" not in line  # an access record's client address is "-"


# --- AC 8: $mcp_tool_call ----------------------------------------------------------------------


def test_mcp_tool_call_events():  # AC 8
    note_id = str(uuid4())
    with _on() as client:
        agent = _tokens(client)["access_token"]  # an OAuth client registered as "Claude"
        pat = token_for(client.app.state.engine, _user_id(client, "a@example.com"))
        _mcp(client, agent, "find_notes", {}, "claude-code/2.1.3 (darwin; arm64)")
        _mcp(client, pat, "find_notes", {})
        _mcp(client, pat, "add_notes", {"notes": [{"type": "basic"}]})
        _mcp(client, pat, "update_note", {"note_id": note_id, "fields": {"front": "x"}})
        _mcp(client, pat, "no_such_tool", {})
        calls = [event["properties"] for event in _events(client, "$mcp_tool_call")]
    oauth, personal, invalid, missing, unknown = calls
    assert oauth["$mcp_tool_name"] == "find_notes" and oauth["$mcp_duration_ms"] >= 0
    assert oauth["$mcp_is_error"] is False
    assert (oauth["$mcp_client_name"], oauth["$mcp_user_agent"], oauth["auth"]) == (
        "Claude", "claude-code/2.1.3", "oauth",
    )  # fmt: skip
    assert (personal["$mcp_client_name"], personal["auth"]) == ("personal token", "token")
    assert invalid["$mcp_is_error"] is True
    assert invalid["$mcp_error_type"] == "ValidationError"
    assert "notes.*.fields: missing" in invalid["$mcp_error_fields"]
    assert missing["$mcp_error_type"] == "NotFound" and "$mcp_error_fields" not in missing
    assert unknown["$mcp_error_type"] == "UnknownTool"
    assert unknown["$mcp_tool_name"] == "unknown"  # never the caller's raw text
    for call in calls:
        assert "$mcp_parameters" not in call and "$mcp_response" not in call


def test_a_dict_key_is_never_an_error_field():  # AC 7, 8: `fields` keys are the caller's data
    with _on() as client:
        pat = _tokens(client)["access_token"]
        _mcp(client, pat, "update_note", {"note_id": str(uuid4()), "fields": {"secret": 3}})
        (call,) = _events(client, "$mcp_tool_call")
    assert call["properties"]["$mcp_error_fields"] == ["fields.*: string_type"]


def test_mcp_replies_are_unchanged_by_counting():  # AC 8
    note_id = str(uuid4())
    calls = [
        ("find_notes", {}),
        ("add_notes", {"notes": [{"type": "basic"}]}),
        ("update_note", {"note_id": note_id, "fields": {"front": "x"}}),
        ("no_such_tool", {}),
    ]

    def replies(client) -> list[bytes]:
        pat = token_for(client.app.state.engine, _user_id(client, "a@example.com"))
        return [_mcp(client, pat, tool, args).content for tool, args in calls]

    with _app() as off, _on() as on:
        _signed_in(off)
        _signed_in(on)
        assert replies(off) == replies(on)
        assert len(_events(on, "$mcp_tool_call")) == len(calls)


# --- AC 9: site page views ---------------------------------------------------------------------


PAGES = ["/", "/privacy", "/support", "/connect", "/connect/claude"]


def test_site_page_views():  # AC 9
    with _on() as client, _app() as off:
        for path in PAGES:
            page = client.get(path).text
            assert page == off.get(path).text  # HTML unchanged
            if not path.startswith("/connect"):
                assert "<script" not in page
        views = _events(client, "$pageview")
        assert [view["properties"]["$pathname"] for view in views] == PAGES
        assert views[0]["properties"] == {
            "$current_url": f"{PUBLIC}/", "$pathname": "/", "$host": "127.0.0.1:8000",
            "app": "la-carte", "$process_person_profile": False,
        }  # fmt: skip
        client.get("/support", headers={"Referer": "https://News.example.com/item?id=1#x"})
        client.get("/support", headers={"Referer": f"{PUBLIC}/privacy"})  # own site: none
        client.head("/")
        client.get("/", headers={"User-Agent": "Mozilla/5.0 (compatible; Googlebot/2.1)"})
        client.get("/site/site.css")
        client.get("/health")
        later = _events(client, "$pageview")[len(PAGES) :]
    assert [view["properties"].get("$referrer") for view in later] == [
        "https://news.example.com", None,
    ]  # fmt: skip


# --- AC 10: the /app CSP -----------------------------------------------------------------------


@pytest.fixture
def dist(tmp_path):
    (tmp_path / "index.html").write_text("<!doctype html><title>la carte</title>")
    return tmp_path


def test_app_csp_allows_posthog_only_with_a_key(dist):  # AC 10
    with _on(web_dir=str(dist)) as on, _app(web_dir=str(dist)) as off:
        with_key = on.get("/app/").headers["content-security-policy"]
        without = off.get("/app/").headers["content-security-policy"]
    assert without == CSP
    assert with_key == CSP.replace(
        "connect-src 'self';", "connect-src 'self' https://eu.i.posthog.com;"
    )


# --- AC 11: log export -------------------------------------------------------------------------


def test_logs_are_exported_without_exception_messages(caplog, log_exporter):  # AC 11
    with _on() as client:
        log = logging.getLogger("la_carte_api.test")
        log.info("an info line")
        try:
            raise KeyError(SENTINEL)
        except KeyError:
            with caplog.at_level(logging.ERROR):
                log.exception("lookup failed")
        assert caplog.records[-1].exc_info is not None  # stdout keeps the traceback
        records = [json.loads(line) for line in _exported(client, log_exporter)]
    info = next(r for r in records if r["body"] == "an info line")
    assert info["resource"]["attributes"]["service.name"] == "la-carte-api"
    assert info["resource"]["attributes"]["app"] == "la-carte"
    failed = next(r for r in records if r["body"] == "lookup failed")
    assert failed["attributes"]["exception.type"] == "KeyError"
    assert (
        "test_logs_are_exported_without_exception_messages"
        in (failed["attributes"]["exception.stacktrace"])
    )
    assert "exception.message" not in failed["attributes"]
    assert SENTINEL not in json.dumps(records)
    for name in analytics.LOGGERS:  # detached at shutdown
        assert not any(isinstance(h, ScrubbedHandler) for h in logging.getLogger(name).handlers)


# --- AC 12: the privacy page -------------------------------------------------------------------


def test_privacy_page_says_what_is_counted():  # AC 12
    with _app() as client:
        privacy = client.get("/privacy").text
    for phrase in ("PostHog", "hosted in the EU", "anonymized", "never contain card text",
                   "sets no cookie", "14 days"):  # fmt: skip
        assert phrase in privacy, phrase
    assert "no third-party analytics" not in privacy
