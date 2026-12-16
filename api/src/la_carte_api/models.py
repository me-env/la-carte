import json
from datetime import UTC, date, datetime
from enum import StrEnum
from typing import Annotated, Any, Literal
from uuid import UUID, uuid4
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

import fsrs
from pydantic import AwareDatetime, BaseModel, ConfigDict, field_validator, model_validator
from pydantic import Field as PydanticField
from sqlmodel import JSON, Column, Field, ForeignKey, Index, SQLModel, UniqueConstraint, Uuid

from la_carte_api import config
from la_carte_api.db import UTCDateTime


def utcnow() -> datetime:
    return datetime.now(UTC)


class Rating(StrEnum):
    again = "again"
    hard = "hard"
    good = "good"
    easy = "easy"

    def to_fsrs(self) -> fsrs.Rating:
        return fsrs.Rating[self.name.capitalize()]


class CardState(StrEnum):
    new = "new"
    learning = "learning"
    review = "review"
    relearning = "relearning"


class NoteType(StrEnum):
    basic = "basic"
    person = "person"
    station = "station"  # one station of a transit network (spec 039), made by `add_network`
    location = "location"  # a place to find on a map (spec 056)


class ReportReason(StrEnum):
    wrong = "wrong"
    drop = "drop"
    doubt = "doubt"
    rephrase = "rephrase"
    other = "other"
    broken_photo = "broken_photo"  # filed by the app when a photo fails to load


class ReportStatus(StrEnum):
    open = "open"
    waiting_user = "waiting_user"
    resolved = "resolved"
    dismissed = "dismissed"


ACTIVE_REPORT = (ReportStatus.open, ReportStatus.waiting_user)  # these hold the card (spec 015)


class ReportOutcome(StrEnum):
    waiting_user = "waiting_user"
    fixed = "fixed"
    kept = "kept"
    deleted = "deleted"


class FeedbackKind(StrEnum):
    bug = "bug"
    confusing = "confusing"
    missing = "missing"
    friction = "friction"
    other = "other"


class FeedbackStatus(StrEnum):
    open = "open"
    done = "done"


class TokenKind(StrEnum):
    access = "access"
    refresh = "refresh"
    pat = "pat"


class TokenScope(StrEnum):
    deck = "deck"  # everything the user owns, REST and MCP
    stats = "stats"  # `GET /stats` only (the widget)


def owner_column() -> Any:
    """`user_id` of an owned row (spec 030a): indexed, required, no foreign key (`DELETE /me`
    deletes owned rows explicitly, like the review history that has no foreign key either)."""
    return Field(sa_column=Column("user_id", Uuid, nullable=False, index=True))


# --- Tables -----------------------------------------------------------------------------------


class User(SQLModel, table=True):
    """An account (spec 030a): one deck. No name, no picture, never a password."""

    id: UUID = Field(default_factory=uuid4, primary_key=True)
    email: str = Field(unique=True)  # casefolded, verified by the identity provider
    created_at: datetime = Field(default_factory=utcnow, sa_type=UTCDateTime)
    last_seen_at: datetime | None = Field(default=None, sa_type=UTCDateTime)


class Identity(SQLModel, table=True):
    """The provider account (Apple or Google `sub`) a user signs in with (spec 030b/e)."""

    provider: str = Field(primary_key=True)
    subject: str = Field(primary_key=True)
    user_id: UUID = Field(
        sa_column=Column(Uuid, ForeignKey("user.id", ondelete="CASCADE"), nullable=False)
    )
    created_at: datetime = Field(default_factory=utcnow, sa_type=UTCDateTime)
    provider_token: str | None = None  # Apple's refresh token only, to revoke on deletion
    provider_client_id: str | None = None


class ApiToken(SQLModel, table=True):
    """One of our opaque tokens (access, refresh or personal); only its SHA-256 is stored."""

    id: UUID = Field(default_factory=uuid4, primary_key=True)
    user_id: UUID = Field(
        sa_column=Column(
            Uuid, ForeignKey("user.id", ondelete="CASCADE"), nullable=False, index=True
        )
    )
    kind: TokenKind
    hash: str = Field(unique=True)
    scope: TokenScope = TokenScope.deck
    name: str | None = None  # personal access tokens
    client_id: str | None = None
    family_id: UUID | None = None  # refresh rotation (spec 030b)
    expires_at: datetime | None = Field(default=None, sa_type=UTCDateTime)
    created_at: datetime = Field(default_factory=utcnow, sa_type=UTCDateTime)
    last_used_at: datetime | None = Field(default=None, sa_type=UTCDateTime)
    revoked_at: datetime | None = Field(default=None, sa_type=UTCDateTime)


class OAuthClient(SQLModel, table=True):
    """A client registered with Dynamic Client Registration (spec 030b); `info` is the SDK's
    `OAuthClientInformationFull` as JSON. The iOS app is built in, never stored."""

    client_id: str = Field(primary_key=True)
    info: str
    created_at: datetime = Field(default_factory=utcnow, sa_type=UTCDateTime)


