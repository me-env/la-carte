"""The public web pages (specs 030h, 033c, 033d, 033e, 033f, 043): landing, privacy policy,
support, and the connect home with one page per app, each with a phone and a computer setup, filled
once at startup; with a PostHog key, every page also runs PostHog's script and ours (spec 043)."""

import base64
import html
import json
import re
from pathlib import Path
from urllib.parse import quote, urlsplit

from starlette.staticfiles import StaticFiles
from starlette.types import Scope

from la_carte_api.config import Settings
from la_carte_api.connect_pages import (
    CONNECT_PAGES,
    OTHER_CONFIG,
    OTHER_TOKEN_CONFIG,
    ConnectPage,
    Logo,
)

SITE = Path(__file__).parent / "site"
DEFAULT_OPERATOR = "the developer of la carte"
APP_TEMPLATE = "connect-app.html"  # every /connect/<slug>, filled from its row (spec 033e)
PAGES = {
    "/": "index.html",
    "/privacy": "privacy.html",
    "/support": "support.html",
    "/connect": "connect.html",
    **{f"/connect/{page.slug}": APP_TEMPLATE for page in CONNECT_PAGES},
}
# posthog-js's `dist/array.no-external.js`, copied byte for byte from `web/node_modules` at the
# version `web/package.json` pins (spec 043 decision 1; a test keeps the two equal).
POSTHOG_JS = "1.456.2"
VENDOR = SITE / "vendor"
# Every page may run same-origin scripts only: /site/copy.js on /connect* (spec 033c) and, with a
# PostHog key, posthog-js and /site/analytics.js (spec 043), which may only talk to PostHog's host.
SITE_CSP = (
    "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self'; media-src 'self'; "
    "connect-src {connect}; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
)
CONNECT_HEADERS = {
    "X-Content-Type-Options": "nosniff",
    "Referrer-Policy": "no-referrer",
    "Permissions-Policy": "camera=(), microphone=(), geolocation=(), clipboard-read=()",
}
LOGOS = "/site/media/logos/"
# The /connect pages' footer line: they show other companies' names and marks (owner's decision,
# 2026-11-30). Microsoft's wording is the one its VS Code brand guidelines ask for.
TRADEMARKS = (
    "Claude, Claude Code, ChatGPT, Codex, Mistral, Vibe, Cursor, Pi, OpenCode and T3 Code are"
    " trademarks of their respective owners. Visual Studio Code, VS Code, and the Visual Studio"
    " Code icon are trademarks of Microsoft Corporation. La Carte isn’t affiliated with or endorsed"
    " by them."
)

# `<!-- if name -->kept when name is set<!-- else -->kept when unset<!-- end -->` (else optional).
# Blocks don't nest.
BLOCK = re.compile(r"<!-- if (\w+) -->(.*?)(?:<!-- else -->(.*?))?<!-- end -->", re.DOTALL)
# `{{name}}`: the value, HTML-escaped. `{{{name}}}`: raw, only for HTML that this module builds
# (every value in it escaped) or that `connect_pages.py` commits.
PLACEHOLDER = re.compile(r"\{\{\{(\w+)\}\}\}|\{\{(\w+)\}\}")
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


def claude_add_link(mcp_url: str) -> str:
    """Claude's custom connector install link, name and URL prefilled (spec 033e "Links")."""
    base = "https://claude.ai/customize/connectors?modal=add-custom-connector"
    return base + "&connectorName=La%20Carte&connectorUrl=" + pct(mcp_url)


def analytics_host(settings: Settings) -> str | None:
    """PostHog's host when analytics are on (a key is set), else None."""
    return (settings.posthog_key and settings.posthog_host) or None


def page_headers(host: str | None) -> dict[str, dict[str, str]]:
    """Route path -> the page's headers (spec 043 decision 9): every page sends `SITE_CSP`, its
    `connect-src` PostHog's origin when analytics are on; /connect* also `CONNECT_HEADERS`."""
    parts = urlsplit(host or "")
    csp = SITE_CSP.format(connect=f"{parts.scheme}://{parts.netloc}" if host else "'none'")
    headers = {"Content-Security-Policy": csp}
    return {
        path: headers | CONNECT_HEADERS if path.startswith("/connect") else headers
        for path in PAGES
    }


def analytics_tags(settings: Settings) -> str:
    """The `<head>` scripts that run PostHog on the site (spec 043 decision 2), '' without a key:
    posthog-js, then ours, which reads the key and host from its `data-` attributes."""
    host = analytics_host(settings)
    if not host:
        return ""
    vendor = f'<script src="/site/vendor/posthog-{POSTHOG_JS}.js" defer></script>'
    key, host = html.escape(settings.posthog_key or ""), html.escape(host)
    ours = f'<script src="/site/analytics.js" data-key="{key}" data-host="{host}" defer></script>'
    return vendor + ours


