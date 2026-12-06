"""Spec 048a: a `learning` / `relearning` card is servable `deck.LEARNING_LEAD` (15 s) before its
due. Review cards and sibling holds keep their exact time.

REST and MCP run on the real clock, so their cards are placed relative to `utcnow()`."""

from datetime import UTC, datetime, timedelta
from random import Random
from uuid import UUID

import fsrs
import pytest
from conftest import USER, USER_EMAIL, add_user, mcp_client
from sqlmodel import Session, select
from test_ladder import MIDNIGHT, _at_risk, _new, _started, _stats, at

from la_carte_api import deck
from la_carte_api.db import make_engine
from la_carte_api.models import Card, CardCreate, NoteCreate, Rating, ReviewLog, utcnow

SECOND = timedelta(seconds=1)
MINUTE = timedelta(minutes=1)
DAY = timedelta(days=1)
NOW = datetime(2026, 12, 6, 12, tzinfo=UTC)
LEARNING_STATES = [fsrs.State.Learning, fsrs.State.Relearning]


def _put(session: Session, card_id: UUID, state: fsrs.State, due: datetime) -> Card:
    """The card in `state`, due at `due`: a (re)learning card was last reviewed 10 min before its
    due (a step), a review card 5 days before."""
    card = session.get(Card, card_id)
    learning = state != fsrs.State.Review
    card.fsrs_state, card.step = state.value, 0 if learning else None
    card.stability, card.difficulty = 2.0, 6.0
    card.last_review = due - (10 * MINUTE if learning else 5 * DAY)
    card.due = due
    session.add(card)
    session.commit()
    session.refresh(card)
    return card


def _add(session: Session, *fronts: str, now: datetime) -> list[UUID]:
    """One-card notes, added a month before `now` (new cards are due)."""
    cards = [CardCreate(front=f, back=f) for f in fronts]
    return [c.id for c in deck.add_cards(session, USER, cards, now=now - 30 * DAY).added]


def _due_ids(session: Session, now: datetime) -> list[UUID]:
    return [c.id for c in deck.due_cards(session, USER, limit=50, now=now)]


def _ids(response) -> list[str]:
    assert response.status_code == 200, response.text
    return [c["id"] for c in response.json()]


# --- AC 1, 2: REST and MCP serve a (re)learning card 15 s early ---------------------------------


@pytest.mark.parametrize("state", LEARNING_STATES, ids=["learning", "relearning"])
def test_a_learning_card_due_in_10_s_is_served_now_over_rest(client, state):  # AC 1
    with Session(client.app.state.engine) as session:
        [card_id] = _add(session, "step", now=utcnow())
        _put(session, card_id, state, utcnow() + 10 * SECOND)

    assert _ids(client.get("/cards/due")) == [str(card_id)]
    stats = client.get("/stats").json()
    assert (stats["due"], stats["next_due"]) == (1, None)


@pytest.mark.anyio
@pytest.mark.parametrize("state", LEARNING_STATES, ids=["learning", "relearning"])
async def test_a_learning_card_due_in_10_s_is_served_now_over_mcp(engine, state):  # AC 1
    with Session(engine) as session:
        [card_id] = _add(session, "step", now=utcnow())
        _put(session, card_id, state, utcnow() + 10 * SECOND)

    async with mcp_client(engine) as client:
        due = (await client.call_tool("due_cards", {})).structured_content["result"]
        stats = (await client.call_tool("deck_stats", {})).structured_content
    assert [c["id"] for c in due] == [str(card_id)]
    assert (stats["due"], stats["next_due"]) == (1, None)


def test_a_learning_card_due_in_20_s_is_next_due_15_s_before_its_due(client):  # AC 2
    with Session(client.app.state.engine) as session:
        [card_id] = _add(session, "step", now=utcnow())
        due = _put(session, card_id, fsrs.State.Relearning, utcnow() + 20 * SECOND).due

    assert _ids(client.get("/cards/due")) == []
    stats = client.get("/stats").json()
    next_due = datetime.fromisoformat(stats["next_due"])
    assert (stats["due"], next_due) == (0, due - deck.LEARNING_LEAD)
    served = _ids(client.get("/cards/due", params={"at": next_due.isoformat()}))
    assert served == [str(card_id)]


# --- AC 3: reviews and sibling holds keep their exact time --------------------------------------


def test_a_review_card_due_in_10_s_waits_for_its_due(session):  # AC 3
    [card_id] = _add(session, "review", now=NOW)
    due = _put(session, card_id, fsrs.State.Review, NOW + 10 * SECOND).due

    assert _due_ids(session, NOW) == []
    stats = deck.stats(session, USER, now=NOW)
    assert (stats.due, stats.next_due) == (0, due)


def _pair(session: Session, now: datetime) -> tuple[UUID, UUID]:
    """A basic note with both directions: (card A, card B)."""
    note = NoteCreate(type="basic", fields={"front": "chien", "back": "dog"})
    [read] = deck.add_notes(session, USER, [note], now=now - 30 * DAY).added
    a, b = read.cards
    return a.id, b.id


def _reviewed(session: Session, card_id: UUID, at: datetime) -> None:
    session.add(ReviewLog(user_id=USER, card_id=card_id, rating=Rating.good, reviewed_at=at))
    session.commit()


