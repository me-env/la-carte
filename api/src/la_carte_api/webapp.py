"""The web app (spec 034): the built Svelte SPA (`web/dist`, `LA_CARTE_WEB_DIR`), served at `/app`.

- `/app` → 308 `/app/`.
- `/app/assets/<file>`: Vite's hashed files, cached for a year. A missing one is a 404, never
  `index.html` (a stale tab loading an old chunk must fail visibly, not parse HTML as JS).
- `/app/<name>`: a file at the top of the folder (`theme.js`, …), else `index.html` (the History
  API fallback: `/app/`, `/app/callback`, `/app/cards/12`, …), both revalidated on every load.
- No path outside the folder is ever read; a `..` segment is a 404. Without a build (pytest, a dev
  who never built it) every `/app/` path answers 404 "The web app isn't built.".
Every response carries `HEADERS` (decision 6), with PostHog's origin added to `connect-src` when
analytics are on (spec 036 decision 9). All public: the files hold no data.
"""

from pathlib import Path
from urllib.parse import urlsplit

from starlette.requests import Request
from starlette.responses import FileResponse, PlainTextResponse, RedirectResponse, Response
from starlette.routing import Route

HEADERS = {
    "Content-Security-Policy": (
        "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' https:; "
        "connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
    ),
    "X-Content-Type-Options": "nosniff",
    "Referrer-Policy": "no-referrer",
    "Permissions-Policy": "camera=(), microphone=(), geolocation=(), payment=(), usb=()",
    "Cross-Origin-Opener-Policy": "same-origin",
}


def headers(analytics_host: str | None = None) -> dict[str, str]:
    """`HEADERS`; with an analytics host, its origin is also allowed in `connect-src`."""
    if not analytics_host:
        return HEADERS
    parts = urlsplit(analytics_host)
    csp = HEADERS["Content-Security-Policy"].replace(
        "connect-src 'self';", f"connect-src 'self' {parts.scheme}://{parts.netloc};"
    )
    return HEADERS | {"Content-Security-Policy": csp}


IMMUTABLE = {"Cache-Control": "public, max-age=31536000, immutable"}
NO_CACHE = {"Cache-Control": "no-cache"}
NOT_BUILT = "The web app isn't built."


def file_in(folder: Path, name: str) -> Path | None:
    """`folder/name` when `name` is one plain, visible file name of a file directly in `folder`
    (after resolving symlinks); else None."""
    if not name or "/" in name or "\\" in name or name.startswith("."):
        return None
    path = folder / name
    if not path.is_file() or path.resolve().parent != folder.resolve():
        return None
    return path


def routes(dist: Path, analytics_host: str | None = None) -> list[Route]:
    """The `/app` routes over the build in `dist` (checked per request: a build made after the
    start is served). `analytics_host`: PostHog's host when analytics are on."""
    sent = headers(analytics_host)

    def not_found(text: str = "Not Found") -> Response:
        return PlainTextResponse(text, status_code=404, headers=sent | NO_CACHE)

    def built() -> bool:
        return (dist / "index.html").is_file()

    async def root(_: Request) -> Response:
        return RedirectResponse("/app/", status_code=308, headers=sent)

    async def asset(request: Request) -> Response:
        if not built():
            return not_found(NOT_BUILT)
        path = file_in(dist / "assets", request.path_params["file"])
        return FileResponse(path, headers=sent | IMMUTABLE) if path else not_found()

    async def page(request: Request) -> Response:
        if not built():
            return not_found(NOT_BUILT)
        name = request.path_params["path"]
        if ".." in name.split("/"):
            return not_found()
        path = file_in(dist, name) or dist / "index.html"
        return FileResponse(path, headers=sent | NO_CACHE)

    return [
        Route("/app", root),
        Route("/app/assets/{file:path}", asset),
        Route("/app/{path:path}", page),
    ]
