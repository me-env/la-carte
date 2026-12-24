"""Spec 060 (API AC 1-10 in comments): the `X-LaCarte-Session` / `X-Request-ID` attributes of the
request log line, the `health.findings` rules, `check_day`'s daily feedback, its scheduling, and
the two MCP descriptions."""

import asyncio
import json
import logging
import re
from datetime import UTC, date, datetime, timedelta
from uuid import UUID, uuid4

import pytest
from conftest import USER, add_user, mcp_client
from sqlmodel import Session, select

from la_carte_api import app as app_module
from la_carte_api import deck, health
from la_carte_api.app import check_health, create_app
from la_carte_api.config import Settings
from la_carte_api.db import make_engine
from la_carte_api.models import ActivityEvent, Feedback, FeedbackKind

SESSION = UUID("6f1c2d3e-4a5b-4c6d-8e7f-0a1b2c3d4e5f")
OTHER_SESSION = UUID("9a02b3c4-d5e6-4f70-8192-a3b4c5d6e7f8")
DAY = date(2026, 12, 23)
T0 = datetime(2026, 12, 23, 2, 16, 5, tzinfo=UTC)


def _event(kind: str, at: datetime, data: dict, session: UUID = SESSION, **changes):
    fields = {"tz": "Europe/Paris", "app_version": "1.0.12", "build": "202612191631",
              "os": "iOS 26.1"} | changes  # fmt: skip
    return ActivityEvent(
        id=uuid4(), user_id=USER, kind=kind, at=at, session=session, data=data, **fields
    )


def _request(start: float, ms: int = 300, session: UUID = SESSION, **data) -> ActivityEvent:
    """A `request` event starting `start` s after T0 and ending `ms` later."""
    values = {"method": "GET", "route": "/cards/due", "status": 200, "ms": ms, "error": "",
              "request_id": str(uuid4()).upper(), "search": False} | data  # fmt: skip
    return _event("request", T0 + timedelta(seconds=start, milliseconds=ms), values, session)


def _screen(at: float, state: str, previous: str | None = None, previous_ms: int | None = None,
            screen: str = "study", session: UUID = SESSION) -> ActivityEvent:  # fmt: skip
    data = {"screen": screen, "state": state, "previous": previous, "previous_ms": previous_ms,
            "provisional": False}  # fmt: skip
    return _event("screen_state", T0 + timedelta(seconds=at), data, session)


def _rules(events: list[ActivityEvent]) -> list[str]:
    return [finding.rule for finding in health.findings(events)]


# --- AC 1-2: the request log line --------------------------------------------------------------


def _due_line(client, caplog, headers: dict[str, str]) -> logging.LogRecord:
    with caplog.at_level(logging.INFO, "la_carte_api.http"):
        caplog.clear()
        assert client.get("/cards/due", headers=headers).status_code == 200
    [record] = [r for r in caplog.records if r.name == "la_carte_api.http"]
    return record


def test_the_log_line_carries_the_hashed_session_and_the_request_id(client, caplog):  # AC 1
    session, request_id = str(SESSION).upper(), "0F9E5C8A-1B2C-4D3E-8F70-6A5B4C3D2E1F"
    headers = {"X-LaCarte-Session": session, "X-Request-ID": request_id}
    record = _due_line(client, caplog, headers)
    session_hash = client.app.state.analytics.anonymous_id(SESSION)
    assert re.fullmatch(r"[0-9a-f]{32}", session_hash)
    assert vars(record)["session_hash"] == session_hash
    assert vars(record)["request_id"] == request_id
    assert record.getMessage().endswith(f" s={session_hash[:8]} r={request_id}")
    assert re.fullmatch(r"GET /cards/due 200 \d+\.\dms s=[0-9a-f]{8} r=\S+", record.getMessage())
    dumped = json.dumps(vars(record), default=str) + record.getMessage()
    assert session not in dumped and str(SESSION) not in dumped


