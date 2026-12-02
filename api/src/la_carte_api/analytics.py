"""Usage events and log export to PostHog (spec 036). A strict no-op without `LA_CARTE_POSTHOG_KEY`.

Every event is built here, from allowlisted values only: enums, counts, durations, anonymized ids
and names of tools, fields and errors. Never field values, card or note text, photo URLs, search
queries, comments, feedback, tool arguments or results, exception messages, emails, tokens, client
IPs or query strings (decision 4).

Identity (decision 3): `distinct_id` is an HMAC of the user id under a salt held in memory only and
replaced at each UTC midnight (and each restart), so a user's events group within a UTC day and
can't be tied to the account. No person profiles.
"""

import hashlib
import hmac
import logging
import re
import secrets
import threading
import time
import traceback
import warnings
from collections.abc import Callable, Iterable
from dataclasses import dataclass
from datetime import datetime
from typing import Any, Protocol
from urllib.parse import urlsplit
from uuid import UUID, uuid4

from mcp.server.auth.middleware.auth_context import get_access_token
from mcp.server.mcpserver import MCPServer
from mcp.server.mcpserver.exceptions import ToolError
from opentelemetry.sdk._logs import LoggerProvider, LoggingHandler
from opentelemetry.sdk._logs.export import BatchLogRecordProcessor, LogRecordExporter
from opentelemetry.sdk.resources import Resource
from pydantic import ValidationError

from la_carte_api import deck
from la_carte_api.config import Settings
from la_carte_api.models import (
    STUDY_LATENCY,
    ActivityEventIn,
    NoteCreate,
    NoteType,
    Rating,
    StudyLatencyData,
    TokenKind,
    utcnow,
)

log = logging.getLogger(__name__)

APP = "la-carte"
SERVICE = "la-carte-api"
# Not `uvicorn.access`: its raw paths hold card ids; `la_carte_api.http` (spec 037) carries the same
# requests as route templates. The access log stays on stdout (Dokploy).
LOGGERS = ("la_carte_api", "uvicorn.error")
BOTS = re.compile(r"bot|crawl|spider|preview|monitor", re.IGNORECASE)
MAX_LABEL = 60  # client names and user agents
PERSONAL_TOKEN = "personal token"


# --- Events (decision 5) -----------------------------------------------------------------------


@dataclass(frozen=True)
class Event:
    name: str
    properties: dict[str, Any]


def source_of(kind: TokenKind, client_id: str | None) -> str:
    """`source` of a REST call: the app (`ios`), the web app (`web`), else `token` (a personal
    access token, or an agent's OAuth token on REST)."""
    if kind == TokenKind.access and client_id == "la-carte-ios":
        return "ios"
    if kind == TokenKind.access and client_id == "la-carte-web":
        return "web"
    return "token"


def review_rated(rating: Rating, source: str, has_confidence: bool, duration_ms: float) -> Event:
    """`duration_ms`: the server time of the rating, entry to commit (spec 037), integer ms."""
    properties = {"rating": rating.value, "source": source, "has_confidence": has_confidence}
    return Event("review_rated", properties | {"duration_ms": round(duration_ms)})


def review_replaced(rating: Rating, previous: Rating, source: str, duration_ms: float) -> Event:
    """A replaced review (spec 038), instead of a second `review_rated`."""
    properties = {"rating": rating.value, "previous_rating": previous.value, "source": source}
    return Event("review_replaced", properties | {"duration_ms": round(duration_ms)})


def elapsed_ms(start: float) -> float:
    """Milliseconds since `start` (a `time.perf_counter()` value)."""
    return (time.perf_counter() - start) * 1000


def study_latency(event: ActivityEventIn) -> Event | None:
    """The app's `study_latency` activity event as a PostHog event (spec 037 decision 6), or None
    for another kind or invalid `data`. Only the timings and the app/iOS versions: never the
    session, card, time zone or event id."""
    if event.kind != STUDY_LATENCY:
        return None
    try:
        data = StudyLatencyData.model_validate(event.data)
    except ValidationError:
        return None
    properties = data.model_dump() | {
        "refill": data.refill_ms is not None,
        "app_version": event.app_version,
        "build": event.build,
        "os": event.os,
        "source": "ios",
    }
    return Event(STUDY_LATENCY, properties)


