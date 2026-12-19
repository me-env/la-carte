"""The deck: every operation on notes and cards. REST routes and MCP tools are thin wrappers.

A note is one thing the user knows (typed, named fields); a card is one direction over its fields
(prompt fields -> answer fields) with its own FSRS state. Cards of a note are siblings (spec 014).
Public functions return the read schemas (`NoteRead`, `CardRead`) shared by REST and MCP.

Every user has their own deck (spec 030a): each function takes the caller's `user_id` right after
the session and only ever reads or writes that user's rows. Another user's id is "not found".
"""

import logging
from collections.abc import Iterable
from dataclasses import dataclass
from datetime import UTC, date, datetime, time, timedelta, tzinfo
from itertools import islice
from random import Random
from typing import Any, Literal
from urllib.parse import urlsplit
from uuid import UUID
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

import fsrs
from fsrs.scheduler import FUZZ_RANGES
from pydantic import ValidationError
from sqlalchemy import and_, exists, null, or_, update
from sqlalchemy.dialects.sqlite import insert
from sqlalchemy.engine import Engine
from sqlalchemy.orm import aliased
from sqlmodel import Session, case, col, delete, func, select

from la_carte_api import anki, geo, transit
from la_carte_api.models import (
    ACTIVE_REPORT,
    OWNED,
    ActivityEvent,
    ActivityEventIn,
    ActivityEventRead,
    ActivityIngest,
    AddCardsResult,
    AddNotesResult,
    AnkiCardCounts,
    AnkiDropped,
    AnkiImportReport,
    AnkiNoteCounts,
    AnkiNoteType,
    AnkiSample,
    AnkiScheduling,
    AnkiSkipped,
    AnkiSkipReason,
    ApiToken,
    AuthCode,
    Card,
    CardCreate,
    CardCurve,
    CardRead,
    CardState,
    CardUpdate,
    CurveReview,
    Curves,
    DeckStats,
    Direction,
    Feedback,
    FeedbackKind,
    FeedbackRead,
    FeedbackStatus,
    Identity,
    MeRead,
    Network,
    NetworkData,
    NetworkImport,
    NetworkImported,
    NetworkLine,
    NetworkMap,
    Note,
    NoteCreate,
    NoteNext,
    NoteRead,
    NoteType,
    NoteUpdate,
    Rating,
    Report,
    ReportCreate,
    ReportOutcome,
    ReportRead,
    ReportReason,
    ReportStatus,
    ReviewEntry,
    ReviewLog,
    Settings,
    StrugglingCard,
    TransitNetwork,
    User,
    utcnow,
)

# Fuzz is ours: `review_card` spreads review dues toward lighter days (spec 023).
_scheduler = fsrs.Scheduler(enable_fuzzing=False)
_rng = Random()
log = logging.getLogger(__name__)

_DAY = timedelta(days=1)

# After a card of a note is reviewed, its siblings are held for at most this long, and never past
# that card's own next due (user decision 2026-11-22: a weak note comes back sooner).
SIBLING_BURY = timedelta(hours=6)
LEARNING = (CardState.learning, CardState.relearning)  # never buried; wins within its note
# Spec 048: a (re)learning card is servable this long before its due, so Study never makes the user
# wait out a step's last seconds. FSRS counts whole days, so a learning step reviewed this early is
# scheduled the same way. Review cards keep their exact due.
LEARNING_LEAD = timedelta(seconds=15)

# Spec 038: a card's latest review can be replaced while at most this old; over REST the caller
# names it by its time, matched within REVIEW_MATCH.
REPLACE_WINDOW = timedelta(hours=24)
REVIEW_MATCH = timedelta(seconds=1)

# Spec 021: `Settings.new_cards_per_day` is the size M of the new-card steps the app shows
# (display only: nothing is held back). A stored 0 reads as the default.
MAX_MILESTONE = 200
DEFAULT_MILESTONE = 15
# The day's "At risk" step: started cards whose recall at local midnight was below
# AT_RISK_RECALL; the step exists only with at least AT_RISK_MIN of them (spec 021 decision 5.1).
AT_RISK_RECALL = 0.8
AT_RISK_MIN = 10

Side = tuple[str, ...]  # field names, in the type's field order
Way = tuple[Side, Side]  # (prompt, answer): a direction, normalized


@dataclass(frozen=True)
class NoteKind:
    fields: Side  # display order
    required: frozenset[str]
    key: Side  # duplicate key for `add_notes`
    default_directions: tuple[Way, ...]
    directions_hint: str  # shown when directions are missing
    prompts: frozenset[str] | None = None  # the allowed prompt fields; None = any field
    prompts_hint: str = ""  # shown when a prompt isn't allowed


NOTE_TYPES: dict[NoteType, NoteKind] = {
    NoteType.basic: NoteKind(
        fields=("front", "back"),
        required=frozenset({"front", "back"}),
        key=("front",),
        default_directions=((("front",), ("back",)), (("back",), ("front",))),
        directions_hint="e.g. front -> back",
    ),
    NoteType.person: NoteKind(
        fields=("photo", "name", "description"),
        required=frozenset({"name"}),
        key=("name",),
        default_directions=(),
        directions_hint="photo -> name + description, name -> photo + description, "
        "description -> name + photo",
    ),
    # Made by `add_network` only (spec 039): its cards are angles (`transit.ANGLES`).
    NoteType.station: NoteKind(
        fields=("name", "network"),
        required=frozenset({"name", "network"}),
        key=("name",),
        default_directions=(),
        directions_hint="",
    ),
    # Spec 056: place it (name -> position + map) or name it (position -> name + map).
    NoteType.location: NoteKind(
        fields=("name", "position", "map"),
        required=frozenset({"name", "position", "map"}),
        key=("name", "map"),
        default_directions=((("name",), ("position", "map")), (("position",), ("name", "map"))),
        directions_hint="name -> position + map, position -> name + map",
        prompts=frozenset({"name", "position"}),
        prompts_hint="name (place it on the map) or position (name it)",
    ),
}

# Person fields removed by spec 014a's amendment, both folded into `description`.
REMOVED_FIELDS: dict[NoteType, Side] = {NoteType.person: ("role", "context")}


class NotFound(LookupError):
    pass


class CardNotFound(NotFound):
    def __init__(self, card_id: UUID) -> None:
        super().__init__(f"No card with id {card_id}")


class NoteNotFound(NotFound):
    def __init__(self, note_id: UUID) -> None:
        super().__init__(f"No note with id {note_id}")


class NetworkNotFound(NotFound):
    def __init__(self, network: UUID | str) -> None:
        if isinstance(network, UUID):
            super().__init__(f"No network with id {network}")
        else:
            super().__init__(f"No network named '{network}' in the deck.")


class ReportNotFound(NotFound):
    def __init__(self, report_id: UUID) -> None:
        super().__init__(f"No report with id {report_id}")


class InvalidReport(ValueError):
    pass


class FeedbackNotFound(NotFound):
    def __init__(self, feedback_id: UUID) -> None:
        super().__init__(f"No feedback with id {feedback_id}")


class InvalidFeedback(ValueError):
    pass


class InvalidNote(ValueError):
    """A note, its fields or its directions break a rule. The message is written for an LLM
    reader and names the field or direction, never a field's value (photos are private)."""


class InvalidSetting(ValueError):
    """A deck setting outside its range (e.g. the new-card milestone not in 1-200)."""


class ReviewNotReplaceable(ValueError):
    """The card has no review that `replace_last_review` may replace (spec 038 decision 7)."""

    def __init__(self) -> None:
        super().__init__("This review can no longer be changed")


class UnknownTimeZone(ValueError):
    def __init__(self, name: str) -> None:
        super().__init__(f"Unknown time zone: {name}")


def time_zone(name: str) -> ZoneInfo:
    """The IANA time zone `name` (e.g. "Europe/Paris"), or `UnknownTimeZone`."""
    try:
        return ZoneInfo(name)
    # ValueError: malformed key ("../x"); OSError: e.g. a name too long for the file system.
    except (ZoneInfoNotFoundError, ValueError, OSError) as error:
        raise UnknownTimeZone(name) from error


# --- Validation (spec 014a rules 1-7) ----------------------------------------------------------


def _show(way: Way) -> str:
    prompt, answer = way
    return f"{' + '.join(prompt) or '(nothing)'} -> {' + '.join(answer) or '(nothing)'}"


def _clean_fields(note_type: NoteType, fields: dict[str, str]) -> dict[str, str]:
    """Trimmed values in the type's field order; an empty value means absent (rules 1-4)."""
    kind = NOTE_TYPES[note_type]
    for name in fields:
        _check_not_removed(note_type, name)
        if name not in kind.fields:
            raise InvalidNote(
                f"Unknown field {name!r} for a {note_type} note; its fields are: "
                f"{', '.join(kind.fields)}."
            )
    cleaned = {name: fields[name].strip() for name in kind.fields if name in fields}
    cleaned = {name: value for name, value in cleaned.items() if value}
    for name in kind.fields:
        if name in kind.required and name not in cleaned:
            raise InvalidNote(f"A {note_type} note needs the field {name!r}.")
    if "photo" in cleaned and not _is_http_url(cleaned["photo"]):
        raise InvalidNote("Field 'photo' must be a public http(s) URL, e.g. https://…/photo.jpg.")
    if note_type == NoteType.location:
        try:
            return geo.clean_fields(cleaned)
        except ValueError as error:
            raise InvalidNote(str(error)) from None
    return cleaned


def _is_http_url(value: str) -> bool:
    try:
        parts = urlsplit(value)
        return parts.scheme in ("http", "https") and bool(parts.hostname)
    except ValueError:  # e.g. a malformed IPv6 host
        return False


def _check_not_removed(note_type: NoteType, name: str) -> None:
    if name in REMOVED_FIELDS.get(note_type, ()):
        raise InvalidNote(
            f"Field {name!r} no longer exists for a {note_type} note: use description."
        )


