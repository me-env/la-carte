"""Spec 038 (API side): replace a card's latest review (AC 1-6 in comments)."""

import shutil
import sqlite3
from datetime import UTC, datetime, timedelta
from random import Random
from uuid import UUID, uuid4

import fsrs
import pytest
from conftest import USER, USER_EMAIL, add_user, bearer, mcp_client
from fastapi.testclient import TestClient
from sqlmodel import Session, select
from test_analytics import _card_of, _events, _mcp, _on
from test_oauth import _ios_tokens
from test_web_session import _signed_in

from la_carte_api import deck
from la_carte_api.db import make_engine
from la_carte_api.models import Card, Direction, NoteCreate, Rating, ReviewLog, utcnow

T = datetime(2026, 12, 2, 9, 14, 3, 120000, tzinfo=UTC)
FIVE_MIN = timedelta(minutes=5)
MESSAGE = "This review can no longer be changed"
FSRS_FIELDS = ("fsrs_state", "step", "stability", "difficulty", "due", "last_review")
NEW_COLUMNS = ("state_before", "step_before", "difficulty_before", "due_before")


def _add(session: Session, front: str) -> UUID:
    note = NoteCreate(
        type="basic", fields={"front": front, "back": "b"}, directions=[Direction(prompt=["front"])]
    )
    return deck.add_notes(session, USER, [note]).added[0].cards[0].id


def _fsrs(session: Session, card_id: UUID) -> tuple:
    session.expire_all()
    card = session.get(Card, card_id)
    return tuple(getattr(card, name) for name in FSRS_FIELDS)


def _logs(session: Session, card_id: UUID) -> list[dict]:
    session.expire_all()
    rows = session.exec(
        select(ReviewLog).where(ReviewLog.card_id == card_id).order_by(ReviewLog.id)
    )
    return [row.model_dump() for row in rows]


def _file_engine(path):
    engine = make_engine(f"sqlite:///{path}")
    add_user(engine, USER_EMAIL, USER)
    return engine


# --- AC 1: the state before each review; the migration -----------------------------------------


def test_a_review_stores_the_whole_state_before_it(session):  # AC 1
    card_id = _add(session, "chat")
    new = session.get(Card, card_id)
    new_due = new.due
    deck.review_card(session, USER, card_id, Rating.good, now=T)
    before_second = _fsrs(session, card_id)
    deck.review_card(session, USER, card_id, Rating.hard, now=T + timedelta(hours=1))

    first, second = _logs(session, card_id)
    assert (first["state_before"], first["step_before"]) == (fsrs.State.Learning.value, 0)
    assert (first["stability_before"], first["difficulty_before"]) == (None, None)
    assert (first["last_review_before"], first["due_before"]) == (None, new_due)
    state, step, stability, difficulty, due, last_review = before_second
    assert (second["state_before"], second["step_before"]) == (state, step)
    assert (second["stability_before"], second["difficulty_before"]) == (stability, difficulty)
    assert (second["due_before"], second["last_review_before"]) == (due, last_review)


def _reviewlog(path) -> tuple[list, list]:
    db = sqlite3.connect(path)
    columns = [row[1:3] for row in db.execute("PRAGMA table_info(reviewlog)")]
    rows = db.execute("SELECT * FROM reviewlog ORDER BY id").fetchall()
    db.close()
    return columns, rows


def test_migration_adds_the_columns_in_place_idempotently(tmp_path):  # AC 1
    path = tmp_path / "deck.db"
    engine = _file_engine(path)
    with Session(engine) as session:
        deck.review_card(session, USER, _add(session, "chat"), Rating.good, now=T)
    engine.dispose()
    db = sqlite3.connect(path)  # back to a pre-038 reviewlog
    for column in NEW_COLUMNS:
        db.execute(f"ALTER TABLE reviewlog DROP COLUMN {column}")
    db.commit()
    db.close()
    old_columns, old_rows = _reviewlog(path)

    make_engine(f"sqlite:///{path}").dispose()
    columns, rows = _reviewlog(path)
    assert columns == old_columns + [
        ("state_before", "INTEGER"), ("step_before", "INTEGER"),
        ("difficulty_before", "FLOAT"), ("due_before", "DATETIME"),
    ]  # fmt: skip
    assert rows == [row + (None, None, None, None) for row in old_rows]

    make_engine(f"sqlite:///{path}").dispose()  # idempotent
    assert _reviewlog(path) == (columns, rows)