def notes_added(
    notes: Iterable[NoteCreate], added: int, cards: int, skipped: int, source: str
) -> Event:
    types = sorted({NoteType(note.type).value for note in notes})
    properties = {"count": added, "cards": cards, "skipped": skipped, "types": types}
    return Event("notes_added", properties | {"source": source})


def client_kind(client_id: str) -> str:
    """`client` of a sign-in: the app, the web app, or an agent."""
    return {"la-carte-ios": "ios", "la-carte-web": "web"}.get(client_id, "agent")


def signed_in(provider: str, client_id: str, new_account: bool) -> Event:
    properties = {"provider": provider, "client": client_kind(client_id)}
    return Event("signed_in", properties | {"new_account": new_account})


def account_deleted(provider: str | None) -> Event:
    return Event("account_deleted", {"provider": provider or "none"})


def origin(url: str) -> str | None:
    """`scheme://host[:port]` of an http(s) URL, else None."""
    try:
        parts = urlsplit(url)
    except ValueError:
        return None
    if parts.scheme not in ("http", "https") or not parts.netloc or "@" in parts.netloc:
        return None
    return f"{parts.scheme}://{parts.netloc}".lower()


def pageview(base_url: str, path: str, referer: str | None) -> Event:
    """A site page view (decision 7): the page's address, and the referring site's origin when it
    is another site (never its path or query)."""
    properties: dict[str, Any] = {
        "$current_url": base_url + path,
        "$pathname": path,
        "$host": urlsplit(base_url).netloc,
    }
    referrer = origin(referer or "")
    if referrer and referrer != origin(base_url):
        properties["$referrer"] = referrer
    return Event("$pageview", properties)


def counted_view(method: str, user_agent: str | None) -> bool:
    """A site page view worth counting: a `GET` from something that isn't a bot."""
    return method == "GET" and not BOTS.search(user_agent or "")


def label(text: str | None) -> str | None:
    return text[:MAX_LABEL] if text else None


def user_agent_product(user_agent: str | None) -> str | None:
    """The first product token of a `User-Agent` (`claude-code/2.1.3`), at most 60 characters."""
    tokens = (user_agent or "").split()
    return label(tokens[0]) if tokens else None


def schema_names(schema: Any) -> set[str]:
    """Every property name of a JSON schema (the names a validation error may cite)."""
    names: set[str] = set()
    if isinstance(schema, dict):
        for key, value in schema.items():
            if key == "properties" and isinstance(value, dict):
                names |= set(value)
            names |= schema_names(value)
    elif isinstance(schema, list):
        for value in schema:
            names |= schema_names(value)
    return names


def error_fields(error: ValidationError, known: set[str]) -> list[str]:
    """`loc: type` of each validation error, list indexes and any name outside the tool's schema
    (a dict key is the caller's data) as `*`. Never the error's `input` or `msg`."""

    def part(name: int | str) -> str:
        return name if isinstance(name, str) and name in known else "*"

    return sorted(
        {".".join(part(name) for name in err["loc"]) + ": " + err["type"] for err in error.errors()}
    )


def root_cause(error: BaseException) -> BaseException:
    """What a tool raised under the SDK's `ToolError` wrappers (`NotFound`, `ValidationError`…);
    a bare `ToolError` when nothing else was raised."""
    while isinstance(error, ToolError) and error.__cause__ is not None:
        error = error.__cause__
    return error


def error_type(error: BaseException) -> str:
    """The exception's class name; any "not found" of the deck is `NotFound`."""
    return "NotFound" if isinstance(error, deck.NotFound) else type(error).__name__


def mcp_tool_call(
    tool: str,
    duration_ms: float,
    error: Exception | None,
    known_tool: bool,
    schema: Any,
    client_name: str | None,
    user_agent: str | None,
    auth: str,
) -> Event:
    """`$mcp_tool_call` (decision 6): PostHog's MCP event and property names."""
    properties: dict[str, Any] = {
        "$mcp_tool_name": tool if known_tool else "unknown",  # never the caller's raw text
        "$mcp_duration_ms": round(max(duration_ms, 0.0), 3),
        "$mcp_is_error": error is not None,
        "$mcp_client_name": client_name,
        "$mcp_user_agent": user_agent,
        "auth": auth,
    }
    if error is not None:
        cause = root_cause(error)
        properties["$mcp_error_type"] = error_type(cause) if known_tool else "UnknownTool"
        if isinstance(cause, ValidationError):
            properties["$mcp_error_fields"] = error_fields(cause, schema_names(schema))
    return Event("$mcp_tool_call", properties)