def _way(note_type: NoteType, direction: Direction, fields: dict[str, str]) -> Way:
    """A direction checked and normalized (rule 5, amended): exactly one prompt field; the answer
    is every other field of the type, stored whole so a field set later shows up (empty ones are
    left out when shown). A given answer must be those fields: all of them, or the set ones."""
    kind = NOTE_TYPES[note_type]
    answer = direction.answer or []
    shown = _show((tuple(direction.prompt), tuple(answer)))
    for name in direction.prompt + answer:
        _check_not_removed(note_type, name)
        if name not in kind.fields:
            raise InvalidNote(
                f"Direction {shown}: unknown field {name!r}; a {note_type} note's fields are: "
                f"{', '.join(kind.fields)}."
            )
    if len(direction.prompt) != 1:
        raise InvalidNote(
            f"Direction {shown}: the prompt is exactly one field ({kind.directions_hint})."
        )
    if kind.prompts is not None and direction.prompt[0] not in kind.prompts:
        raise InvalidNote(f"Direction {shown}: a {note_type}'s prompt is {kind.prompts_hint}.")
    rest = tuple(f for f in kind.fields if f not in direction.prompt)
    way = (tuple(direction.prompt), rest)
    if direction.answer is not None and set(answer) not in (
        set(rest),
        {f for f in rest if f in fields},
    ):
        raise InvalidNote(f"Direction {shown}: the answer is every other field: {_show(way)}.")
    return way


def _ways(
    note_type: NoteType, directions: list[Direction] | None, fields: dict[str, str]
) -> list[Way]:
    """The note's directions: given ones, or the type's default when None (rules 5 and 7)."""
    kind = NOTE_TYPES[note_type]
    if directions is None:
        if not kind.default_directions:
            raise InvalidNote(
                f"Choose directions for this {note_type} note ({kind.directions_hint}): "
                "which field to show; the others are recalled."
            )
        return list(kind.default_directions)
    ways: list[Way] = []
    for direction in directions:
        way = _way(note_type, direction, fields)
        if way in ways:
            raise InvalidNote(f"Direction {_show(way)} is listed twice.")
        ways.append(way)
    if not ways:
        raise InvalidNote("A note needs at least one direction (a prompt field).")
    return ways


def _check_ways_use_fields(ways: Iterable[Way], fields: dict[str, str]) -> None:
    """Every direction's prompt field is set, and at least one of its answer fields (rule 6)."""
    for way in ways:
        prompt, answer = way
        for name in prompt:
            if name not in fields:
                raise InvalidNote(
                    f"Direction {_show(way)} uses field {name!r}, which is empty: set the "
                    "field, or remove the direction first."
                )
        if not any(name in fields for name in answer):
            raise InvalidNote(
                f"Direction {_show(way)} has nothing to recall: set {' or '.join(answer)}, "
                "or remove the direction first."
            )


# --- Reading -----------------------------------------------------------------------------------


def _way_of(card: Card) -> Way:
    return tuple(card.prompt), tuple(card.answer)


def _card_order(card: Card, note: Note) -> tuple:
    """Oldest first; cards created together follow the type's field order. A station's cards
    (angles, not fields) are never created together (`add_network`)."""
    if note.type == NoteType.station:
        return card.created_at, [], []
    fields = NOTE_TYPES[note.type].fields
    prompt, answer = _way_of(card)
    return card.created_at, [fields.index(f) for f in prompt], [fields.index(f) for f in answer]


def _note(session: Session, user_id: UUID, note_id: UUID) -> Note:
    note = session.get(Note, note_id)
    if note is None or note.user_id != user_id:
        raise NoteNotFound(note_id)
    return note


def _card(session: Session, user_id: UUID, card_id: UUID) -> Card:
    card = session.get(Card, card_id)
    if card is None or card.user_id != user_id:
        raise CardNotFound(card_id)
    return card


def _cards_of(session: Session, note: Note) -> list[Card]:
    cards = session.exec(select(Card).where(Card.note_id == note.id))
    return sorted(cards, key=lambda card: _card_order(card, note))


def _next_cards(session: Session, user_id: UUID, now: datetime) -> dict[UUID, NoteNext]:
    """Per note, the card Study serves first and when (spec 028), read from `_candidates`: the
    first card in queue order that is ready now, else the one ready earliest (ties: queue order).
    A note whose cards are all held by a report has no entry."""
    nexts: dict[UUID, NoteNext] = {}
    for card, _, ready in _candidates(session, user_id, now):
        current = nexts.get(card.note_id)
        if current is None or (current.ready_at > now and ready < current.ready_at):
            nexts[card.note_id] = NoteNext(card_id=card.id, ready_at=ready)
    return nexts


def _note_reads(
    session: Session, user_id: UUID, notes: list[Note], now: datetime | None = None
) -> list[NoteRead]:
    cards: dict[UUID, list[Card]] = {note.id: [] for note in notes}
    for card in session.exec(select(Card).where(col(Card.note_id).in_(list(cards)))):
        cards[card.note_id].append(card)
    nexts = _next_cards(session, user_id, now or utcnow())
    networks = _networks_of(session, user_id, notes)
    reads = []
    for note in notes:
        read = NoteRead.of(
            note,
            sorted(cards[note.id], key=lambda c, n=note: _card_order(c, n)),
            nexts.get(note.id),
        )
        if network := networks.get(note.fields.get("network", "")):
            station = transit.station_view(note.fields["network"], network[0], note.fields["name"])
            read = read.model_copy(update={"station": station})
        reads.append(read)
    return reads


Networks = dict[str, tuple[NetworkData, transit.Basemap | None, UUID]]


def _networks_of(session: Session, user_id: UUID, notes: Iterable[Note]) -> Networks:
    """The networks the station notes among `notes` belong to, by name, with their base map
    when mapped (spec 049) and their id (spec 051's place cards point at the network's map)."""
    names = {note.fields.get("network") for note in notes if note.type == NoteType.station}
    if not names:
        return {}
    rows = session.exec(
        select(TransitNetwork).where(
            TransitNetwork.user_id == user_id, col(TransitNetwork.name).in_(names)
        )
    )
    return {
        row.name: (
            NetworkData.model_validate(row.data),
            transit.mapped_base(row.bundled_name),
            row.id,
        )
        for row in rows
    }


def _card_reads(session: Session, user_id: UUID, rows: list[tuple[Card, Note]]) -> list[CardRead]:
    """`CardRead`s; a station card also gets `transit`, a location card `geo` (spec 056), both
    their text `front` / `back`."""
    networks = _networks_of(session, user_id, (note for _, note in rows))
    return [_card_read(card, note, networks) for card, note in rows]


def _card_read(card: Card, note: Note, networks: Networks) -> CardRead:
    read = CardRead.of(card, note)
    if note.type == NoteType.location:
        front, back = geo.card_text(card, note)
        shown = geo.card_geo(card, note)
        return read.model_copy(update={"geo": shown, "front": front, "back": back})
    if note.type != NoteType.station:
        return read
    name, network = note.fields.get("name", ""), note.fields.get("network", "")
    found = networks.get(network)
    view = found and transit.card_view(network, found[0], name, card.prompt, found[1], found[2])
    if not view:
        return read.model_copy(update={"front": name, "back": ""})
    shown, front, back = view
    return read.model_copy(update={"transit": shown, "front": front, "back": back})


def _matches(note: Note, needle: str) -> bool:
    """`needle` (trimmed, casefolded) is a substring of a field other than `photo`.

    Matched in Python, not SQL: SQLite's LIKE only folds ASCII case ("été" must find "Été")."""
    return any(needle in value.casefold() for name, value in note.fields.items() if name != "photo")


def list_notes(
    session: Session,
    user_id: UUID,
    query: str | None = None,
    type: NoteType | None = None,
    limit: int = 100,
    now: datetime | None = None,
) -> list[NoteRead]:
    """Newest first, optionally filtered by `type` and by `query` (see `_matches`)."""
    statement = select(Note).where(Note.user_id == user_id).order_by(col(Note.created_at).desc())
    if type is not None:
        statement = statement.where(Note.type == type)
    needle = (query or "").strip().casefold()
    notes = (note for note in session.exec(statement) if _matches(note, needle))
    return _note_reads(session, user_id, list(islice(notes, limit)), now)


def get_note(
    session: Session, user_id: UUID, note_id: UUID, now: datetime | None = None
) -> NoteRead:
    return _note_reads(session, user_id, [_note(session, user_id, note_id)], now)[0]


def list_cards(
    session: Session, user_id: UUID, query: str | None = None, limit: int = 100
) -> list[CardRead]:
    """Newest first: cards whose note matches `query` (same matching as `list_notes`)."""
    statement = (
        select(Card, Note)
        .join(Note, col(Card.note_id) == col(Note.id))
        .where(Card.user_id == user_id)
        .order_by(col(Card.created_at).desc())
    )
    needle = (query or "").strip().casefold()
    rows = ((card, note) for card, note in session.exec(statement) if _matches(note, needle))
    return _card_reads(session, user_id, list(islice(rows, limit)))


def get_card(session: Session, user_id: UUID, card_id: UUID) -> CardRead:
    card = _card(session, user_id, card_id)
    return _card_reads(session, user_id, [(card, _note(session, user_id, card.note_id))])[0]


# --- Writing notes -----------------------------------------------------------------------------


def _new_card(note: Note, way: Way, now: datetime) -> Card:
    prompt, answer = way
    return Card(
        user_id=note.user_id, note_id=note.id, prompt=list(prompt), answer=list(answer),
        created_at=now, updated_at=now, due=now,
    )  # fmt: skip


def _duplicate_key(note_type: NoteType, fields: dict[str, str]) -> tuple[NoteType, tuple[str, ...]]:
    key = NOTE_TYPES[note_type].key
    return note_type, tuple(fields.get(name, "").strip().casefold() for name in key)


def _add_notes(
    session: Session,
    user_id: UUID,
    notes: list[NoteCreate],
    now: datetime | None,
    skip_duplicates: bool,
) -> tuple[list[Note], list[Note]]:
    """(added, skipped) notes; all or nothing: an invalid note raises before anything is saved."""
    now = now or utcnow()
    existing: dict[tuple[NoteType, tuple[str, ...]], Note] = {}  # duplicate key -> oldest note
    if skip_duplicates:  # one personal deck: matching in Python is fine
        mine = select(Note).where(Note.user_id == user_id).order_by(col(Note.created_at))
        for note in session.exec(mine):
            existing.setdefault(_duplicate_key(note.type, note.fields), note)

    added: list[Note] = []
    skipped: list[Note] = []
    cards: list[Card] = []
    for i, new in enumerate(notes):
        try:
            if new.type == NoteType.station:
                raise InvalidNote(transit.STATION_NOTES)
            fields = _clean_fields(new.type, new.fields)
            ways = _ways(new.type, new.directions, fields)
            _check_ways_use_fields(ways, fields)
        except InvalidNote as error:
            raise InvalidNote(f"Note {i + 1}: {error}" if len(notes) > 1 else str(error)) from None
        key = _duplicate_key(new.type, fields)
        if skip_duplicates and key in existing:
            skipped.append(existing[key])
            continue
        note = Note(user_id=user_id, type=new.type, fields=fields, created_at=now, updated_at=now)
        cards += [_new_card(note, way, now) for way in ways]
        existing[key] = note
        added.append(note)
    session.add_all(added)
    session.flush()  # notes before their cards (foreign key; there is no ORM relationship)
    session.add_all(cards)
    session.commit()
    return added, skipped