# --- AC 2: a replace = only the new rating ever given ------------------------------------------


def _replaced_equals_reviewed_once(tmp_path, card_id, at, first: Rating, then: Rating):
    """Reviews `first` at `at`, replaces it with `then` 5 min later; a copy of the deck taken
    before gets `then` once at `at`. Both end with the same FSRS fields → those fields."""
    path, copy = tmp_path / "deck.db", tmp_path / "copy.db"
    shutil.copy(path, copy)
    engine, reference = make_engine(f"sqlite:///{path}"), make_engine(f"sqlite:///{copy}")
    with Session(engine) as session, Session(reference) as other:
        deck.review_card(session, USER, card_id, first, now=at, rng=Random(1))
        card, previous = deck.replace_last_review(
            session, USER, card_id, then, now=at + FIVE_MIN, rng=Random(7)
        )
        deck.review_card(other, USER, card_id, then, now=at, rng=Random(7))
        assert previous == first
        assert card.last_review == at
        assert _fsrs(session, card_id) == _fsrs(other, card_id)
        assert [log["rating"] for log in _logs(session, card_id)][-1] == then
        return _fsrs(session, card_id)


def test_replacing_a_new_cards_review(tmp_path):  # AC 2
    engine = _file_engine(tmp_path / "deck.db")
    with Session(engine) as session:
        card_id = _add(session, "chat")
    engine.dispose()
    state, *_ = _replaced_equals_reviewed_once(tmp_path, card_id, T, Rating.good, Rating.again)
    assert state == fsrs.State.Learning.value


def test_replacing_a_review_through_the_balanced_due(tmp_path):  # AC 2
    engine = _file_engine(tmp_path / "deck.db")
    with Session(engine) as session:
        card_id = _add(session, "chat")
        at = T
        for _ in range(4):  # good at each due: a review card with an interval of days
            deck.review_card(session, USER, card_id, Rating.good, now=at, rng=Random(3))
            at = max(session.get(Card, card_id).due, at + timedelta(minutes=10))
        for day in range(1, 60):  # other cards due on most days: the balancing has a choice
            other = session.get(Card, _add(session, f"filler {day}"))
            other.due, other.last_review = at + timedelta(days=day, hours=1), at
            session.add(other)
        session.commit()
    engine.dispose()
    state, _, _, _, due, _ = _replaced_equals_reviewed_once(
        tmp_path, card_id, at, Rating.good, Rating.easy
    )
    assert state == fsrs.State.Review.value
    assert due - at >= timedelta(days=3)  # went through `_balanced_due`


# --- AC 3: history, struggling cards, stats and curves see one review --------------------------


def test_history_and_stats_see_one_review_with_the_new_rating(session):  # AC 3
    card_id = _add(session, "chat")
    deck.review_card(session, USER, card_id, Rating.good, now=T - timedelta(days=1))
    deck.review_card(session, USER, card_id, Rating.good, now=T)
    later = T + timedelta(minutes=10)
    keys = ("reviewed_today", "streak", "reviews_done", "at_risk_done")
    before = deck.stats(session, USER, now=later).model_dump(include=set(keys))

    deck.replace_last_review(session, USER, card_id, Rating.again, now=T + FIVE_MIN)

    [entry] = deck.review_history(session, USER, since=T - timedelta(hours=1), card_id=card_id)
    assert (entry.rating, entry.reviewed_at) == (Rating.again, T)
    assert len(deck.review_history(session, USER, card_id=card_id)) == 2
    [struggling] = deck.struggling_cards(session, USER)
    assert (struggling.card.id, struggling.again, struggling.reviews) == (card_id, 1, 2)
    assert deck.stats(session, USER, now=later).model_dump(include=set(keys)) == before
    [curve] = deck.curves(session, USER).cards
    assert [r.rating for r in curve.reviews] == [Rating.good, Rating.again]
    assert curve.reviews[-1].reviewed_at == T

    deck.replace_last_review(session, USER, card_id, Rating.good, now=T + 2 * FIVE_MIN)
    assert deck.struggling_cards(session, USER) == []


# --- AC 4: PUT /cards/{id}/review ---------------------------------------------------------------


def _reviewed(client: TestClient, rating: str = "good") -> tuple[str, str]:
    """A new card rated `rating` over REST → (card id, its `last_review`)."""
    note = client.post("/notes", json={"type": "basic", "fields": {"front": "chat", "back": "c"}})
    card_id = note.json()["cards"][0]["id"]
    reviewed = client.post(f"/cards/{card_id}/review", json={"rating": rating})
    return card_id, reviewed.json()["last_review"]