class AuthRequest(SQLModel, table=True):
    """A pending `/authorize` request while the user signs in with the identity provider (10
    min). `id` is our `state` towards the provider; `client_state` is the client's own."""

    id: str = Field(primary_key=True)
    client_id: str
    redirect_uri: str
    redirect_uri_provided_explicitly: bool
    code_challenge: str
    scopes: str  # space-separated
    resource: str
    client_state: str | None = None
    provider: str  # the identity provider the user picked ("google" | "fake" | "apple", spec 030g)
    nonce: str
    provider_verifier: str  # our PKCE verifier towards the identity provider
    created_at: datetime = Field(default_factory=utcnow, sa_type=UTCDateTime)


class AuthCode(SQLModel, table=True):
    """One of our authorization codes (`lc_ac_`, 5 min, single use); only its SHA-256 is
    stored."""

    hash: str = Field(primary_key=True)
    user_id: UUID = Field(
        sa_column=Column(
            Uuid, ForeignKey("user.id", ondelete="CASCADE"), nullable=False, index=True
        )
    )
    client_id: str
    redirect_uri: str
    redirect_uri_provided_explicitly: bool
    code_challenge: str
    scopes: str  # space-separated
    resource: str
    expires_at: datetime = Field(sa_type=UTCDateTime)


class Note(SQLModel, table=True):
    """One thing the user knows: typed, named fields (spec 014). Its cards are directions over
    those fields. One deck per user, so no deck id."""

    id: UUID = Field(default_factory=uuid4, primary_key=True)
    user_id: UUID = owner_column()
    type: NoteType
    fields: dict[str, str] = Field(sa_column=Column(JSON, nullable=False))
    created_at: datetime = Field(default_factory=utcnow, sa_type=UTCDateTime)
    updated_at: datetime = Field(default_factory=utcnow, sa_type=UTCDateTime)


class Card(SQLModel, table=True):
    """One direction over a note's fields (`prompt` fields -> `answer` fields, both in the type's
    field order) plus its own FSRS scheduling state. `user_id` is always its note's."""

    __table_args__ = (Index("ix_card_user_id_due", "user_id", "due"),)

    id: UUID = Field(default_factory=uuid4, primary_key=True)
    user_id: UUID = owner_column()
    note_id: UUID = Field(
        sa_column=Column(
            Uuid, ForeignKey("note.id", ondelete="CASCADE"), nullable=False, index=True
        )
    )
    prompt: list[str] = Field(sa_column=Column(JSON, nullable=False))
    answer: list[str] = Field(sa_column=Column(JSON, nullable=False))
    created_at: datetime = Field(default_factory=utcnow, sa_type=UTCDateTime)
    updated_at: datetime = Field(default_factory=utcnow, sa_type=UTCDateTime)

    # FSRS state, mirrors `fsrs.Card`.
    due: datetime = Field(default_factory=utcnow, sa_type=UTCDateTime, index=True)
    fsrs_state: int = fsrs.State.Learning.value
    step: int | None = 0
    stability: float | None = None
    difficulty: float | None = None
    last_review: datetime | None = Field(default=None, sa_type=UTCDateTime)

    @property
    def state(self) -> CardState:
        if self.last_review is None:
            return CardState.new
        return CardState(fsrs.State(self.fsrs_state).name.lower())

    def to_fsrs(self) -> fsrs.Card:
        # A fixed card_id: without one, `fsrs.Card` sleeps 1 ms to make a unique id (unused here).
        return fsrs.Card(
            card_id=0,
            state=fsrs.State(self.fsrs_state),
            step=self.step,
            stability=self.stability,
            difficulty=self.difficulty,
            due=self.due,
            last_review=self.last_review,
        )

    def apply_fsrs(self, card: fsrs.Card) -> None:
        self.fsrs_state = card.state.value
        self.step = card.step
        self.stability = card.stability
        self.difficulty = card.difficulty
        self.due = card.due
        self.last_review = card.last_review


class ReviewLog(SQLModel, table=True):
    """One review. Never deleted: `card_id` has no foreign key so the history (streak,
    reviewed_today) survives deleting the card (spec 012)."""

    id: int | None = Field(default=None, primary_key=True)
    user_id: UUID = owner_column()
    card_id: UUID = Field(sa_column=Column(Uuid, nullable=False, index=True))
    rating: Rating
    reviewed_at: datetime = Field(default_factory=utcnow, sa_type=UTCDateTime, index=True)
    confidence: float | None = None  # measured 0-1 drag value (spec 013); not used by FSRS
    # The card's memory state just before this review; null when it was new (spec 021).
    stability_before: float | None = None
    last_review_before: datetime | None = Field(default=None, sa_type=UTCDateTime)
    # The rest of the card's FSRS state before this review, so it can be replaced (spec 038);
    # null on rows recorded before 038 (`due_before` is always set since).
    state_before: int | None = None
    step_before: int | None = None
    difficulty_before: float | None = None
    due_before: datetime | None = Field(default=None, sa_type=UTCDateTime)