def add_notes(
    session: Session,
    user_id: UUID,
    notes: list[NoteCreate],
    now: datetime | None = None,
    skip_duplicates: bool = False,
) -> AddNotesResult:
    """Adds notes with their cards, due immediately. With `skip_duplicates`, a note whose type and
    duplicate key (basic: front, person: name, location: name + map; trimmed, casefolded) match
    an existing note or an earlier one of the same call is not added; the matching note is
    reported in `skipped`."""
    added, skipped = _add_notes(session, user_id, notes, now, skip_duplicates)
    return AddNotesResult(
        added=_note_reads(session, user_id, added, now),
        skipped=_note_reads(session, user_id, skipped, now),
    )


def update_note(
    session: Session,
    user_id: UUID,
    note_id: UUID,
    changes: NoteUpdate,
    now: datetime | None = None,
) -> NoteRead:
    """`fields` merge key by key ("" clears). `directions` is the full desired set: kept ones keep
    their card (id, FSRS state), new ones become cards due now, missing ones are deleted (their
    review history stays)."""
    now = now or utcnow()
    note = _note(session, user_id, note_id)
    if note.type == NoteType.station:
        raise InvalidNote(transit.STATION_NOTES)
    cards = {_way_of(card): card for card in _cards_of(session, note)}
    fields = _clean_fields(note.type, {**note.fields, **(changes.fields or {})})
    if changes.directions is None:
        ways = list(cards)
    else:
        ways = _ways(note.type, changes.directions, fields)
    _check_ways_use_fields(ways, fields)

    note.fields = fields  # a new dict: JSON columns don't track in-place changes
    note.updated_at = now
    for way, card in cards.items():
        if way not in ways:
            session.delete(card)
    session.add_all(_new_card(note, way, now) for way in ways if way not in cards)
    session.commit()
    return get_note(session, user_id, note_id, now)


def add_direction(
    session: Session,
    user_id: UUID,
    note_id: UUID,
    direction: Direction,
    now: datetime | None = None,
) -> NoteRead:
    """A new card for the note, due now."""
    note = _note(session, user_id, note_id)
    if note.type == NoteType.station:
        raise InvalidNote(transit.STATION_NOTES)
    current = [_way_of(card) for card in _cards_of(session, note)]
    if (way := _way(note.type, direction, note.fields)) in current:
        raise InvalidNote(f"This note already has the direction {_show(way)}.")
    directions = [Direction(prompt=list(p), answer=list(a)) for p, a in [*current, way]]
    return update_note(session, user_id, note_id, NoteUpdate(directions=directions), now)


def remove_direction(session: Session, user_id: UUID, card_id: UUID) -> NoteRead:
    """Deletes one card of a note (its review history stays). Refuses the note's last card."""
    card = _card(session, user_id, card_id)
    note = _note(session, user_id, card.note_id)
    if len(_cards_of(session, note)) == 1:
        raise InvalidNote("This is the note's last card: delete the note instead (delete_note).")
    session.delete(card)
    session.commit()
    return get_note(session, user_id, note.id)


def delete_note(session: Session, user_id: UUID, note_id: UUID) -> None:
    """Deletes the note and all its cards. Their ReviewLog rows stay (no foreign key), so past
    study days still count for stats."""
    note = _note(session, user_id, note_id)
    session.exec(delete(Card).where(col(Card.note_id) == note.id))
    session.delete(note)
    session.commit()


# --- Cards (compatibility layer: front/back, spec 014a) ----------------------------------------


def add_cards(
    session: Session,
    user_id: UUID,
    cards: list[CardCreate],
    now: datetime | None = None,
    skip_duplicates: bool = False,
) -> AddCardsResult:
    """Adds `basic` notes `front -> back` and returns their cards. With `skip_duplicates`, a front
    matching an existing basic note's front (or an earlier card of the call), ignoring case and
    surrounding whitespace, is skipped and that note's first card is reported instead."""
    notes = [
        NoteCreate(
            type=NoteType.basic,
            fields={"front": c.front, "back": c.back},
            directions=[Direction(prompt=["front"], answer=["back"])],
        )
        for c in cards
    ]
    added, skipped = _add_notes(session, user_id, notes, now, skip_duplicates)

    def first_card(note: Note) -> CardRead:
        return CardRead.of(_cards_of(session, note)[0], note)

    return AddCardsResult(
        added=[first_card(n) for n in added], skipped=[first_card(n) for n in skipped]
    )


def update_card(session: Session, user_id: UUID, card_id: UUID, changes: CardUpdate) -> CardRead:
    """Edits what this card shows: `front` sets its prompt field, `back` its answer field, on the
    note (so siblings see it). A side showing several fields can't be edited this way."""
    card = _card(session, user_id, card_id)
    if _note(session, user_id, card.note_id).type == NoteType.station:
        raise InvalidNote(transit.STATION_NOTES)
    fields: dict[str, str] = {}
    for side, value, names in (
        ("front", changes.front, card.prompt),
        ("back", changes.back, card.answer),
    ):
        if value is None:
            continue
        if len(names) != 1:
            raise InvalidNote(
                f"This card's {side} shows several fields ({', '.join(names)}): edit the note "
                f"instead (PATCH /notes/{card.note_id}, or the update_note tool)."
            )
        fields[names[0]] = value
    update_note(session, user_id, card.note_id, NoteUpdate(fields=fields))
    return get_card(session, user_id, card_id)


def delete_card(session: Session, user_id: UUID, card_id: UUID) -> None:
    """Removes this direction; the note goes too if it was its last card. Review history stays."""
    card = _card(session, user_id, card_id)
    note = _note(session, user_id, card.note_id)
    if len(_cards_of(session, note)) == 1:
        delete_note(session, user_id, note.id)
    else:
        remove_direction(session, user_id, card_id)


# --- Transit networks (spec 039) ---------------------------------------------------------------


def _user_networks(session: Session, user_id: UUID) -> list[TransitNetwork]:
    return list(session.exec(select(TransitNetwork).where(TransitNetwork.user_id == user_id)))


def _network_named(session: Session, user_id: UUID, name: str) -> TransitNetwork | None:
    key = name.strip().casefold()
    return next((n for n in _user_networks(session, user_id) if n.name.casefold() == key), None)


def _station_notes(session: Session, user_id: UUID, network: str) -> list[Note]:
    notes = session.exec(select(Note).where(Note.user_id == user_id, Note.type == NoteType.station))
    return [note for note in notes if note.fields.get("network") == network]


def _network_cards(session: Session, user_id: UUID) -> dict[str, int]:
    """network name -> how many cards its station notes have."""
    counts: dict[str, int] = {}
    rows = session.exec(
        select(Note.fields, func.count(col(Card.id)))
        .join(Card, col(Card.note_id) == col(Note.id))
        .where(Note.user_id == user_id, Note.type == NoteType.station)
        .group_by(col(Note.id))
    )
    for fields, cards in rows:
        counts[fields["network"]] = counts.get(fields["network"], 0) + cards
    return counts


def _network(
    name: str, data: NetworkData, row: TransitNetwork | None, cards: dict[str, int]
) -> Network:
    return Network(
        id=row.id if row else None,
        name=name,
        city=data.city,
        bundled=transit.bundled_name(name) is not None,
        in_deck=row is not None,
        source=data.source,
        licence=data.licence,
        attribution=data.attribution,
        stations=len(data.stations),
        lines=[
            NetworkLine(
                **transit.line_view(line).model_dump(),
                stations=len({name for path in line.paths for name in path}),
            )
            for line in data.lines
        ],
        angles=row.angles if row else None,
        lines_chosen=row.lines_chosen if row else None,
        cards=cards.get(name, 0) if row else 0,
        map=transit.mapped_base(row.bundled_name if row else transit.bundled_name(name))
        is not None,
    )


def list_networks(session: Session, user_id: UUID) -> list[Network]:
    """Every bundled network (bundle order), then the deck's other networks by name. A network
    in the deck shows the data it was imported with."""
    mine = {row.name.casefold(): row for row in _user_networks(session, user_id)}
    cards = _network_cards(session, user_id)
    networks = []
    for name, data in transit.bundle().items():
        row = mine.pop(name.casefold(), None)
        stored = NetworkData.model_validate(row.data) if row else data
        networks.append(_network(row.name if row else name, stored, row, cards))
    for row in sorted(mine.values(), key=lambda row: row.name.casefold()):
        networks.append(_network(row.name, NetworkData.model_validate(row.data), row, cards))
    return networks


def _not_bundled(name: str) -> transit.InvalidNetwork:
    return transit.InvalidNetwork(
        f"No bundled network named '{name}'. Bundled: {', '.join(transit.BUNDLE)}. For another "
        "network, pass data built from official open data."
    )


