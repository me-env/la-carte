import asyncio
import logging
import re
import time
from collections.abc import Callable
from contextlib import asynccontextmanager
from datetime import datetime, timedelta
from pathlib import Path
from uuid import UUID

from fastapi import FastAPI
from mcp.server.transport_security import TransportSecuritySettings
from sqlalchemy.engine import Engine
from sqlmodel import Session
from starlette.middleware.gzip import GZipMiddleware
from starlette.responses import FileResponse, HTMLResponse
from starlette.routing import BaseRoute, Match, Mount
from starlette.types import ASGIApp, Message, Receive, Scope, Send

from la_carte_api import analytics, auth, deck, health, oauth, webapp
from la_carte_api.build import source_hash
from la_carte_api.config import Settings
from la_carte_api.db import open_database
from la_carte_api.identity import apple_from, provider_from
from la_carte_api.mcp_server import build_mcp
from la_carte_api.models import utcnow
from la_carte_api.rest import router
from la_carte_api.site import (
    PAGES,
    POSTHOG_JS,
    SITE,
    VENDOR,
    MediaFiles,
    analytics_host,
    page_headers,
    render_pages,
)

log = logging.getLogger(__name__)
# One line per request (spec 037), always at INFO: stdout via the root handler the MCP server sets
# up, and PostHog Logs when the key is set.
http_log = logging.getLogger("la_carte_api.http")
http_log.setLevel(logging.INFO)
STATIC = Path(__file__).parent / "static"
# The la carte icon (rendered by docs/design/brand/render.py), for clients showing the site icon.
ICONS = {
    "/favicon.ico": ("favicon.ico", "image/x-icon"),
    "/icon.png": ("icon.png", "image/png"),
    "/apple-touch-icon.png": ("apple-touch-icon.png", "image/png"),
    "/icon.svg": ("icon.svg", "image/svg+xml"),
    # Apple's Sign in with Apple logo for the consent page's button (spec 030g), byte-for-byte from
    # developer.apple.com/design/resources (Logo-Sign-in-with-Apple, Left-aligned Small): never edit
    "/apple-logo-white.svg": ("apple-logo-white.svg", "image/svg+xml"),
    "/apple-logo-black.svg": ("apple-logo-black.svg", "image/svg+xml"),
    # Google's "G" for the consent page's Google button, byte-for-byte from the Sign in with Google
    # branding guidelines' download (signin-assets.zip, Android + Web/SVG, Light and Dark, Show
    # text=No, Shape=Pill): never edit. The page shows only the G, cropped from the file.
    "/google-logo-light.svg": ("google-logo-light.svg", "image/svg+xml"),
    "/google-logo-dark.svg": ("google-logo-dark.svg", "image/svg+xml"),
}
# Served without a bearer token: clients fetch them anonymously (plus all of /site/media/, a mount).
# Every other REST route needs one. (Public too, as Starlette routes rather than REST: the OAuth
# routes of `oauth.routes`, the web app's cookie-authenticated `/oauth/session*` and its files at
# `/app*`, spec 034.) test_accounts.py checks every other REST route (token, scope and cross-user
# cases) by excluding these, and lists the public Starlette routes.
SCRIPTS = {  # the site's scripts (specs 033c, 043)
    "/site/copy.js": SITE / "copy.js",
    "/site/analytics.js": SITE / "analytics.js",
    f"/site/vendor/posthog-{POSTHOG_JS}.js": VENDOR / f"posthog-{POSTHOG_JS}.js",
}
PUBLIC_PATHS = {"/health", *ICONS, *PAGES, "/site/site.css", *SCRIPTS, "/analytics/config"}
PRUNE_EVERY = 24 * 60 * 60  # seconds: activity older than 90 days goes at start, then daily
# Spec 060: client headers tying a log line to an app session and to the app's `request` event.
SESSION_HEADER = b"x-lacarte-session"
REQUEST_ID_HEADER = b"x-request-id"
UUID_TEXT = re.compile(r"^[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$")


def file_route(file: Path, media_type: str) -> Callable[[], FileResponse]:
    def serve() -> FileResponse:
        headers = {"Cache-Control": "public, max-age=86400"}
        return FileResponse(file, media_type=media_type, headers=headers)

    return serve


def page_route(body: str, extra_headers: dict[str, str]) -> Callable[[], HTMLResponse]:
    """A site page. Not counted here: its own script sends the page view (spec 043 decision 8)."""
    headers = {"Cache-Control": "public, max-age=300", **extra_headers}

    def page() -> HTMLResponse:
        return HTMLResponse(body, headers=headers)

    return page