class Report(SQLModel, table=True):
    """The user flagged a card while studying (spec 015). While `open` or `waiting_user` the card
    is held out of study. `card_id` / `note_id` have no foreign key: a report outlives its card."""

    id: UUID = Field(default_factory=uuid4, primary_key=True)
    user_id: UUID = owner_column()
    card_id: UUID = Field(sa_column=Column(Uuid, nullable=False, index=True))
    note_id: UUID = Field(sa_column=Column(Uuid, nullable=False))
    reason: ReportReason
    comment: str | None = None
    status: ReportStatus = ReportStatus.open
    resolution: str | None = None  # the agent's last note: its question, or what it did
    created_at: datetime = Field(default_factory=utcnow, sa_type=UTCDateTime)
    updated_at: datetime = Field(default_factory=utcnow, sa_type=UTCDateTime)
    resolved_at: datetime | None = Field(default=None, sa_type=UTCDateTime)


class Feedback(SQLModel, table=True):
    """An agent's feedback to the developer who runs this server (spec 025). Never touches the
    deck; closed once with an optional `resolution`."""

    id: UUID = Field(default_factory=uuid4, primary_key=True)
    user_id: UUID = owner_column()
    kind: FeedbackKind = FeedbackKind.other
    message: str
    status: FeedbackStatus = FeedbackStatus.open
    resolution: str | None = None
    created_at: datetime = Field(default_factory=utcnow, sa_type=UTCDateTime)
    closed_at: datetime | None = Field(default=None, sa_type=UTCDateTime)


class Settings(SQLModel, table=True):
    """A user's deck settings (spec 021, keyed by user since 030a). No row = the defaults."""

    user_id: UUID = Field(primary_key=True)
    new_cards_per_day: int = 15  # the new-card milestone size M (1-200; a stored 0 reads 15)


class ActivityEvent(SQLModel, table=True):
    """Something the user did in the app (spec 029), sent lazily by the app. `id` is the
    client's UUID (ingest is idempotent on it); `card_id` has no foreign key."""

    id: UUID = Field(primary_key=True)
    user_id: UUID = owner_column()
    kind: str = Field(index=True)
    at: datetime = Field(sa_type=UTCDateTime, index=True)  # device clock, stored in UTC
    tz: str
    session: UUID
    card_id: UUID | None = Field(default=None, sa_column=Column(Uuid, index=True))
    app_version: str
    build: str
    os: str
    data: dict[str, Any] = Field(default_factory=dict, sa_column=Column(JSON, nullable=False))
    received_at: datetime = Field(default_factory=utcnow, sa_type=UTCDateTime)  # server clock


class TransitNetwork(SQLModel, table=True):
    """A transit network in the user's deck (spec 039): its structure (`data`, a `NetworkData`)
    and what the user chose to learn. Its stations are `station` notes naming it."""

    __table_args__ = (UniqueConstraint("user_id", "name"),)

    id: UUID = Field(default_factory=uuid4, primary_key=True)
    user_id: UUID = owner_column()
    name: str  # unique per user, casefolded (checked by `deck.add_network`)
    bundled_name: str | None = None  # the bundled network it came from; null for agent data
    data: dict[str, Any] = Field(sa_column=Column(JSON, nullable=False))
    angles: list[str] = Field(sa_column=Column(JSON, nullable=False))
    lines_chosen: list[str] | None = Field(default=None, sa_column=Column(JSON, nullable=True))
    created_at: datetime = Field(default_factory=utcnow, sa_type=UTCDateTime)
    updated_at: datetime = Field(default_factory=utcnow, sa_type=UTCDateTime)


# Spec 030a: every table whose rows belong to one user (`user_id`), parents first. Migration 030
# gives them their owner; `DELETE /me` empties them for the user (children first).
OWNED = (Note, Card, ReviewLog, Report, Feedback, ActivityEvent, Settings, TransitNetwork)


# --- Public schemas (REST + MCP) ---------------------------------------------------------------


class CardCreate(BaseModel):
    front: str = PydanticField(min_length=1, description="Prompt side of the card.")
    back: str = PydanticField(min_length=1, description="Answer side of the card.")


class CardUpdate(BaseModel):
    front: str | None = PydanticField(default=None, min_length=1)
    back: str | None = PydanticField(default=None, min_length=1)


