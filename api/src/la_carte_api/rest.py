"""REST API consumed by the iOS app."""

import tempfile
import time
from datetime import UTC, datetime
from functools import partial
from pathlib import Path
from typing import Annotated
from uuid import UUID

import anyio.to_thread
from anyio import from_thread
from fastapi import APIRouter, Depends, HTTPException, Query, Request, Response, status
from fastapi.concurrency import run_in_threadpool
from sqlmodel import Session

from la_carte_api import analytics, anki, auth, deck, geo, transit
from la_carte_api.analytics import Analytics
from la_carte_api.auth import (
    AccountDeleter,
    CurrentUser,
    PrincipalDep,
    SessionDep,
    StatsUser,
    TokenCreator,
)
from la_carte_api.models import (
    ActivityBatch,
    ActivityEventRead,
    ActivityIngest,
    AnalyticsConfig,
    AnkiImportReport,
    AreaMap,
    CardCreate,
    CardRead,
    CardUpdate,
    Curves,
    DeckStats,
    FeedbackCreate,
    MeRead,
    Network,
    NetworkImport,
    NetworkImported,
    NetworkMap,
    NoteCreate,
    NoteRead,
    NoteType,
    NoteUpdate,
    PersonalToken,
    PersonalTokenCreate,
    PersonalTokenCreated,
    ReportCreate,
    ReportRead,
    ReviewCreate,
    ReviewReplace,
    utcnow,
)

router = APIRouter()


def _usage(request: Request) -> Analytics:
    return request.app.state.analytics


def _source(principal: PrincipalDep) -> str:
    return analytics.source_of(principal.kind, principal.client_id)


Usage = Annotated[Analytics, Depends(_usage)]  # spec 036: counts, never content
Source = Annotated[str, Depends(_source)]


# --- Analytics (spec 036) -----------------------------------------------------------------------


@router.get("/analytics/config", response_model=AnalyticsConfig)
def analytics_config(request: Request, response: Response):
    """Public: the web app's PostHog project key and host, or `{"posthog": null}` (no key: the
    web app loads no analytics)."""
    response.headers["Cache-Control"] = "public, max-age=300"
    return AnalyticsConfig.of(request.app.state.settings)


# --- Notes (spec 014a) -------------------------------------------------------------------------


@router.get("/notes", response_model=list[NoteRead])
def list_notes(
    session: SessionDep,
    user: CurrentUser,
    query: str | None = None,
    type: NoteType | None = None,
    limit: int = Query(100, le=500),
):
    return deck.list_notes(session, user, query, type, limit)


@router.post("/notes", response_model=NoteRead, status_code=status.HTTP_201_CREATED)
def add_note(
    session: SessionDep, user: CurrentUser, body: NoteCreate, usage: Usage, source: Source
):
    note = _call(deck.add_notes, session, user, [body]).added[0]
    usage.capture(analytics.notes_added([body], 1, len(note.cards), 0, source), user)
    return note


@router.get("/notes/{note_id}", response_model=NoteRead)
def get_note(session: SessionDep, user: CurrentUser, note_id: UUID):
    return _call(deck.get_note, session, user, note_id)


@router.patch("/notes/{note_id}", response_model=NoteRead)
def update_note(session: SessionDep, user: CurrentUser, note_id: UUID, body: NoteUpdate):
    return _call(deck.update_note, session, user, note_id, body)