@pytest.mark.parametrize(
    "headers",
    [
        {},
        {"X-LaCarte-Session": "not-a-uuid", "X-Request-ID": "x" * 36},
        {"X-LaCarte-Session": f"{{{SESSION}}}", "X-Request-ID": f"urn:uuid:{uuid4()}"},
        {"X-LaCarte-Session": SESSION.hex, "X-Request-ID": f"{uuid4()} r=forged"},
    ],
)
def test_missing_or_invalid_headers_log_as_before(client, caplog, headers):  # AC 2
    record = _due_line(client, caplog, headers)
    assert "session_hash" not in vars(record) and "request_id" not in vars(record)
    assert re.fullmatch(r"GET /cards/due 200 \d+\.\dms", record.getMessage())


# --- AC 3: duplicate_request -------------------------------------------------------------------


def test_three_gets_within_two_seconds_are_one_burst():  # AC 3
    [burst] = health.findings([_request(0), _request(0.9), _request(1.8)])
    assert (burst.rule, burst.route, burst.count, burst.session) == (
        "duplicate_request", "/cards/due", 3, SESSION
    )  # fmt: skip
    assert burst.at == T0


@pytest.mark.parametrize(
    "events",
    [
        [_request(0), _request(2.5)],  # 2.5 s apart
        [_request(0, search=True), _request(0.5, search=True)],
        [_request(0, status=0, error="timedOut"), _request(0.5)],  # 059's retry
        [_request(0, ms=100, status=401), _request(0.2)],  # the 401 refresh
        [_request(0, session=SESSION), _request(0.5, session=OTHER_SESSION)],
        [_request(0), _request(0.5, route="/stats")],
        [_request(0), _request(0.5, method="POST")],
    ],
)
def test_not_a_duplicate(events):  # AC 3
    assert _rules(events) == []


def test_a_request_after_a_cancelled_one_is_a_duplicate():  # AC 3
    [burst] = health.findings([_request(0, ms=100, status=0, error="cancelled"), _request(0.2)])
    assert (burst.rule, burst.count) == ("duplicate_request", 2)


# --- AC 4-6: slow_loading, offline_while_reachable, cards_blank -------------------------------


def test_slow_loading():  # AC 4
    assert _rules([_screen(1, "studying", "loading", 1200)]) == ["slow_loading"]
    assert _rules([_screen(1, "studying", "loading", 900)]) == []
    assert _rules([_screen(1, "studying", "offline", 5000)]) == []
    assert "slow_loading" not in _rules([_screen(1, "list", "loading", 1200, screen="cards")])


def test_offline_while_reachable():  # AC 5
    offline = _screen(0, "offline", "loading", 400)
    after = _screen(5, "studying", "offline", 5000)
    [finding] = health.findings([offline, _request(1.7), after])  # a 200 at T+2 s
    assert (finding.rule, finding.at, finding.session) == ("offline_while_reachable", T0, SESSION)
    assert _rules([offline, _request(4.2), after]) == []  # the 200 at T+4.5 s
    assert _rules([offline, _request(1.7, status=0, error="timedOut"), after]) == []


def test_offline_without_a_closing_state_ends_at_app_background():  # AC 5
    offline = _screen(0, "offline", "loading", 400)
    background = _event("app_background", T0 + timedelta(seconds=5), {})
    late = _event("app_foreground", T0 + timedelta(seconds=60), {})
    assert _rules([offline, _request(1.7), background, late]) == ["offline_while_reachable"]
    assert _rules([offline, _request(4.2), background, late]) == []  # not the last event's T+60
    assert _rules([offline, _request(4.2), late]) == ["offline_while_reachable"]  # else the last


def test_offline_ends_at_app_background_before_the_next_study_state():  # AC 5
    offline = _screen(0, "offline", "loading", 400)
    background = _event("app_background", T0 + timedelta(seconds=2), {})
    reminder_sync = _request(10, route="/stats")  # 2xx from the background reminder sync
    after = _screen(30, "studying", "offline", 30000)
    assert _rules([offline, background, reminder_sync, after]) == []