# --- Sending -----------------------------------------------------------------------------------


class Client(Protocol):
    """What we use of `posthog.Posthog` (tests pass a recording fake)."""

    def capture(self, event: str, **kwargs: Any) -> Any: ...

    def shutdown(self) -> None: ...


def report_error(error: Exception, *_: Any) -> None:
    log.warning("PostHog send failed: %s", type(error).__name__)


def make_client(settings: Settings) -> Client:
    """The real PostHog client (background thread; built only when the key is set)."""
    from posthog import Posthog

    return Posthog(
        settings.posthog_key or "",
        host=settings.posthog_host,
        disable_geoip=True,
        on_error=report_error,
        enable_exception_autocapture=False,
    )


class Analytics:
    """Sends events when a client exists (the key is set); otherwise does nothing at all."""

    def __init__(self, client: Client | None = None, clock: Callable[[], datetime] = utcnow):
        self.client = client
        self.clock = clock  # tests move it across midnight
        self._lock = threading.Lock()
        self._day = None
        self._salt = b""

    def anonymous_id(self, user_id: UUID) -> str:
        """HMAC-SHA256 of the user id under today's salt (decision 3)."""
        with self._lock:
            day = self.clock().date()
            if day != self._day:
                self._day, self._salt = day, secrets.token_bytes(32)
            salt = self._salt
        return hmac.new(salt, str(user_id).encode(), hashlib.sha256).hexdigest()[:32]

    def capture(
        self, event: Event, user_id: UUID | None = None, timestamp: datetime | None = None
    ) -> None:
        """Queues the event (a user's anonymized id, or a fresh random one), at `timestamp` when
        it happened earlier (default: now). Never raises."""
        if self.client is None:
            return
        try:
            distinct_id = self.anonymous_id(user_id) if user_id else str(uuid4())
            when = {"timestamp": timestamp} if timestamp else {}
            self.client.capture(
                event.name,
                distinct_id=distinct_id,
                properties={**event.properties, "app": APP, "$process_person_profile": False},
                options={"process_person_profile": False},
                **when,
            )
        except Exception as error:  # analytics must never break a request
            log.warning("PostHog capture failed: %s", type(error).__name__)

    def shutdown(self) -> None:
        """Flushes the queue (server shutdown)."""
        if self.client is None:
            return
        try:
            self.client.shutdown()
        except Exception as error:
            log.warning("PostHog shutdown failed: %s", type(error).__name__)


def from_settings(settings: Settings) -> Analytics:
    """No key: no client (nothing is ever sent)."""
    return Analytics(make_client(settings) if settings.posthog_key else None)


# --- MCP tool usage (decision 6) ---------------------------------------------------------------


class TrackedMCPServer(MCPServer):
    """Emits `$mcp_tool_call` for every tool call; the result or exception passes unchanged.
    `client_name(client_id)` resolves an OAuth client's registered name."""

    def __init__(
        self,
        *args: Any,
        analytics: Analytics,
        client_name: Callable[[str], Any],
        **kwargs: Any,
    ) -> None:
        super().__init__(*args, **kwargs)
        self.analytics = analytics
        self.client_name = client_name
        self._client_names: dict[str, str | None] = {}

    async def call_tool(self, name: str, arguments: dict[str, Any], context: Any = None) -> Any:
        if self.analytics.client is None:
            return await super().call_tool(name, arguments, context)
        start = time.perf_counter()
        error: Exception | None = None
        try:
            return await super().call_tool(name, arguments, context)
        except Exception as raised:
            error = raised
            raise
        finally:
            await self._track(name, (time.perf_counter() - start) * 1000, error, context)

    async def _track(self, name: str, ms: float, error: Exception | None, context: Any) -> None:
        try:
            token = get_access_token()
            personal = token is not None and getattr(token, "kind", None) == TokenKind.pat
            client = PERSONAL_TOKEN if personal else await self._name_of(token)
            tool = self._tool_manager.get_tool(name)
            event = mcp_tool_call(
                name, ms, error, tool is not None, tool.parameters if tool else None,
                client, user_agent_product(headers_of(context).get("user-agent")),
                "token" if personal else "oauth",
            )  # fmt: skip
            subject = token.subject if token else None
            self.analytics.capture(event, UUID(subject) if subject else None)
        except Exception as failure:  # never let counting change the reply
            log.warning("MCP tool call not counted: %s", type(failure).__name__)

    async def _name_of(self, token: Any) -> str | None:
        """The OAuth client's DCR `client_name`, cached per `client_id`."""
        if token is None:
            return None
        client_id = token.client_id
        if client_id not in self._client_names:
            client = await self.client_name(client_id)
            self._client_names[client_id] = label(client.client_name if client else None)
        return self._client_names[client_id]