class CardRead(BaseModel):
    """A card with its note's data. `front` / `back` are the prompt / answer field values joined
    by a newline, for clients that predate notes (spec 014)."""

    id: UUID
    note_id: UUID
    type: NoteType
    prompt: list[str]
    answer: list[str]
    fields: dict[str, str]  # the whole note's fields
    front: str
    back: str
    state: CardState
    due: datetime
    last_review: datetime | None
    created_at: datetime
    updated_at: datetime
    transit: "Transit | None" = None  # station cards only: what the card shows (spec 039)
    geo: "Geo | None" = None  # location cards only: the map question (spec 056)

    @classmethod
    def of(cls, card: Card, note: Note) -> "CardRead":
        def side(names: list[str]) -> str:
            return "\n".join(note.fields[name] for name in names if name in note.fields)

        return cls(
            id=card.id,
            note_id=note.id,
            type=note.type,
            prompt=card.prompt,
            answer=shown(card.answer, note),
            fields=note.fields,
            front=side(card.prompt),
            back=side(card.answer),
            state=card.state,
            due=card.due,
            last_review=card.last_review,
            created_at=card.created_at,
            updated_at=max(card.updated_at, note.updated_at),
        )


def shown(answer: list[str], note: Note) -> list[str]:
    """A card's answer as shown: its fields that are set (a person's answer is stored whole)."""
    return [name for name in answer if name in note.fields]


class Direction(BaseModel):
    prompt: list[str] = PydanticField(
        description='The one field shown as the question, e.g. ["photo"].'
    )
    answer: list[str] | None = PydanticField(
        default=None,
        description="Fields to recall: always every other field of the note (empty ones are "
        'left out when shown), e.g. ["name", "description"]. May be omitted.',
    )


class NoteCreate(BaseModel):
    type: NoteType = PydanticField(description="basic, person or location.")
    fields: dict[str, str] = PydanticField(
        description="basic: front, back (both required). person: photo (public http(s) URL), "
        'name (required), description (free text, e.g. "Mistral CEO"). location: name, '
        'position ("lat, lon"), map (paris, france or world), all required.'
    )
    directions: list[Direction] | None = PydanticField(
        default=None,
        description="The cards to create, one per prompt field. Omit for basic (both: front -> "
        "back and back -> front; pass one only when the reverse isn't a meaningful question); "
        "required for person: any of photo, name, description as prompt. location: omit for "
        "both (name -> position: place it on the map; position -> name: name it), or pass one.",
    )


class NoteUpdate(BaseModel):
    fields: dict[str, str] | None = PydanticField(
        default=None, description="Merged key by key; an empty string clears a field."
    )
    directions: list[Direction] | None = PydanticField(
        default=None,
        description="The full desired set: kept directions keep their card and schedule, new "
        "ones become cards due now, missing ones are deleted (review history kept).",
    )


class NoteCard(BaseModel):
    id: UUID
    prompt: list[str]
    answer: list[str]
    state: CardState
    due: datetime
    last_review: datetime | None


class NoteNext(BaseModel):
    """The card of a note Study serves first, and when (spec 028)."""

    card_id: UUID
    ready_at: datetime


class NoteRead(BaseModel):
    id: UUID
    type: NoteType
    fields: dict[str, str]
    cards: list[NoteCard]
    next: NoteNext | None
    created_at: datetime
    updated_at: datetime
    station: "Station | None" = None  # station notes only (spec 039)

    @classmethod
    def of(cls, note: Note, cards: list[Card], next: NoteNext | None) -> "NoteRead":
        return cls(
            id=note.id,
            type=note.type,
            fields=note.fields,
            cards=[
                NoteCard(
                    id=c.id,
                    prompt=c.prompt,
                    answer=shown(c.answer, note),
                    state=c.state,
                    due=c.due,
                    last_review=c.last_review,
                )
                for c in cards
            ],
            next=next,
            created_at=note.created_at,
            updated_at=note.updated_at,
        )


# --- Transit networks (spec 039) ----------------------------------------------------------------


class NetworkLineData(BaseModel):
    line: str = PydanticField(description='The line\'s public label, e.g. "1", "7bis", "A".')
    color: str = PydanticField(description="Official line colour, #RRGGBB.")
    text_color: str | None = PydanticField(
        default=None, description="Label colour on `color`, #RRGGBB; omitted = black or white."
    )
    paths: list[list[str]] = PydanticField(
        description="1-4 ordered lists of station names, all from the same first station (the "
        "shared terminus) to another terminus: a fork or a one-way loop is one more path."
    )


class StationData(BaseModel):
    name: str
    lat: float
    lon: float


class NetworkData(BaseModel):
    """A network's structure, built from official open data (also the bundle file format)."""

    city: str = ""
    source: str = PydanticField(default="", description="The official dataset's http(s) URL.")
    licence: str = PydanticField(default="", description='The data licence, e.g. "ODbL 1.0".')
    attribution: str = PydanticField(default="", description="Who to credit, shown in the app.")
    lines: list[NetworkLineData] = []
    stations: list[StationData] = PydanticField(
        default=[], description="Every station on a path, once: name, lat, lon."
    )