def add_network(
    session: Session, user_id: UUID, request: NetworkImport, now: datetime | None = None
) -> tuple[NetworkImported, bool]:
    """Adds the network or makes the deck match it again (decision 6); whether it was created.

    Data used: `request.data`, else the current bundle when the name is bundled, else the data
    stored with the deck's network. One `station` note per station with a card; per station a
    `neighbours` card per chosen line (on a mapped network, spec 049: one `map` card instead)
    and a `lines` card when 2+ lines serve it, and a `place` card (spec 051, mapped networks
    only). Kept cards keep their id and schedule, also when
    a station's cards switch between strips and map (`_switch_form`); new ones are due now,
    created 1 ms apart in teaching order (decision 8); notes and cards no longer chosen are
    deleted (review history stays). Nothing is saved when the data or the choice breaks a rule
    (`transit.InvalidNetwork`)."""
    now = now or utcnow()
    name = transit.check_name(request.network)
    row = _network_named(session, user_id, name)
    bundled = transit.bundled_name(name)
    if request.data is not None:
        data, source = request.data, None
    elif bundled:
        data, source = transit.bundle()[bundled], bundled
    elif row:
        data, source = NetworkData.model_validate(row.data), row.bundled_name
    else:
        raise _not_bundled(name)
    name = row.name if row else (bundled or name)
    data, warnings = transit.validate(data)
    mapped = transit.mapped_base(source) is not None
    lines = transit.check_choice(
        name, data, request.angles, request.lines, mapped, sent_data=request.data is not None
    )
    angles = [angle for angle in transit.ANGLES if angle in request.angles]
    wanted = transit.plan(data, angles, lines, mapped=mapped)

    notes = {note.fields["name"]: note for note in _station_notes(session, user_id, name)}
    cards: dict[UUID, dict[tuple[str, ...], Card]] = {note.id: {} for note in notes.values()}
    for card in session.exec(select(Card).where(col(Card.note_id).in_(list(cards)))):
        cards[card.note_id][tuple(card.prompt)] = card
    line_order = [line.line for line in data.lines]
    for station, note in notes.items():
        prompts = [tuple(prompt) for name, prompt in wanted if name == station]
        _switch_form(cards[note.id], prompts, line_order, now)

    notes_removed = cards_removed = 0
    kept = {(station, tuple(prompt)) for station, prompt in wanted}
    for station, note in notes.items():
        prompts = {prompt for name, prompt in kept if name == station}
        for prompt, card in cards[note.id].items():
            if prompt not in prompts:
                session.delete(card)
                cards_removed += 1
        if not prompts:
            session.delete(note)
            notes_removed += 1

    new_notes: list[Note] = []
    new_cards: list[Card] = []
    for station, prompt in wanted:
        note = notes.get(station)
        if note is not None and tuple(prompt) in cards.get(note.id, {}):
            continue
        created = now + len(new_cards) * timedelta(milliseconds=1)
        if note is None:
            fields = {"name": station, "network": name}
            note = Note(user_id=user_id, type=NoteType.station, fields=fields,
                        created_at=created, updated_at=created)  # fmt: skip
            notes[station] = note
            new_notes.append(note)
        new_cards.append(
            Card(
                user_id=user_id,
                note_id=note.id,
                prompt=prompt,
                answer=[],
                created_at=created,
                updated_at=created,
                due=now,
            )  # fmt: skip
        )

    created = row is None
    row = row or TransitNetwork(user_id=user_id, name=name, data={}, angles=[], created_at=now)
    row.bundled_name = source
    row.data = data.model_dump()
    row.angles = angles
    row.lines_chosen = lines
    row.updated_at = now
    session.add(row)
    session.add_all(new_notes)
    session.flush()  # notes before their cards (foreign key; there is no ORM relationship)
    session.add_all(new_cards)
    session.commit()
    network = _network(name, data, row, _network_cards(session, user_id))
    imported = NetworkImported(
        network=network,
        notes_added=len(new_notes),
        notes_removed=notes_removed,
        cards_added=len(new_cards),
        cards_removed=cards_removed,
        new=new_card_count(session, user_id),
        warnings=warnings,
    )
    return imported, created


def _switch_form(
    cards: dict[tuple[str, ...], Card],
    wanted: list[tuple[str, ...]],
    line_order: list[str],
    now: datetime,
) -> None:
    """Spec 049 decision 10: when a station's `neighbours` cards must change form (strip cards
    -> its `map` card, or back), one old-form card takes the new prompt and keeps its id,
    schedule and history (`_kept_on_switch`); `add_network` then deletes the other old-form
    cards as no longer wanted. Map -> strips: the map card becomes the strip card of the
    station's first chosen line. `cards` (prompt -> card) is updated in place."""
    strips = [p for p in cards if p[0] == transit.NEIGHBOURS]
    to_map = (transit.MAP,) in wanted and (transit.MAP,) not in cards and strips
    first_strip = next((p for p in wanted if p[0] == transit.NEIGHBOURS), None)
    to_strip = first_strip and (transit.MAP,) in cards and not strips
    if to_map:
        strips.sort(key=lambda p: line_order.index(p[1]) if p[1] in line_order else len(line_order))
        old, new = _kept_on_switch([cards[p] for p in strips]), (transit.MAP,)
    elif to_strip:
        old, new = cards[transit.MAP,], first_strip
    else:
        return
    del cards[tuple(old.prompt)]
    old.prompt, old.updated_at = list(new), now
    cards[new] = old


def _kept_on_switch(old_form: list[Card]) -> Card:
    """The card whose schedule a station keeps when its cards change form (spec 049 decision
    10, open owner question 1: a default the owner may change). The weakest: the reviewed card
    with the lowest stability, which comes due first; none reviewed: the first one given
    (network line order)."""
    reviewed = [card for card in old_form if card.last_review is not None]
    return min(reviewed, key=lambda card: card.stability or 0.0) if reviewed else old_form[0]


def sync_station_maps(engine: Engine) -> None:
    """Spec 049 decision 11, at API start: a bundled network whose station cards are in the
    wrong form for its map data (strip cards on a mapped network, map cards on an unmapped one)
    is re-imported with its stored choice, which converts them (`_switch_form`). Idempotent. A
    network whose check or import fails (e.g. a broken base map file) is logged and skipped;
    this never stops the start."""
    with Session(engine) as session:
        rows = session.exec(
            select(TransitNetwork).where(col(TransitNetwork.bundled_name).is_not(None))
        ).all()
        todo = [(row.id, row.user_id) for row in rows if transit.NEIGHBOURS in row.angles]
    for network_id, user_id in todo:
        with Session(engine) as session:
            row = session.get(TransitNetwork, network_id)
            try:
                if not _wrong_form(session, row):
                    continue
                request = NetworkImport(network=row.name, angles=row.angles, lines=row.lines_chosen)
                add_network(session, user_id, request)
            except Exception as error:  # noqa: BLE001 - one broken network must not stop the start
                session.rollback()
                log.warning("network_sync_failed %s %s", network_id, error)


def _wrong_form(session: Session, row: TransitNetwork) -> bool:
    mapped = transit.mapped_base(row.bundled_name) is not None
    notes = [note.id for note in _station_notes(session, row.user_id, row.name)]
    prompts = session.exec(select(Card.prompt).where(col(Card.note_id).in_(notes)))
    wrong = [transit.NEIGHBOURS] if mapped else [transit.MAP]
    return any(prompt[: len(wrong)] == wrong for prompt in prompts)


def network_map(session: Session, user_id: UUID, network_id: UUID) -> NetworkMap:
    """The whole map of the user's network (spec 051), the one every `place` card points at.
    `NetworkNotFound` for an unknown id, another user's network, or one without our map data."""
    row = session.get(TransitNetwork, network_id)
    if row is None or row.user_id != user_id or transit.mapped_base(row.bundled_name) is None:
        raise NetworkNotFound(network_id)
    return transit.network_map(row.bundled_name)


def remove_network(session: Session, user_id: UUID, network: UUID | str) -> None:
    """Deletes the network (by id, or by name in any case) with its station notes and their
    cards. Review history stays."""
    if isinstance(network, UUID):
        row = session.get(TransitNetwork, network)
        row = row if row and row.user_id == user_id else None
    else:
        row = _network_named(session, user_id, network)
    if row is None:
        raise NetworkNotFound(network)
    notes = [note.id for note in _station_notes(session, user_id, row.name)]
    session.exec(delete(Card).where(col(Card.note_id).in_(notes)))
    session.exec(delete(Note).where(col(Note.id).in_(notes)))
    session.delete(row)
    session.commit()


# --- Studying ----------------------------------------------------------------------------------


def _candidates(
    session: Session, user_id: UUID, now: datetime
) -> list[tuple[Card, Note, datetime]]:
    """Every card not held, with the time it becomes servable, in queue order.

    A sibling's latest review at `t` buries a card until `min(t + SIBLING_BURY, sibling.due)`:
    never longer than until that sibling is due again (its own reviews don't bury it). The
    sibling's current `due` is the one set by that latest review. A (re)learning card is never
    buried, and is ready `LEARNING_LEAD` before its due (spec 048): a card the user failed comes
    back without a last-seconds wait. Order: a (re)learning card, then
    the review most at risk of being forgotten, then the oldest new card.
    Held cards (an active report, spec 015) are left out entirely: they don't bury siblings.
    `_queue` (Study) and `_next_cards` (`Note.next`, spec 028) both read this list."""
    held = set(session.exec(_held_card_ids(user_id)).all())
    recent: dict[UUID, datetime] = dict(
        session.exec(
            select(ReviewLog.card_id, func.max(ReviewLog.reviewed_at))
            .where(ReviewLog.user_id == user_id, col(ReviewLog.reviewed_at) > now - SIBLING_BURY)
            .group_by(col(ReviewLog.card_id))
        ).all()
    )
    rows = [
        (card, note)
        for card, note in session.exec(
            select(Card, Note)
            .join(Note, col(Card.note_id) == col(Note.id))
            .where(Card.user_id == user_id)
        )
        if card.id not in held
    ]
    # note -> [(recently reviewed card, the time until which it holds its siblings)]
    holds: dict[UUID, list[tuple[UUID, datetime]]] = {}
    for card, _ in rows:
        if card.id in recent:
            until = min(recent[card.id] + SIBLING_BURY, card.due)
            holds.setdefault(card.note_id, []).append((card.id, until))

    def ready_at(card: Card) -> datetime:
        if card.state in LEARNING:
            return card.due - LEARNING_LEAD
        return max([card.due, *(t for cid, t in holds.get(card.note_id, []) if cid != card.id)])

    def order(row: tuple[Card, Note]) -> tuple:
        """(Re)learning by due, then reviews lowest retrievability first, then new cards oldest
        first (specs 021, 022). Ties: earlier due, then `_card_order`, then id."""
        card, note = row
        if card.state in LEARNING:
            group, risk = 0, 0.0
        elif card.state == CardState.review:
            group, risk = 1, _scheduler.get_card_retrievability(card.to_fsrs(), now)
        else:
            group, risk = 2, 0.0
        return group, risk, card.due, *_card_order(card, note), str(card.id)

    return [(card, note, ready_at(card)) for card, note in sorted(rows, key=order)]


def _held_card_ids(user_id: UUID):
    """The user's cards held by an active report (spec 015), as a subquery."""
    return select(Report.card_id).where(
        Report.user_id == user_id, col(Report.status).in_(ACTIVE_REPORT)
    )


def _queue(
    session: Session, user_id: UUID, now: datetime
) -> tuple[list[tuple[Card, Note]], datetime | None]:
    """The servable queue and the next time a card not servable now becomes servable.

    Servable = ready (see `_candidates`; a (re)learning card `LEARNING_LEAD` before its due), at
    most one card per note: its first in queue order.
    The queue keeps that same order."""
    servable: list[tuple[Card, Note]] = []
    served_notes: set[UUID] = set()
    later: list[datetime] = []
    for card, note, ready in _candidates(session, user_id, now):
        if ready > now:
            later.append(ready)
        elif card.note_id not in served_notes:
            served_notes.add(card.note_id)
            servable.append((card, note))
    return servable, min(later, default=None)