def headers_of(context: Any) -> dict[str, str]:
    """The HTTP request headers of a tool call (none in process)."""
    try:
        return {key.lower(): value for key, value in (context.headers or {}).items()}
    except Exception:  # no request (in-process client)
        return {}


# --- Server logs (decision 10) -----------------------------------------------------------------


def make_log_exporter(settings: Settings) -> LogRecordExporter:
    """OTLP over HTTP to PostHog Logs (built only when the key is set)."""
    from opentelemetry.exporter.otlp.proto.http._log_exporter import OTLPLogExporter

    return OTLPLogExporter(
        endpoint=f"{settings.posthog_host}/i/v1/logs",
        headers={"Authorization": f"Bearer {settings.posthog_key}"},
    )


def frames(tb: Any) -> str:
    """A traceback's frames (file, line, function), without the exception's message or locals."""
    return "".join(
        f"  File {frame.filename}, line {frame.lineno}, in {frame.name}\n"
        for frame in traceback.extract_tb(tb)
    )


def scrubbed(record: logging.LogRecord) -> logging.LogRecord:
    """A copy of the record (stdout keeps the original): an exception becomes its type and frames,
    never its message (a pydantic or SQL error can hold card text)."""
    copy = logging.makeLogRecord(record.__dict__)
    if copy.exc_info:
        exc_type, _, tb = copy.exc_info
        copy.__dict__["exception.type"] = exc_type.__name__ if exc_type else "Exception"
        copy.__dict__["exception.stacktrace"] = frames(tb)
    copy.exc_info = None
    copy.exc_text = None
    return copy


class ScrubbedHandler(LoggingHandler):
    """OTel's handler over `scrubbed` records."""

    def __init__(self, provider: LoggerProvider) -> None:
        with warnings.catch_warnings():  # the SDK handler is deprecated, not removed
            warnings.simplefilter("ignore", DeprecationWarning)
            super().__init__(level=logging.INFO, logger_provider=provider)
        self.provider = provider
        self.levels: dict[str, int] = {}

    def emit(self, record: logging.LogRecord) -> None:
        super().emit(scrubbed(record))


def export_logs(exporter: LogRecordExporter) -> ScrubbedHandler:
    """Attaches a handler sending `LOGGERS` (INFO and above) to `exporter`, replacing a previous
    one. stdout logging is unchanged."""
    provider = LoggerProvider(resource=Resource.create({"service.name": SERVICE, "app": APP}))
    provider.add_log_record_processor(BatchLogRecordProcessor(exporter))
    handler = ScrubbedHandler(provider)
    for name in LOGGERS:
        logger = logging.getLogger(name)
        for old in [h for h in logger.handlers if isinstance(h, ScrubbedHandler)]:
            stop_log_export(old)
        handler.levels[name] = logger.level
        if logger.level == logging.NOTSET or logger.level > logging.INFO:
            logger.setLevel(logging.INFO)
        logger.addHandler(handler)
    return handler


def stop_log_export(handler: ScrubbedHandler) -> None:
    """Detaches the handler, restores the loggers' levels and flushes what is queued."""
    for name, level in handler.levels.items():
        logger = logging.getLogger(name)
        if handler in logger.handlers:
            logger.removeHandler(handler)
            logger.setLevel(level)
    handler.provider.shutdown()