def page_values(settings: Settings) -> dict[str, str]:
    """Placeholder values from config. An unset (or empty) value is '', except the operator,
    which falls back to DEFAULT_OPERATOR. `mcp_url` is the MCP resource clients type (030b)."""
    mcp_url = settings.base_url + "/mcp"
    vscode = vscode_link(mcp_url)
    app_store = settings.app_store_url or ""
    testflight = "" if app_store else settings.testflight_url or ""
    return {
        "support_email": settings.support_email or "",
        # The landing shows one: the App Store badge, else the TestFlight link, else "Coming soon".
        "app_store_url": app_store,
        "testflight_url": testflight,
        "store_soon": "" if app_store or testflight else "yes",
        "operator": settings.operator_name or DEFAULT_OPERATOR,
        "source_url": settings.source_url or "",
        "mcp_url": mcp_url,
        "claude_add_link": claude_add_link(mcp_url),
        "vscode_link": vscode,
        "vscode_web_link": "https://vscode.dev/redirect?url=" + pct(vscode),
        "cursor_link": cursor_link(mcp_url),
        "trademarks": TRADEMARKS,
        "tiles_chat": tiles("chat", "computer"),
        "tiles_coding": tiles("coding", "computer"),
        "tiles_chat_phone": tiles("chat", "phone"),
        "public_base": settings.base_url,
        "page_link_wbr": address(settings.base_url + "/connect"),
        "coding_names": and_list([page.name for page in CONNECT_PAGES if page.group == "coding"]),
        "other_config": OTHER_CONFIG.replace("<url>", mcp_url),
        "other_token_config": OTHER_TOKEN_CONFIG.replace("<url>", mcp_url),
        "analytics": analytics_tags(settings),
    }


def fill(template: str, values: dict[str, str]) -> str:
    """Resolves the if/else blocks, then replaces `{{name}}` with its HTML-escaped value and
    `{{{name}}}` with its raw value."""

    def block(match: re.Match[str]) -> str:
        name, then, otherwise = match.groups()
        return then if values[name] else otherwise or ""

    def placeholder(match: re.Match[str]) -> str:
        raw, escaped = match.groups()
        return values[raw] if raw else html.escape(values[escaped])

    return PLACEHOLDER.sub(placeholder, BLOCK.sub(block, template))


def mark(logo: Logo) -> str:
    """An app's mark: the owner's file at its scale class, with the dark file in a `<picture>`
    when the owner ships one."""
    scale = f"scale-{round(logo.scale * 100)}"
    img = f'<img class="{scale}" src="{html.escape(LOGOS + logo.light)}" alt="">'
    if logo.dark:
        dark = html.escape(LOGOS + logo.dark)
        source = f'<source media="(prefers-color-scheme: dark)" srcset="{dark}">'
        img = f"<picture>{source}{img}</picture>"
    return f'<span class="mark">{img}</span>'


def tiles(group: str, setup: str) -> str:
    """The home grid's tiles of one group in one setup (spec 033e "Home texts"): each links to its
    page in the same setup (spec 033f decision 4); the phone setup's ids end in `-phone`. A click
    is the `connect_client_chosen` step (spec 043 decision 5)."""
    suffix = "-phone" if setup == "phone" else ""
    rows = []
    for page in CONNECT_PAGES:
        if page.group != group:
            continue
        slug = html.escape(page.slug)
        caption = (
            f'<span class="caption">{html.escape(page.caption)}</span>' if page.caption else ""
        )
        rows.append(
            f'<a class="tile" id="tile-{slug}{suffix}" data-attr="connect_client_chosen"'
            f' data-client="{slug}" data-setup="{setup}" href="/connect/{slug}#{setup}">'
            f"{mark(page.logo)}"
            f'<span class="name">{html.escape(page.name)}</span>{caption}</a>'
        )
    return "\n".join(rows)


def and_list(names: list[str]) -> str:
    """`a, b and c`."""
    return ", ".join(names[:-1]) + " and " + names[-1]


def address(url: str) -> str:
    """A page address to read (spec 033f decision 8): every part escaped, a `<wbr>` after each `/`
    so it only breaks there. Its text stays the address: the share button sends it."""
    return "/<wbr>".join(html.escape(part) for part in url.split("/"))