def test_a_sibling_hold_ending_in_10_s_is_not_shortened(session):  # AC 3
    a, b = _pair(session, NOW)
    _put(session, a, fsrs.State.Review, NOW + 10 * DAY)
    hold_end = NOW + 10 * SECOND
    _reviewed(session, a, hold_end - deck.SIBLING_BURY)  # holds B until now + 10 s
    _put(session, b, fsrs.State.Review, NOW - DAY)

    assert _due_ids(session, NOW) == []
    stats = deck.stats(session, USER, now=NOW)
    assert (stats.due, stats.next_due) == (0, hold_end)
    assert _due_ids(session, hold_end) == [b]


# --- AC 4, 5: siblings and order ----------------------------------------------------------------


def test_a_relearning_card_in_its_lead_wins_its_note_over_a_due_sibling(session):  # AC 4
    a, b = _pair(session, NOW)
    a_due = _put(session, a, fsrs.State.Relearning, NOW + 10 * SECOND).due
    _reviewed(session, a, NOW - MINUTE)  # holds B until A's due
    _put(session, b, fsrs.State.Review, NOW - DAY)

    assert _due_ids(session, NOW) == [a]
    assert deck.stats(session, USER, now=NOW).due == 1
    [note] = deck.list_notes(session, USER, now=NOW)
    assert (note.next.card_id, note.next.ready_at) == (a, a_due - deck.LEARNING_LEAD)


def test_a_relearning_card_in_its_lead_comes_before_due_reviews_and_new_cards(client):  # AC 5
    now = utcnow()
    with Session(client.app.state.engine) as session:
        relearn, overdue, new = _add(session, "relearn", "overdue", "new", now=now)
        _put(session, relearn, fsrs.State.Relearning, now + 10 * SECOND)
        _put(session, overdue, fsrs.State.Review, now - DAY)

    assert _ids(client.get("/cards/due")) == [str(relearn), str(overdue), str(new)]


# --- AC 6: FSRS schedules a step answered 10 s early like one answered on time -------------------


def _relearning_deck(due: datetime) -> tuple[Session, UUID]:
    """A fresh deck holding one relearning card due at `due`, last reviewed 10 min before."""
    engine = make_engine("sqlite://")
    add_user(engine, USER_EMAIL, USER)
    session = Session(engine)
    [card_id] = _add(session, "step", now=due)
    _put(session, card_id, fsrs.State.Relearning, due)
    return session, card_id


def _schedule(session: Session, card_id: UUID, reviewed_at: datetime) -> tuple:
    """What FSRS decided: memory state, step and the interval from the review."""
    card = session.get(Card, card_id)
    session.refresh(card)
    return card.stability, card.difficulty, card.state, card.step, card.due - reviewed_at


def test_answering_a_step_10_s_early_schedules_it_like_answering_on_time():  # AC 6
    due, early = NOW, NOW - 10 * SECOND
    early_deck, early_id = _relearning_deck(due)
    on_time_deck, on_time_id = _relearning_deck(due)
    fresh_deck, fresh_id = _relearning_deck(due)
    with early_deck, on_time_deck, fresh_deck:
        deck.review_card(early_deck, USER, early_id, Rating.good, now=early, rng=Random(7))
        deck.review_card(on_time_deck, USER, on_time_id, Rating.good, now=due, rng=Random(7))
        assert _schedule(early_deck, early_id, early) == _schedule(on_time_deck, on_time_id, due)

        log = early_deck.exec(select(ReviewLog).where(ReviewLog.card_id == early_id)).one()
        assert (log.reviewed_at, log.due_before) == (early, due)

        # `replace_last` restores the card as it was before (old due included) and reschedules
        # it from the review's own time: the same as rating `again` 10 s early in the first place.
        _, previous = deck.replace_last_review(
            early_deck, USER, early_id, Rating.again, now=early + MINUTE, rng=Random(7)
        )
        deck.review_card(fresh_deck, USER, fresh_id, Rating.again, now=early, rng=Random(7))
        assert previous == Rating.good
        assert _schedule(early_deck, early_id, early) == _schedule(fresh_deck, fresh_id, early)
        early_deck.refresh(log)
        assert (log.rating, log.reviewed_at, log.due_before) == (Rating.again, early, due)


# --- AC 7: the ladder only sees `due` and `next_due` move ---------------------------------------


def test_a_step_entering_its_lead_moves_only_due_and_next_due(session):  # AC 7
    _at_risk(session, 11)
    [failed] = _started(session, 1, 10.0, MIDNIGHT - 5 * DAY, due=at(9), prefix="failed")
    _new(session, 2)
    step_due = deck.review_card(session, USER, failed, Rating.again, now=at(9)).due  # today
    inside = step_due - 10 * SECOND
    before, after = _stats(session, inside - 16 * SECOND), _stats(session, inside)

    unchanged = ("reviews_total", "reviews_done", "at_risk_total", "at_risk_done", "due_new")
    assert after.model_dump(include=set(unchanged)) == before.model_dump(include=set(unchanged))
    assert after.due == before.due + 1
    assert before.next_due == step_due - deck.LEARNING_LEAD and after.next_due != before.next_due
    assert failed in _due_ids(session, inside) and failed not in _due_ids(
        session, inside - 16 * SECOND
    )
    assert before.at_risk_total and before.due_new  # sanity: the counts are not all zero


def test_the_lead_is_15_seconds():  # AC 8 (the single definition is checked in review)
    assert deck.LEARNING_LEAD == timedelta(seconds=15)
