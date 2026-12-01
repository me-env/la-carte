"""Spec 035: `GET /cards/curves`, the memory state behind the caught-up chart."""

from datetime import UTC, datetime, timedelta
from uuid import UUID

from conftest import USER, add_user
from sqlmodel import Session

from la_carte_api import deck
from la_carte_api.models import Card, Direction, NoteCreate, Rating

T0 = datetime(2026, 11, 1, 8, tzinfo=UTC)
ONE_WAY = [Direction(prompt=["front"])]


def _card(session: Session, front: str, user_id: UUID = USER) -> UUID:
    note = NoteCreate(type="basic", fields={"front": front, "back": "b"}, directions=ONE_WAY)
    return deck.add_notes(session, user_id, [note]).added[0].cards[0].id


def _review(session: Session, card_id: UUID, days: float, rating: str = "good") -> None:
    deck.review_card(session, USER, card_id, Rating(rating), now=T0 + timedelta(days=days))


def test_reviewed_cards_newest_first_with_their_reviews_ascending(session):  # AC 1, 4
    chat, chien, _never = _card(session, "chat"), _card(session, "chien"), _card(session, "x")
    _review(session, chat, 0, "again")
    _review(session, chien, 1)
    _review(session, chat, 2)

    curves = deck.curves(session, USER)

    assert curves.decay == 0.1542
    assert [c.id for c in curves.cards] == [chat, chien]  # never-reviewed card absent
    first = curves.cards[0]
    stored = session.get(Card, chat)
    assert (first.stability, first.last_review) == (stored.stability, T0 + timedelta(days=2))
    new, again = first.reviews
    assert (new.reviewed_at, new.rating) == (T0, Rating.again)
    assert (new.stability_before, new.last_review_before) == (None, None)  # was new
    assert again.reviewed_at == T0 + timedelta(days=2)
    assert again.stability_before > 0 and again.last_review_before == T0


def test_same_last_review_orders_by_id(session):  # AC 1
    ids = [_card(session, front) for front in ("a", "b", "c")]
    for card_id in ids:
        _review(session, card_id, 0)
    assert [c.id for c in deck.curves(session, USER).cards] == sorted(ids)


def test_since_keeps_cards_reviewed_since(session):  # AC 2
    old, recent = _card(session, "old"), _card(session, "recent")
    _review(session, old, 0)
    _review(session, recent, 0)
    _review(session, recent, 3)
    since = datetime.fromisoformat("2026-11-04T09:00:00+01:00")  # = T0 + 3 d, in UTC
    curves = deck.curves(session, USER, since=since)
    assert [c.id for c in curves.cards] == [recent]
    assert len(curves.cards[0].reviews) == 2  # `since` filters cards, not reviews


def test_from_keeps_only_reviews_in_the_window_but_every_card(session):  # AC 3
    old, recent = _card(session, "old"), _card(session, "recent")
    _review(session, old, 0)
    _review(session, recent, 0)
    _review(session, recent, 40)
    curves = deck.curves(session, USER, from_=T0 + timedelta(days=10))
    by_id = {c.id: c for c in curves.cards}
    assert [r.reviewed_at for r in by_id[recent].reviews] == [T0 + timedelta(days=40)]
    assert by_id[old].reviews == [] and by_id[old].last_review == T0  # still drawn


def test_deleted_and_other_users_cards_are_absent(session):  # AC 5
    kept, gone = _card(session, "kept"), _card(session, "gone")
    other_user = add_user(session.get_bind(), "other@example.com")
    other = _card(session, "other", other_user)
    _review(session, kept, 0)
    _review(session, gone, 0)
    deck.review_card(session, other_user, other, Rating.good, now=T0)
    deck.delete_card(session, USER, gone)
    assert [c.id for c in deck.curves(session, USER).cards] == [kept]
    assert [c.id for c in deck.curves(session, other_user).cards] == [other]


def test_rest_returns_the_contract(client):  # AC 1-5
    note = client.post("/notes", json={"type": "basic", "fields": {"front": "chat", "back": "c"}})
    card_id = note.json()["cards"][0]["id"]
    assert client.post(f"/cards/{card_id}/review", json={"rating": "good"}).is_success

    body = client.get("/cards/curves").json()
    assert body["decay"] == 0.1542
    [card] = body["cards"]
    assert set(card) == {"id", "stability", "last_review", "reviews"}
    assert card["id"] == card_id
    [review] = card["reviews"]
    assert review["rating"] == "good"
    assert set(review) == {"reviewed_at", "rating", "stability_before", "last_review_before"}
    assert review["stability_before"] is None and review["last_review_before"] is None

    later = "2999-01-01T00:00:00+02:00"
    assert client.get("/cards/curves", params={"since": later}).json()["cards"] == []
    windowed = client.get("/cards/curves", params={"from": later}).json()["cards"]
    assert [(c["id"], c["reviews"]) for c in windowed] == [(card_id, [])]
    for name in ("since", "from"):
        assert client.get("/cards/curves", params={name: "yesterday"}).status_code == 422
