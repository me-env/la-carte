"""Spec 040a: `GET /cards/due?at=` serves the queue as it will be at `max(at, now)`.

REST runs on the real clock, so cards are placed relative to `utcnow()`."""

from datetime import UTC, datetime, timedelta

import fsrs
import pytest
from conftest import USER, mcp_client
from sqlmodel import Session

from la_carte_api import deck
from la_carte_api.models import (
    Card,
    CardCreate,
    NoteCreate,
    Rating,
    ReviewLog,
    utcnow,
)

HOUR = timedelta(hours=1)
DAY = timedelta(days=1)


def _put(session: Session, card: Card, state: fsrs.State, due: datetime, stability=10.0) -> Card:
    card.fsrs_state = state.value
    card.step = None if state == fsrs.State.Review else 0
    card.stability = stability
    card.difficulty = 5.0
    card.last_review = due - 5 * DAY
    card.due = due
    session.add(card)
    session.commit()
    session.refresh(card)
    return card


def _add(session: Session, *fronts: str, now: datetime) -> list[Card]:
    added = deck.add_cards(
        session, USER, [CardCreate(front=f, back=f) for f in fronts], now=now - 30 * DAY
    ).added
    return [session.get(Card, c.id) for c in added]


def _ids(response) -> list[str]:
    assert response.status_code == 200, response.text
    return [c["id"] for c in response.json()]


def _at(moment: datetime) -> dict[str, str]:
    return {"at": moment.isoformat()}


def test_at_serves_cards_due_by_then_in_queue_order_with_limit(client):  # AC 1
    now = utcnow()
    with Session(client.app.state.engine) as session:
        in_1h, in_3h, overdue, relearn = _add(
            session, "in 1h", "in 3h", "overdue", "relearn", now=now
        )
        in_1h = _put(session, in_1h, fsrs.State.Review, now + HOUR, stability=1.0)
        in_3h = _put(session, in_3h, fsrs.State.Review, now + 3 * HOUR)
        overdue = _put(session, overdue, fsrs.State.Review, now - DAY, stability=50.0)
        relearn = _put(session, relearn, fsrs.State.Relearning, now + 30 * timedelta(minutes=1))

        at = now + 2 * HOUR
        served = _ids(client.get("/cards/due", params=_at(at)))
        assert str(in_1h.id) in served and str(in_3h.id) not in served
        # The order is `_queue`'s at `at`: relearning first, then reviews by risk.
        assert served == [str(c.id) for c in deck.due_cards(session, USER, now=at)]
        assert served == [str(relearn.id), str(in_1h.id), str(overdue.id)]
        assert _ids(client.get("/cards/due")) == [str(overdue.id)]

        limited = _ids(client.get("/cards/due", params={**_at(at), "limit": 2}))
        assert limited == served[:2]


def test_a_buried_sibling_is_served_once_its_burial_ends_before_at(client):  # AC 1
    now = utcnow()
    with Session(client.app.state.engine) as session:
        [note] = deck.add_notes(
            session,
            USER,
            [NoteCreate(type="basic", fields={"front": "chien", "back": "dog"})],
            now=now - 30 * DAY,
        ).added
        reviewed, sibling = (session.get(Card, c.id) for c in note.cards)
        # `reviewed` was rated 5 h ago: its sibling is buried until now + 1 h.
        _put(session, reviewed, fsrs.State.Review, now + 10 * DAY)
        session.add(ReviewLog(user_id=USER, card_id=reviewed.id, rating=Rating.good,
                              reviewed_at=now - 5 * HOUR))  # fmt: skip
        session.commit()
        sibling_id = str(_put(session, sibling, fsrs.State.Review, now - DAY).id)

    assert _ids(client.get("/cards/due")) == []
    assert _ids(client.get("/cards/due", params=_at(now + 2 * HOUR))) == [sibling_id]


def test_a_past_or_missing_at_is_now_and_a_naive_at_is_utc(client):  # AC 2
    now = utcnow()
    with Session(client.app.state.engine) as session:
        due, in_1h = _add(session, "due", "in 1h", now=now)
        due_id = str(_put(session, due, fsrs.State.Review, now - DAY).id)
        _put(session, in_1h, fsrs.State.Review, now + HOUR)

    current = _ids(client.get("/cards/due"))
    assert current == [due_id]
    assert _ids(client.get("/cards/due", params=_at(now - 3 * DAY))) == current

    naive = (now + 2 * HOUR).replace(tzinfo=None)
    aware = _ids(client.get("/cards/due", params=_at(now + 2 * HOUR)))
    assert _ids(client.get("/cards/due", params=_at(naive))) == aware
    assert len(aware) == 2


def test_an_unparsable_at_is_422(client):  # AC 2
    assert client.get("/cards/due", params={"at": "abc"}).status_code == 422


def test_deck_due_cards_reads_at_as_max_of_at_and_now(session):  # AC 1-2, at the deck level
    now = datetime(2026, 12, 2, 12, tzinfo=UTC)
    due, in_1h = _add(session, "due", "in 1h", now=now)
    _put(session, due, fsrs.State.Review, now - DAY)
    _put(session, in_1h, fsrs.State.Review, now + HOUR)

    def ids(at):
        return [c.id for c in deck.due_cards(session, USER, now=now, at=at)]

    assert ids(None) == [due.id]
    assert ids(now - DAY) == [due.id]
    assert set(ids(now + 2 * HOUR)) == {due.id, in_1h.id}
    # Naive = UTC: 12:30 naive is past `now` + 30 min, not before the 1 h card in any zone.
    assert ids(datetime(2026, 12, 2, 12, 30)) == [due.id]
    assert set(ids(datetime(2026, 12, 2, 14))) == {due.id, in_1h.id}


@pytest.mark.anyio
async def test_mcp_due_cards_has_no_at(engine):  # AC 2
    async with mcp_client(engine) as client:
        tools = {tool.name: tool for tool in (await client.list_tools()).tools}
    assert "at" not in tools["due_cards"].input_schema["properties"]