def test_cards_blank():  # AC 6
    assert _rules([_screen(1, "list", "loading", 350, screen="cards")]) == ["cards_blank"]
    assert _rules([_screen(1, "list", "loading", 250, screen="cards")]) == []


# --- AC 7-8: check_day -------------------------------------------------------------------------


def _store(session: Session, events: list[ActivityEvent]) -> None:
    session.add_all(events)
    session.commit()


def _feedback(session: Session) -> list[Feedback]:
    return list(session.exec(select(Feedback)))


def test_check_day_files_one_bug_per_user_once(engine, session):  # AC 7
    other_user = add_user(engine, "other@example.com")
    clean = _screen(1, "studying", "loading", 200)
    clean.user_id = other_user
    next_day = _screen(24 * 3600 + 10, "list", "loading", 900, screen="cards")
    _store(session, [
        _request(0), _request(0.9), _request(1.8), _screen(4, "studying", "loading", 1200),
        _screen(7, "list", "loading", 260, screen="cards"), next_day, clean,
    ])  # fmt: skip
    assert health.check_day(session, DAY) == 1
    [feedback] = _feedback(session)
    assert (feedback.user_id, feedback.kind) == (USER, FeedbackKind.bug)
    assert feedback.message == (
        "App health 2026-12-23 (iOS 1.0.12 (202612191631))\n"
        f"- duplicate_request: 1 burst; worst GET /cards/due ×3 at 02:16:05Z; sessions {SESSION}\n"
        f"- slow_loading: 1; worst 1200 ms at 02:16:09Z; sessions {SESSION}\n"
        "Read activity_log(session=…) around each time."
    )
    assert health.check_day(session, DAY) == 0  # a restart the same day
    assert len(_feedback(session)) == 1
    assert health.check_day(session, DAY + timedelta(days=1)) == 1  # the next day's own item


def test_the_message_lists_at_most_three_sessions_and_fits(session):  # AC 7
    sessions = [uuid4() for _ in range(300)]
    events = [_screen(i, "studying", "loading", 1001 + i, session=s)
              for i, s in enumerate(sessions)]  # fmt: skip
    events += [_screen(i, "list", "loading", 400, screen="cards", session=s)
               for i, s in enumerate(sessions)]  # fmt: skip
    events += [r for i, s in enumerate(sessions) for r in (_request(i, session=s),
               _request(i + 0.1, session=s))]  # fmt: skip
    _store(session, events)
    assert health.check_day(session, DAY) == 1
    [feedback] = _feedback(session)
    assert len(feedback.message) <= deck.FEEDBACK_MAX
    lines = feedback.message.splitlines()
    assert lines[1].startswith("- duplicate_request: 300 bursts; worst GET /cards/due ×2 at ")
    assert lines[2] == (
        f"- slow_loading: 300; worst 1300 ms at 02:21:04Z; sessions {sessions[0]}, "
        f"{sessions[1]}, {sessions[2]}"
    )
    assert lines[3].startswith("- cards_blank: 300; worst 400 ms at 02:16:05Z; ")
    assert all(line.count(", ") <= 2 for line in lines)


def test_only_allowlisted_values_reach_the_message(session):  # AC 8
    secret = "Capital of France? Paris"
    noisy = {"secret": secret, "note": secret}
    _store(session, [
        _request(0, route="/notes/Paris", **noisy), _request(0.5, route="/notes/Paris"),
        _request(10, route="/" + "a" * 199), _request(10.5, route="/" + "a" * 199),
        _event("screen_state", T0 + timedelta(seconds=20), {
            "screen": "study", "state": secret, "previous": "loading", "previous_ms": 1500,
            **noisy,
        }, app_version="1.0 Paris", build=secret, os=secret),
    ])  # fmt: skip
    assert health.check_day(session, DAY) == 1
    [feedback] = _feedback(session)
    lines = feedback.message.splitlines()
    assert lines[0] == "App health 2026-12-23 (app ? (?))"
    assert "worst GET other ×2" in lines[1]
    assert "Paris" not in feedback.message and "aaa" not in feedback.message
    assert "Capital" not in feedback.message