@router.delete("/notes/{note_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_note(session: SessionDep, user: CurrentUser, note_id: UUID):
    _call(deck.delete_note, session, user, note_id)


# --- Transit networks (spec 039) ---------------------------------------------------------------


@router.get("/networks", response_model=list[Network])
def list_networks(session: SessionDep, user: CurrentUser):
    return deck.list_networks(session, user)


@router.post("/networks", response_model=NetworkImported, status_code=status.HTTP_201_CREATED)
def add_network(session: SessionDep, user: CurrentUser, body: NetworkImport, response: Response):
    """Adds the network (201) or makes the deck match it again (200)."""
    imported, created = _call(deck.add_network, session, user, body)
    if not created:
        response.status_code = status.HTTP_200_OK
    return imported


@router.get("/networks/{network_id}/map", response_model=NetworkMap)
def network_map(session: SessionDep, user: CurrentUser, network_id: UUID):
    """The whole network's map for its `place` cards (spec 051): 404 unless mapped."""
    return _call(deck.network_map, session, user, network_id)


@router.get("/maps/{map_id}", response_model=AreaMap)
def area_map(user: CurrentUser, map_id: str):
    """The base map of `location` cards on `map_id` (spec 056): paris, france or world."""
    if map_id not in geo.MAPS:
        raise HTTPException(status.HTTP_404_NOT_FOUND, f"No map named {map_id!r}")
    return geo.area_map(map_id)


@router.delete("/networks/{network_id}", status_code=status.HTTP_204_NO_CONTENT)
def remove_network(session: SessionDep, user: CurrentUser, network_id: UUID):
    _call(deck.remove_network, session, user, network_id)


# --- Cards -------------------------------------------------------------------------------------


@router.get("/cards", response_model=list[CardRead])
def list_cards(
    session: SessionDep,
    user: CurrentUser,
    query: str | None = None,
    limit: int = Query(100, le=500),
):
    return deck.list_cards(session, user, query, limit)


@router.post("/cards", response_model=CardRead, status_code=status.HTTP_201_CREATED)
def add_card(session: SessionDep, user: CurrentUser, body: CardCreate):
    return _call(deck.add_cards, session, user, [body]).added[0]


@router.get("/cards/due", response_model=list[CardRead])
def due_cards(
    session: SessionDep,
    user: CurrentUser,
    limit: int = Query(20, le=200),
    at: datetime | None = None,
):
    # `at` (naive = UTC) asks for the queue as it will be then, never earlier than now (spec 040).
    now = utcnow()
    if at:
        now = max(at.replace(tzinfo=at.tzinfo or UTC), now)
    return deck.due_cards(session, user, limit, now=now)


@router.get("/cards/curves", response_model=Curves)
def card_curves(
    session: SessionDep,
    user: CurrentUser,
    since: datetime | None = None,
    from_: Annotated[datetime | None, Query(alias="from")] = None,
):
    return deck.curves(session, user, since, from_)


@router.get("/cards/{card_id}", response_model=CardRead)
def get_card(session: SessionDep, user: CurrentUser, card_id: UUID):
    return _call(deck.get_card, session, user, card_id)


@router.patch("/cards/{card_id}", response_model=CardRead)
def update_card(session: SessionDep, user: CurrentUser, card_id: UUID, body: CardUpdate):
    return _call(deck.update_card, session, user, card_id, body)


@router.delete("/cards/{card_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_card(session: SessionDep, user: CurrentUser, card_id: UUID):
    _call(deck.delete_card, session, user, card_id)


@router.post("/cards/{card_id}/review", response_model=CardRead)
def review_card(
    session: SessionDep,
    user: CurrentUser,
    card_id: UUID,
    body: ReviewCreate,
    usage: Usage,
    source: Source,
):
    start = time.perf_counter()
    card = _call(deck.review_card, session, user, card_id, body.rating, None, body.confidence)
    rated = analytics.review_rated(
        body.rating, source, body.confidence is not None, analytics.elapsed_ms(start)
    )
    usage.capture(rated, user)
    return card


@router.put("/cards/{card_id}/review", response_model=CardRead)
def replace_review(
    session: SessionDep,
    user: CurrentUser,
    card_id: UUID,
    body: ReviewReplace,
    usage: Usage,
    source: Source,
):
    """Replaces the card's latest review, the one at `reviewed_at` (spec 038); 409 when it can't
    be (not the latest, older than 24 h, or recorded before 038)."""
    start = time.perf_counter()
    replace = partial(deck.replace_last_review, confidence=body.confidence)
    card, previous = _call(replace, session, user, card_id, body.rating, body.reviewed_at)
    usage.capture(
        analytics.review_replaced(body.rating, previous, source, analytics.elapsed_ms(start)), user
    )
    return card


@router.post(
    "/cards/{card_id}/report", response_model=ReportRead, status_code=status.HTTP_201_CREATED
)
def report_card(
    session: SessionDep, user: CurrentUser, card_id: UUID, body: ReportCreate, response: Response
):
    """Holds the card out of study until an agent closes the report (spec 015).
    An already active `broken_photo` report is returned with 200 instead of a new one."""
    report, created = _call(deck.report_card, session, user, card_id, body)
    if not created:
        response.status_code = status.HTTP_200_OK
    return report


@router.get("/stats", response_model=DeckStats)
def stats(session: SessionDep, user: StatsUser, tz: str = "UTC"):
    """`tz`: IANA time zone defining the local days of `reviewed_today`, `new_today`, `streak`
    and `history`."""
    try:
        zone = deck.time_zone(tz)
    except deck.UnknownTimeZone as error:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, str(error)) from error
    return deck.stats(session, user, tz=zone)


@router.post("/feedback", status_code=status.HTTP_204_NO_CONTENT)
def send_feedback(session: SessionDep, user: CurrentUser, body: FeedbackCreate):
    """Feedback from the user to the developer, the same as MCP `send_feedback` (spec 046).
    No REST listing: triage stays on MCP (`list_feedback`)."""
    try:
        deck.send_feedback(session, user, body.message, body.kind)
    except deck.InvalidFeedback as error:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, str(error)) from error


# --- Account (spec 030a) ----------------------------------------------------------------------


@router.get("/me", response_model=MeRead)
def get_me(session: SessionDep, user: CurrentUser):
    return deck.me(session, user)


@router.delete("/me", status_code=status.HTTP_204_NO_CONTENT)
def delete_me(request: Request, session: SessionDep, user: AccountDeleter, usage: Usage):
    """Deletes the account and everything it owns, at once (App Store 5.1.1(v)), after revoking
    its Sign in with Apple authorization (best effort: Apple being down never keeps the data).
    Only from the app (an `la-carte-ios` access token): a PAT or an agent's token gets 403 and
    nothing is deleted (spec 030a decision 7)."""
    from_thread.run(request.app.state.oauth.revoke_provider_grants, user)
    usage.capture(analytics.account_deleted(deck.me(session, user).provider), user)
    deck.delete_account(session, user)