class NetworkImport(BaseModel):
    """`POST /networks` / MCP `add_network`: add a network or make the deck match it again."""

    network: str = PydanticField(description='The network\'s name, e.g. "Paris metro".')
    angles: list[str] = PydanticField(
        description="Any of neighbours, lines, place (ask the user; place only where map is true)."
    )
    lines: list[str] | None = PydanticField(
        default=None, description="Only these lines (ask the user); null = every line."
    )
    data: NetworkData | None = PydanticField(
        default=None, description="Only for a network that isn't bundled: from official data."
    )


class TransitLine(BaseModel):
    line: str
    color: str
    text_color: str


class NetworkLine(TransitLine):
    stations: int


class Network(BaseModel):
    id: UUID | None  # null while not in the deck
    name: str
    city: str
    bundled: bool
    in_deck: bool
    source: str
    licence: str
    attribution: str
    stations: int
    lines: list[NetworkLine]
    angles: list[str] | None
    lines_chosen: list[str] | None
    cards: int
    map: bool  # spec 049: both angles are drawn on a map (bundled data with our base map)


class NetworkImported(BaseModel):
    network: Network
    notes_added: int
    notes_removed: int
    cards_added: int
    cards_removed: int
    new: int  # never-reviewed cards in the deck after the import
    warnings: list[str]  # show them to the user


class Transit(BaseModel):
    """What a station card shows (spec 039 decision 9), built by the server."""

    model_config = ConfigDict(populate_by_name=True, serialize_by_alias=True)

    angle: Literal["neighbours", "lines", "map", "place"]
    network: str
    line: TransitLine | None  # neighbours: its line
    stops: list[str]  # neighbours: up to 2 stations each side, top = the path's first station
    hidden: int | None  # neighbours: index in `stops` of the station asked
    from_: str | None = PydanticField(alias="from")  # the path's first terminus, unless in stops
    to: str | None  # the path's last terminus, unless in `stops`
    lines: list[TransitLine]  # lines: the station's lines, network order
    map: "TransitMap | None" = None  # map: the window around the station (spec 049)
    place: "TransitPlace | None" = None  # place: which station to find on the network's map (051)


class TransitPlace(BaseModel):
    """A place card (spec 051): find `station` on the network's map (`GET /networks/{id}/map`)."""

    network_id: UUID
    version: str  # the `NetworkMap.version` to use (clients cache maps by it)
    station: str
    hidden_places: list[str]  # places not drawn on this card: they share a word with `station`


class MapStation(BaseModel):
    name: str | None  # the asked station, its neighbours inside the window (+ beyond, decision 6)
    x: float  # east, the window is -1..1
    y: float  # down (screen order)
    inside: bool  # false: an edge's endpoint outside the window, no dot


class MapEdge(BaseModel):
    a: int  # index in `stations`
    b: int
    lines: list[str]  # the lines running this pair, network order
    points: list[float]  # flat x, y of the track between a and b, a -> b; [] = straight chord


class MapPlace(BaseModel):
    name: str
    x: float
    y: float


class MapBase(BaseModel):
    """OpenStreetMap layers clipped to the window (+/-1.14), never any street or station name."""

    water: list[list[list[float]]]  # polygons: rings of flat x, y (first outer), even-odd
    parks: list[list[list[float]]]
    roads: list[list[float]]  # polylines, flat x, y
    places: list[MapPlace]  # curated landmarks, after the per-card word filter


MapAsk = Literal["station", "lines"]  # spec 049: a map card or a lines card


class TransitMap(BaseModel):
    """A small north-up map around the station (spec 049), cut by the server."""

    ask: MapAsk
    stations: list[MapStation]  # [0] = the asked station at (0, 0)
    edges: list[MapEdge]
    lines: list[TransitLine]  # every line in `edges`, network order
    base: MapBase
    credit: str  # the short always-visible credit
    attribution: str  # the full notice
    zoom: "TransitMapZoom | None" = None  # ask "station": the network map to zoom out on (052)


class TransitMapZoom(BaseModel):
    """Spec 052: a map card's window on the network's map (`GET /networks/{id}/map`), so the
    clients can draw it there and let the user zoom out and pan."""

    network_id: UUID
    version: str  # the `NetworkMap.version` to use (as `TransitPlace.version`)
    half_width: float  # the window's half-width in network map units (r km / km_per_unit)
    hidden_places: list[str]  # places not drawn: they share a word with the station (051)


class NetworkMapStation(BaseModel):
    name: str
    x: float  # east, every station within -1..1
    y: float  # down (screen order)


class NetworkMap(BaseModel):
    """The whole mapped network in one frame (spec 051), the same for every place card."""

    version: str  # content hash: equal versions are equal maps
    network: str
    km_per_unit: float  # one unit of x / y in km
    stations: list[NetworkMapStation]  # every station, data order
    edges: list[MapEdge]  # a / b index `stations`
    lines: list[TransitLine]  # every line, network order
    base: MapBase  # clipped to +/-1.1
    attribution: str