def due_cards(
    session: Session, user_id: UUID, limit: int = 20, now: datetime | None = None
) -> list[CardRead]:
    """The servable queue (see `_queue`): what can be studied now."""
    queue, _ = _queue(session, user_id, now or utcnow())
    return _card_reads(session, user_id, queue[:limit])


def review_card(
    session: Session,
    user_id: UUID,
    card_id: UUID,
    rating: Rating,
    now: datetime | None = None,
    confidence: float | None = None,
    rng: Random | None = None,
) -> CardRead:
    """Reschedules the card from `rating` alone; `confidence` (0-1, optional) is only stored.
    A review interval of 3+ days moves to a lighter nearby day (`_balanced_due`, spec 023).
    Its siblings are then buried until its new due, at most `SIBLING_BURY` (see `_queue`)."""
    now = now or utcnow()
    card = _card(session, user_id, card_id)
    log = ReviewLog(
        user_id=user_id,
        card_id=card.id,
        rating=rating,
        reviewed_at=now,
        confidence=confidence,
        stability_before=card.stability,  # the memory state before this review: null when new
        last_review_before=card.last_review,
        state_before=card.fsrs_state,  # the rest of it, to replace this review (spec 038)
        step_before=card.step,
        difficulty_before=card.difficulty,
        due_before=card.due,
    )
    _schedule(session, card, rating, now, rng or _rng)
    session.add(log)
    session.commit()
    return get_card(session, user_id, card_id)


def replace_last_review(
    session: Session,
    user_id: UUID,
    card_id: UUID,
    rating: Rating,
    reviewed_at: datetime | None = None,
    now: datetime | None = None,
    confidence: float | None = None,
    rng: Random | None = None,
) -> tuple[CardRead, Rating]:
    """Replaces the card's latest review by one rated `rating` at the same time (spec 038): the
    card gets back its state from before that review and is rescheduled from `rating` at the
    review's `reviewed_at`; the `ReviewLog` row keeps its time and gets the new rating and
    `confidence`. Returns the card and the replaced rating.

    `ReviewNotReplaceable` when the card has no review, the latest is older than
    `REPLACE_WINDOW` or predates 038, or `reviewed_at` (when given) is not it within
    `REVIEW_MATCH`. Nothing changes then."""
    now = now or utcnow()
    card = _card(session, user_id, card_id)
    log = session.exec(
        select(ReviewLog)
        .where(ReviewLog.user_id == user_id, ReviewLog.card_id == card.id)
        .order_by(col(ReviewLog.reviewed_at).desc(), col(ReviewLog.id).desc())
        .limit(1)
    ).first()
    if (
        log is None
        or log.due_before is None
        or now - log.reviewed_at > REPLACE_WINDOW
        or (reviewed_at is not None and abs(reviewed_at - log.reviewed_at) > REVIEW_MATCH)
    ):
        raise ReviewNotReplaceable()
    previous = log.rating
    card.fsrs_state = log.state_before
    card.step = log.step_before
    card.stability = log.stability_before
    card.difficulty = log.difficulty_before
    card.due = log.due_before
    card.last_review = log.last_review_before
    _schedule(session, card, rating, log.reviewed_at, rng or _rng)
    if not _rewrite_if_latest(session, log, rating, confidence):  # a review landed meanwhile
        session.rollback()
        raise ReviewNotReplaceable()
    session.commit()
    return get_card(session, user_id, card_id), previous


def _rewrite_if_latest(
    session: Session, log: ReviewLog, rating: Rating, confidence: float | None
) -> bool:
    """Sets the log's rating and confidence only if it is still the card's latest review, in one
    statement: a review committed since `log` was read wins. Whether it was written."""
    other = aliased(ReviewLog)
    later = select(other.id).where(
        other.card_id == log.card_id,
        or_(
            other.reviewed_at > log.reviewed_at,
            and_(other.reviewed_at == log.reviewed_at, other.id > log.id),
        ),
    )
    result = session.exec(
        update(ReviewLog)
        .where(col(ReviewLog.id) == log.id, ~exists(later))
        .values(rating=rating, confidence=confidence)
        .execution_options(synchronize_session=False)
    )
    session.expire(log)
    return result.rowcount == 1


def _schedule(session: Session, card: Card, rating: Rating, at: datetime, rng: Random) -> None:
    """Applies `rating` given at `at` to the card's FSRS state; a review interval of 3+ days
    moves to a lighter nearby day (`_balanced_due`)."""
    scheduled, _ = _scheduler.review_card(card.to_fsrs(), rating.to_fsrs(), review_datetime=at)
    if scheduled.state == fsrs.State.Review:
        scheduled.due = _balanced_due(session, card, scheduled.due, at, rng)
    card.apply_fsrs(scheduled)


def _balance_window(interval: int) -> tuple[int, int]:
    """Days the due may move to around an FSRS `interval` (days): the library's fuzz window."""
    delta = 1.0 + sum(
        r["factor"] * max(min(float(interval), r["end"]) - r["start"], 0.0) for r in FUZZ_RANGES
    )
    hi = min(round(interval + delta), _scheduler.maximum_interval)
    return min(max(2, round(interval - delta)), hi), hi


def _day_weight(count: int, day: int) -> float:
    """Anki 24.11 load-balancer weight of moving to `day`, which has `count` other cards due."""
    return 1.0 if count == 0 else (1 / count) ** 2.15 * (1 / day) ** 3