def strip_query(record: logging.LogRecord) -> bool:
    """Access-log filter: drops the query string from the logged path. Queries carry OAuth codes
    and states (`/oauth/callback`) and searches, which the privacy policy says aren't logged."""
    args = record.args
    if isinstance(args, tuple) and len(args) == 5 and isinstance(args[2], str):
        record.args = (*args[:2], args[2].split("?", 1)[0], *args[3:])
    return True


def quiet_access_log() -> None:
    """Installs `strip_query` on uvicorn's access log (once; `create_app` runs for every server,
    including `scripts/api-dev.sh` and the Docker image)."""
    access = logging.getLogger("uvicorn.access")
    if strip_query not in access.filters:
        access.addFilter(strip_query)


def prune(engine: Engine) -> int:
    """Applies the activity retention (spec 029; the privacy policy promises 90 days)."""
    with Session(engine) as session:
        return deck.prune_activity(session)


def check_health(engine: Engine, now: datetime | None = None) -> int:
    """Spec 060: files the previous UTC day's app health feedback. Never raises (logged): it
    must not stop pruning or the next run."""
    try:
        with Session(engine) as session:
            return health.check_day(session, (now or utcnow()).date() - timedelta(days=1))
    except Exception:
        log.exception("app health check failed")
        return 0


async def prune_daily(engine: Engine, every: float = PRUNE_EVERY) -> None:
    """Checks app health (spec 060), then prunes the activity log, every `every` seconds while
    the server runs."""
    while True:
        await asyncio.sleep(every)
        await asyncio.to_thread(check_health, engine)
        try:
            await asyncio.to_thread(prune, engine)
        except Exception:  # a failed run must not stop the next ones
            log.exception("activity pruning failed")


def with_scope_challenge(app: ASGIApp) -> ASGIApp:
    """Adds `scope="deck"` to the 401 challenge of `/mcp` (MCP authorization spec): the SDK
    sends only `resource_metadata`."""

    async def wrapped(scope: Scope, receive: Receive, send: Send) -> None:
        async def send_with_scope(message: Message) -> None:
            if message["type"] == "http.response.start" and message["status"] == 401:
                message = {**message, "headers": [
                    (name, value + b', scope="deck"' if name == b"www-authenticate" else value)
                    for name, value in message["headers"]
                ]}  # fmt: skip
            await send(message)

        await app(scope, receive, send_with_scope)

    return wrapped


def route_template(scope: Scope, request: Scope, routes: list[BaseRoute]) -> str:
    """The matched route's template (`/cards/{card_id}/review`, `/mcp`, `/token`), never the raw
    path; `unmatched` only when no route matched (a 404 of the catch-all `/` mount).
    `scope["route"]` is set for FastAPI's routes and inside the MCP app, but not for the plain
    Starlette routes (`oauth.py`) or mounts: those are matched again against `request`, the scope
    as received (before a mount changed its `root_path`)."""
    if path := getattr(scope.get("route"), "path", ""):
        return path
    for route in routes:
        if isinstance(route, Mount) and not route.path:
            continue  # the catch-all `/` mount: its own router sets `scope["route"]`
        if route.matches(request)[0] is not Match.NONE:
            return getattr(route, "path", "") or "unmatched"
    return "unmatched"


def client_ids(scope: Scope) -> dict[str, str]:
    """Spec 060 decision 5: `session_hash` (the app session, HMAC under the daily salt: the raw
    session never reaches a log) and `request_id` (a nonce, as sent), each only when its header
    is a UUID (headers are client input)."""
    headers = dict(scope["headers"])
    ids = {}
    if UUID_TEXT.fullmatch(session := headers.get(SESSION_HEADER, b"").decode("latin-1")):
        ids["session_hash"] = scope["app"].state.analytics.anonymous_id(UUID(session))
    if UUID_TEXT.fullmatch(request_id := headers.get(REQUEST_ID_HEADER, b"").decode("latin-1")):
        ids["request_id"] = request_id
    return ids


def log_request(
    method: str, route: str, status: int, ms: float, ids: dict[str, str] | None = None
) -> None:
    """Spec 037 decision 2: one line per request, its attributes filterable in PostHog Logs.
    Spec 060: plus `client_ids`, also at the end of the message (` s=<8 hex> r=<uuid>`) so plain
    `docker logs` show bursts."""
    ids = ids or {}
    attributes = {"http.method": method, "http.route": route, "http.status_code": status}
    extra = attributes | {"duration_ms": ms} | ids
    suffix = f" s={ids['session_hash'][:8]}" if "session_hash" in ids else ""
    suffix += f" r={ids['request_id']}" if "request_id" in ids else ""
    http_log.info("%s %s %d %.1fms%s", method, route, status, ms, suffix, extra=extra)


