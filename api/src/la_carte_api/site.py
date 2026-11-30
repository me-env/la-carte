"""The public web pages (specs 030h, 033c, 033d): landing, privacy policy, support and the connect
page, filled once at startup."""

import base64
import html
import json
import re
from pathlib import Path
from urllib.parse import quote

from starlette.staticfiles import StaticFiles
from starlette.types import Scope

from la_carte_api.config import Settings

SITE = Path(__file__).parent / "site"
DEFAULT_OPERATOR = "the developer of la carte"
PAGES = {
    "/": "index.html",
    "/privacy": "privacy.html",
    "/support": "support.html",
    "/connect": "connect.html",
}
# Only /connect runs a script: the same-origin /site/copy.js (spec 033c). The other pages have none.
CONNECT_CSP = (
    "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self'; connect-src 'none'; "
    "base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
)
PAGE_HEADERS = {
    "/connect": {
        "Content-Security-Policy": CONNECT_CSP,
        "X-Content-Type-Options": "nosniff",
        "Referrer-Policy": "no-referrer",
        "Permissions-Policy": "camera=(), microphone=(), geolocation=(), clipboard-read=()",
    },
}

# `<!-- if name -->kept when name is set<!-- else -->kept when unset<!-- end -->` (else optional).
BLOCK = re.compile(r"<!-- if (\w+) -->(.*?)(?:<!-- else -->(.*?))?<!-- end -->", re.DOTALL)
PLACEHOLDER = re.compile(r"\{\{(\w+)\}\}")
# A code block of /connect: a copy target, or a diff (`class="diff"`). Its text holds no tags, only
# entities.
CODE_BLOCK = re.compile(r'(<pre( class="diff")?><code id="[^"]+">)(.*?)(</code></pre>)', re.DOTALL)


def pct(text: str) -> str:
    """Percent-encodes every byte except RFC 3986 unreserved characters (spec 033d "Links")."""
    return quote(text, safe="")


def vscode_link(mcp_url: str) -> str:
    """VS Code's MCP install link for the connector (spec 033d "Links")."""
    config = json.dumps({"name": "la-carte", "type": "http", "url": mcp_url}, separators=(",", ":"))
    return "vscode:mcp/install?" + pct(config)


def cursor_link(mcp_url: str) -> str:
    """Cursor's MCP install deep link for the connector (spec 033d "Links")."""
    config = base64.b64encode(json.dumps({"url": mcp_url}, separators=(",", ":")).encode())
    base = "cursor://anysphere.cursor-deeplink/mcp/install?name=la-carte&config="
    return base + pct(config.decode())


def page_values(settings: Settings) -> dict[str, str]:
    """Placeholder values from config. An unset (or empty) value is '', except the operator,
    which falls back to DEFAULT_OPERATOR. `mcp_url` is the MCP resource clients type (030b)."""
    mcp_url = settings.base_url + "/mcp"
    vscode = vscode_link(mcp_url)
    return {
        "support_email": settings.support_email or "",
        "app_store_url": settings.app_store_url or "",
        "operator": settings.operator_name or DEFAULT_OPERATOR,
        "source_url": settings.source_url or "",
        "mcp_url": mcp_url,
        "vscode_link": vscode,
        "vscode_web_link": "https://vscode.dev/redirect?url=" + pct(vscode),
        "cursor_link": cursor_link(mcp_url),
    }


def fill(template: str, values: dict[str, str]) -> str:
    """Resolves the if/else blocks, then replaces `{{name}}` with its HTML-escaped value."""

    def block(match: re.Match[str]) -> str:
        name, then, otherwise = match.groups()
        return then if values[name] else otherwise or ""

    resolved = BLOCK.sub(block, template)
    return PLACEHOLDER.sub(lambda match: html.escape(values[match[1]]), resolved)


def tokens(text: str) -> str:
    """Wraps each space-free run in `<span class="tok">`, so a line wraps only at spaces (browsers
    also break after `-`: `la-` / `carte`)."""
    return re.sub(r"\S+", r'<span class="tok">\g<0></span>', text)


def keep_tokens(page: str) -> str:
    """Token-wraps every code block of the page; in a diff, each line (with its newline) also
    goes in a `<span class="line">`, so a wrapped line keeps a hanging indent past the `+`. Only
    text goes in the spans: the `textContent` the copy script copies stays byte-identical."""

    def block(match: re.Match[str]) -> str:
        start, diff, text, end = match.groups()
        if not diff:
            return start + tokens(text) + end
        lines = text.splitlines(keepends=True)
        return start + "".join(f'<span class="line">{tokens(line)}</span>' for line in lines) + end

    return CODE_BLOCK.sub(block, page)


def render_pages(settings: Settings) -> dict[str, str]:
    """Route path -> filled HTML for every page."""
    values = page_values(settings)
    return {
        path: keep_tokens(fill((SITE / name).read_text(), values)) for path, name in PAGES.items()
    }


class MediaFiles(StaticFiles):
    """`site/media/*`, cacheable for a day."""

    def file_response(self, full_path, stat_result, scope: Scope, status_code: int = 200):
        response = super().file_response(full_path, stat_result, scope, status_code)
        response.headers["Cache-Control"] = "public, max-age=86400"
        return response
