"""App health (spec 060): a daily check of each user's activity log for what the user only feels
(the same request sent several times, a long loading or blank screen, "Can't reach your deck"
while the server answers). `findings` is pure; `check_day` files one `bug` feedback per user and
day, built only from allowlisted values (event `data` is client input)."""

import re
from collections import defaultdict
from collections.abc import Iterable
from dataclasses import dataclass
from datetime import UTC, date, datetime, time, timedelta
from typing import Any
from uuid import UUID

from sqlmodel import Session, col, select

from la_carte_api import deck
from la_carte_api.models import ActivityEvent, Feedback, FeedbackKind

DUPLICATE_REQUEST = "duplicate_request"
SLOW_LOADING = "slow_loading"
OFFLINE_WHILE_REACHABLE = "offline_while_reachable"
CARDS_BLANK = "cards_blank"
RULES = (DUPLICATE_REQUEST, SLOW_LOADING, OFFLINE_WHILE_REACHABLE, CARDS_BLANK)

BURST_GAP = timedelta(seconds=2)  # consecutive starts at most this far apart: one burst
SLOW_LOADING_MS = 1000  # Study's loading state shown longer than this
CARDS_BLANK_MS = 300  # Cards' spinner shown longer than this (the loading rule's 300 ms)
REACHABLE_MARGIN = timedelta(seconds=1)  # a success this long before "offline" ended
SESSIONS_PER_LINE = 3
ROUTE = re.compile(r"^/[a-z{}/]{1,64}$")
VERSION = re.compile(r"^\d{1,16}(\.\d{1,16}){0,3}$")  # app version and build: digits only
PLATFORMS = {"iOS", "iPadOS", "macOS", "visionOS", "watchOS"}  # `os`'s first word
FOOTER = "Read activity_log(session=…) around each time."


@dataclass(frozen=True)
class Finding:
    rule: str
    session: UUID
    at: datetime  # UTC: when it happened (a burst's first start)
    ms: int | None = None  # slow_loading, cards_blank: how long the loading state lasted
    route: str | None = None  # duplicate_request: as the client sent it (unchecked)
    count: int = 1  # duplicate_request: requests in the burst


def _int(data: dict[str, Any], key: str) -> int | None:
    value = data.get(key)
    return int(value) if isinstance(value, int | float) and not isinstance(value, bool) else None


def _start(request: ActivityEvent) -> datetime:
    return request.at - timedelta(milliseconds=_int(request.data, "ms") or 0)


def _failed(request: ActivityEvent) -> bool:
    """Ended without an answer (but a cancellation) or with an error status: what follows is a
    retry (059's quiet retry, the 401 refresh), not a duplicate."""
    status = _int(request.data, "status")
    if status is None:
        return False
    return status >= 400 or (status == 0 and request.data.get("error") != "cancelled")


def _succeeded(event: ActivityEvent) -> bool:
    status = _int(event.data, "status")
    return event.kind == "request" and status is not None and 200 <= status < 300


def _screen(event: ActivityEvent, screen: str) -> bool:
    return event.kind == "screen_state" and event.data.get("screen") == screen


def _duplicates(events: list[ActivityEvent]) -> list[Finding]:
    """Bursts of 2+ identical non-search GETs whose consecutive starts are ≤ 2 s apart."""
    by_route: dict[str, list[ActivityEvent]] = defaultdict(list)
    for event in events:
        data = event.data
        route = data.get("route")
        if event.kind == "request" and data.get("method") == "GET" and not data.get("search"):
            if isinstance(route, str):
                by_route[route].append(event)
    found = []
    for route, requests in by_route.items():
        runs: list[list[ActivityEvent]] = []
        for request in sorted(requests, key=_start):
            last = runs[-1][-1] if runs else None
            retry = last is not None and _failed(last) and _start(request) >= last.at
            if last is not None and not retry and _start(request) - _start(last) <= BURST_GAP:
                runs[-1].append(request)
            else:
                runs.append([request])
        found += [
            Finding(DUPLICATE_REQUEST, run[0].session, _start(run[0]), route=route, count=len(run))
            for run in runs
            if len(run) >= 2
        ]
    return found


def _long_loading(events: list[ActivityEvent], screen: str, rule: str, limit: int) -> list[Finding]:
    """`screen_state`s leaving `loading` after more than `limit` ms."""
    found = []
    for event in events:
        ms = _int(event.data, "previous_ms")
        loaded = _screen(event, screen) and event.data.get("previous") == "loading"
        if loaded and ms is not None and ms > limit:
            found.append(Finding(rule, event.session, event.at, ms=ms))
    return found