# --- AC 9: scheduling --------------------------------------------------------------------------


def test_check_health_checks_the_previous_utc_day(engine, session):  # AC 9
    _store(session, [_screen(1, "studying", "loading", 1500)])
    assert check_health(engine, now=datetime(2026, 12, 24, 0, 30, tzinfo=UTC)) == 1
    assert check_health(engine, now=datetime(2026, 12, 25, 0, 30, tzinfo=UTC)) == 0


def _database_with_yesterday(tmp_path) -> tuple[str, UUID]:
    """A database file with a slow load yesterday (UTC) and an event received 91 days ago."""
    url = f"sqlite:///{tmp_path / 'deck.db'}"
    engine = make_engine(url)
    add_user(engine, "user@example.com", USER)
    now = datetime.now(UTC)
    slow = _screen(1, "studying", "loading", 1500)
    slow.at = now - timedelta(days=1)
    old = _screen(1, "studying", "loading", 200)
    old.received_at = now - timedelta(days=91)
    old_id = old.id
    with Session(engine) as session:
        _store(session, [slow, old])
    engine.dispose()
    return url, old_id


def test_the_check_runs_at_startup(tmp_path):  # AC 9
    url, _ = _database_with_yesterday(tmp_path)
    app = create_app(Settings(database_url=url, _env_file=None))
    with Session(app.state.engine) as session:
        [feedback] = _feedback(session)
    app.state.engine.dispose()
    assert feedback.message.startswith("App health ")
    assert "slow_loading: 1;" in feedback.message


def _boom(*_, **__):
    raise RuntimeError("detector bug")


def test_a_failing_check_is_logged_and_startup_still_prunes(tmp_path, monkeypatch, caplog):  # 9
    url, old_id = _database_with_yesterday(tmp_path)
    monkeypatch.setattr(health, "check_day", _boom)
    with caplog.at_level(logging.ERROR, "la_carte_api.app"):
        app = create_app(Settings(database_url=url, _env_file=None))
    with Session(app.state.engine) as session:
        assert session.get(ActivityEvent, old_id) is None
        assert _feedback(session) == []
    app.state.engine.dispose()
    assert "app health check failed" in caplog.text


def test_the_daily_task_checks_then_prunes_even_when_the_check_fails(
    engine, monkeypatch, caplog
):  # AC 9
    pruned = []
    monkeypatch.setattr(health, "check_day", _boom)
    monkeypatch.setattr(app_module, "prune", lambda engine: pruned.append(engine))

    async def two_ticks() -> None:
        task = asyncio.create_task(app_module.prune_daily(engine, every=0))
        for _ in range(500):
            if len(pruned) >= 2:
                break
            await asyncio.sleep(0.01)
        task.cancel()

    with caplog.at_level(logging.ERROR, "la_carte_api.app"):
        asyncio.run(two_ticks())
    assert len(pruned) >= 2
    assert caplog.text.count("app health check failed") >= 2


# --- AC 10: MCP descriptions -------------------------------------------------------------------


@pytest.mark.anyio
async def test_mcp_descriptions_explain_the_new_events_and_app_health(engine):  # AC 10
    async with mcp_client(engine) as client:
        tools = {t.name: t.description or "" for t in (await client.list_tools()).tools}
    assert "`request`" in tools["activity_log"] and "`screen_state`" in tools["activity_log"]
    assert "App health" in tools["list_feedback"]
    assert "daily check" in tools["list_feedback"]
    assert "activity_log(session=…)" in tools["list_feedback"]


@pytest.fixture
def anyio_backend():
    return "asyncio"