def _day_loads(
    session: Session, user_id: UUID, card_id: UUID, now: datetime, lo: int, hi: int
) -> dict[int, int]:
    """The user's other cards due on each day `k` in `lo..hi`, day `k` being
    `(now + (k-1) d, now + k d]`."""
    dues = session.exec(
        select(Card.due).where(
            Card.user_id == user_id,
            col(Card.due) > now + (lo - 1) * _DAY,
            col(Card.due) <= now + hi * _DAY,
            col(Card.id) != card_id,
        )
    )
    loads = dict.fromkeys(range(lo, hi + 1), 0)
    for due in dues:
        loads[-((now - due) // _DAY)] += 1  # ceil((due - now) / 1 day)
    return loads


def _balanced_due(
    session: Session, card: Card, due: datetime, now: datetime, rng: Random
) -> datetime:
    """FSRS's `due` moved within `_balance_window`, weighted toward days with fewer cards due."""
    interval = (due - now).days
    if interval < 3:
        return due
    loads = _day_loads(session, card.user_id, card.id, now, *_balance_window(interval))
    weights = [_day_weight(count, day) for day, count in loads.items()]
    return now + rng.choices(list(loads), weights)[0] * _DAY


def stats(
    session: Session, user_id: UUID, now: datetime | None = None, tz: tzinfo = UTC
) -> DeckStats:
    """Deck counts at `now`. `due` / `next_due` / `due_new` follow the servable queue (burying
    applied); `total` / `new` count cards; `reviewed_today`, `new_today`, the ladder counts
    (`at_risk_*`, `reviews_*`), `streak` and `history` use calendar days in `tz` (specs 007, 021,
    024)."""
    now = now or utcnow()
    today = now.astimezone(tz).date()
    start_of_day, end_of_day = _local_midnight(today, tz), _local_midnight(today + _DAY, tz)

    first_today = _first_reviews_between(session, user_id, start_of_day, end_of_day)
    first_reviews = (
        select(func.min(ReviewLog.reviewed_at).label("first"))
        .where(ReviewLog.user_id == user_id)
        .group_by(col(ReviewLog.card_id))
        .subquery()
    )
    new_today = session.exec(
        select(func.count())
        .select_from(first_reviews)
        .where(first_reviews.c.first >= start_of_day, first_reviews.c.first < end_of_day)
    ).one()
    review_times = session.exec(
        select(ReviewLog.reviewed_at).where(
            ReviewLog.user_id == user_id, col(ReviewLog.reviewed_at) < end_of_day
        )
    )
    history_start, history = _history({t.astimezone(tz).date() for t in review_times}, today)
    streak, streak_start = _streak(history, history_start)
    queue, next_due = _queue(session, user_id, now)
    at_risk_total, at_risk_done = _at_risk(session, user_id, first_today, start_of_day)
    reviews_done = len(first_today) - new_today
    reviews_waiting = sum(
        c.last_review is not None and c.last_review < start_of_day for c, _ in queue
    )
    return DeckStats(
        total=session.exec(select(func.count()).where(Card.user_id == user_id)).one(),
        due=len(queue),
        new=new_card_count(session, user_id),
        reviewed_today=len(first_today),
        next_due=next_due,
        new_today=new_today,
        milestone=get_milestone(session, user_id),
        streak=streak,
        streak_start=streak_start,
        history_start=history_start,
        history=history,
        due_new=sum(card.last_review is None for card, _ in queue),
        at_risk_total=at_risk_total,
        at_risk_done=at_risk_done,
        reviews_total=reviews_done + reviews_waiting,
        reviews_done=reviews_done,
    )


def new_card_count(session: Session, user_id: UUID) -> int:
    """Never-reviewed cards (report-held ones included)."""
    return session.exec(
        select(func.count()).where(Card.user_id == user_id, col(Card.last_review).is_(None))
    ).one()


def _first_reviews_between(
    session: Session, user_id: UUID, start: datetime, end: datetime
) -> dict[UUID, ReviewLog]:
    """card id -> its first review in `[start, end)`, deleted cards included."""
    logs = session.exec(
        select(ReviewLog)
        .where(
            ReviewLog.user_id == user_id,
            col(ReviewLog.reviewed_at) >= start,
            col(ReviewLog.reviewed_at) < end,
        )
        .order_by(col(ReviewLog.reviewed_at), col(ReviewLog.id))
    )
    first: dict[UUID, ReviewLog] = {}
    for log in logs:
        first.setdefault(log.card_id, log)
    return first


def _was_at_risk(stability: float | None, last_review: datetime | None, at: datetime) -> bool:
    """A started card whose FSRS recall at `at` was below `AT_RISK_RECALL`."""
    if stability is None or last_review is None:
        return False
    # A fixed card_id: without one, `fsrs.Card` sleeps 1 ms to make a unique id (unused here).
    memory = fsrs.Card(card_id=0, stability=stability, last_review=last_review)
    return _scheduler.get_card_retrievability(memory, at) < AT_RISK_RECALL


def _at_risk(
    session: Session, user_id: UUID, first_today: dict[UUID, ReviewLog], start_of_day: datetime
) -> tuple[int, int]:
    """(at_risk_total, at_risk_done) of the day's snapshot (spec 021 decision 5.1): the cards at
    risk at `start_of_day`. A card reviewed today is judged by the state stored with its first
    review today (done, even if deleted since); any other card by its current state (waiting,
    unless held by a report). (0, 0) when fewer than `AT_RISK_MIN`."""
    done = sum(
        _was_at_risk(log.stability_before, log.last_review_before, start_of_day)
        for log in first_today.values()
    )
    started = session.exec(
        select(Card).where(
            Card.user_id == user_id,
            col(Card.last_review).is_not(None),
            col(Card.id).not_in(_held_card_ids(user_id)),
        )
    )
    waiting = sum(
        card.id not in first_today and _was_at_risk(card.stability, card.last_review, start_of_day)
        for card in started
    )
    total = done + waiting
    return (total, done) if total >= AT_RISK_MIN else (0, 0)


# --- New-card milestone (spec 021) ---------------------------------------------------------------


def get_milestone(session: Session, user_id: UUID) -> int:
    """The size M of the new-card steps the app shows: the stored setting, 15 when missing or 0."""
    settings = session.get(Settings, user_id)
    return (settings and settings.new_cards_per_day) or DEFAULT_MILESTONE


def set_milestone(session: Session, user_id: UUID, value: int) -> int:
    """Stores the new-card milestone size (1-200) for every client and returns it."""
    if not 1 <= value <= MAX_MILESTONE:
        raise InvalidSetting(f"new_card_milestone must be between 1 and {MAX_MILESTONE}.")
    settings = session.get(Settings, user_id) or Settings(user_id=user_id)
    settings.new_cards_per_day = value
    session.add(settings)  # inserts the user's row the first time
    session.commit()
    return value


# --- Reports (spec 015) -----------------------------------------------------------------------


def _report_read(session: Session, report: Report) -> ReportRead:
    card = session.get(Card, report.card_id)
    if card is None or card.user_id != report.user_id:
        return ReportRead.of(report, None)
    note = _note(session, card.user_id, card.note_id)
    return ReportRead.of(report, _card_reads(session, card.user_id, [(card, note)])[0])


def report_card(
    session: Session, user_id: UUID, card_id: UUID, body: ReportCreate, now: datetime | None = None
) -> tuple[ReportRead, bool]:
    """Opens a report on the card, which holds it out of study until the report is closed.
    Returns `(report, created)`: a `broken_photo` report is not duplicated while one is active."""
    now = now or utcnow()
    card = _card(session, user_id, card_id)
    if body.reason == ReportReason.broken_photo:
        active = session.exec(
            select(Report).where(
                Report.user_id == user_id,
                Report.card_id == card.id,
                Report.reason == body.reason,
                col(Report.status).in_(ACTIVE_REPORT),
            )
        ).first()
        if active:
            return _report_read(session, active), False
    report = Report(
        user_id=user_id, card_id=card.id, note_id=card.note_id, reason=body.reason,
        comment=body.comment, created_at=now, updated_at=now,
    )  # fmt: skip
    session.add(report)
    session.commit()
    return _report_read(session, report), True


ReportFilter = Literal["active", "all"] | ReportStatus


def list_reports(
    session: Session, user_id: UUID, status: ReportFilter = "active"
) -> list[ReportRead]:
    """Oldest first. `active` = open + waiting_user."""
    statement = select(Report).where(Report.user_id == user_id).order_by(col(Report.created_at))
    if status == "active":
        statement = statement.where(col(Report.status).in_(ACTIVE_REPORT))
    elif status != "all":
        statement = statement.where(Report.status == status)
    return [_report_read(session, report) for report in session.exec(statement)]


_OUTCOME_STATUS = {
    ReportOutcome.waiting_user: ReportStatus.waiting_user,
    ReportOutcome.fixed: ReportStatus.resolved,
    ReportOutcome.kept: ReportStatus.dismissed,
    ReportOutcome.deleted: ReportStatus.resolved,
}


def update_report(
    session: Session,
    user_id: UUID,
    report_id: UUID,
    outcome: ReportOutcome,
    note: str,
    now: datetime | None = None,
) -> ReportRead:
    """Records the agent's `note` as `resolution` and applies `outcome` (see `_OUTCOME_STATUS`).
    `deleted` deletes the card like `delete_card` (if it still exists). The card's schedule is
    never touched."""
    now = now or utcnow()
    report = session.get(Report, report_id)
    if report is None or report.user_id != user_id:
        raise ReportNotFound(report_id)
    if report.status not in ACTIVE_REPORT:
        raise InvalidReport(f"Report {report_id} is already {report.status}.")
    if not note.strip():
        raise InvalidReport("`note` is required: your question, or what you did.")
    report.status = _OUTCOME_STATUS[outcome]
    report.resolution = note.strip()
    report.updated_at = now
    if report.status != ReportStatus.waiting_user:
        report.resolved_at = now
    session.add(report)
    card = session.get(Card, report.card_id)
    if outcome == ReportOutcome.deleted and card and card.user_id == user_id:
        delete_card(session, user_id, report.card_id)  # commits the report too
    session.commit()
    return _report_read(session, report)


# --- Feedback (spec 025) ----------------------------------------------------------------------

FEEDBACK_MAX = 2000
FeedbackFilter = Literal["all"] | FeedbackStatus


def _feedback_read(session: Session, feedback: Feedback) -> FeedbackRead:
    sender = session.get(User, feedback.user_id)
    return FeedbackRead(**feedback.model_dump(), user_email=sender.email if sender else "")


def _save_feedback(session: Session, feedback: Feedback) -> FeedbackRead:
    session.add(feedback)
    session.commit()
    session.refresh(feedback)  # commit expires the row; model_dump doesn't reload it
    return _feedback_read(session, feedback)


def send_feedback(
    session: Session,
    user_id: UUID,
    message: str,
    kind: FeedbackKind = FeedbackKind.other,
    now: datetime | None = None,
) -> FeedbackRead:
    """Stores feedback for the developer (trimmed message, 1-2000 chars). Touches nothing else."""
    message = message.strip()
    if not message:
        raise InvalidFeedback("`message` is required: what went wrong, or what's missing.")
    if len(message) > FEEDBACK_MAX:
        raise InvalidFeedback(f"`message` is at most {FEEDBACK_MAX} characters.")
    feedback = Feedback(user_id=user_id, kind=kind, message=message, created_at=now or utcnow())
    return _save_feedback(session, feedback)


def list_feedback(
    session: Session,
    user_id: UUID,
    status: FeedbackFilter = "open",
    owner_email: str | None = None,
) -> list[FeedbackRead]:
    """Oldest first: the user's own feedback, or everyone's for the owner (spec 030a)."""
    statement = select(Feedback).order_by(col(Feedback.created_at))
    if not is_owner(session, user_id, owner_email):
        statement = statement.where(Feedback.user_id == user_id)
    if status != "all":
        statement = statement.where(Feedback.status == status)
    return [_feedback_read(session, feedback) for feedback in session.exec(statement)]


def close_feedback(
    session: Session,
    user_id: UUID,
    feedback_id: UUID,
    note: str | None = None,
    now: datetime | None = None,
    owner_email: str | None = None,
) -> FeedbackRead:
    """Marks open feedback as done; a blank `note` is stored as no resolution. The owner may
    close anyone's (spec 030a)."""
    feedback = session.get(Feedback, feedback_id)
    if feedback is None or (
        feedback.user_id != user_id and not is_owner(session, user_id, owner_email)
    ):
        raise FeedbackNotFound(feedback_id)
    if feedback.status == FeedbackStatus.done:
        raise InvalidFeedback(f"Feedback {feedback_id} is already done.")
    feedback.status = FeedbackStatus.done
    feedback.resolution = (note or "").strip() or None
    feedback.closed_at = now or utcnow()
    return _save_feedback(session, feedback)


def _local_midnight(day: date, tz: tzinfo) -> datetime:
    """Start of `day` in `tz`, as UTC (a local day is 23 or 25 hours long across DST)."""
    return datetime.combine(day, time(), tzinfo=tz).astimezone(UTC)


def _history(studied: set[date], today: date) -> tuple[date, str]:
    """(first day, one letter per local day from it to `today`), spec 024 decision 3.

    `s` studied, `f` frozen, `m` missed, `p` today not yet studied. Walking chronologically, a
    missed day is frozen when the day before is studied, no frozen day lies in the 6 days before
    it, and the day after is studied or is today (so a missed yesterday is frozen provisionally)."""
    start = min(studied, default=today)
    letters, last_freeze, day = [], None, start
    while day < today:
        if day in studied:
            letters.append("s")
        elif (
            day - _DAY in studied
            and (last_freeze is None or day - last_freeze > 6 * _DAY)
            and (day + _DAY in studied or day + _DAY == today)
        ):
            letters.append("f")
            last_freeze = day
        else:
            letters.append("m")
        day += _DAY
    letters.append("s" if today in studied else "p")
    return start, "".join(letters)


def _streak(history: str, start: date) -> tuple[int, date | None]:
    """(days in the current run, its first day): the trailing studied/frozen days, ending today,
    or yesterday while today is pending."""
    run = history.removesuffix("p")
    streak = len(run) - len(run.rstrip("sf"))
    return streak, start + (len(run) - streak) * _DAY if streak else None


# --- Activity (spec 029) ----------------------------------------------------------------------

ACTIVITY_RETENTION = timedelta(days=90)
ACTIVITY_BATCH_MAX = 500
ACTIVITY_LIST_MAX = 1000


class TooManyEvents(ValueError):
    def __init__(self) -> None:
        super().__init__(f"At most {ACTIVITY_BATCH_MAX} events per request.")


def _valid_event(raw: object) -> ActivityEventIn | None:
    try:
        return ActivityEventIn.model_validate(raw)
    except ValidationError:
        return None


def store_activity(
    session: Session, user_id: UUID, events: list[Any], now: datetime | None = None
) -> tuple[ActivityIngest, list[ActivityEventIn]]:
    """Stores the app's events, validating each on its own: invalid ones are skipped (`rejected`),
    ids the user already stored are ignored (`duplicates`), ids another user stored are
    `rejected`. More than `ACTIVITY_BATCH_MAX` → `TooManyEvents`, nothing stored. Touches nothing
    else. Also returns the events this call newly stored (spec 037: only those are forwarded)."""
    if len(events) > ACTIVITY_BATCH_MAX:
        raise TooManyEvents()
    valid = [event for raw in events if (event := _valid_event(raw))]
    unique: dict[UUID, ActivityEventIn] = {}
    for event in valid:
        unique.setdefault(event.id, event)  # first wins on a repeated id
    inserted: set[UUID] = set()
    foreign = set(
        session.exec(
            select(ActivityEvent.id).where(
                col(ActivityEvent.id).in_(list(unique)), ActivityEvent.user_id != user_id
            )
        ).all()
    )
    taken = sum(event.id in foreign for event in valid)
    received_at = now or utcnow()
    values = [
        ActivityEvent(**event.model_dump(), user_id=user_id, received_at=received_at).model_dump()
        for event in unique.values()
        if event.id not in foreign
    ]
    if values:
        table = ActivityEvent.__table__
        statement = insert(table).values(values).on_conflict_do_nothing(index_elements=["id"])
        # rows really inserted: right even under a concurrent retry
        inserted = set(session.exec(statement.returning(table.c.id)).scalars())
        session.commit()
    stored = len(inserted)
    counts = ActivityIngest(
        stored=stored,
        duplicates=len(valid) - taken - stored,
        rejected=len(events) - len(valid) + taken,
    )
    return counts, [event for event in unique.values() if event.id in inserted]


def _utc(moment: datetime) -> datetime:
    """A naive query bound is read as UTC."""
    return moment if moment.tzinfo else moment.replace(tzinfo=UTC)


def list_activity(
    session: Session,
    user_id: UUID,
    since: datetime | None = None,
    until: datetime | None = None,
    card_id: UUID | None = None,
    kind: str | None = None,
    session_id: UUID | None = None,
    limit: int = 100,
) -> list[ActivityEventRead]:
    """Events newest first, `since <= at < until`, optionally of one card, kind or app session."""
    statement = select(ActivityEvent).where(ActivityEvent.user_id == user_id)
    if since is not None:
        statement = statement.where(ActivityEvent.at >= _utc(since))
    if until is not None:
        statement = statement.where(ActivityEvent.at < _utc(until))
    if card_id is not None:
        statement = statement.where(ActivityEvent.card_id == card_id)
    if kind is not None:
        statement = statement.where(ActivityEvent.kind == kind)
    if session_id is not None:
        statement = statement.where(ActivityEvent.session == session_id)
    statement = statement.order_by(
        col(ActivityEvent.at).desc(), col(ActivityEvent.received_at).desc()
    ).limit(limit)
    return [ActivityEventRead.of(event) for event in session.exec(statement)]


def prune_activity(session: Session, now: datetime | None = None) -> int:
    """Deletes events received (server clock, `received_at`) more than `ACTIVITY_RETENTION` ago;
    returns how many. Not the device's `at`: a wrong device clock can't keep an event longer or
    drop it on arrival."""
    cutoff = (now or utcnow()) - ACTIVITY_RETENTION
    result = session.exec(delete(ActivityEvent).where(col(ActivityEvent.received_at) < cutoff))
    session.commit()
    return result.rowcount


# --- History (spec 031) ------------------------------------------------------------------------

HISTORY_LIST_MAX = 1000
STRUGGLING_LIST_MAX = 100


def _card_reads_by_id(session: Session, user_id: UUID, card_ids: set[UUID]) -> dict[UUID, CardRead]:
    """The user's cards that still exist among `card_ids`, as `CardRead`."""
    rows = session.exec(
        select(Card, Note)
        .join(Note, col(Card.note_id) == col(Note.id))
        .where(Card.user_id == user_id, col(Card.id).in_(card_ids))
    ).all()
    return {read.id: read for read in _card_reads(session, user_id, list(rows))}


def review_history(
    session: Session,
    user_id: UUID,
    since: datetime | None = None,
    until: datetime | None = None,
    card_id: UUID | None = None,
    note_id: UUID | None = None,
    rating: Rating | None = None,
    limit: int = 100,
) -> list[ReviewEntry]:
    """Ratings newest first, `since <= reviewed_at < until`, optionally of one card, of the
    note's current cards, or of one rating. Each with the card as it is now (null once deleted)."""
    statement = select(ReviewLog).where(ReviewLog.user_id == user_id)
    if since is not None:
        statement = statement.where(ReviewLog.reviewed_at >= _utc(since))
    if until is not None:
        statement = statement.where(ReviewLog.reviewed_at < _utc(until))
    if card_id is not None:
        statement = statement.where(ReviewLog.card_id == card_id)
    if note_id is not None:
        note_cards = select(Card.id).where(Card.user_id == user_id, Card.note_id == note_id)
        statement = statement.where(col(ReviewLog.card_id).in_(note_cards))
    if rating is not None:
        statement = statement.where(ReviewLog.rating == rating)
    statement = statement.order_by(
        col(ReviewLog.reviewed_at).desc(), col(ReviewLog.id).desc()
    ).limit(limit)
    logs = session.exec(statement).all()
    cards = _card_reads_by_id(session, user_id, {log.card_id for log in logs})
    return [
        ReviewEntry(
            card_id=log.card_id,
            reviewed_at=log.reviewed_at,
            rating=log.rating,
            confidence=log.confidence,
            card=cards.get(log.card_id),
        )
        for log in logs
    ]


def struggling_cards(
    session: Session, user_id: UUID, since: datetime | None = None, limit: int = 20
) -> list[StrugglingCard]:
    """Existing cards with at least one `again` since `since`: most `again` first, then the
    highest again / reviews, then the latest `again`, then card id."""
    failed = ReviewLog.rating == Rating.again
    again = func.sum(case((failed, 1), else_=0))
    reviews = func.count(col(ReviewLog.id))
    last_again_at = func.max(case((failed, col(ReviewLog.reviewed_at))))
    statement = (
        select(Card, Note, reviews, again, last_again_at)
        .select_from(ReviewLog)
        .join(Card, col(Card.id) == col(ReviewLog.card_id))
        .join(Note, col(Note.id) == col(Card.note_id))
        .where(ReviewLog.user_id == user_id, Card.user_id == user_id)
        .group_by(col(Card.id), col(Note.id))
        .having(again > 0)
        .order_by(again.desc(), (again * 1.0 / reviews).desc(), last_again_at.desc(), col(Card.id))
        .limit(limit)
    )
    if since is not None:
        statement = statement.where(ReviewLog.reviewed_at >= _utc(since))
    rows = session.exec(statement).all()
    reads = _card_reads(session, user_id, [(card, note) for card, note, *_ in rows])
    return [
        StrugglingCard(card=read, reviews=total, again=failures, last_again_at=last)
        for read, (_, _, total, failures, last) in zip(reads, rows, strict=True)
    ]


# --- Memory curves (spec 035) ------------------------------------------------------------------


def curves(
    session: Session, user_id: UUID, since: datetime | None = None, from_: datetime | None = None
) -> Curves:
    """Every reviewed card (`last_review` set), most recently reviewed first (ties: id), with its
    reviews ascending. `since`: only cards with a review at or after it. `from_`: only the reviews
    at or after it (a card with none still comes, for its last segment). Deleted cards are absent:
    their logs stay but have no card. The client draws R(t) from these and `decay`."""
    cards_query = select(Card).where(Card.user_id == user_id, col(Card.last_review).is_not(None))
    if since is not None:
        recent = select(ReviewLog.card_id).where(
            ReviewLog.user_id == user_id, ReviewLog.reviewed_at >= _utc(since)
        )
        cards_query = cards_query.where(col(Card.id).in_(recent))
    cards = session.exec(cards_query.order_by(col(Card.last_review).desc(), col(Card.id))).all()

    # A subquery, not one bound id per card: SQLite caps the number of variables.
    card_ids = cards_query.with_only_columns(col(Card.id))
    logs_query = select(ReviewLog).where(
        ReviewLog.user_id == user_id, col(ReviewLog.card_id).in_(card_ids)
    )
    if from_ is not None:
        logs_query = logs_query.where(ReviewLog.reviewed_at >= _utc(from_))
    reviews: dict[UUID, list[CurveReview]] = {card.id: [] for card in cards}
    for log in session.exec(logs_query.order_by(col(ReviewLog.reviewed_at), col(ReviewLog.id))):
        reviews[log.card_id].append(
            CurveReview(
                reviewed_at=log.reviewed_at,
                rating=log.rating,
                stability_before=log.stability_before,
                last_review_before=log.last_review_before,
            )
        )
    return Curves(
        decay=_scheduler.parameters[20],
        cards=[
            CardCurve(
                id=card.id,
                stability=card.stability,
                last_review=card.last_review,
                reviews=reviews[card.id],
            )
            for card in cards
        ],
    )


# --- Accounts (spec 030a) ----------------------------------------------------------------------


class UserNotFound(NotFound):
    def __init__(self) -> None:
        super().__init__("user not found")


def is_owner(session: Session, user_id: UUID, owner_email: str | None) -> bool:
    """The user is the server's owner: their email is `LA_CARTE_OWNER_EMAIL` (unset: nobody)."""
    user = session.get(User, user_id)
    return bool(owner_email) and user is not None and user.email == owner_email


def me(session: Session, user_id: UUID) -> MeRead:
    user = session.get(User, user_id)
    if user is None:
        raise UserNotFound()
    oldest = select(Identity).where(Identity.user_id == user_id).order_by(col(Identity.created_at))
    identity = session.exec(oldest).first()  # a linked account (030i): the one that created it
    return MeRead(
        id=user.id,
        email=user.email,
        provider=identity.provider if identity else None,
        created_at=user.created_at,
    )


def delete_account(session: Session, user_id: UUID) -> None:
    """Deletes, in one transaction, every row the user owns (their review history included), their
    tokens and identities, and the user. Other users are untouched."""
    for table in (*reversed(OWNED), ApiToken, AuthCode, Identity):
        session.exec(delete(table).where(col(table.user_id) == user_id))
    session.exec(delete(User).where(col(User.id) == user_id))
    session.commit()


def activity_user(
    session: Session, user_id: UUID, email: str | None, owner_email: str | None
) -> UUID:
    """Whose activity `activity_log(user=…)` reads: the caller when `email` is unset or theirs;
    for the owner only, a user who sent at least one feedback. Anything else: `UserNotFound`."""
    caller = session.get(User, user_id)
    email = (email or "").strip().casefold()
    if not email or (caller and caller.email == email):
        return user_id
    if not is_owner(session, user_id, owner_email):
        raise UserNotFound()
    target = session.exec(select(User).where(User.email == email)).first()
    if (
        target is None
        or not session.exec(select(Feedback.id).where(Feedback.user_id == target.id)).first()
    ):
        raise UserNotFound()
    return target.id


# --- Anki import (spec 053) ---------------------------------------------------------------------

ANKI_SAMPLES = 5
# fsrs-rs `memory_state_from_sm2`'s retention: Anki's default "historical retention".
SM2_RETENTION = 0.9
_FRONT_BACK: Way = (("front",), ("back",))
_BACK_FRONT: Way = (("back",), ("front",))
_ANKI_STATES = {
    anki.REVIEW: fsrs.State.Review,
    anki.LEARNING: fsrs.State.Learning,
    anki.RELEARNING: fsrs.State.Relearning,
}


def _epoch_ms(ms: float) -> datetime | None:
    """An Anki epoch-ms value as a time, or None when out of range."""
    try:
        moment = datetime.fromtimestamp(ms / 1000, UTC)
    except (OverflowError, OSError, ValueError):
        return None
    return moment if moment.year >= 2000 else None


def _anki_memory(card: anki.Card, reviews: list[anki.Review]) -> tuple[str, float, float] | None:
    """(source, stability, difficulty) in decision 6's order: Anki's FSRS state, else a replay of
    its review history with la-carte's scheduler, else from the SM-2 ease and interval."""
    s, d = card.data.get("s"), card.data.get("d")
    if isinstance(s, int | float) and isinstance(d, int | float) and s > 0:
        return "fsrs", float(s), min(max(float(d), 1.0), 10.0)
    logs = [
        fsrs.ReviewLog(0, fsrs.Rating(r.ease), review_datetime=at, review_duration=None)
        for r in reviews
        if 1 <= r.ease <= 4 and (at := _epoch_ms(r.at_ms)) is not None
    ]  # ease 0: manual or rescheduled entries
    if logs:
        replayed = _scheduler.reschedule_card(fsrs.Card(card_id=0), logs)
        if replayed.stability is not None and replayed.difficulty is not None:
            return "replayed", replayed.stability, replayed.difficulty
    if card.ivl > 0:
        ease = card.factor / 1000 if card.factor > 0 else 2.5
        stability, difficulty = anki.memory_state_from_sm2(
            ease, card.ivl, _scheduler.parameters, SM2_RETENTION, fsrs.scheduler.STABILITY_MIN
        )
        return "sm2", stability, difficulty
    return None


def _anki_last_review(card: anki.Card, reviews: list[anki.Review]) -> datetime | None:
    """`data.lrt` (epoch s, Anki >= 25.07), else the latest review entry (not a manual one)."""
    lrt = card.data.get("lrt")
    if isinstance(lrt, int | float) and (moment := _epoch_ms(lrt * 1000)):
        return moment
    times = (_epoch_ms(r.at_ms) for r in reversed(reviews) if r.ease > 0)
    return next(filter(None, times), None)


def _anki_due(card: anki.Card, crt: int | None) -> datetime | None:
    """A review card's due: `col.crt` + `due` days (`odue` while in a filtered deck)."""
    day = card.odue if card.odid and card.odue else card.due
    return _epoch_ms((crt + day * 86400) * 1000) if crt else None


def _anki_schedule(
    card: anki.Card, reviews: list[anki.Review], crt: int | None, now: datetime
) -> tuple[str, dict[str, Any]]:
    """How the card is scheduled ("fsrs" / "replayed" / "sm2" / "new") and its `Card` state.
    Review cards keep Anki's due; (re)learning ones come in at step 0, due now (Anki's steps
    differ); new cards, and learning ones with nothing to go on, stay new."""
    state = _ANKI_STATES.get(card.type)
    memory = _anki_memory(card, reviews) if state else None
    if state is None or memory is None:
        return "new", {}
    source, stability, difficulty = memory
    last_review = _anki_last_review(card, reviews)
    if state != fsrs.State.Review:
        due, step = now, 0
    else:
        due, step = _anki_due(card, crt), None
        if due is None:
            due = (last_review or now) + timedelta(days=card.ivl)
        if last_review is None:
            last_review = due - timedelta(days=card.ivl)
    schedule = {
        "fsrs_state": state.value,
        "step": step,
        "stability": stability,
        "difficulty": difficulty,
        "due": due,
        "last_review": min(last_review or now, now),
    }
    return source, schedule


def import_anki(
    session: Session,
    user_id: UUID,
    collection: anki.Collection,
    dry_run: bool,
    now: datetime | None = None,
) -> AnkiImportReport:
    """Imports an Anki collection (spec 053) as `basic` notes, or with `dry_run` only reports what
    would come over. Two-sided notes only, as plain text, with their memory state; duplicates
    (basic key `front`) and suspended cards are skipped. All or nothing: one commit at the end."""
    now = now or utcnow()
    existing = {
        _duplicate_key(NoteType.basic, fields)
        for fields in session.exec(
            select(Note.fields).where(Note.user_id == user_id, Note.type == NoteType.basic)
        )
    }
    note_ids = {note.id for note in collection.notes}
    cards_of: dict[int, list[anki.Card]] = {}
    for card in collection.cards:
        if card.nid in note_ids:  # a card without its note (a broken collection) is not counted
            cards_of.setdefault(card.nid, []).append(card)
    shapes = {mid: anki.two_sided(nt) for mid, nt in collection.note_types.items()}
    type_notes: dict[int, int] = {}
    skipped = {reason: AnkiSkipped(reason=reason) for reason in AnkiSkipReason}
    notes_count = AnkiNoteCounts(found=len(collection.notes))
    cards_count = AnkiCardCounts(found=sum(len(cards) for cards in cards_of.values()))
    dropped, scheduling = AnkiDropped(), AnkiScheduling()
    decks: set[int] = set()
    samples: list[AnkiSample] = []
    new_notes: list[Note] = []
    new_cards: list[Card] = []

    def skip(reason: AnkiSkipReason, notes: int, cards: int) -> None:
        skipped[reason].notes += notes
        skipped[reason].cards += cards

    for anki_note in collection.notes:
        type_notes[anki_note.mid] = type_notes.get(anki_note.mid, 0) + 1
        cards = cards_of.get(anki_note.id, [])
        note_type = collection.note_types.get(anki_note.mid)
        shape = shapes.get(anki_note.mid)
        if note_type is None or shape is None:
            cloze = note_type is not None and anki.is_cloze(note_type)
            reason = AnkiSkipReason.cloze if cloze else AnkiSkipReason.unsupported_note_type
            skip(reason, 1, len(cards))
            continue
        values = anki_note.fields + ("",) * (len(note_type.fields) - len(anki_note.fields))
        front, back = anki.plain_text(values[shape.front]), anki.plain_text(values[shape.back])
        empty = [side for side in (front, back) if not side.text]
        if empty:
            media = any(side.images or side.audio for side in empty)
            skip(AnkiSkipReason.media_only if media else AnkiSkipReason.empty_field, 1, len(cards))
            continue

        live: list[tuple[Way, anki.Card]] = []
        for card in cards:
            asks_front = shape.asks_front.get(card.ord)
            way = _FRONT_BACK if asks_front else _BACK_FRONT
            if card.queue == anki.SUSPENDED:
                skip(AnkiSkipReason.suspended, 0, 1)
            elif asks_front is None or any(way == seen for seen, _ in live):
                skip(AnkiSkipReason.unsupported_note_type, 0, 1)  # no such template / repeated
            else:
                live.append((way, card))
        if not live:
            suspended = any(card.queue == anki.SUSPENDED for card in cards)
            reason = AnkiSkipReason.suspended if suspended else AnkiSkipReason.unsupported_note_type
            skip(reason, 1, 0)
            continue
        fields = {"front": front.text, "back": back.text}
        key = _duplicate_key(NoteType.basic, fields)
        if key in existing:
            notes_count.duplicates += 1
            cards_count.duplicates += len(live)
            continue
        existing.add(key)

        created = _epoch_ms(anki_note.id)
        created = created if created is not None and created <= now else now
        note = Note(
            user_id=user_id, type=NoteType.basic, fields=fields, created_at=created, updated_at=now
        )
        new_notes.append(note)
        live.sort(key=lambda pair: pair[0] != _FRONT_BACK)
        for way, card in live:
            source, schedule = _anki_schedule(
                card, collection.revlog.get(card.id, []), collection.crt, now
            )
            setattr(scheduling, source, getattr(scheduling, source) + 1)
            new_card = _new_card(note, way, now)
            for name, value in ({"created_at": created} | schedule).items():
                setattr(new_card, name, value)
            new_cards.append(new_card)
            decks.add(card.odid or card.did)
        kept = {shape.front, shape.back}
        dropped.images += front.images + back.images
        dropped.audio += front.audio + back.audio
        dropped.math += front.math + back.math
        dropped.formatting += front.formatting + back.formatting
        dropped.fields += sum(
            1 for i, value in enumerate(values) if i not in kept and value.strip()
        )
        dropped.tags += bool(anki_note.tags.strip())
        if dry_run and len(samples) < ANKI_SAMPLES:
            ways = [_show(way) for way, _ in live]
            samples.append(AnkiSample(front=front.text, back=back.text, directions=ways))

    notes_count.imported, cards_count.imported = len(new_notes), len(new_cards)
    notes_count.skipped = sum(s.notes for s in skipped.values())
    cards_count.skipped = sum(s.cards for s in skipped.values())
    dropped.decks = len(decks) if len(decks) > 1 else 0  # one deck: nothing merged
    report = AnkiImportReport(
        dry_run=dry_run,
        format=collection.format,
        scheduling_included=bool(collection.revlog)
        or any(card.type != anki.NEW for card in collection.cards),
        notes=notes_count,
        cards=cards_count,
        skipped=list(skipped.values()),
        note_types=_anki_note_types(collection, shapes, type_notes),
        dropped=dropped,
        scheduling=scheduling,
        samples=samples,
    )
    if not dry_run:
        try:
            session.add_all(new_notes)
            session.flush()  # notes before their cards (foreign key)
            for card in new_cards:
                if card.step is None:  # a review card: an insert would write the default 0
                    card.step = null()
            session.add_all(new_cards)
            session.commit()
        except Exception:
            session.rollback()
            raise
    return report


def _anki_note_types(
    collection: anki.Collection,
    shapes: dict[int, anki.TwoSided | None],
    type_notes: dict[int, int],
) -> list[AnkiNoteType]:
    """The file's note types that have notes, most notes first."""
    rows = []
    for mid, count in type_notes.items():
        note_type = collection.note_types.get(mid)
        shape = shapes.get(mid)
        if note_type is None:
            continue
        names = note_type.fields
        rows.append(
            AnkiNoteType(
                name=note_type.name,
                notes=count,
                imported=shape is not None,
                front=names[shape.front] if shape else None,
                back=names[shape.back] if shape else None,
                dropped_fields=[
                    name for i, name in enumerate(names) if i not in (shape.front, shape.back)
                ]
                if shape
                else [],
            )
        )
    return sorted(rows, key=lambda row: (-row.notes, row.name))