def _offline_while_reachable(events: list[ActivityEvent]) -> list[Finding]:
    """Study showed `offline` while a request succeeded more than 1 s before it ended. `events`:
    one session, sorted by `at`."""
    found = []
    for index, event in enumerate(events):
        if not (_screen(event, "study") and event.data.get("state") == "offline"):
            continue
        later = events[index + 1 :]
        end = (
            next((e.at for e in later if _screen(e, "study")), None)
            or next((e.at for e in later if e.kind == "app_background"), None)
            or events[-1].at
        )
        if any(_succeeded(e) and event.at <= e.at < end - REACHABLE_MARGIN for e in events):
            found.append(Finding(OFFLINE_WHILE_REACHABLE, event.session, event.at))
    return found


def findings(events: Iterable[ActivityEvent]) -> list[Finding]:
    """What went wrong in one user's events of one day (decision 7), oldest first."""
    sessions: dict[UUID, list[ActivityEvent]] = defaultdict(list)
    for event in sorted(events, key=lambda e: e.at):
        sessions[event.session].append(event)
    found: list[Finding] = []
    for session_events in sessions.values():
        found += _duplicates(session_events)
        found += _long_loading(session_events, "study", SLOW_LOADING, SLOW_LOADING_MS)
        found += _offline_while_reachable(session_events)
        found += _long_loading(session_events, "cards", CARDS_BLANK, CARDS_BLANK_MS)
    return sorted(found, key=lambda finding: finding.at)


def _clock(moment: datetime) -> str:
    return moment.astimezone(UTC).strftime("%H:%M:%SZ")


def _allowed(value: str, pattern: re.Pattern[str], fallback: str) -> str:
    return value if pattern.fullmatch(value) else fallback


def _line(rule: str, found: list[Finding]) -> str:
    """One rule's summary: count, the worst (or first) one, up to 3 full session ids."""
    sessions = list(dict.fromkeys(finding.session for finding in found))[:SESSIONS_PER_LINE]
    tail = "sessions " + ", ".join(str(session) for session in sessions)
    count = len(found)
    if rule == DUPLICATE_REQUEST:
        worst = max(found, key=lambda finding: finding.count)
        route = _allowed(worst.route or "", ROUTE, "other")
        bursts = f"{count} burst{'' if count == 1 else 's'}"
        return f"- {rule}: {bursts}; worst GET {route} ×{worst.count} at {_clock(worst.at)}; {tail}"
    if rule == OFFLINE_WHILE_REACHABLE:
        return f"- {rule}: {count}; at {_clock(found[0].at)}; {tail}"
    worst = max(found, key=lambda finding: finding.ms or 0)
    return f"- {rule}: {count}; worst {worst.ms} ms at {_clock(worst.at)}; {tail}"


def message(day: date, found: list[Finding], events: list[ActivityEvent]) -> str:
    """Decision 8's feedback text, ≤ `deck.FEEDBACK_MAX` chars (whole lines dropped if needed)."""
    latest = max(events, key=lambda event: event.at)
    platform = latest.os.split(" ", 1)[0]
    platform = platform if platform in PLATFORMS else "app"
    version = _allowed(latest.app_version, VERSION, "?")
    build = _allowed(latest.build, VERSION, "?")
    header = f"App health {day.isoformat()} ({platform} {version} ({build}))"
    lines = [
        _line(rule, of_rule)
        for rule in RULES
        if (of_rule := [finding for finding in found if finding.rule == rule])
    ]
    while len(text := "\n".join([header, *lines, FOOTER])) > deck.FEEDBACK_MAX:
        lines.pop()
    return text


def check_day(session: Session, day: date, now: datetime | None = None) -> int:
    """Files one `bug` feedback per user whose events of `day` (UTC, by `at`) have findings;
    returns how many. Idempotent: a user who already has that day's "App health" item is
    skipped (deploys restart the server several times a day)."""
    start = datetime.combine(day, time(), UTC)
    in_day = (col(ActivityEvent.at) >= start, col(ActivityEvent.at) < start + timedelta(days=1))
    prefix = f"App health {day.isoformat()}"
    users = list(session.exec(select(ActivityEvent.user_id).where(*in_day).distinct()))
    stored = 0
    for user_id in users:
        filed = select(Feedback.id).where(
            Feedback.user_id == user_id, col(Feedback.message).startswith(prefix)
        )
        if session.exec(filed).first() is not None:
            continue
        events = list(
            session.exec(
                select(ActivityEvent)
                .where(ActivityEvent.user_id == user_id, *in_day)
                .order_by(col(ActivityEvent.at))
            )
        )
        if found := findings(events):
            text = message(day, found, events)
            deck.send_feedback(session, user_id, text, FeedbackKind.bug, now=now)
            stored += 1
    return stored