class Position(BaseModel):
    lat: float
    lon: float


class StationNeighbour(BaseModel):
    line: str
    toward: str  # the terminus in that direction
    station: str


class Station(BaseModel):
    network: str
    attribution: str  # the network data's attribution, shown with the station
    lines: list[TransitLine]
    position: Position
    neighbours: list[StationNeighbour]


class GeoStart(BaseModel):
    """Where a location card's map starts (spec 056 decision 7), in the map's frame units."""

    x: float  # centre, east
    y: float  # centre, down
    half_width: float  # half the view on the frame's shorter axis; start zoom = 1 / half_width


class Geo(BaseModel):
    """What a location card asks (spec 056): place it (`angle` place: the name is shown, the user
    taps the spot) or name it (`angle` name: the spot is marked, the user says the name)."""

    angle: Literal["place", "name"]
    map: str  # `AreaMap.id`
    version: str  # the `AreaMap.version` to draw it on (clients cache maps by it)
    lat: float
    lon: float
    start: GeoStart


class AreaTrack(BaseModel):
    lines: list[str]  # the lines running this track, network order (drawn side by side)
    points: list[float]  # flat x, y, endpoints included


class AreaMap(BaseModel):
    """A fixed base map for location cards (`GET /maps/{id}`, spec 056): never any name on it.
    Equirectangular: x = (lon - lon0) * cos(lat0) / deg_per_unit, y = (lat0 - lat) / deg_per_unit
    (east, down); layers clipped to +/-1.6."""

    id: str
    version: str  # content hash: equal versions are equal maps
    name: str  # display name: Paris, France, World
    lat0: float
    lon0: float
    deg_per_unit: float
    max_zoom: int
    start_km: float  # half-width of a card's start view on the frame's shorter axis
    right_km: float  # a pin this close is "Right"
    close_km: float  # this close is "Close"
    land: list[list[list[float]]]  # polygons: rings of flat x, y (first outer), even-odd
    water: list[list[list[float]]]
    rivers: list[list[float]]  # polylines, flat x, y
    borders: list[list[float]]  # land borders between countries (not coasts)
    parks: list[list[list[float]]]
    roads: list[list[float]]
    tracks: list[AreaTrack]  # paris: the metro lines, no stations
    lines: list[TransitLine]  # the lines in `tracks`, network order
    attribution: str


TransitMap.model_rebuild()  # `zoom` names TransitMapZoom, defined after it
Transit.model_rebuild()  # `map` names TransitMap, defined after it
CardRead.model_rebuild()  # `transit` / `station` name the classes above
NoteRead.model_rebuild()


class ReviewCreate(BaseModel):
    rating: Rating
    confidence: float | None = PydanticField(
        default=None, ge=0, le=1, description="Measured 0-1 confidence; stored, not scheduled."
    )


class ReviewReplace(ReviewCreate):
    """`PUT /cards/{id}/review` (spec 038): the card's latest review, recorded at `reviewed_at`
    (within 1 s), now rated `rating`."""

    reviewed_at: AwareDatetime


class DeckStats(BaseModel):
    total: int  # cards, not notes
    due: int  # size of the servable queue (sibling burying applied, spec 014)
    new: int
    reviewed_today: int
    next_due: datetime | None  # earliest time after now a card becomes servable; null if none
    new_today: int  # distinct cards first reviewed today (local day in tz), from ReviewLog (021)
    milestone: int  # the new-card milestone size M, 1-200 (spec 021)
    streak: int  # days in the current run, frozen days included (spec 024 decision 4)
    streak_start: date | None  # the run's first local day; null when streak = 0
    history_start: date  # the first local review day, or today when there are none
    # One letter per local day from history_start to today: s studied, f frozen, m missed,
    # p today not yet studied (spec 024).
    history: str
    due_new: int  # never-reviewed cards in the servable queue (a subset of `due`)
    # The app's daily ladder (spec 021 decision 5), display only: nothing is held back.
    at_risk_total: int  # 0 when the at-risk step doesn't exist today (fewer than AT_RISK_MIN)
    at_risk_done: int
    reviews_total: int
    reviews_done: int  # = reviewed_today - new_today


class ReviewEntry(BaseModel):
    """MCP `review_history` (spec 031): one `ReviewLog` row with the card as it is now."""

    card_id: UUID
    reviewed_at: datetime  # UTC
    rating: Rating
    confidence: float | None
    card: CardRead | None  # null once the card was deleted


class StrugglingCard(BaseModel):
    """MCP `struggling_cards` (spec 031): an existing card's `again` count in the window."""

    card: CardRead
    reviews: int  # all ratings of the card in the window
    again: int
    last_again_at: datetime  # UTC


class CurveReview(BaseModel):
    """`GET /cards/curves` (spec 035): one review and the memory state just before it."""

    reviewed_at: datetime  # UTC
    rating: Rating
    stability_before: float | None  # null when the card was new or the row predates spec 021
    last_review_before: datetime | None