def with_server_timing(app: ASGIApp) -> ASGIApp:
    """Spec 037: `Server-Timing: app;dur=<ms>` on every response (receipt → response start) and a
    request log line (not for `/health`). Pure ASGI: `/mcp` streams pass through unbuffered."""

    async def wrapped(scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http":
            await app(scope, receive, send)
            return
        start = time.perf_counter()
        started = False
        request = dict(scope)  # before routing changes it (see `route_template`)
        routes = scope["app"].router.routes
        ids = client_ids(scope)

        async def send_with_timing(message: Message) -> None:
            nonlocal started
            if message["type"] == "http.response.start":
                started = True
                ms = analytics.elapsed_ms(start)
                timing = (b"server-timing", f"app;dur={ms:.1f}".encode())
                message = {**message, "headers": [*message.get("headers", []), timing]}
                if scope["path"] != "/health":
                    log_request(
                        scope["method"],
                        route_template(scope, request, routes),
                        message["status"],
                        ms,
                        ids,
                    )
            await send(message)

        try:
            await app(scope, receive, send_with_timing)
        except Exception:
            if not started:  # Starlette's error middleware answers 500 outside this one
                ms = analytics.elapsed_ms(start)
                route = route_template(scope, request, routes)
                log_request(scope["method"], route, 500, ms, ids)
            raise

    return wrapped


def create_app(settings: Settings | None = None) -> FastAPI:
    settings = settings or Settings()
    quiet_access_log()
    if settings.api_token and not settings.owner_email:  # before touching the database
        raise RuntimeError("LA_CARTE_API_TOKEN is set: set LA_CARTE_OWNER_EMAIL too")
    identity = provider_from(settings)  # refuses a configuration that must not start
    apple = apple_from(settings)  # likewise
    key, new_key = settings.database_keys()
    engine, first_start = open_database(settings.database_url, settings.owner_email, key, new_key)
    with Session(engine) as session:
        auth.import_owner(
            session, settings.owner_email, settings.api_token, first_start=first_start
        )
    check_health(engine)  # spec 060: at start (deploys restart often: idempotent), then daily
    prune(engine)  # spec 029: at start, then daily (lifespan)
    deck.sync_station_maps(engine)  # spec 049: decks follow the bundles' map data
    # Spec 036: nothing at all without the key (no client, no log exporter).
    usage = analytics.from_settings(settings)
    logs = analytics.export_logs(analytics.make_log_exporter(settings)) if usage.client else None
    authorization = oauth.LaCarteOAuth(engine, settings, identity, apple=apple, usage=usage)
    mcp = build_mcp(engine, settings, authorization, usage)
    mcp_app = mcp.streamable_http_app(
        streamable_http_path="/mcp",
        stateless_http=True,
        json_response=True,
        # Access is controlled by the bearer token, not by the Host header.
        transport_security=TransportSecuritySettings(enable_dns_rebinding_protection=False),
    )

    @asynccontextmanager
    async def lifespan(_: FastAPI):
        pruning = asyncio.create_task(prune_daily(engine))
        try:
            async with mcp.session_manager.run():
                yield
        finally:
            pruning.cancel()
            usage.shutdown()  # flushes the queued events
            if logs:
                analytics.stop_log_export(logs)

    app = FastAPI(title="la carte", lifespan=lifespan)
    app.state.engine = engine
    app.state.settings = settings
    app.state.oauth = authorization
    app.state.analytics = usage
    app.state.log_export = logs
    build = source_hash()

    @app.get("/health")
    def health() -> dict[str, str]:
        return {"status": "ok", "build": build}

    for path, (name, media_type) in ICONS.items():
        app.add_api_route(path, file_route(STATIC / name, media_type), include_in_schema=False)

    # Web pages (specs 030h, 033c, 043): filled from config once, here.
    headers = page_headers(analytics_host(settings))
    for path, body in render_pages(settings).items():
        route = page_route(body, headers[path])
        app.add_api_route(path, route, methods=["GET", "HEAD"], include_in_schema=False)
    css = file_route(SITE / "site.css", "text/css; charset=utf-8")
    app.add_api_route("/site/site.css", css, include_in_schema=False)
    for path, file in SCRIPTS.items():
        script = file_route(file, "text/javascript; charset=utf-8")
        app.add_api_route(path, script, include_in_schema=False)
    app.mount("/site/media", MediaFiles(directory=SITE / "media"))

    app.include_router(router)
    app.router.routes.extend(oauth.routes(authorization))  # before the mount: ours win
    app.router.routes.extend(oauth.session_routes(authorization))  # spec 034
    app.router.routes.extend(
        webapp.routes(settings.web_root, settings.posthog_key and settings.posthog_host)
    )  # spec 034
    # Serves /mcp (bearer-checked by the SDK) and /register; mounted last.
    app.mount("/", with_scope_challenge(mcp_app))
    app.add_middleware(GZipMiddleware, minimum_size=1000)  # spec 049: map windows are 4-12 KB
    app.add_middleware(with_server_timing)  # spec 037
    return app