PRIVACY = "No forms, no cookies. We count visits and clicks anonymously. "


def phone_privacy_note(page: ConnectPage) -> str:
    """The phone setup's privacy note (spec 033f "Privacy notes per setup")."""
    button = {
        "direct": f"The button only opens {page.name}.",
        "paste": f"The button copies and opens {page.name}, nothing else.",
    }.get(page.kind, "The button only shares this page's address.")
    return PRIVACY + button


def privacy_note(page: ConnectPage) -> str:
    button = {
        "direct": f"The button only opens {page.name}.",
        "editor": f"The button only opens {page.name}.",
        "paste": f"The button copies and opens {page.name}, nothing else.",
        "cli": "The button only copies: nothing runs until you paste.",
        "pointer": "The button only opens another page of this site.",
    }[page.kind]
    return PRIVACY + button


LINK_FIELD = re.compile(r"<(url|claude_add_link|vscode_link|vscode_web_link|cursor_link)>")


def app_values(page: ConnectPage, values: dict[str, str]) -> dict[str, str]:
    """The app template's values for one row: its texts with `<url>` and the links filled in,
    and which of the template's blocks show in each setup (spec 033f: the computer setup is
    033e's page, the phone setup a chat app's phone link or, for the rest, "send it over")."""
    links = values | {"url": values["mcp_url"]}

    def text(field: str) -> str:
        return LINK_FIELD.sub(lambda match: links[match[1]], field)

    kind, link, web_link = page.kind, text(page.link), page.web_link
    opens = kind in ("direct", "editor")
    chat = kind in ("direct", "paste")

    def flag(on: bool) -> str:
        return "1" if on else ""

    return values | {
        "slug": page.slug,
        "name": page.name,
        "subtitle": page.subtitle,
        "mark": mark(page.logo),
        "link": link,
        "web_link": web_link,
        "primary_id": f"{page.slug}-add-link" if kind == "direct" else f"{page.slug}-link",
        "primary_label": page.label,
        "open_web": flag(opens and link.startswith("https://")),
        "open_app": flag(opens and not link.startswith("https://")),
        "paste_app": flag(kind == "paste" and bool(link)),
        "paste_web": flag(kind == "paste" and not link),
        "browser_line": flag(kind == "paste" and bool(link)),
        "cli": flag(kind == "cli"),
        "editor": flag(kind == "editor"),
        "pointer": flag(kind == "pointer"),
        "next": page.next,
        "url_label": {
            "direct": "Or paste the connector URL yourself",
            "paste": "Connector URL",
        }.get(kind, ""),
        "command": text(page.command),
        "diff": text(page.diff),
        "diff_note": page.diff_note,
        "token_command": text(page.token_command),
        "token_steps": "".join(f"<li>{step}</li>" for step in page.token_steps),
        "token_diff": text(page.token_diff),
        "token_diff_note": page.token_diff_note,
        "note": page.note,
        "privacy_note": privacy_note(page),
        "phone_direct": flag(kind == "direct"),
        "phone_paste": flag(kind == "paste"),
        "phone_remote": flag(not chat),
        "phone_link": text(page.phone_link),
        "phone_browser_link": link + "#no_universal_links" if kind == "direct" else "",
        "phone_next": page.phone_next,
        "phone_line": page.phone_line,
        "phone_note": page.phone_note,
        "phone_privacy_note": phone_privacy_note(page),
        "page_link_wbr": address(f"{values['public_base']}/connect/{page.slug}"),
    }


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
    """Route path -> filled HTML for every page; each /connect/<slug> from its row."""
    values = page_values(settings)
    pages = {
        path: fill((SITE / name).read_text(), values)
        for path, name in PAGES.items()
        if name != APP_TEMPLATE
    }
    template = (SITE / APP_TEMPLATE).read_text()
    for page in CONNECT_PAGES:
        pages[f"/connect/{page.slug}"] = fill(template, app_values(page, values))
    return {path: keep_tokens(body) for path, body in pages.items()}


SVG_CSP = "default-src 'none'; style-src 'unsafe-inline'"


class MediaFiles(StaticFiles):
    """`site/media/*`, cacheable for a day; SVGs under a CSP that blocks script and fetches."""

    def file_response(self, full_path, stat_result, scope: Scope, status_code: int = 200):
        response = super().file_response(full_path, stat_result, scope, status_code)
        response.headers["Cache-Control"] = "public, max-age=86400"
        if str(full_path).endswith(".svg"):
            # Same origin as /app: an SVG opened directly must not run script or load anything.
            response.headers["Content-Security-Policy"] = SVG_CSP
        return response