class CardCurve(BaseModel):
    """A reviewed card's memory state and its reviews (ascending), to draw R(t). No card text."""

    id: UUID
    stability: float
    last_review: datetime
    reviews: list[CurveReview]


class Curves(BaseModel):
    """`GET /cards/curves`: FSRS `decay` (w[20]) and the cards, most recently reviewed first."""

    decay: float
    cards: list[CardCurve]


class MilestoneSetting(BaseModel):
    """MCP `new_card_milestone`: the size of the new-card steps the app shows (spec 021)."""

    milestone: int


class AddCardsResult(BaseModel):
    added: list[CardRead]
    skipped: list[CardRead]  # existing cards whose front matched


class AddNotesResult(BaseModel):
    added: list[NoteRead]
    skipped: list[NoteRead]  # existing notes whose duplicate key matched


class AddNotesReply(AddNotesResult):
    """MCP only: never-reviewed cards after the insert, and the milestone size."""

    new: int
    milestone: int


class ReportCreate(BaseModel):
    reason: ReportReason
    comment: str | None = PydanticField(
        default=None, description="Trimmed, 1-500 chars; required when the reason is other."
    )

    @field_validator("comment")
    @classmethod
    def _trimmed(cls, comment: str | None) -> str | None:
        comment = (comment or "").strip() or None
        if comment and len(comment) > 500:
            raise ValueError("comment is at most 500 characters")
        return comment

    @model_validator(mode="after")
    def _other_needs_comment(self) -> "ReportCreate":
        if self.reason == ReportReason.other and self.comment is None:
            raise ValueError("a comment is required when the reason is other")
        return self


class ReportRead(BaseModel):
    id: UUID
    card_id: UUID
    note_id: UUID
    reason: ReportReason
    comment: str | None
    status: ReportStatus
    resolution: str | None
    created_at: datetime
    updated_at: datetime
    resolved_at: datetime | None
    card: CardRead | None  # null once the card is deleted

    @classmethod
    def of(cls, report: Report, card: CardRead | None) -> "ReportRead":
        return cls(**report.model_dump(), card=card)


class FeedbackCreate(BaseModel):
    """`POST /feedback` (spec 046): the app's feedback to the developer."""

    message: str = PydanticField(description="Trimmed, 1-2000 chars.")
    kind: FeedbackKind = FeedbackKind.other


class FeedbackRead(BaseModel):
    id: UUID
    user_email: str  # who sent it (spec 030a: only the owner sees other users' feedback)
    kind: FeedbackKind
    message: str
    status: FeedbackStatus
    resolution: str | None
    created_at: datetime
    closed_at: datetime | None


ACTIVITY_DATA_MAX = 4096  # bytes of an event's serialized `data`


class ActivityEventIn(BaseModel):
    """One event as the app sends it (spec 029). Validated on its own: a bad one is skipped."""

    id: UUID
    kind: str = PydanticField(pattern=r"^[a-z][a-z_]{0,39}$")
    at: AwareDatetime
    tz: str = PydanticField(max_length=64)
    session: UUID
    app_version: str = PydanticField(max_length=32)
    build: str = PydanticField(max_length=32)
    os: str = PydanticField(max_length=32)
    card_id: UUID | None = None
    data: dict[str, Any] = PydanticField(default_factory=dict)

    @field_validator("at")
    @classmethod
    def _to_utc(cls, value: datetime) -> datetime:
        return value.astimezone(UTC)

    @field_validator("tz")
    @classmethod
    def _known_zone(cls, value: str) -> str:
        try:
            ZoneInfo(value)
        except (ZoneInfoNotFoundError, ValueError, OSError) as error:
            raise ValueError(f"unknown time zone {value!r}") from error
        return value

    @field_validator("data")
    @classmethod
    def _small_data(cls, value: dict[str, Any]) -> dict[str, Any]:
        if len(json.dumps(value, separators=(",", ":")).encode()) > ACTIVITY_DATA_MAX:
            raise ValueError(f"data is at most {ACTIVITY_DATA_MAX} bytes")
        return value


STUDY_LATENCY = "study_latency"  # activity kind (spec 037), forwarded to PostHog when valid
LatencyMs = Annotated[int, PydanticField(ge=0, le=60_000)]


class StudyLatencyData(BaseModel):
    """The `data` of a `study_latency` event (spec 037): a rating's tap → next card (or "All caught
    up"), in ms. Only a valid one is forwarded to PostHog; any event is stored as sent (029)."""

    model_config = ConfigDict(extra="forbid", strict=True)

    outcome: Literal["next_card", "caught_up"]
    total_ms: LatencyMs
    request_ms: LatencyMs
    review_ms: LatencyMs
    refill_ms: LatencyMs | None
    server_ms: LatencyMs | None
    render_ms: LatencyMs