def _state(client: TestClient, card_id: str) -> tuple:
    with Session(client.app.state.engine) as session:
        return _fsrs(session, UUID(card_id)), _logs(session, UUID(card_id))


def test_put_replaces_the_latest_review(client):  # AC 4
    card_id, reviewed_at = _reviewed(client, "good")
    response = client.put(
        f"/cards/{card_id}/review", json={"rating": "again", "reviewed_at": reviewed_at}
    )
    assert response.status_code == 200, response.text
    assert response.json()["id"] == card_id
    assert response.json()["last_review"] == reviewed_at
    _, logs = _state(client, card_id)
    assert [log["rating"] for log in logs] == [Rating.again]


def test_put_matches_reviewed_at_within_a_second(client):  # AC 4
    card_id, reviewed_at = _reviewed(client)
    near = datetime.fromisoformat(reviewed_at) + timedelta(milliseconds=900)
    body = {"rating": "hard", "reviewed_at": near.isoformat()}
    assert client.put(f"/cards/{card_id}/review", json=body).status_code == 200


def _put_conflicts(client: TestClient, card_id: str, reviewed_at: str) -> None:
    before = _state(client, card_id)
    response = client.put(
        f"/cards/{card_id}/review", json={"rating": "easy", "reviewed_at": reviewed_at}
    )
    assert (response.status_code, response.json()) == (409, {"detail": MESSAGE})
    assert _state(client, card_id) == before  # nothing changed


def test_put_409_without_a_review(client):  # AC 4
    note = client.post("/notes", json={"type": "basic", "fields": {"front": "chat", "back": "c"}})
    _put_conflicts(client, note.json()["cards"][0]["id"], T.isoformat())


def test_put_409_when_the_review_is_over_24_hours_old(client):  # AC 4
    note = client.post("/notes", json={"type": "basic", "fields": {"front": "chat", "back": "c"}})
    card_id = note.json()["cards"][0]["id"]
    old = utcnow() - deck.REPLACE_WINDOW - timedelta(seconds=1)
    with Session(client.app.state.engine) as session:
        deck.review_card(session, USER, UUID(card_id), Rating.good, now=old)
    _put_conflicts(client, card_id, old.isoformat())


def test_put_409_for_a_review_from_before_038(client):  # AC 4
    card_id, reviewed_at = _reviewed(client)
    with Session(client.app.state.engine) as session:
        log = session.exec(select(ReviewLog).where(ReviewLog.card_id == UUID(card_id))).one()
        log.state_before = log.step_before = log.difficulty_before = log.due_before = None
        session.add(log)
        session.commit()
    _put_conflicts(client, card_id, reviewed_at)


def test_put_409_when_another_review_came_since(client):  # AC 4
    card_id, first = _reviewed(client)
    with Session(client.app.state.engine) as session:  # e.g. an agent's quiz, 2 s later
        later = datetime.fromisoformat(first) + timedelta(seconds=2)
        deck.review_card(session, USER, UUID(card_id), Rating.hard, now=later)
    _put_conflicts(client, card_id, first)


def test_put_409_when_a_review_lands_between_the_check_and_the_write(client, monkeypatch):  # AC 4
    card_id, first = _reviewed(client)
    schedule, landed = deck._schedule, []

    def review_meanwhile(session, card, rating, at, rng):  # once: another review commits now
        if not landed:
            landed.append(True)
            with Session(client.app.state.engine) as other:
                later = datetime.fromisoformat(first) + timedelta(seconds=2)
                deck.review_card(other, USER, UUID(card_id), Rating.hard, now=later)
            landed.append(_state(client, card_id))
        schedule(session, card, rating, at, rng)

    monkeypatch.setattr(deck, "_schedule", review_meanwhile)
    response = client.put(f"/cards/{card_id}/review", json={"rating": "easy", "reviewed_at": first})
    assert (response.status_code, response.json()) == (409, {"detail": MESSAGE})
    after = _state(client, card_id)
    assert after == landed[1]  # the review that landed stands; the replace changed nothing
    assert [log["rating"] for log in after[1]] == [Rating.good, Rating.hard]