@router.get("/me/tokens", response_model=list[PersonalToken])
def list_tokens(session: SessionDep, user: CurrentUser):
    return auth.list_personal_tokens(session, user)


@router.post("/me/tokens", response_model=PersonalTokenCreated, status_code=status.HTTP_201_CREATED)
def create_token(session: SessionDep, user: TokenCreator, body: PersonalTokenCreate):
    """A personal access token, shown once. Only from the app (an `la-carte-ios` access
    token): a PAT or an agent's token gets 403."""
    try:
        return auth.create_personal_token(session, user, body)
    except auth.TooManyTokens as error:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, str(error)) from error


@router.delete("/me/tokens/{token_id}", status_code=status.HTTP_204_NO_CONTENT)
def revoke_token(session: SessionDep, user: CurrentUser, token_id: UUID):
    try:
        auth.revoke_personal_token(session, user, token_id)
    except auth.TokenNotFound as error:
        raise HTTPException(status.HTTP_404_NOT_FOUND, str(error)) from error


# --- Activity (spec 029) ----------------------------------------------------------------------


@router.post("/activity", response_model=ActivityIngest)
def post_activity(session: SessionDep, user: CurrentUser, body: ActivityBatch, usage: Usage):
    """The app's activity events; each is validated on its own (invalid ones are `rejected`).
    Each newly stored valid `study_latency` also goes to PostHog, anonymized (spec 037)."""
    try:
        counts, stored = deck.store_activity(session, user, body.events)
    except deck.TooManyEvents as error:
        raise HTTPException(status.HTTP_413_CONTENT_TOO_LARGE, str(error)) from error
    for event in stored:
        if latency := analytics.study_latency(event):
            usage.capture(latency, user, timestamp=event.at)
    return counts


@router.get("/activity", response_model=list[ActivityEventRead])
def list_activity(
    session: SessionDep,
    user: CurrentUser,
    since: datetime | None = None,
    until: datetime | None = None,
    card_id: UUID | None = None,
    kind: str | None = None,
    session_id: Annotated[UUID | None, Query(alias="session")] = None,
    limit: int = Query(100, ge=1, le=deck.ACTIVITY_LIST_MAX),
):
    return deck.list_activity(session, user, since, until, card_id, kind, session_id, limit)


# --- Anki import (spec 053) ---------------------------------------------------------------------

UNPACKED_RATIO = 2.5  # the unpacked collection's limit, relative to the upload's (AnkiWeb's ratio)


def _too_large(max_mb: int) -> HTTPException:
    return HTTPException(
        status.HTTP_413_CONTENT_TOO_LARGE,
        f"This file is over {max_mb} MB. Export again with “Include media” unticked.",
    )


async def _receive(request: Request, path: Path, max_mb: int) -> None:
    """Streams the body to `path`, refusing it past `max_mb`."""
    limit = max_mb * 1024 * 1024
    if int(request.headers.get("content-length") or 0) > limit:
        raise _too_large(max_mb)
    size = 0
    with path.open("wb") as file:
        async for chunk in request.stream():
            size += len(chunk)
            if size > limit:
                raise _too_large(max_mb)
            await anyio.to_thread.run_sync(file.write, chunk)


def _import_package(
    session: Session, user: UUID, package: Path, max_mb: int, dry_run: bool
) -> AnkiImportReport:
    try:
        limit = int(max_mb * 1024 * 1024 * UNPACKED_RATIO)
        collection = anki.read(package, package.parent, limit)
    except anki.TooLarge as error:
        raise _too_large(max_mb) from error
    except anki.NotAnkiExport as error:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, str(error)) from error
    return deck.import_anki(session, user, collection, dry_run)


@router.post("/import/anki", response_model=AnkiImportReport)
async def import_anki(
    request: Request, session: SessionDep, user: CurrentUser, usage: Usage, dry_run: bool = True
):
    """Body: an Anki `.apkg` / `.colpkg`, as is (`application/octet-stream`). The report of what
    comes over; `dry_run=false` also imports it, all or nothing (spec 053). The file is kept in
    a temporary folder for the request only, and never logged."""
    max_mb = request.app.state.settings.import_max_mb
    with tempfile.TemporaryDirectory(prefix="la-carte-import-") as workdir:
        package = Path(workdir) / "upload"
        await _receive(request, package, max_mb)
        report = await run_in_threadpool(_import_package, session, user, package, max_mb, dry_run)
    usage.capture(analytics.anki_imported(report), user)
    return report


def _call(operation, *args):
    """Runs a deck operation; not found → 404, a broken note rule → 422, a review that can't be
    replaced → 409, each `{"detail": message}`."""
    try:
        return operation(*args)
    except deck.NotFound as error:
        raise HTTPException(status.HTTP_404_NOT_FOUND, str(error)) from error
    except deck.ReviewNotReplaceable as error:
        raise HTTPException(status.HTTP_409_CONFLICT, str(error)) from error
    except (deck.InvalidNote, transit.InvalidNetwork) as error:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, str(error)) from error