class ActivityBatch(BaseModel):
    events: list[Any]  # each element validated on its own (`ActivityEventIn`)


class ActivityIngest(BaseModel):
    stored: int
    duplicates: int
    rejected: int


class ActivityEventRead(BaseModel):
    id: UUID
    kind: str
    at: datetime  # UTC
    local_at: datetime  # `at` in `tz`, with its offset
    tz: str
    session: UUID
    card_id: UUID | None
    app_version: str
    build: str
    os: str
    data: dict[str, Any]
    received_at: datetime

    @classmethod
    def of(cls, event: ActivityEvent) -> "ActivityEventRead":
        local_at = event.at.astimezone(ZoneInfo(event.tz))
        return cls(**event.model_dump(), local_at=local_at)


# --- Accounts (spec 030a) ----------------------------------------------------------------------


class MeRead(BaseModel):
    id: UUID
    email: str
    provider: str | None  # "apple" | "google"; null for the migrated owner before sign-in
    created_at: datetime


class PersonalToken(BaseModel):
    """A personal access token as listed: never the token itself, nor its hash."""

    id: UUID
    name: str | None
    scope: TokenScope
    created_at: datetime
    expires_at: datetime | None
    last_used_at: datetime | None


class PersonalTokenCreate(BaseModel):
    """`POST /me/tokens` (spec 030b): only from the app (an `la-carte-ios` access token)."""

    name: str = PydanticField(min_length=1, max_length=60)
    scope: TokenScope = TokenScope.deck
    expires_in_days: int | None = PydanticField(default=None, ge=1, le=365)

    @field_validator("name", mode="before")
    @classmethod
    def _trimmed(cls, name: Any) -> Any:
        return name.strip() if isinstance(name, str) else name


class PersonalTokenCreated(PersonalToken):
    """A new personal access token: the only reply that ever holds `token`."""

    token: str


class PostHogConfig(BaseModel):
    key: str  # the project key (`phc_…`): write-only, shipped to browsers
    host: str


class AnalyticsConfig(BaseModel):
    """`GET /analytics/config` (spec 036): `posthog` is null when analytics are off."""

    posthog: PostHogConfig | None

    @classmethod
    def of(cls, settings: config.Settings) -> "AnalyticsConfig":
        key = settings.posthog_key
        return cls(posthog=PostHogConfig(key=key, host=settings.posthog_host) if key else None)


# --- Anki import (spec 053) ----------------------------------------------------------------------


class AnkiSkipReason(StrEnum):
    cloze = "cloze"
    unsupported_note_type = "unsupported_note_type"
    media_only = "media_only"
    empty_field = "empty_field"
    suspended = "suspended"


class AnkiNoteCounts(BaseModel):
    """`found` = `imported` + `duplicates` + `skipped`."""

    found: int = 0
    imported: int = 0
    duplicates: int = 0  # matched an existing note or an earlier one of the file
    skipped: int = 0  # the sum of `skipped[].notes`


class AnkiCardCounts(BaseModel):
    """`found` = `imported` + `duplicates` + `skipped`."""

    found: int = 0
    imported: int = 0
    duplicates: int = 0  # cards of duplicate notes
    skipped: int = 0  # the sum of `skipped[].cards`


class AnkiSkipped(BaseModel):
    reason: AnkiSkipReason
    notes: int = 0
    cards: int = 0


class AnkiNoteType(BaseModel):
    """User text: sent to the client only, never logged."""

    name: str
    notes: int
    imported: bool
    front: str | None  # the Anki field that becomes `front`
    back: str | None
    dropped_fields: list[str]  # the type's other fields


class AnkiDropped(BaseModel):
    images: int = 0
    audio: int = 0
    math: int = 0  # fields kept with math source text
    formatting: int = 0  # fields whose HTML was simplified
    fields: int = 0  # non-empty fields of imported notes that were dropped
    tags: int = 0  # imported notes with tags
    decks: int = 0  # Anki decks of imported cards merged into the one deck; 0 when one


class AnkiScheduling(BaseModel):
    """How each imported card's memory state was obtained (spec 053 decision 6)."""

    fsrs: int = 0
    replayed: int = 0
    sm2: int = 0
    new: int = 0


class AnkiSample(BaseModel):
    front: str
    back: str
    directions: list[str]  # e.g. "front -> back"


class AnkiImportReport(BaseModel):
    """`POST /import/anki`: what comes over and what doesn't (spec 053)."""

    dry_run: bool
    format: Literal["anki21b", "anki21", "anki2"]
    scheduling_included: bool
    notes: AnkiNoteCounts
    cards: AnkiCardCounts
    skipped: list[AnkiSkipped]  # every reason, in `AnkiSkipReason` order
    note_types: list[AnkiNoteType]
    dropped: AnkiDropped
    scheduling: AnkiScheduling
    samples: list[AnkiSample]  # up to 5, dry run only