def test_put_404_and_422(client):  # AC 4
    body = {"rating": "again", "reviewed_at": T.isoformat()}
    assert client.put(f"/cards/{uuid4()}/review", json=body).status_code == 404
    card_id, reviewed_at = _reviewed(client)
    bad = {"rating": "meh", "reviewed_at": reviewed_at}
    assert client.put(f"/cards/{card_id}/review", json=bad).status_code == 422
    naive = {"rating": "again", "reviewed_at": "2026-12-02T09:14:03"}
    assert client.put(f"/cards/{card_id}/review", json=naive).status_code == 422
    assert client.delete(f"/cards/{card_id}").status_code == 204
    deleted = {"rating": "again", "reviewed_at": reviewed_at}
    assert client.put(f"/cards/{card_id}/review", json=deleted).status_code == 404


# --- AC 5: MCP review_card(replace_last=true) --------------------------------------------------


@pytest.fixture
def anyio_backend():
    return "asyncio"


@pytest.mark.anyio
async def test_mcp_replace_last(engine):  # AC 5
    with Session(engine) as session:
        card_id = _add(session, "chat")
    arguments = {"card_id": str(card_id), "rating": "good"}
    async with mcp_client(engine) as mcp:
        failed = await mcp.call_tool("review_card", arguments | {"replace_last": True})
        assert failed.is_error and MESSAGE in failed.content[0].text

        await mcp.call_tool("review_card", arguments)
        await mcp.call_tool("review_card", arguments)  # without the flag: a new review
        with Session(engine) as session:
            assert [log["rating"] for log in _logs(session, card_id)] == [Rating.good] * 2
            second = _logs(session, card_id)[-1]

        replaced = await mcp.call_tool(
            "review_card", arguments | {"rating": "again", "replace_last": True}
        )
        assert not replaced.is_error, replaced.content
        card = replaced.structured_content
        assert card["id"] == str(card_id)

    with Session(engine) as session:
        logs = _logs(session, card_id)
        assert [log["rating"] for log in logs] == [Rating.good, Rating.again]
        assert logs[-1]["reviewed_at"] == second["reviewed_at"]
        card = session.get(Card, card_id)
        assert card.last_review == second["reviewed_at"]
        assert card.fsrs_state == fsrs.State.Learning.value  # `again` from step 1: back to step 0
        assert card.step == 0


@pytest.mark.anyio
async def test_mcp_replace_last_unknown_card(engine):  # AC 5
    async with mcp_client(engine) as mcp:
        arguments = {"card_id": str(uuid4()), "rating": "good", "replace_last": True}
        assert (await mcp.call_tool("review_card", arguments)).is_error


# --- AC 6: review_replaced, never a second review_rated ----------------------------------------


def test_replace_emits_review_replaced_by_source():  # AC 6
    with _on() as client:
        ios = _ios_tokens(client)["access_token"]
        web = _signed_in(client)
        replaced = []
        for token in (ios, web):
            card = _card_of(client, token, f"front {len(replaced)}")
            rated = client.post(
                f"/cards/{card}/review", json={"rating": "good"}, headers=bearer(token)
            )
            body = {"rating": "again", "reviewed_at": rated.json()["last_review"]}
            put = client.put(f"/cards/{card}/review", json=body, headers=bearer(token))
            assert put.status_code == 200, put.text
            replaced.append(card)
        _mcp(client, ios, "review_card", {"card_id": replaced[0], "rating": "hard",
                                          "replace_last": True})  # fmt: skip
        events = [e["properties"] for e in _events(client, "review_replaced")]
        assert len(_events(client, "review_rated")) == 2  # the two POSTs only
    keys = ("rating", "previous_rating", "source")
    assert [tuple(e[k] for k in keys) for e in events] == [
        ("again", "good", "ios"), ("again", "good", "web"), ("hard", "again", "mcp"),
    ]  # fmt: skip
    assert all(isinstance(e["duration_ms"], int) for e in events)


# --- Activity log (decision 10): the `rerated` kind is stored and listed -----------------------


def test_rerated_activity_is_stored_and_listed(client):
    event = {
        "id": str(uuid4()), "kind": "rerated", "at": "2026-12-02T10:14:03.120+01:00",
        "tz": "Europe/Paris", "session": str(uuid4()), "app_version": "1.0", "build": "42",
        "os": "iOS 26.1", "card_id": str(uuid4()),
        "data": {"rating": "again", "previous_rating": "good", "input": "button"},
    }  # fmt: skip
    assert client.post("/activity", json={"events": [event]}).status_code == 200
    [listed] = client.get("/activity", params={"kind": "rerated"}).json()
    assert listed["data"] == event["data"]
