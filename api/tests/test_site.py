"""Specs 030h, 033c, 033d, 033e, 033f, 043: landing, privacy, support and connect pages served by
the API. Spec 043's analytics attributes are tested on their own (end of file); the earlier specs'
tests read the pages without them (`bare`)."""

import hashlib
import html
import json
import re
import shutil
import subprocess
from html.parser import HTMLParser

import pytest
from fastapi.testclient import TestClient

from la_carte_api.app import create_app
from la_carte_api.config import Settings
from la_carte_api.site import (
    SITE,
    VENDOR,
    claude_add_link,
    cursor_link,
    fill,
    page_values,
    vscode_link,
)

PAGES = ["/", "/privacy", "/support"]  # no script
# Every page, with one per /connect kind (all eleven app pages are in the /connect tests below).
ALL_PAGES = [*PAGES, "/connect", "/connect/claude", "/connect/vibe", "/connect/codex"]
ALL_PAGES += ["/connect/vscode", "/connect/t3-code"]
MEDIA = sorted(p.name for p in (SITE / "media").iterdir() if p.is_file() and p.name[0] != ".")
CONTENT_TYPES = {".webp": "image/webp", ".mp4": "video/mp4", ".svg": "image/svg+xml"}
SET = {
    "support_email": "help@example.com",
    "app_store_url": "https://apps.apple.com/app/id0",
    "operator_name": "Example",
}


def make_client(**settings: str) -> TestClient:
    return TestClient(create_app(Settings(database_url="sqlite://", _env_file=None, **settings)))


# Spec 043 decision 5's named-step attributes and the ids added with them.
FUNNEL = re.compile(
    r' (?:data-(?:attr|client|what|setup|placement)="[^"]*"'
    r'|id="(?:app-store-link|connect-link|footer-connect)")'
)


def bare(page: str) -> str:
    """The page without spec 043's funnel attributes, as the earlier specs' tests expect it."""
    return FUNNEL.sub("", page)


@pytest.fixture
def unset():
    with make_client(api_token="secret", owner_email="owner@example.com") as client:
        yield client


@pytest.fixture
def configured():
    with make_client(api_token="secret", owner_email="owner@example.com", **SET) as client:
        yield client


# AC 1


@pytest.mark.parametrize("path", ALL_PAGES)
def test_pages_are_public_html(unset, path):
    response = unset.get(path)
    assert response.status_code == 200
    assert response.headers["content-type"].startswith("text/html")
    assert response.headers["cache-control"] == "public, max-age=300"
    assert "set-cookie" not in response.headers


def test_css_and_media_are_public_with_content_types(unset):
    css = unset.get("/site/site.css")
    assert css.status_code == 200
    assert css.headers["content-type"].startswith("text/css")
    assert css.headers["cache-control"] == "public, max-age=86400"
    assert MEDIA
    for name in MEDIA:
        response = unset.get(f"/site/media/{name}")
        assert response.status_code == 200, name
        assert response.headers["content-type"] == CONTENT_TYPES[name[name.rindex(".") :]]
        assert response.headers["cache-control"] == "public, max-age=86400"


def test_templates_are_not_served_raw(unset):
    assert unset.get("/site/index.html").status_code != 200
    assert unset.get("/site/media/%2e%2e/privacy.html").status_code == 404


def test_rest_mcp_and_icons_unchanged(unset):
    assert unset.get("/cards/due").status_code == 401
    assert unset.post("/mcp", json={}).status_code == 401
    # Only site.css and /site/media/ are served under /site (accounts: an unknown path is a 404).
    assert unset.get("/site").status_code == 404
    assert unset.get("/site/index.html").status_code == 404
    assert unset.get("/icon.svg").status_code == 200
    assert unset.get("/health").status_code == 200
    authorized = unset.get("/health", headers={"Authorization": "Bearer secret"})
    assert authorized.status_code == 200


# AC 2


# The landing's metro still is an OpenStreetMap map: ODbL asks for this credit link (spec 049).
OSM_COPYRIGHT = "https://www.openstreetmap.org/copyright"


@pytest.mark.parametrize("path", PAGES)
def test_pages_load_nothing_external(configured, path):
    page = configured.get(path).text
    assert "<script" not in page.lower()
    for src in re.findall(r'\b(?:src|srcset|poster)="([^"]*)"', page):
        assert src.startswith("/") and not src.startswith("//"), src
    for href in re.findall(r'href="([^"]*)"', page):
        ok = href.startswith("/") and not href.startswith("//")
        allowed = {SET["app_store_url"]} | ({OSM_COPYRIGHT} if path == "/" else set())
        assert ok or href.startswith("mailto:") or href in allowed, href


def test_css_loads_nothing_external():
    css = (SITE / "site.css").read_text()
    assert "@import" not in css
    for url in re.findall(r"url\(([^)]*)\)", css):
        assert url.strip("'\"").startswith("/"), url


def test_css_has_no_percentage_grid_track():
    """Chromium collapses a % track in a grid item sized by a % of its area (widget vanished)."""
    css = (SITE / "site.css").read_text()
    for value in re.findall(r"grid-template-columns:\s*([^;}]*)", css):
        assert "%" not in value, value


# AC 3


def test_configured_values_are_shown(configured):
    landing = configured.get("/").text
    assert 'href="https://apps.apple.com/app/id0"' in landing
    assert "Coming soon to the App Store" not in landing
    privacy = configured.get("/privacy").text
    assert "run by Example." in privacy
    assert 'href="mailto:help@example.com"' in privacy
    assert 'deletion at\n    <a class="ph-no-capture" href="mailto:help@example.com">' in privacy
    support = configured.get("/support").text
    assert 'href="mailto:help@example.com"' in support
    assert "within 30 days" in support


def test_values_are_html_escaped():
    with make_client(operator_name="<b>Ex & Co</b>", support_email='a"<x>@example.com') as client:
        privacy = client.get("/privacy").text
    assert "&lt;b&gt;Ex &amp; Co&lt;/b&gt;" in privacy
    assert "<b>Ex" not in privacy
    assert 'mailto:a&quot;&lt;x&gt;@example.com"' in privacy


@pytest.mark.parametrize("path", ALL_PAGES)
def test_unset_values_leave_no_trace(unset, path):
    page = unset.get(path).text
    assert "{{" not in page
    assert "<!-- if" not in page and "<!-- else" not in page and "<!-- end" not in page
    assert "mailto:" not in page
    assert "app-store-badge" not in page


def test_unset_store_url_shows_coming_soon(unset):
    assert '<p class="store-soon">Coming soon to the App Store</p>' in unset.get("/").text


def test_unset_email_keeps_surrounding_text(unset):
    support = unset.get("/support").text
    assert "Questions or problems?" not in support
    assert "Settings → Delete Account" in support
    assert "Connect an AI agent" in support
    assert 'href="/privacy"' in support
    privacy = unset.get("/privacy").text
    assert "Contact:" not in privacy
    assert "or its deletion, and complain" in privacy


def test_unset_operator_uses_the_default(unset):
    assert "run by the developer of la carte." in unset.get("/privacy").text


def test_empty_env_values_count_as_unset():
    with make_client(support_email="", app_store_url="", operator_name="") as client:
        assert "Coming soon to the App Store" in client.get("/").text
        assert "mailto:" not in client.get("/support").text
        assert "the developer of la carte" in client.get("/privacy").text


TESTFLIGHT = "https://testflight.apple.com/join/TEST1234"


def test_landing_shows_the_app_store_badge_over_testflight():
    with make_client(app_store_url=SET["app_store_url"], testflight_url=TESTFLIGHT) as client:
        landing = client.get("/").text
    assert 'id="app-store-link"' in landing
    assert "testflight" not in landing.lower()
    assert "Coming soon to the App Store" not in landing


def test_landing_shows_testflight_without_a_store_url():
    with make_client(testflight_url=TESTFLIGHT) as client:
        landing = client.get("/").text
    link = (
        '<a class="primary" id="testflight-link" data-attr="testflight_clicked" '
        f'href="{TESTFLIGHT}">'
        "Join the beta on TestFlight</a>"
    )
    assert link in landing
    assert "app-store-link" not in landing
    assert "Coming soon to the App Store" not in landing
    assert landing.index('id="testflight-link"') < landing.index('id="web-app-link"')


def test_landing_credits_openstreetmap(unset):
    landing = unset.get("/").text
    assert (
        '<a id="osm-credit-link" href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>'
        " contributors"
    ) in landing


@pytest.mark.parametrize(
    "url",
    ["", "http://testflight.apple.com/join/TEST1234", "https://example.com/join/TEST1234",
     "https://testflight.apple.com/join/", "https://testflight.apple.com/join/A1?x=1"],
)  # fmt: skip
def test_landing_says_coming_soon_without_a_valid_testflight_url(url):
    with make_client(testflight_url=url) as client:
        landing = client.get("/").text
    assert "Coming soon to the App Store" in landing
    assert "testflight" not in landing.lower()


def test_fill_blocks_inside_a_sentence():
    template = (
        "A<!-- if x --> [{{x}}]<!-- else --> none<!-- end -->, B<!-- if y --> {{y}}<!-- end -->."
    )
    assert fill(template, {"x": "1 < 2", "y": ""}) == "A [1 &lt; 2], B."
    assert fill(template, {"x": "", "y": "z"}) == "A none, B z."


# AC 4


def test_privacy_content(unset):
    privacy = unset.get("/privacy").text
    for phrase in [
        "openid email",
        "Hide My Email",
        "90 days",
        "Delete Account",
        "The developer can read the feedback you send",
        "no tracking",
        "can’t read",
        "not end-to-end encryption",
        "only the newest few megabytes are kept",  # docker-compose.yml `logging:` rotation
        "server logs until rotated out",
    ]:
        assert phrase in privacy, phrase
    assert "logs up to 30 days" not in privacy and "kept for up to 30 days" not in privacy
    assert re.search(r"Last updated: \d{1,2} \w+ \d{4}", privacy)


# AC 5, 6


def text_files():
    return [p for p in SITE.rglob("*") if p.suffix in {".html", ".css", ".svg", ".js"}]


def test_committed_site_text_has_no_urls_or_emails():
    for path in text_files():
        if path.name in LOGO_FILES:  # the owners' bytes, pinned (033e decision 6)
            continue
        if path.parent == VENDOR:  # posthog-js, byte for byte (spec 043 decision 1)
            continue
        # The SVG namespace is an XML identifier, not a link (Apple badge files keep it).
        text = path.read_text().replace('xmlns="http://www.w3.org/2000/svg"', "")
        if path.name == "index.html":
            text = text.replace(f'href="{OSM_COPYRIGHT}"', "", 1)
        assert not re.search(r"https?://", text), path
        assert not re.search(r"[\w.+-]+@[\w-]+\.[\w.-]+", text), path


def test_mailto_links_are_not_captured():
    """PostHog autocapture would send the support email as `$el_text` (spec 043)."""
    links = [
        (path.name, tag)
        for path in SITE.glob("*.html")
        for tag in re.findall(r"<a\b[^>]*>", path.read_text())
        if 'href="mailto:' in tag
    ]
    assert links
    for page, tag in links:
        assert re.search(r'class="[^"]*\bph-no-capture\b', tag), (page, tag)


def test_site_size_and_media_rules():
    files = [p for p in SITE.rglob("*") if p.is_file()]
    assert sum(p.stat().st_size for p in files) <= 4 * 1024 * 1024
    for video in SITE.rglob("*.mp4"):
        assert video.stat().st_size <= 1.5 * 1024 * 1024, video
    for path in SITE.glob("*.html"):
        page = path.read_text()
        for img in re.findall(r"<img\b[^>]*>", page):
            assert "alt=" in img, (path, img)
        for video in re.findall(r"<video\b[^>]*>", page):
            assert "aria-label=" in video and "poster=" in video, (path, video)


# Specs 033c, 033d, 033e: /connect (the grid) and /connect/<slug> (one page per app). The texts
# below are 033d's "Source of truth" table plus 033e's additions, copied word for word with
# `<url>` as written there; `table()` fills it in.

MCP_URL = "https://la-carte.example/mcp"
SLUGS = [
    "claude", "chatgpt", "vibe",
    "claude-code", "codex", "opencode", "pi", "vibe-cli", "t3-code", "vscode", "cursor",
]  # fmt: skip
APP_PAGES = [f"/connect/{slug}" for slug in SLUGS]
CONNECT_PAGES = ["/connect", *APP_PAGES]
CLIS = ["claude-code", "codex", "opencode", "pi", "vibe-cli"]
EDITORS = ["vscode", "cursor"]


def table(texts: dict[str, str]) -> dict[str, str]:
    return {id_: text.replace("<url>", MCP_URL) for id_, text in texts.items()}


def slug_of(id_: str) -> str:
    """The page an element id belongs to: its longest slug prefix (`vibe-cli-diff` → vibe-cli)."""
    return max((slug for slug in SLUGS if id_.startswith(slug + "-")), key=len)


CLAUDE_ADD_LINK = (
    "https://claude.ai/customize/connectors?modal=add-custom-connector&connectorName=La%20Carte"
    "&connectorUrl=https%3A%2F%2Fla-carte.example%2Fmcp"
)
VSCODE_LINK = (
    "vscode:mcp/install?%7B%22name%22%3A%22la-carte%22%2C%22type%22%3A%22http%22%2C%22url%22%3A"
    "%22https%3A%2F%2Fla-carte.example%2Fmcp%22%7D"
)
VSCODE_WEB_LINK = (
    "https://vscode.dev/redirect?url=vscode%3Amcp%2Finstall%3F%257B%2522name%2522%253A%2522la-carte"
    "%2522%252C%2522type%2522%253A%2522http%2522%252C%2522url%2522%253A%2522https%253A%252F%252F"
    "la-carte.example%252Fmcp%2522%257D"
)
CURSOR_LINK = (
    "cursor://anysphere.cursor-deeplink/mcp/install?name=la-carte&config="
    "eyJ1cmwiOiJodHRwczovL2xhLWNhcnRlLmV4YW1wbGUvbWNwIn0%3D"
)
# 033e "Links": the only off-site links, per page (plus `{{source_url}}`). The home and every other
# page: none.
CLAUDE_BROWSER_LINK = CLAUDE_ADD_LINK + "#no_universal_links"
CHATGPT_PHONE_LINK = "https://chatgpt.com/plugins#no_universal_links"
VIBE_PHONE_LINK = "https://chat.mistral.ai/connections"
OFF_SITE = {  # 033f "Phone links" added
    "claude": [CLAUDE_ADD_LINK, CLAUDE_BROWSER_LINK],
    "chatgpt": ["https://chatgpt.com/plugins", CHATGPT_PHONE_LINK],
    "vibe": ["lechat://app/connections", "https://chat.mistral.ai/chat/", VIBE_PHONE_LINK],
    "vscode": [VSCODE_WEB_LINK],
    "cursor": [CURSOR_LINK],
}
CSP = (  # spec 043 decision 9, without a PostHog key
    "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self'; media-src 'self'; "
    "connect-src 'none'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
)
URLS = ["claude-url", "chatgpt-url", "vibe-url"]
VIBE_TOKEN_COMMAND = (
    "mkdir -p ~/.vibe && touch ~/.vibe/.env && chmod 600 ~/.vibe/.env && printf 'Paste your"
    " La Carte token: ' && read -rs t && printf 'LA_CARTE_TOKEN=%s\\n' \"$t\" >> ~/.vibe/.env"
    " && unset t && echo && vibe mcp add la-carte --url <url> --api-key-env LA_CARTE_TOKEN"
)
# Every copy target besides the URLs: the commands.
COMMANDS = table(
    {
        "claude-code-command": "claude mcp add --transport http --scope user la-carte <url> ;"
        " claude mcp login la-carte",
        "claude-code-token-command": "claude mcp add-json --scope user la-carte"
        """ '{"type":"http","url":"<url>","""
        """"headers":{"Authorization":"Bearer ${LA_CARTE_TOKEN}"}}'""",
        "codex-command": "codex mcp add la-carte --url <url>",
        "codex-token-command": "codex mcp add la-carte --url <url> --bearer-token-env-var"
        " LA_CARTE_TOKEN",
        "opencode-command": "opencode mcp add la-carte --global --url <url> &&"
        " opencode mcp auth la-carte",
        "opencode-token-command": "opencode mcp add la-carte --global --url <url> --header"
        " 'Authorization=Bearer {env:LA_CARTE_TOKEN}'",
        "pi-command": 'pi mcp add la-carte --url <url> --description "La Carte flashcard deck" ;'
        " pi mcp login la-carte",
        "pi-token-command": 'pi mcp add la-carte --url <url> --description "La Carte'
        ' flashcard deck" --bearer-token-env-var LA_CARTE_TOKEN',
        "vibe-cli-command": "vibe mcp add la-carte --url <url>",
        "vibe-cli-token-command": VIBE_TOKEN_COMMAND,
        "vscode-command": f"open '{VSCODE_LINK}'",
        "cursor-command": f"open '{CURSOR_LINK}'",
    }
)
DIFFS = table(
    {
        "claude-code-diff": """--- ~/.claude.json
+++ ~/.claude.json
@@ "mcpServers" @@
+  "la-carte": {
+    "type": "http",
+    "url": "<url>"
+  }""",
        "claude-code-token-diff": """--- ~/.claude.json
+++ ~/.claude.json
@@ "mcpServers" @@
+  "la-carte": {
+    "type": "http",
+    "url": "<url>",
+    "headers": {
+      "Authorization": "Bearer ${LA_CARTE_TOKEN}"
+    }
+  }""",
        "codex-diff": """--- ~/.codex/config.toml
+++ ~/.codex/config.toml
@@ new table @@
+[mcp_servers.la-carte]
+url = "<url>\"""",
        "codex-token-diff": """--- ~/.codex/config.toml
+++ ~/.codex/config.toml
@@ new table @@
+[mcp_servers.la-carte]
+url = "<url>"
+bearer_token_env_var = "LA_CARTE_TOKEN\"""",
        "opencode-diff": """--- ~/.config/opencode/opencode.json
+++ ~/.config/opencode/opencode.json
@@ "mcp" › "servers" @@
+  "la-carte": {
+    "type": "remote",
+    "url": "<url>"
+  }""",
        "opencode-token-diff": """--- ~/.config/opencode/opencode.json
+++ ~/.config/opencode/opencode.json
@@ "mcp" › "servers" @@
+  "la-carte": {
+    "type": "remote",
+    "url": "<url>",
+    "headers": {
+      "Authorization": "Bearer {env:LA_CARTE_TOKEN}"
+    }
+  }""",
        "pi-diff": """--- ~/.pi/agent/mcp.json
+++ ~/.pi/agent/mcp.json
@@ "mcpServers" @@
+  "la-carte": {
+    "url": "<url>",
+    "description": "La Carte flashcard deck"
+  }""",
        "pi-token-diff": """--- ~/.pi/agent/mcp.json
+++ ~/.pi/agent/mcp.json
@@ "mcpServers" @@
+  "la-carte": {
+    "url": "<url>",
+    "description": "La Carte flashcard deck",
+    "headers": {
+      "Authorization": "Bearer ${LA_CARTE_TOKEN}"
+    }
+  }""",
        "vibe-cli-diff": """--- ~/.vibe/config.toml
+++ ~/.vibe/config.toml
@@ end of file @@
+[[mcp_servers]]
+name = "la-carte"
+transport = "streamable-http"
+url = "<url>"
+
+[mcp_servers.auth]
+type = "oauth"
+scopes = []""",
        "vibe-cli-token-diff": """--- ~/.vibe/config.toml
+++ ~/.vibe/config.toml
@@ end of file @@
+[[mcp_servers]]
+name = "la-carte"
+transport = "streamable-http"
+url = "<url>"
+
+[mcp_servers.auth]
+type = "static"
+api_key_env = "LA_CARTE_TOKEN"
--- ~/.vibe/.env
+++ ~/.vibe/.env
@@ end of file @@
+LA_CARTE_TOKEN=<your token>""",
        "vscode-diff": """--- ~/Library/Application Support/Code/User/mcp.json
+++ ~/Library/Application Support/Code/User/mcp.json
@@ "servers" @@
+  "la-carte": {
+    "type": "http",
+    "url": "<url>"
+  }""",
        "cursor-diff": """--- ~/.cursor/mcp.json
+++ ~/.cursor/mcp.json
@@ "mcpServers" @@
+  "la-carte": {
+    "url": "<url>"
+  }""",
    }
)
DIFF_NOTES = {
    "claude-code-diff-note": "Claude Code adds only this entry to ~/.claude.json, a file it"
    " manages. It keeps your sign-in itself, not in this file.",
    "claude-code-token-diff-note": "Claude Code adds only this entry to ~/.claude.json. It names"
    " LA_CARTE_TOKEN, never the token.",
    "codex-diff-note": "Codex adds only these lines to ~/.codex/config.toml and replaces an older"
    " la-carte entry. It keeps your sign-in itself, not in this file.",
    "codex-token-diff-note": "Codex adds only these lines to ~/.codex/config.toml. They name"
    " LA_CARTE_TOKEN, never the token.",
    "opencode-diff-note": "OpenCode adds only this entry to ~/.config/opencode/opencode.json"
    " (opencode.jsonc if that is the file you have) and replaces an older la-carte entry. It keeps"
    " your comments, and keeps your sign-in itself, not in this file.",
    "opencode-token-diff-note": "OpenCode adds only this entry to"
    " ~/.config/opencode/opencode.json. It names LA_CARTE_TOKEN, never the token.",
    "pi-diff-note": "Pi adds only this entry to ~/.pi/agent/mcp.json and replaces an older la-carte"
    " entry. Signing in saves your sign-in in ~/.pi/agent/mcp-auth.json.",
    "pi-token-diff-note": "Pi adds only this entry to ~/.pi/agent/mcp.json. It names"
    " LA_CARTE_TOKEN, never the token.",
    "vibe-cli-diff-note": "Vibe adds this to ~/.vibe/config.toml and saves the file in its own"
    " format, so comments in it aren't kept. It keeps your sign-in in the Keychain.",
    "vibe-cli-token-diff-note": "Vibe saves config.toml in its own format, so comments in it aren't"
    " kept. The token goes in ~/.vibe/.env, which only you can read.",
    "vscode-diff-note": "VS Code shows this server and asks before adding it to its mcp.json.",
    "cursor-diff-note": "Cursor shows this server and asks before adding it to ~/.cursor/mcp.json.",
}
# Slug -> its note (none for Cursor), as the reader sees it.
NOTES = {
    "claude": "Add it once: it works in Claude on the web, desktop and iPhone, and in Claude Code."
    " The free plan allows one custom connector. On Team and Enterprise plans, an owner adds it.",
    "chatgpt": "ChatGPT adds MCP servers on the web only. On Business and Enterprise plans, an"
    " admin may need to allow it. On Plus and Pro, ChatGPT can't add cards: use Codex.",
    "vibe": "Add it once: it works in Vibe on the web, the Mac app and your phone. On a Team plan,"
    " an admin may need to add it.",
    "claude-code": "Already added the Claude connector and signed in to Claude Code with the same"
    " account? Skip this: Claude Code has it.",
    "codex": "Works in the Codex CLI, the Codex IDE extension and Codex in the ChatGPT desktop app."
    " Codex in the cloud doesn't use it.",
    "opencode": "For OpenCode 2. On OpenCode 1, leave out --global.",
    "pi": "Needs a recent Pi with built-in MCP. Update Pi if pi mcp isn't found.",
    "vibe-cli": "Mistral's terminal agent; the Vibe Mac app's Code sessions share its settings. For"
    " Vibe chat, use Vibe.",
    "t3-code": "T3 Code runs the agents you already use and loads the MCP servers each one has."
    " Add La Carte to that agent once.",
    "vscode": "Needs VS Code with GitHub Copilot's agent mode.",
}
NOTE_LINKS = {"chatgpt": "/connect/codex#computer", "vibe-cli": "/connect/vibe#computer"}
ENV_STEPS = [
    "On your computer, add export LA_CARTE_TOKEN= to ~/.zshrc and paste the token after the =.",
    "Open a new terminal and run the command.",
]
TOKEN_STEPS = {
    "claude-code": [
        *ENV_STEPS,
        "Added la-carte before? Remove it first: claude mcp remove la-carte.",
    ],
    "codex": [*ENV_STEPS, "Added la-carte before? Remove it first: codex mcp remove la-carte."],
    "opencode": ENV_STEPS,
    "pi": [*ENV_STEPS, "Added la-carte before? Remove it first: pi mcp remove la-carte."],
    "vibe-cli": [
        "Copy the token, then run the command on your computer.",
        "Paste the token when it asks and press Return. It isn't shown.",
        "Added la-carte before? Remove it first: vibe mcp remove la-carte.",
    ],
}
APP_NAMES = {
    "claude-code": "Claude Code", "codex": "Codex", "opencode": "OpenCode", "pi": "Pi",
    "vibe-cli": "Vibe CLI",
}  # fmt: skip
# 033e "Per-page texts": slug -> (name, caption, subtitle, next line).
PAGE_TEXTS = {
    "claude": ("Claude", "", "Web, desktop and iPhone",
               "Press Add in Claude, then Connect and sign in."),
    "chatgpt": ("ChatGPT", "", "Web",
                "Click Add custom MCP server, paste the URL and press Create."),
    "vibe": ("Vibe", "", "Mistral · web, Mac and phone",
             "Paste the URL in New connector › Add custom connector."),
    "claude-code": ("Claude Code", "Terminal", "Anthropic · terminal",
                    "Paste in Terminal and press Return."),
    "codex": ("Codex", "Terminal", "OpenAI · terminal and IDE",
              "Paste in Terminal and press Return."),
    "opencode": ("OpenCode", "Terminal", "Anomaly · terminal",
                 "Paste in Terminal and press Return."),
    "pi": ("Pi", "Terminal", "pi.dev · terminal", "Paste in Terminal and press Return."),
    "vibe-cli": ("Vibe CLI", "Terminal", "Mistral · terminal",
                 "Paste in Terminal and press Return."),
    "t3-code": ("T3 Code", "App", "Runs your coding agents",
                "Then restart the agent's session in T3 Code."),
    "vscode": ("VS Code", "Editor", "Microsoft · with GitHub Copilot",
               "Click Install in VS Code, then sign in."),
    "cursor": ("Cursor", "Editor", "Anysphere", "Click Install in Cursor, then sign in."),
}  # fmt: skip
PRIVACY = "No forms, no cookies. We count visits and clicks anonymously."
PRIVACY_NOTES = {
    "/connect": PRIVACY,
    **{f"/connect/{slug}": f"{PRIVACY} The button only opens {PAGE_TEXTS[slug][0]}."
       for slug in ["claude", *EDITORS]},
    **{f"/connect/{slug}": f"{PRIVACY} The button copies and opens {PAGE_TEXTS[slug][0]},"
       " nothing else." for slug in ["chatgpt", "vibe"]},
    **{f"/connect/{slug}": f"{PRIVACY} The button only copies: nothing runs until you paste."
       for slug in CLIS},
    "/connect/t3-code": f"{PRIVACY} The button only opens another page of this site.",
}  # fmt: skip
SOURCE_SENTENCE = " This page is part of the La Carte source code."
TRADEMARKS = (
    "Claude, Claude Code, ChatGPT, Codex, Mistral, Vibe, Cursor, Pi, OpenCode and T3 Code are"
    " trademarks of their respective owners. Visual Studio Code, VS Code, and the Visual Studio"
    " Code icon are trademarks of Microsoft Corporation. La Carte isn’t affiliated with or endorsed"
    " by them."
)
# The owners' files under site/media/logos/, byte for byte (design note docs/design/connect.md,
# "Logos"; owner's decision 2026-11-30: ship the marks with a trademark line). Renamed only where
# the published name has spaces. File -> (SHA-256, source).
LOGO_FILES = {
    "Claude-Spark-Clay.svg": (
        "6d53db4be375e899c937c26cf16684a80d6e869b1928d72b37748bef2560e219",
        "anthropic.com/press-kit zip: Claude logos/3 Claude Spark/SVG/Claude Spark - Clay.svg",
    ),
    "OAI_OpenAI-Blossom_Black.svg": (
        "75c1e9fffa5e8c437bec1d67197a73992bca45d166c6ff23215185dea8fae92a",
        "cdn.openai.com/brand/openai-logos.zip (openai.com/brand): OpenAI-logos/SVGs/",
    ),
    "OAI_OpenAI-Blossom_White.svg": (
        "01d158767c4eec0e47bd617e67759c33da0accd1438be1a8d29dfdb99ce87285",
        "cdn.openai.com/brand/openai-logos.zip (openai.com/brand): OpenAI-logos/SVGs/",
    ),
    "Mistral-Icon-Gradient-RGB.svg": (
        "5aa0534fb52009c3ef9321544cd14d4b84ba34d4ee041abb3bdde9c3f2e765ca",
        "mistral.ai/brand Mistral_Logos_2026.zip: Icon/Gradient/RGB/SVG/",
    ),
    "pi-logo-auto.svg": (
        "abd66e7868b2d24f0f0895f9237ee8a6dcb22337583b0dc54aeb595acecb4d6b",
        "pi.dev/logo-auto.svg (pi.dev 'Download SVG')",
    ),
    "vscode.svg": (
        "74ad401c6487a0dc5af1f6b2935556ab2d3553ae45effc7e1697b4d117d046b6",
        "code.visualstudio.com/brand visual-studio-code-icons.zip",
    ),
    "CUBE_2D_LIGHT.svg": (
        "c483c02f78eb2619778fdd959e72a9adfac4844854472cd2653d4cbfd60e4d71",
        "cursor.com/brand cursor-brand-assets.zip: General Logos/Cube/SVG/",
    ),
    "CUBE_2D_DARK.svg": (
        "cd0e3e5d8991a4cdd4577f8896cd063105207665165c73e25a1ff918dd367eb7",
        "cursor.com/brand cursor-brand-assets.zip: General Logos/Cube/SVG/",
    ),
    "opencode-logo-transparent-light.svg": (
        "8fb1cffb7171c85d4c12a8219250f31a397e316b53e94ca14c171452eb3efed7",
        "opencode.ai/brand/files/ (the Default logo)",
    ),
    "opencode-logo-transparent-dark.svg": (
        "502ff18efbef0432d8a702481669767c0738d744d18c45d6c3bd3b776d2d6a8e",
        "opencode.ai/brand/files/ (the Default logo)",
    ),
    # The one derived file (033f decision 10): the glyph of github.com/pingdotgg/t3code
    # assets/prod/logo.svg (same at 7380d2a and 163c174), SHA-256
    # fbceddbceeb75136fb8e2c702cf0fe459d153b629abbda6262a63d7c4c65e673; its square removed,
    # viewBox cropped, fill #000 / #fff.
    "t3code-mark-black.svg": (
        "48a72a56b8577e7d86c1e527d14029a4de3e2ed0edf0b6546335111b6847fd44",
        "derived from github.com/pingdotgg/t3code assets/prod/logo.svg (7380d2a)",
    ),
    "t3code-mark-white.svg": (
        "359eccf96e76a0bcd8985584b38c0cafd96de71bd5312d30507ac93e8d054071",
        "derived from github.com/pingdotgg/t3code assets/prod/logo.svg (7380d2a)",
    ),
}
# Slug -> (light file, dark file or None). Every app has one (033f: T3 Code's derived glyph).
LOGOS = {
    "claude": ("Claude-Spark-Clay.svg", None),
    "claude-code": ("Claude-Spark-Clay.svg", None),
    "chatgpt": ("OAI_OpenAI-Blossom_Black.svg", "OAI_OpenAI-Blossom_White.svg"),
    "codex": ("OAI_OpenAI-Blossom_Black.svg", "OAI_OpenAI-Blossom_White.svg"),
    "vibe": ("Mistral-Icon-Gradient-RGB.svg", None),
    "vibe-cli": ("Mistral-Icon-Gradient-RGB.svg", None),
    "pi": ("pi-logo-auto.svg", None),
    "vscode": ("vscode.svg", None),
    "cursor": ("CUBE_2D_LIGHT.svg", "CUBE_2D_DARK.svg"),
    "opencode": ("opencode-logo-transparent-light.svg", "opencode-logo-transparent-dark.svg"),
    "t3-code": ("t3code-mark-black.svg", "t3code-mark-white.svg"),
}


@pytest.fixture
def public():
    with make_client(public_url="https://la-carte.example", db_key="0" * 64) as client:
        yield client


@pytest.fixture(scope="module")
def pages() -> dict[str, str]:
    """Every /connect page as served, with the test URL."""
    with make_client(public_url="https://la-carte.example", db_key="0" * 64) as client:
        return {path: bare(client.get(path).text) for path in CONNECT_PAGES}


def text_of(page: str, id_: str) -> str:
    """The element's `textContent`: its content, tags stripped, entities unescaped."""
    found = re.findall(rf'<(\w+)[^>]*\bid="{id_}"[^>]*>(.*?)</\1>', page, re.DOTALL)
    assert len(found) == 1, id_
    return html.unescape(re.sub(r"<[^>]+>", "", found[0][1]))


def plain(fragment: str) -> str:
    return " ".join(html.unescape(re.sub(r"<[^>]+>", "", fragment)).split())


def tag_with_id(page: str, id_: str) -> str:
    return re.search(rf'<\w+\b[^>]*\bid="{id_}"[^>]*>', page)[0]


def attribute(tag: str, name: str) -> str | None:
    found = re.search(rf'\s{name}="([^"]*)"', tag)
    return html.unescape(found[1]) if found else None


def main_of(page: str) -> str:
    return re.search(r"<main\b.*?</main>", page, re.DOTALL)[0]


def page_of(pages: dict[str, str], id_: str) -> str:
    return pages[f"/connect/{slug_of(id_)}"]


def setup(page: str, name: str) -> str:
    """The page's `<div class="setup setup-<name>">` region (spec 033f), nested divs included."""
    start = page.index(f'<div class="setup setup-{name}">')
    depth = 0
    for tag in re.finditer(r"<(/?)div\b[^>]*>", page[start:]):
        depth += -1 if tag[1] else 1
        if depth == 0:
            return page[start : start + tag.end()]
    raise AssertionError(name)


# 033e AC 1: the home


def test_home(pages):
    main = main_of(pages["/connect"])
    assert re.findall(r"<h1>(.*?)</h1>", main) == ["Connect an AI agent"]
    assert plain(re.search(r'<p class="lead">(.*?)</p>', main, re.S)[1]) == (
        "Let your AI read and add cards in your deck. Pick your app."
    )
    computer = setup(pages["/connect"], "computer")
    assert text_of(computer, "privacy-note") == PRIVACY
    home = computer[: computer.index('<section class="other"')]  # the grid
    groups = re.findall(r"<h2[^>]*>(.*?)</h2>\s*<div class=\"tiles\">(.*?)</div>", home, re.S)
    assert [title for title, _ in groups] == ["Chat apps", "Coding agents and editors"]
    in_groups = [re.findall(r'<a class="tile" id="tile-([\w-]+)"', tiles) for _, tiles in groups]
    assert in_groups == [SLUGS[:3], SLUGS[3:]]
    for slug in SLUGS:
        tile = re.search(rf'<a class="tile" id="tile-{slug}" href="([^"]*)">(.*?)</a>', home)
        assert tile[1] == f"/connect/{slug}#computer"
        name, caption, _, _ = PAGE_TEXTS[slug]
        assert re.findall(r'<span class="name">(.*?)</span>', tile[2]) == [name]
        assert re.findall(r'<span class="caption">(.*?)</span>', tile[2]) == (
            [caption] if caption else []
        )
    for banned in ["<pre", "<code", "<ol", 'class="toc"', "la-carte.example", "://"]:
        assert banned not in home, banned


# 033e AC 2: one page per app, back link and header


@pytest.mark.parametrize("slug", SLUGS)
def test_app_page_header(pages, slug):
    name, _, subtitle, _ = PAGE_TEXTS[slug]
    for part, back_id in [("computer", "back"), ("phone", "back-phone")]:
        page = setup(pages[f"/connect/{slug}"], part)
        back = re.search(rf'<a class="back" id="{back_id}" href="/connect#{part}">(.*?)</a>', page)
        back = back[1]
        assert back == '<span aria-hidden="true">‹</span> All apps'
        assert re.findall(r"<h1>(.*?)</h1>", page) == [html.escape(name)]
        assert re.findall(r'<p class="subtitle">(.*?)</p>', page) == [html.escape(subtitle)]
    assert '<header class="brandbar">' in pages[f"/connect/{slug}"]


@pytest.mark.parametrize(
    "path", ["/connect/foo", "/connect/claude/x", "/connect/", "/connect/x.html"]
)
def test_unknown_app_is_a_404(unset, path):
    assert unset.get(path).status_code == 404


# 033e AC 3 (033d AC 11, 22 on every /connect page)


@pytest.mark.parametrize("path", CONNECT_PAGES)
def test_connect_headers(unset, path):
    page = unset.get(path)
    assert page.status_code == 200
    assert page.headers["content-security-policy"] == CSP
    assert page.headers["x-content-type-options"] == "nosniff"
    assert page.headers["referrer-policy"] == "no-referrer"
    assert page.headers["permissions-policy"] == (
        "camera=(), microphone=(), geolocation=(), clipboard-read=()"
    )
    assert page.headers["cache-control"] == "public, max-age=300"
    assert "set-cookie" not in page.headers
    assert unset.head(path).status_code == 200
    for method in ["post", "put", "patch", "delete"]:
        assert getattr(unset, method)(path).status_code in {404, 405}, method


def test_csp_allows_nothing_loose():
    for directive in CSP.split(";"):
        for banned in ["unsafe-inline", "unsafe-eval", "*", "data:", "http"]:
            assert banned not in directive, directive


def test_copy_script_is_served(unset):
    script = unset.get("/site/copy.js")
    assert script.status_code == 200
    assert script.headers["content-type"].startswith("text/javascript")
    assert "set-cookie" not in script.headers


@pytest.mark.parametrize("path", PAGES)
def test_other_pages_send_the_site_csp(unset, path):  # spec 043 AC 4
    page = unset.get(path)
    assert page.headers["content-security-policy"] == CSP
    assert "referrer-policy" not in page.headers


# 033e AC 4: no input, one script, links on the page's allow-list only


@pytest.mark.parametrize("path", CONNECT_PAGES)
def test_connect_loads_nothing_external(pages, path):
    page = pages[path]
    assert re.findall(r"<script\b[^>]*>.*?</script>", page, re.DOTALL) == [
        '<script src="/site/copy.js" defer></script>'
    ]
    assert not re.search(r"\son\w+=", page)
    for src in re.findall(r'\b(?:src|srcset|poster)="([^"]*)"', page):
        assert src.startswith("/") and not src.startswith("//"), src
    for tag in re.findall(r"<link\b[^>]*>", page):
        assert not re.search(r"\brel=\"[^\"]*(?:preload|prefetch|preconnect)", tag), tag
        assert attribute(tag, "href").startswith("/") and not attribute(tag, "href").startswith(
            "//"
        )
    allowed = OFF_SITE.get(path.removeprefix("/connect/"), [])
    external = []
    for tag in re.findall(r"<a\b[^>]*>", page):
        href = attribute(tag, "href")
        if href.startswith("#") or (href.startswith("/") and not href.startswith("//")):
            assert "target=" not in tag, tag
            continue
        assert href in allowed, (path, href)
        if href.startswith("https://"):
            assert 'target="_blank"' in tag and 'rel="noopener noreferrer"' in tag, tag
        else:
            assert 'rel="noreferrer"' in tag and "target=" not in tag, tag
        external.append(href)
    assert sorted(set(external)) == sorted(allowed)


@pytest.mark.parametrize("path", CONNECT_PAGES)
def test_connect_has_no_input(pages, path):
    page = pages[path].lower()
    for banned in [
        "<form", "<input", "<textarea", "<select", "contenteditable", "<iframe", "<object",
        "<embed", " ping=", 'type="file"', "dropzone", "draggable",
    ]:  # fmt: skip
        assert banned not in page, banned


# 033e AC 5: the primary action


def primaries(page: str) -> list[str]:
    return re.findall(r'<(?:a|button)\b[^>]*class="primary[^"]*"[^>]*>.*?</(?:a|button)>', page)


@pytest.mark.parametrize("slug", SLUGS)
def test_primary_action(pages, slug):
    page = setup(pages[f"/connect/{slug}"], "computer")
    found = primaries(page)
    assert len(found) == 1, slug  # 033f: Vibe too
    for element in found:
        tag = re.match(r"<[^>]*>", element)[0]
        label = plain(element)
        if slug == "claude":
            assert attribute(tag, "id") == "claude-add-link" and label == "Add to Claude"
            assert attribute(tag, "href") == CLAUDE_ADD_LINK
            assert attribute(tag, "data-copy") is None
        elif slug in ("chatgpt", "vibe"):
            assert attribute(tag, "data-copy") == f"{slug}-url"
            name = PAGE_TEXTS[slug][0]
            spans = re.findall(r'<span class="(if-copy|no-copy)">(.*?)</span>', element)
            assert spans == [("if-copy", "Copy URL and open"), ("no-copy", "Open")]
            assert element.endswith(f"</span> {name}</a>")
            ids = {"chatgpt": "chatgpt-link", "vibe": "vibe-app-link"}
            assert attribute(tag, "id") == ids[slug]
        elif slug in CLIS:
            assert element.startswith(
                f'<button type="button" class="primary" id="{slug}-copy"'
                f' data-copy="{slug}-command" hidden>'
            )
            assert label == "Copy command"
        elif slug in EDITORS:
            assert attribute(tag, "id") == f"{slug}-link"
            assert attribute(tag, "class") == "primary"
            assert label == {"vscode": "Add to VS Code", "cursor": "Add to Cursor"}[slug]
            assert attribute(tag, "data-copy") is None
        else:
            assert tag == (
                '<a class="primary" id="t3-code-link" href="/connect/claude-code#computer">'
            )
            assert label == "Set up Claude Code"
    hrefs = {
        "chatgpt": ["https://chatgpt.com/plugins"],
        "vibe": ["lechat://app/connections"],
        "vscode": [VSCODE_WEB_LINK],
        "cursor": [CURSOR_LINK],
    }
    if slug in hrefs:
        assert [attribute(element, "href") for element in found] == hrefs[slug]


def test_claude_add_link_builder():
    assert claude_add_link(MCP_URL) == CLAUDE_ADD_LINK


def test_link_builders_match_033d():
    assert vscode_link(MCP_URL) == VSCODE_LINK
    assert cursor_link(MCP_URL) == CURSOR_LINK
    values = page_values(Settings(public_url="https://la-carte.example", _env_file=None))
    assert values["vscode_web_link"] == VSCODE_WEB_LINK


# 033e AC 6: the next line


@pytest.mark.parametrize("slug", SLUGS)
def test_next_line(pages, slug):
    page = pages[f"/connect/{slug}"]
    next_line = PAGE_TEXTS[slug][3]
    assert text_of(page, f"{slug}-next") == next_line
    assert len(next_line) <= 60
    assert "next-touch" not in page  # 033f: the setup decides
    assert "class" not in tag_with_id(page, f"{slug}-next").replace('class="next"', "")


# 033e AC 7: the texts equal the table


@pytest.mark.parametrize("id_", [*COMMANDS, *DIFFS, *DIFF_NOTES])
def test_texts_match_the_table(pages, id_):
    assert text_of(page_of(pages, id_), id_) == {**COMMANDS, **DIFFS, **DIFF_NOTES}[id_]


@pytest.mark.parametrize("slug", SLUGS)
def test_url_blocks(pages, slug):
    page = pages[f"/connect/{slug}"]
    if f"{slug}-url" in URLS:
        assert text_of(page, f"{slug}-url") == MCP_URL
        label = {"claude": "Or paste the connector URL yourself"}.get(slug, "Connector URL")
        block = f'<p class="label">{label}</p>\n  <div class="snippet">\n    <pre><code id='
        assert block + f'"{slug}-url">' in page
    else:
        assert f'id="{slug}-url' not in page and "Connector URL" not in page


def test_connector_url_is_the_mcp_resource(public):
    resource = public.get("/.well-known/oauth-protected-resource/mcp").json()["resource"]
    assert resource == MCP_URL


def test_connector_url_unset_is_the_local_address(unset):
    base = unset.app.state.settings.base_url
    for id_ in URLS:
        assert text_of(unset.get(f"/connect/{slug_of(id_)}").text, id_) == f"{base}/mcp", id_


@pytest.mark.parametrize("slug", SLUGS)
def test_notes(pages, slug):
    page = setup(pages[f"/connect/{slug}"], "computer")
    found = re.findall(r'<p class="note" id="([\w-]+)">(.*?)</p>', page, re.DOTALL)
    if slug not in NOTES:
        assert found == []
        return
    assert [(id_, plain(note)) for id_, note in found] == [(f"{slug}-note", NOTES[slug])]
    links = re.findall(r'<a href="([^"]*)">', found[0][1])
    assert links == ([NOTE_LINKS[slug]] if slug in NOTE_LINKS else [])


@pytest.mark.parametrize("slug", SLUGS)
def test_what_it_changes_and_the_token_disclosure(pages, slug):
    page = pages[f"/connect/{slug}"]
    changes = re.search(rf'<details id="{slug}-changes">(.*?)</details>', page, re.DOTALL)
    token = re.search(rf'<details id="{slug}-token">(.*?)</details>', page, re.DOTALL)
    if slug in CLIS + EDITORS:
        assert changes[1].strip().startswith("<summary>What it changes</summary>")
        assert f'id="{slug}-diff"' in changes[1] and f'id="{slug}-diff-note"' in changes[1]
        assert page.index(f'id="{slug}-command"') < page.index(f'id="{slug}-changes"')
    else:
        assert changes is None
    if slug in CLIS:
        body = token[1]
        assert body.strip().startswith("<summary>No browser on that computer?</summary>")
        intro = re.search(r"</summary>\s*<p>(.*?)</p>", body, re.DOTALL)[1]
        assert plain(intro) == (
            f"Create a token in the La Carte app: Settings › Connect an AI App ›"
            f" {APP_NAMES[slug]} › Create a Token. This page never shows a token."
        )
        steps = re.findall(r"<li>(.*?)</li>", body, re.DOTALL)
        assert [plain(step) for step in steps] == TOKEN_STEPS[slug]
        order = [f'id="{slug}-token-command"', "What it changes", f'id="{slug}-token-diff"']
        positions = [body.index(marker) for marker in [*order, f'id="{slug}-token-diff-note"']]
        assert positions == sorted(positions)
        assert page.index(f'id="{slug}-changes"') < page.index(f'id="{slug}-token"')
    else:
        assert token is None


def test_editor_and_pointer_extras(pages):
    for slug in EDITORS:
        page = pages[f"/connect/{slug}"]
        assert '<p class="label">Or run this in Terminal</p>' in page
        assert "mac-only" not in page and "Open this page on your Mac" not in page
    t3 = pages["/connect/t3-code"]
    other = re.search(r'<p class="meta" id="t3-code-other">(.*?)</p>', t3)[1]
    assert plain(other) == "Using Codex or OpenCode in T3 Code? Set up Codex or OpenCode."
    assert re.findall(r'<a href="([^"]*)">', other) == [
        "/connect/codex#computer",
        "/connect/opencode#computer",
    ]
    for banned in ["<pre", "<details", "data-copy"]:
        assert banned not in main_of(t3), banned
    vibe = pages["/connect/vibe"]
    line = re.search(r'<p class="meta" id="vibe-browser-line">(.*?)</p>', vibe)[1]
    assert plain(line) == "No Vibe app? Open it in the browser"
    assert attribute(tag_with_id(vibe, "vibe-browser-link"), "href") == (
        "https://chat.mistral.ai/chat/"
    )
    for slug in set(SLUGS) - {"vibe"}:
        assert "browser-line" not in pages[f"/connect/{slug}"], slug


# 033e AC 8 (033d AC 13): pastejacking, no token


class CopyTargets(HTMLParser):
    """Each copy target's `textContent` (every text node inside it, entities decoded) and the tags
    nested in it, as a browser's DOM would give them."""

    def __init__(self, ids: list[str]) -> None:
        super().__init__(convert_charrefs=True)
        self.ids, self.open, self.text, self.inner = set(ids), [], {}, {}

    def handle_starttag(self, tag, attrs):
        if self.open:
            self.inner[self.open[0][0]].append((tag, dict(attrs)))
            self.open.append((self.open[0][0], tag))
        elif dict(attrs).get("id") in self.ids:
            id_ = dict(attrs)["id"]
            self.text[id_], self.inner[id_] = "", []
            self.open.append((id_, tag))

    def handle_endtag(self, tag):
        if self.open:
            self.open.pop()

    def handle_data(self, data):
        if self.open:
            self.text[self.open[0][0]] += data


def copy_targets(page: str) -> set[str]:
    return set(re.findall(r'data-copy="([^"]+)"', page))


def test_copy_targets_copy_exactly_their_visible_text(pages):
    """The text the copy script copies is the table's, and nothing inside a copy target is hidden
    (no pastejacking): its only elements are the bare `<span class="tok">` token wraps, whose only
    CSS rule sets layout and wrapping, and no rule about code blocks hides or replaces text."""
    urls = [*URLS, *(f"{id_}-phone" for id_ in URLS), "other-url", "other-url-phone"]
    expected = {**dict.fromkeys(urls, MCP_URL), **COMMANDS, **OTHER_SNIPPETS}
    found = {}
    for path, page in pages.items():
        parser = CopyTargets(sorted(copy_targets(page)))
        parser.feed(page)
        assert set(parser.text) == copy_targets(page), path
        for id_, inner in parser.inner.items():
            assert inner, id_  # token-wrapped
            assert {(tag, tuple(attrs.items())) for tag, attrs in inner} == {
                ("span", (("class", "tok"),))
            }
            assert not parser.text[id_].endswith("\n"), id_
        found |= parser.text
    assert found == expected
    css = (SITE / "site.css").read_text()
    rules = re.findall(r"([^{}]*\.tok\b[^{}]*)\{([^}]*)\}", css)
    assert [selector.split("*/")[-1].strip() for selector, _ in rules] == [".tok"]
    properties = [d.split(":")[0].strip() for d in rules[0][1].split(";") if d.strip()]
    assert properties == ["display", "max-width", "word-break", "text-indent"]
    assert re.search(r"display:\s*inline-block", rules[0][1])
    for selector, body in re.findall(r"([^{}]*)\{([^}]*)\}", css):
        if re.search(r"\.snippet|\bcode\b", selector.split("*/")[-1]):
            hides = r"display:\s*none|visibility|content\s*:|font-size:\s*0(?![.\d])|opacity"
            assert not re.search(hides, body), selector


def test_copied_text_is_one_safe_line():
    for id_, text in COMMANDS.items():
        for banned in ["cat >>", "<<", "curl", "| sh", "\n", "\r"]:
            assert banned not in text, (id_, banned)


def test_connect_shows_no_token(pages):
    for path, page in pages.items():
        text = html.unescape(re.sub(r"<[^>]+>", "", page))
        assert "lc_pat_" not in text, path
        for match in re.finditer("Bearer ", text):
            rest = text[match.end() :]
            # 033f's token line names "a Bearer header" in prose.
            allowed = ("${LA_CARTE_TOKEN}", "{env:LA_CARTE_TOKEN}", "header. ")
            assert rest.startswith(allowed), rest[:40]
    for id_, text in {**COMMANDS, **DIFFS}.items():
        if "-token-" in id_:
            assert "LA_CARTE_TOKEN" in text, id_
    assert DIFFS["vibe-cli-token-diff"].endswith("+LA_CARTE_TOKEN=<your token>")


def test_diffs_are_not_copy_targets(pages):
    for id_ in DIFFS:
        page = page_of(pages, id_)
        assert f'data-copy="{id_}"' not in page
        assert f'<pre class="diff"><code id="{id_}">' in page  # no select-all


def test_diff_lines_wrap_with_their_gutter(pages):
    """QA 033cd bug 1: each diff line is its own `.line` (hanging indent past the `+`), its
    newline inside, so the diff's text is unchanged."""
    for id_, diff in DIFFS.items():
        block = re.search(rf'id="{id_}">(.*?)</code>', page_of(pages, id_), re.S)[1]
        lines = re.findall(r'<span class="line">(.*?)</span>(?=<span class="line">|$)', block, re.S)
        assert [html.unescape(re.sub(r"<[^>]+>", "", line)) for line in lines] == (
            diff.splitlines(keepends=True)
        ), id_
    block = re.search(r'id="claude-code-diff">(.*?)</code>', pages["/connect/claude-code"], re.S)[1]
    assert '<span class="tok">&quot;https://la-carte.example/mcp&quot;</span>' in block
    css = (SITE / "site.css").read_text()
    hanging = r"pre\.diff \.line \{ display: block; padding-left: 2ch; text-indent: -2ch;"
    assert re.search(hanging, css)


def test_code_blocks_wrap_only_at_spaces(pages):
    page = pages["/connect/claude-code"]
    block = re.search(r'<code id="claude-code-command">(.*?)</code>', page)[1]
    assert block.startswith('<span class="tok">claude</span> <span class="tok">mcp</span>')
    assert '<span class="tok">la-carte</span>' in block
    assert '<span class="tok">--transport</span>' in block


def test_config_disclosure_is_gone(pages):
    for page in pages.values():  # 033f's home "Using another tool?" snippets aside
        assert not re.search(r'id="(?!other-)[\w-]+-(?:config|config-path|token-config)"', page)
        assert "Config file" not in page and "&lt;&lt;" not in page


# 033e AC 9: copy controls


@pytest.mark.parametrize("path", CONNECT_PAGES)
def test_copy_controls(pages, path):
    page = pages[path]
    for target in copy_targets(page):
        assert len(re.findall(rf'\bid="{target}"', page)) == 1, target
    for attributes, label in re.findall(r"<button\b([^>]*)>(.*?)</button>", page, re.DOTALL):
        assert 'type="button"' in attributes and re.search(r"\bhidden\b", attributes), attributes
        if "data-share=" in attributes:
            assert label == "Send this page to your computer"
        else:
            assert label == ("Copy command" if 'class="primary"' in attributes else "Copy")
    slug = path.removeprefix("/connect/")
    other = ["other-url", "other-config", "other-token-config"]
    chat = {slug: [f"{slug}-url"] for slug in ["claude", "chatgpt", "vibe"]}
    computer = {
        **chat, "vscode": ["vscode-command"], "cursor": ["cursor-command"],
        **{cli: [f"{cli}-token-command"] for cli in CLIS}, "/connect": other,
    }  # fmt: skip
    phone = {**chat, "/connect": other}  # a coding page's phone setup copies nothing
    for part, expected in [("computer", computer), ("phone", phone)]:
        suffix = "-phone" if part == "phone" else ""
        region = setup(page, part)
        copy_buttons = re.findall(r'<button type="button" class="copy" data-copy="([^"]+)"', region)
        assert copy_buttons == [id_ + suffix for id_ in expected.get(slug, [])], part


def test_copy_label_css():
    css = (SITE / "site.css").read_text()
    assert re.search(r"(?m)^\.if-copy \{ display: none; \}", css)
    assert re.search(r"(?m)^\.can-copy \.if-copy \{ display: inline; \}", css)
    assert re.search(r"(?m)^\.can-copy \.no-copy \{ display: none; \}", css)
    assert re.search(r"(?m)^\.primary\[hidden\] \{ display: none; \}", css)


# 033e AC 10 (033d AC 14): the copy script


def test_copy_script_rules():
    script = (SITE / "copy.js").read_text()
    assert len(script.encode()) <= 1536
    banned = ["fetch", "XMLHttpRequest", "import", "eval", "Function(", "localStorage"]
    banned += ["sessionStorage", "indexedDB", "cookie", "http", "sendBeacon", "WebSocket"]
    banned += ["EventSource", "postMessage", "Worker", "open(", "location", "innerHTML"]
    banned += ["outerHTML", "insertAdjacentHTML", "document.write", "src", "href", "readText"]
    banned += [".read(", "FileReader", "showOpenFilePicker", "preventDefault"]
    for word in banned:
        assert word not in script, word
    code = "\n".join(line for line in script.splitlines() if not line.startswith("//"))
    assert code.startswith("const flash = ")  # 033f: the label helper, then the copy controls
    assert code.index("if (navigator.clipboard) {\n") < code.index("[data-share]")
    assert 'document.documentElement.classList.add("can-copy");' in code
    assert 'querySelectorAll("[data-copy]")' in code
    # Written inside the click handler, not after an await (the link leaves right after).
    handler = code[code.index('addEventListener("click", () => {') :]
    assert "await" not in code
    assert handler.index("navigator.clipboard.writeText(block.textContent)") < handler.index(
        ".then("
    )


# 033f AC 2 (replaces 033e AC 11): the setup, by CSS and the fragment only

PHONE_MEDIA = (
    "@media (hover: none) and (pointer: coarse) and ((max-width: 500px) or (max-height: 500px))"
)


def test_setup_css():
    css = (SITE / "site.css").read_text()
    assert re.search(
        re.escape(PHONE_MEDIA) + r" \{\s*\.setup-phone \{ display: block; \}\s*"
        r"\.setup-computer \{ display: none; \}\s*\}",
        css,
    )
    assert re.search(r"(?m)^\.setup-phone \{ display: none; \}", css)
    assert css.index(".setup-phone { display: none; }") < css.index(PHONE_MEDIA)
    for shown, hidden in [("phone", "computer"), ("computer", "phone")]:
        assert f"body:has(#{shown}:target) .setup-{shown} {{ display: block; }}" in css
        assert f"body:has(#{shown}:target) .setup-{hidden} {{ display: none; }}" in css
    assert re.search(r"(?m)^\.setup-target \{ position: absolute; top: 0; \}", css)
    assert "on-touch" not in css and "on-pointer" not in css


def test_no_pointer_or_touch_classes(pages):
    for path in SITE.glob("*.html"):
        assert "on-touch" not in path.read_text() and "on-pointer" not in path.read_text(), path
    for path, page in pages.items():
        assert "on-touch" not in page and "on-pointer" not in page, path
        for gone in ["vibe-web-link", "vibe-next-touch", "vscode-mac-only", "cursor-mac-only"]:
            assert f'id="{gone}"' not in page, (path, gone)


# 033e AC 12: logos


def marks(fragment: str) -> list[str]:
    return re.findall(r'<span class="mark">(.*?)</span>', fragment)


def expected_mark(slug: str) -> list[tuple[str, str | None]]:
    return [LOGOS[slug]] if slug in LOGOS else []


def mark_files(mark: str) -> tuple[str, str | None]:
    light = re.search(r'<img class="scale-\d+" src="/site/media/logos/([^"]+)" alt="">', mark)[1]
    dark = re.search(
        r'<source media="\(prefers-color-scheme: dark\)" srcset="/site/media/logos/([^"]+)">', mark
    )
    if dark:
        assert mark.startswith("<picture><source") and mark.endswith("</picture>")
    return light, dark[1] if dark else None


def test_tiles_and_headers_show_the_marks(pages):
    home = pages["/connect"]
    for slug in SLUGS:
        tile = re.search(rf'<a class="tile" id="tile-{slug}"[^>]*>(.*?)</a>', home)[1]
        header = re.search(r'<header class="app-head">(.*?)</header>', pages[f"/connect/{slug}"],
                           re.DOTALL)[1]  # fmt: skip
        for fragment in [tile, header]:
            found = [mark_files(mark) for mark in marks(fragment)]
            assert found == expected_mark(slug), slug
            if slug not in LOGOS:
                assert "<img" not in fragment and "<picture" not in fragment


def test_logo_files_are_the_owners_and_all_used(unset):
    folder = SITE / "media" / "logos"
    assert sorted(p.name for p in folder.iterdir()) == sorted(LOGO_FILES)
    for name, (digest, _) in LOGO_FILES.items():
        assert hashlib.sha256((folder / name).read_bytes()).hexdigest() == digest, name
        response = unset.get(f"/site/media/logos/{name}")
        assert response.status_code == 200, name
        assert response.headers["content-type"] == "image/svg+xml"
        assert response.headers["cache-control"] == "public, max-age=86400"
        assert response.headers["content-security-policy"] == (
            "default-src 'none'; style-src 'unsafe-inline'"
        )
    used = {file for files in LOGOS.values() for file in files if file}
    assert used == set(LOGO_FILES)
    assert set(LOGOS) == set(SLUGS)  # 033f: no names-only tile any more


# Logos are served same-origin with /app: nothing in them may run script or load anything.
UNSAFE_SVG = re.compile(
    r"<script|\son\w+=|href=|<foreignObject|<!ENTITY|<!DOCTYPE|url\(http", re.IGNORECASE
)


def test_logo_files_hold_no_script_links_or_entities():
    for path in (SITE / "media" / "logos").iterdir():
        found = UNSAFE_SVG.search(path.read_text())
        assert found is None, f"{path.name}: {found and found[0]}"


def test_only_svgs_get_the_svg_csp(unset):
    png = next(name for name in MEDIA if not name.endswith(".svg"))
    assert "content-security-policy" not in unset.get(f"/site/media/{png}").headers


def test_every_logo_scale_has_a_css_rule(pages):
    css = (SITE / "site.css").read_text()
    for scale in set(re.findall(r'class="(scale-\d+)"', pages["/connect"])):
        assert f".mark .{scale} {{ transform: scale(" in css, scale


# 033e AC 13: privacy note and source link


@pytest.mark.parametrize("path", CONNECT_PAGES)
def test_privacy_note_without_source_url(pages, path):
    page = pages[path]
    assert text_of(page, "privacy-note") == PRIVACY_NOTES[path]
    assert "source code" not in page and "{{" not in page and "<!-- if" not in page
    main_end = page.index("</main>")
    assert page.index('id="privacy-note"') < main_end
    assert not re.search(
        r"<(?:p|details|div|pre)\b", page[page.index('id="privacy-note"') : main_end]
    )


@pytest.mark.parametrize("path", ["/connect", "/connect/codex", "/connect/claude"])
def test_privacy_note_with_source_url(path):
    with make_client(
        public_url="https://la-carte.example", db_key="0" * 64, source_url="https://example.com/src"
    ) as client:
        page = client.get(path).text
    assert text_of(page, "privacy-note") == PRIVACY_NOTES[path] + SOURCE_SENTENCE
    note = re.search(r'id="privacy-note">(.*?)</p>', page, re.DOTALL)[1]
    assert re.findall(r"<a\b[^>]*>", note) == [
        '<a href="https://example.com/src" target="_blank" rel="noopener noreferrer">'
    ]


@pytest.mark.parametrize("path", CONNECT_PAGES)
def test_trademark_line(pages, path):
    footer = re.search(r"<footer\b.*?</footer>", pages[path], re.DOTALL)[0]
    assert text_of(footer, "trademarks") == TRADEMARKS


# 033e AC 14 (033d AC 15): no query, flat blocks, raw placeholders only for built HTML


@pytest.mark.parametrize("path", [*PAGES, *CONNECT_PAGES])
def test_links_to_connect_have_no_query(unset, path):
    for href in re.findall(r'href="(/connect[^"]*)"', unset.get(path).text):
        assert "?" not in href, href


def test_templates_have_flat_blocks_and_known_raw_placeholders():
    raw = {  # 033f decision 11: 033e's five plus tiles_chat_phone, page_link_wbr, phone_note
        "connect.html": {"tiles_chat_phone", "page_link_wbr", "tiles_chat", "tiles_coding"},
        # Built by site.py (mark, page_link_wbr: every value escaped) or committed in
        # connect_pages.py (token_steps, note, phone_note).
        "connect-app.html": {"mark", "page_link_wbr", "token_steps", "note", "phone_note"},
    }
    assert len(set().union(*raw.values())) == 8
    for path in SITE.glob("*.html"):
        template = path.read_text()
        found = set(re.findall(r"\{\{\{(\w+)\}\}\}", template))
        # Every page: spec 043's analytics scripts, built by site.py (every value escaped).
        assert found == raw.get(path.name, set()) | {"analytics"}, path.name
        assert "{{{{" not in template
        depth = 0
        for marker in re.findall(r"<!-- (if \w+|else|end) -->", template):
            depth += 1 if marker.startswith("if ") else -1 if marker == "end" else 0
            assert depth in (0, 1), path.name
        assert depth == 0, path.name


def test_fill_raw_and_escaped():
    assert fill("{{{a}}}|{{a}}", {"a": "<b>"}) == "<b>|&lt;b&gt;"


# 033c AC 8


@pytest.mark.parametrize("path", ALL_PAGES)
def test_footer_links(unset, path):
    page = bare(unset.get(path).text)
    footer = re.search(r"<footer\b.*?</footer>", page, re.DOTALL)[0]
    links = re.findall(r'<a href="([^"]*)"([^>]*)>', footer)
    assert [href for href, _ in links] == ["/connect", "/privacy", "/support"]
    for href, rest in links:
        assert ('aria-current="page"' in rest) == (href == path), href


def test_landing_and_support_link_connect(unset):
    landing = bare(unset.get("/").text)
    item = re.search(r"<li><strong>Your AI agent can add cards\.</strong>.*?</li>", landing)[0]
    assert item.endswith(' <a href="/connect">How to connect</a></li>')
    support = unset.get("/support").text
    paragraph = re.search(r"<p>Follow the steps.*?</p>", support, re.DOTALL)[0]
    assert '<a href="/connect">Connect page</a>' in paragraph
    assert plain(paragraph) == (
        "Follow the steps on the Connect page: it has the address to paste and the command for"
        " each agent."
    )


# 033e AC 10, 033f AC 11: copy.js's behaviour, run in Node against a stub DOM (skipped where Node
# is missing; QA checks the real browsers).

COPY_JS_HARNESS = r"""
const vm = require("vm");
const script = require("fs").readFileSync(process.argv[1], "utf8");
let unhandled = 0;
process.on("unhandledRejection", () => { unhandled += 1; });
const flush = () => new Promise((resolve) => setTimeout(resolve, 0));
async function run({ clipboard, share }) {
  const copied = [], shared = [], classes = [];
  let timers = [], prevented = false;
  const control = (tagName, text, dataset) => ({
    tagName, textContent: text, hidden: tagName === "BUTTON", dataset, on: {},
    addEventListener(type, handler) { this.on[type] = handler; },
  });
  const button = control("BUTTON", "Copy command", { copy: "x-command" });
  const link = control("A", "Copy URL and open X", { copy: "x-url" });
  const send = control("BUTTON", "Send this page to your computer", { share: "x-address" });
  const blocks = { "x-command": { textContent: "cmd" }, "x-url": { textContent: "url" },
    "x-address": { textContent: "https://la-carte.example/connect" } };
  const navigator = {};
  if (clipboard) navigator.clipboard = { writeText: (text) => {
    copied.push(text); return Promise.resolve(); } };
  if (share) navigator.share = (data) => {
    shared.push(data);
    return share === "reject" ? Promise.reject(new Error("abort")) : Promise.resolve();
  };
  const lists = { "[data-copy]": [button, link], "[data-share]": [send] };
  const context = {
    navigator,
    document: {
      documentElement: { classList: { add: (name) => classes.push(name) } },
      querySelectorAll: (selector) => lists[selector] || [],
      getElementById: (id) => blocks[id],
    },
    setTimeout: (handler, ms) => { timers.push([handler, ms]); return timers.length; },
    clearTimeout: () => {},
  };
  vm.runInNewContext(script, context);
  const click = (target) => target.on.click &&
    target.on.click({ preventDefault: () => { prevented = true; } });
  click(link);
  const afterLink = [...copied];
  click(button);
  const afterButton = [...copied];
  await flush();
  const shown = button.textContent;
  const delays = timers.map(([, ms]) => ms);
  timers.forEach(([handler]) => handler());
  const copyResult = { classes, buttonHidden: button.hidden, afterLink, afterButton, prevented,
    shown, delays, restored: button.textContent, linkText: link.textContent };
  timers = [];
  copied.length = 0;
  let threw = false;
  try { click(send); } catch (error) { threw = true; }
  await flush();
  const sendShown = send.textContent;
  const sendDelays = timers.map(([, ms]) => ms);
  timers.forEach(([handler]) => handler());
  const shareResult = { sendHidden: send.hidden, shared, sendCopied: [...copied], sendShown,
    sendDelays, sendRestored: send.textContent, threw, unhandled };
  return { ...copyResult, ...shareResult };
}
(async () => {
  const results = [];
  for (const nav of [{ clipboard: true }, {}, { clipboard: true, share: "ok" },
    { share: "reject" }, { clipboard: true, share: "reject" }]) results.push(await run(nav));
  console.log(JSON.stringify(results));
})();
"""
SEND = "Send this page to your computer"
HOME_ADDRESS = "https://la-carte.example/connect"


def copy_js_results() -> list[dict]:
    node = shutil.which("node")
    if not node:
        pytest.skip("node not installed")
    out = subprocess.run(
        [node, "-e", COPY_JS_HARNESS, str(SITE / "copy.js")],
        capture_output=True, text=True, check=True, timeout=30,
    )  # fmt: skip
    return json.loads(out.stdout)


def test_copy_script_behaviour():
    with_clipboard, without, *_ = copy_js_results()
    assert {key: with_clipboard[key] for key in list(with_clipboard)[:9]} == {
        "classes": ["can-copy"],
        "buttonHidden": False,
        "afterLink": ["url"],  # copied inside the click, before the link leaves
        "afterButton": ["url", "cmd"],
        "prevented": False,
        "shown": "Copied",
        "delays": [2000],
        "restored": "Copy command",  # the button's own label comes back
        "linkText": "Copy URL and open X",  # a link's label never changes
    }
    assert without["classes"] == [] and without["buttonHidden"] is True
    assert without["afterLink"] == [] and without["afterButton"] == []


def test_share_script_behaviour():
    """033f AC 11: (a) share: the sheet with the address, no copy, a rejection swallowed;
    (b) clipboard only: a copy and "Link copied" for 2 s; (c) neither: hidden, nothing called."""
    clipboard_only, neither, share, share_rejects, both_rejects = copy_js_results()
    for result in [share, share_rejects, both_rejects]:
        assert result["sendHidden"] is False
        assert result["shared"] == [{"url": HOME_ADDRESS}]
        assert result["sendCopied"] == [] and result["sendDelays"] == []
        assert result["sendShown"] == SEND and result["threw"] is False
        assert result["unhandled"] == 0
    assert clipboard_only["sendHidden"] is False and clipboard_only["shared"] == []
    assert clipboard_only["sendCopied"] == [HOME_ADDRESS]
    assert clipboard_only["sendShown"] == "Link copied"
    assert clipboard_only["sendDelays"] == [2000]
    assert clipboard_only["sendRestored"] == SEND
    assert neither["sendHidden"] is True and neither["shared"] == []
    assert neither["sendCopied"] == [] and neither["sendShown"] == SEND
    assert neither["threw"] is False and neither["sendDelays"] == []


# Spec 033f: phone and computer setups on every /connect page, and "Using another tool?".

CHAT = ["claude", "chatgpt", "vibe"]
REMOTE = [slug for slug in SLUGS if slug not in CHAT]  # coding agents and editors (8)
URL_SLUGS = CHAT
OTHER_CONFIG = """{
  "mcpServers": {
    "la-carte": {
      "url": "https://la-carte.example/mcp"
    }
  }
}"""
OTHER_TOKEN_CONFIG = """{
  "mcpServers": {
    "la-carte": {
      "url": "https://la-carte.example/mcp",
      "headers": {
        "Authorization": "Bearer ${LA_CARTE_TOKEN}"
      }
    }
  }
}"""
OTHER_SNIPPETS = {
    "other-config": OTHER_CONFIG,
    "other-config-phone": OTHER_CONFIG,
    "other-token-config": OTHER_TOKEN_CONFIG,
    "other-token-config-phone": OTHER_TOKEN_CONFIG,
}
# 033f "Phone texts, chat apps": slug -> (primary id, label, href, data-copy, next, line, note).
PHONE_CHAT = {
    "claude": (
        "claude-add-link-phone", "Add to Claude", CLAUDE_ADD_LINK, None,
        "Press Add, then Connect and sign in.",
        "Opens the Claude app if you have it. Fields empty? Add it in the browser",
        NOTES["claude"],
    ),
    "chatgpt": (
        "chatgpt-link-phone", "Copy URL and open ChatGPT", CHATGPT_PHONE_LINK, "chatgpt-url-phone",
        "Tap Add custom MCP server, paste the URL, tap Create.",
        "ChatGPT adds MCP servers on the web only, so this opens your browser.",
        "On Business and Enterprise plans, an admin may need to allow it. On Plus and Pro, ChatGPT"
        " can't add cards: use Claude or Vibe.",
    ),
    "vibe": (
        "vibe-link-phone", "Copy URL and open Vibe", VIBE_PHONE_LINK, "vibe-url-phone",
        "Paste the URL in New connector › Add custom connector.",
        "Opens in your browser. Once added, it works in the Vibe app too.",
        "On a Team plan, an admin may need to add it.",
    ),
}  # fmt: skip
PHONE_PRIVACY = {
    "/connect": f"{PRIVACY} The Send button only shares this page's address.",
    "/connect/claude": f"{PRIVACY} The button only opens Claude.",
    "/connect/chatgpt": f"{PRIVACY} The button copies and opens ChatGPT, nothing else.",
    "/connect/vibe": f"{PRIVACY} The button copies and opens Vibe, nothing else.",
    **{f"/connect/{slug}": f"{PRIVACY} The button only shares this page's address."
       for slug in REMOTE},
}  # fmt: skip
CODING_NAMES = (
    "Claude Code, Codex, OpenCode, Pi, Vibe CLI, T3 Code, VS Code and Cursor run on your computer."
)
OTHER_TEXTS = {
    "other-next": "Add the URL as a remote MCP server. If your tool offers OAuth or sign-in with"
    " your browser, choose it.",
    "other-token-meta": "${LA_CARTE_TOKEN} is how many tools read an environment variable; check"
    " how yours does.",
}
TOKEN_LINE = (
    "Create a token in the La Carte app: Settings › Access Tokens. Put it in LA_CARTE_TOKEN on your"
    " computer and send it as a Bearer header. This page never shows a token."
)
SUFFIX = {"phone": "-phone", "computer": ""}


# 033f AC 1: both setups, the fragment targets first, unique ids


@pytest.mark.parametrize("path", CONNECT_PAGES)
def test_both_setups_and_unique_ids(pages, path):
    page = pages[path]
    assert re.search(
        r'<div class="page">\s*<span class="setup-target" id="phone"></span>'
        r'<span class="setup-target" id="computer"></span>\s*<header class="brandbar">',
        page,
    )
    for name in ["phone", "computer"]:
        assert len(re.findall(rf'class="[^"]*\bsetup-{name}\b', page)) == 1, name
        assert setup(page, name).count('id="privacy-note') == 1
    ids = re.findall(r'\bid="([^"]+)"', page)
    assert len(ids) == len(set(ids)), [id_ for id_ in ids if ids.count(id_) > 1]
    phone = setup(page, "phone")
    for id_ in re.findall(r'\bid="([^"]+)"', phone):
        assert id_.endswith("-phone"), id_
    for part in ["phone", "computer"]:  # data-copy / data-share point inside their own setup
        region = setup(page, part)
        for target in re.findall(r'data-(?:copy|share)="([^"]+)"', region):
            assert f'id="{target}"' in region, (part, target)


# 033f AC 3: the switch


@pytest.mark.parametrize("path", CONNECT_PAGES)
def test_setup_switch(pages, path):
    for name in ["phone", "computer"]:
        region = setup(pages[path], name)
        navs = re.findall(r"<nav\b([^>]*)>(.*?)</nav>", region, re.DOTALL)
        assert len(navs) == 1
        attributes, links = navs[0]
        assert attributes == f' class="seg" id="seg-in-{name}" aria-label="Setup"'
        anchors = re.findall(r"<a ([^>]*)>(.*?)</a>", links)
        current = ' aria-current="true"'
        assert anchors == [
            ('href="#phone"' + (current if name == "phone" else ""), "Phone"),
            ('href="#computer"' + (current if name == "computer" else ""), "Computer"),
        ]
    # One place: under the lead (home) or the header (app pages), before the first action.
    for name in ["phone", "computer"]:
        region = setup(pages[path], name)
        before = "</header>" if path != "/connect" else ""
        assert region.index(before) < region.index('class="seg"')
        after = '<h2 class="group">' if path == "/connect" else '<div class="act">'
        assert region.index('class="seg"') < region.index(after)


# 033f AC 4: the choice carries through links


@pytest.mark.parametrize("path", CONNECT_PAGES)
def test_links_keep_the_setup(pages, path):
    page = pages[path]
    for name in ["phone", "computer"]:
        for href in re.findall(r'href="(/connect/[^"]*)"', setup(page, name)):
            assert href.endswith(f"#{name}"), (name, href)
        for href in re.findall(r'href="(/connect[^"]*)"', page):
            assert "?" not in href, href
    if path == "/connect":
        phone, computer = setup(page, "phone"), setup(page, "computer")
        tiles = re.findall(r'<a class="tile" id="tile-([\w-]+)" href="([^"]*)"', phone)
        assert tiles == [(f"{slug}-phone", f"/connect/{slug}#phone") for slug in CHAT]
        tiles = re.findall(r'<a class="tile" id="tile-([\w-]+)" href="([^"]*)"', computer)
        assert tiles == [(slug, f"/connect/{slug}#computer") for slug in SLUGS]
    else:
        assert attribute(tag_with_id(page, "back"), "href") == "/connect#computer"
        assert attribute(tag_with_id(page, "back-phone"), "href") == "/connect#phone"


# 033f AC 5: the phone home


def test_phone_home(pages):
    phone = setup(pages["/connect"], "phone")
    assert re.findall(r'<h2 class="group">(.*?)</h2>', phone) == [
        "Chat apps",
        "Coding agents and editors",
    ]
    assert text_of(phone, "coding-names-phone") == CODING_NAMES
    send = tag_with_id(phone, "send-phone")
    assert send == (
        '<button type="button" class="primary secondary" id="send-phone"'
        ' data-share="address-phone" hidden>'
    )
    assert text_of(phone, "send-phone") == SEND
    assert text_of(phone, "address-phone") == HOME_ADDRESS
    assert text_of(phone, "address-line-phone") == f"Or open {HOME_ADDRESS} on your computer."
    for slug in REMOTE:
        assert f"tile-{slug}" not in phone, slug
    order = ['id="coding-names-phone"', 'id="send-phone"', 'id="address-line-phone"']
    order += ['id="other-phone"', 'id="privacy-note-phone"']
    assert [phone.index(marker) for marker in order] == sorted(phone.index(m) for m in order)


def test_coding_names_follow_the_rows():
    """Built from the rows, so a new coding tile is named on the phone too."""
    from la_carte_api.connect_pages import CONNECT_PAGES as ROWS
    from la_carte_api.site import and_list

    names = [row.name for row in ROWS if row.group == "coding"]
    assert and_list(names) + " run on your computer." == CODING_NAMES
    assert and_list(["A", "B", "C"]) == "A, B and C"


# 033f AC 6: the phone chat pages


@pytest.mark.parametrize("slug", CHAT)
def test_phone_chat_page(pages, slug):
    phone = setup(pages[f"/connect/{slug}"], "phone")
    id_, label, href, copy, next_line, line, note = PHONE_CHAT[slug]
    found = primaries(phone)
    assert len(found) == 1
    tag = re.match(r"<[^>]*>", found[0])[0]
    assert attribute(tag, "id") == id_ and attribute(tag, "class") == "primary"
    assert attribute(tag, "href") == href
    assert attribute(tag, "target") == "_blank" and attribute(tag, "rel") == "noopener noreferrer"
    assert attribute(tag, "data-copy") == copy
    if copy:
        spans = re.findall(r'<span class="(if-copy|no-copy)">(.*?)</span>', found[0])
        assert spans == [("if-copy", "Copy URL and open"), ("no-copy", "Open")]
        assert plain(found[0].replace('<span class="no-copy">Open</span>', "")) == label
    else:
        assert plain(found[0]) == label
    assert text_of(phone, f"{slug}-next-phone") == next_line and len(next_line) <= 60
    assert plain(re.search(rf'id="{slug}-line-phone">(.*?)</p>', phone, re.S)[1]) == line
    assert plain(re.search(rf'id="{slug}-note-phone">(.*?)</p>', phone, re.S)[1]) == note
    assert text_of(phone, f"{slug}-url-phone") == MCP_URL
    label_text = "Or paste the connector URL yourself" if slug == "claude" else "Connector URL"
    assert f'<p class="label">{label_text}</p>' in phone
    assert f'<button type="button" class="copy" data-copy="{slug}-url-phone" hidden>' in phone
    if slug == "claude":
        browser = tag_with_id(phone, "claude-browser-link-phone")
        assert attribute(browser, "href") == CLAUDE_BROWSER_LINK
        assert 'target="_blank" rel="noopener noreferrer"' in browser
    if slug == "vibe":
        assert " ›" in next_line
    if slug == "chatgpt":
        note_html = re.search(r'id="chatgpt-note-phone">(.*?)</p>', phone, re.S)[1]
        assert re.findall(r'<a href="([^"]*)">', note_html) == [
            "/connect/claude#phone",
            "/connect/vibe#phone",
        ]
    assert "<details" not in phone and "data-share" not in phone


# 033f AC 7: the phone coding and editor pages


@pytest.mark.parametrize("slug", REMOTE)
def test_phone_remote_page(pages, slug):
    phone = setup(pages[f"/connect/{slug}"], "phone")
    assert text_of(phone, f"{slug}-remote-phone") == "Runs on your computer. Set it up there."
    assert tag_with_id(phone, f"{slug}-send-phone") == (
        f'<button type="button" class="primary" id="{slug}-send-phone"'
        f' data-share="{slug}-address-phone" hidden>'
    )
    assert text_of(phone, f"{slug}-send-phone") == SEND
    address = f"{HOME_ADDRESS}/{slug}"
    assert text_of(phone, f"{slug}-address-phone") == address
    assert text_of(phone, f"{slug}-address-line-phone") == f"Or open {address} on your computer."
    for banned in ["<pre", "<code", "<details", 'class="diff"', "data-copy", 'class="note"']:
        assert banned not in phone, banned
    assert "-other" not in phone and "Using Codex" not in phone
    assert len(primaries(phone)) == 1


@pytest.mark.parametrize("path", CONNECT_PAGES)
def test_address_spans(pages, path):
    """033f AC 12: the address the share button sends is the page's own, no fragment or query."""
    for id_ in re.findall(r'data-share="([^"]+)"', pages[path]):
        span = re.search(rf'<span class="address" id="{id_}">(.*?)</span>', pages[path])[1]
        assert span.replace("/<wbr>", "/") == path.replace("/connect", HOME_ADDRESS, 1)
        assert not re.search(r"[<#?]", span.replace("<wbr>", ""))


def test_address_is_escaped():
    from la_carte_api.site import address

    assert address('https://x.example/a"<b>') == "https:/<wbr>/<wbr>x.example/<wbr>a&quot;&lt;b&gt;"


# 033f AC 8: the computer setup is 033e's page


@pytest.mark.parametrize("slug", SLUGS)
def test_computer_setup_holds_033e(pages, slug):
    computer = setup(pages[f"/connect/{slug}"], "computer")
    ids = [*COMMANDS, *DIFFS, *DIFF_NOTES, *URLS, f"{slug}-next", f"{slug}-note"]
    for id_ in ids:
        if id_ == f"{slug}-note" and slug not in NOTES:
            continue
        if slug_of(id_) == slug:
            assert f'id="{id_}"' in computer, id_
    if slug == "vibe":
        assert 'id="vibe-app-link"' in computer and 'id="vibe-browser-line"' in computer


# 033f AC 9: the phone privacy notes


@pytest.mark.parametrize("path", CONNECT_PAGES)
def test_phone_privacy_note(pages, path):
    phone = setup(pages[path], "phone")
    assert text_of(phone, "privacy-note-phone") == PHONE_PRIVACY[path]


@pytest.mark.parametrize("path", ["/connect", "/connect/codex", "/connect/claude"])
def test_phone_privacy_note_with_source_url(path):
    with make_client(
        public_url="https://la-carte.example", db_key="0" * 64, source_url="https://example.com/src"
    ) as client:
        page = client.get(path).text
    assert text_of(page, "privacy-note-phone") == PHONE_PRIVACY[path] + SOURCE_SENTENCE


# 033f AC 10: "Using another tool?"


@pytest.mark.parametrize("name", ["phone", "computer"])
def test_using_another_tool(pages, name):
    region = setup(pages["/connect"], name)
    sfx = SUFFIX[name]
    if name == "computer":
        section = re.search(r'<section class="other" id="other">(.*)</section>', region, re.S)[1]
        assert section.strip().startswith('<h2 class="group">Using another tool?</h2>')
    else:
        section = re.search(r'<details class="other" id="other-phone">(.*)</details>', region, re.S)
        section = section[1]
        assert section.strip().startswith("<summary>Using another tool?</summary>")
        assert "open" not in tag_with_id(region, "other-phone")
    for id_, text in OTHER_TEXTS.items():
        assert text_of(section, id_ + sfx) == text
    assert text_of(section, "other-url" + sfx) == MCP_URL
    assert json.loads(text_of(section, "other-config" + sfx)) == json.loads(OTHER_CONFIG)
    assert text_of(section, "other-config" + sfx) == OTHER_CONFIG
    assert text_of(section, "other-token-config" + sfx) == OTHER_TOKEN_CONFIG
    token = re.search(rf'<details id="other-token{sfx}">(.*?)</details>', section, re.S)[1]
    assert token.strip().startswith("<summary>No browser sign-in in your tool?</summary>")
    assert plain(re.search(r"</summary>\s*<p>(.*?)</p>", token, re.S)[1]) == TOKEN_LINE
    assert 'id="other-token-config' in token and 'id="other-token-meta' in token
    labels = re.findall(r'<p class="label">(.*?)</p>', section)
    assert labels == ["Connector URL", "Or in a config file"]
    for snippet in [OTHER_CONFIG, OTHER_TOKEN_CONFIG]:
        for banned in ["lc_pat_", "cat >>", "<<", "curl", "| sh"]:
            assert banned not in snippet, banned
    assert "Bearer ${LA_CARTE_TOKEN}" in OTHER_TOKEN_CONFIG and "Bearer" not in OTHER_CONFIG


def test_other_snippets_are_the_constants():
    from la_carte_api import connect_pages

    for constant, expected in [
        (connect_pages.OTHER_CONFIG, OTHER_CONFIG),
        (connect_pages.OTHER_TOKEN_CONFIG, OTHER_TOKEN_CONFIG),
    ]:
        assert constant.replace("<url>", MCP_URL) == expected
        assert not constant.endswith("\n")


# Spec 043: the site funnel (ACs 1-7). PostHog's script and ours, only with a key; the named-step
# attributes; one CSP on every page; the privacy text.

KEY = "phc_test"
HOST = "https://eu.i.posthog.com"  # the default `posthog_host`
REPO = SITE.parents[3]
FUNNEL_PAGES = ["/", "/privacy", "/support", "/connect", "/connect/claude"]
EVERY_PAGE = ["/", "/privacy", "/support", *CONNECT_PAGES]
STEPS = {
    "app_store_clicked", "testflight_clicked", "web_app_opened", "connect_clicked",
    "connect_client_chosen", "connector_copied", "connector_opened", "connect_page_shared",
}  # fmt: skip
OPENED = {  # decision 5: links that open the app without copying
    "claude": ["claude-add-link-phone", "claude-browser-link-phone", "claude-add-link"],
    "vibe": ["vibe-browser-link"],
    "vscode": ["vscode-link"],
    "cursor": ["cursor-link"],
}


def posthog_js_version() -> str:
    return json.loads((REPO / "web" / "package.json").read_text())["dependencies"]["posthog-js"]


@pytest.fixture(scope="module")
def tracked() -> dict[str, str]:
    """Every site page as served with a PostHog key."""
    with make_client(posthog_key=KEY, **SET) as client:
        return {path: client.get(path).text for path in EVERY_PAGE}


def scripts(page: str) -> list[str]:
    return re.findall(r"<script\b[^>]*>", page)


def head(page: str) -> str:
    return re.search(r"<head>.*?</head>", page, re.DOTALL)[0]


@pytest.mark.parametrize("path", EVERY_PAGE)
def test_no_key_no_analytics(unset, path):  # AC 1
    page = unset.get(path)
    assert "posthog" not in page.text and "analytics.js" not in page.text
    assert "connect-src 'none';" in page.headers["content-security-policy"]
    copy = ['<script src="/site/copy.js" defer>'] if path.startswith("/connect") else []
    assert scripts(page.text) == copy


@pytest.mark.parametrize("path", FUNNEL_PAGES)
def test_key_adds_the_two_scripts(tracked, path):  # AC 2
    version = posthog_js_version()
    expected = [
        f'<script src="/site/vendor/posthog-{version}.js" defer>',
        f'<script src="/site/analytics.js" data-key="{KEY}" data-host="{HOST}" defer>',
    ]
    found = scripts(head(tracked[path]))
    assert scripts(tracked[path]) == found  # all in <head>
    copy = '<script src="/site/copy.js" defer>'
    assert [tag for tag in found if tag != copy] == expected
    assert found.count(copy) == (1 if path.startswith("/connect") else 0)


def test_script_attributes_are_escaped():  # AC 2: values HTML-escaped
    with make_client(posthog_key='phc_"<x>&') as client:
        page = client.get("/").text
    assert 'data-key="phc_&quot;&lt;x&gt;&amp;"' in page


def test_scripts_are_served(unset):  # AC 3
    version = posthog_js_version()
    vendor = unset.get(f"/site/vendor/posthog-{version}.js")
    assert vendor.status_code == 200
    assert vendor.headers["content-type"].startswith("text/javascript")
    assert vendor.headers["cache-control"] == "public, max-age=86400"
    assert "set-cookie" not in vendor.headers
    ours = unset.get("/site/analytics.js")
    assert ours.status_code == 200 and ours.headers["content-type"].startswith("text/javascript")
    assert (VENDOR / "LICENSE-posthog-js").is_file()
    assert sorted(p.name for p in VENDOR.iterdir()) == [
        "LICENSE-posthog-js",
        f"posthog-{version}.js",
    ]  # bumping posthog-js in web/ fails here until the file is re-copied
    assert unset.get("/site/vendor/LICENSE-posthog-js").status_code == 404  # only the script


def test_vendored_posthog_js_is_the_pinned_build():  # decision 1
    vendored = (VENDOR / f"posthog-{posthog_js_version()}.js").read_bytes()
    assert b"phc_" not in vendored and b"phx_" not in vendored
    package = REPO / "web" / "node_modules" / "posthog-js"
    if not (package / "package.json").is_file():
        pytest.skip("web/node_modules not installed")
    installed = json.loads((package / "package.json").read_text())["version"]
    assert installed == posthog_js_version()
    assert vendored == (package / "dist" / "array.no-external.js").read_bytes()


@pytest.mark.parametrize("path", EVERY_PAGE)
def test_site_csp_with_a_key(path):  # AC 4
    with make_client(posthog_key=KEY) as client:
        page = client.get(path)
    assert page.headers["content-security-policy"] == CSP.replace("'none'; base", f"{HOST}; base")
    if path.startswith("/connect"):
        assert page.headers["referrer-policy"] == "no-referrer"
        assert page.headers["permissions-policy"] == (
            "camera=(), microphone=(), geolocation=(), clipboard-read=()"
        )
        assert page.headers["x-content-type-options"] == "nosniff"


def test_site_csp_allows_the_hosts_origin_only():  # AC 4
    with make_client(posthog_key=KEY, posthog_host="https://ph.example:8443/ingest/") as client:
        csp = client.get("/connect").headers["content-security-policy"]
    assert "connect-src https://ph.example:8443; " in csp


def tags_with(page: str, attribute_name: str) -> list[str]:
    return re.findall(rf"<\w+\b[^>]*\s{attribute_name}=[^>]*>", page)


def test_landing_steps(tracked):  # AC 6
    landing = tracked["/"]
    store = tag_with_id(landing, "app-store-link")
    assert store.startswith('<a class="store" ')
    assert attribute(store, "data-attr") == "app_store_clicked"
    web = tag_with_id(landing, "web-app-link")
    assert web == '<a id="web-app-link" data-attr="web_app_opened" href="/app/">'
    assert '<p class="store-soon">' + web + "Or use it in your browser</a></p>" in landing
    assert landing.index('id="app-store-link"') < landing.index('id="web-app-link"')
    connect = tag_with_id(landing, "connect-link")
    assert attribute(connect, "href") == "/connect"
    assert attribute(connect, "data-attr") == "connect_clicked"
    assert attribute(connect, "data-placement") == "features"


def test_web_app_link_without_a_store_url(unset):  # AC 6
    landing = unset.get("/").text
    assert "app-store-link" not in landing
    soon = landing.index("Coming soon to the App Store")
    assert soon < landing.index('<a id="web-app-link" data-attr="web_app_opened" href="/app/">')


@pytest.mark.parametrize("path", EVERY_PAGE)
def test_footer_connect_step(tracked, path):  # AC 6
    footer = re.search(r"<footer\b.*?</footer>", tracked[path], re.DOTALL)[0]
    connect = tag_with_id(footer, "footer-connect")
    assert attribute(connect, "href") == "/connect"
    assert attribute(connect, "data-attr") == "connect_clicked"
    assert attribute(connect, "data-placement") == "footer"


def test_tiles_are_client_choices(tracked):  # AC 6
    tiles = re.findall(r'<a class="tile"[^>]*>', tracked["/connect"])
    assert len(tiles) == len(SLUGS) + len(CHAT)
    for tile in tiles:
        id_ = attribute(tile, "id").removeprefix("tile-")
        phone = id_.endswith("-phone")
        assert attribute(tile, "data-attr") == "connect_client_chosen", tile
        assert attribute(tile, "data-client") == id_.removesuffix("-phone"), tile
        assert attribute(tile, "data-setup") == ("phone" if phone else "computer"), tile


def what_of(target: str) -> str:
    base = target.removesuffix("-phone")
    for suffix, what in [("token-config", "token_config"), ("config", "config"), ("url", "url")]:
        if base.endswith(f"-{suffix}"):
            return what
    assert base.endswith("-command"), target
    return "command"


@pytest.mark.parametrize("path", CONNECT_PAGES)
def test_copy_share_and_open_steps(tracked, path):  # AC 6
    page = tracked[path]
    client = "other" if path == "/connect" else path.removeprefix("/connect/")
    for name in ["phone", "computer"]:
        region = setup(page, name)
        for tag in tags_with(region, "data-copy"):
            assert attribute(tag, "data-attr") == "connector_copied", tag
            assert attribute(tag, "data-client") == client, tag
            assert attribute(tag, "data-what") == what_of(attribute(tag, "data-copy")), tag
            assert attribute(tag, "data-setup") == name, tag
        for tag in tags_with(region, "data-share"):
            assert attribute(tag, "data-attr") == "connect_page_shared", tag
            assert attribute(tag, "data-client") == ("home" if client == "other" else client)
            assert attribute(tag, "data-setup") == "phone" == name, tag
        for tag in re.findall(r'<\w+\b[^>]*data-attr="connector_opened"[^>]*>', region):
            assert attribute(tag, "data-client") == client and "data-copy" not in tag, tag
            assert attribute(tag, "data-setup") == name, tag
    opened = re.findall(r'<a [^>]*id="([^"]+)" data-attr="connector_opened"', page)
    assert opened == OPENED.get(client, [])
    assert len(tags_with(page, "data-copy")) == page.count("data-copy=")


def test_step_attributes_are_known_and_hold_no_address(tracked):  # AC 6
    for path, page in tracked.items():
        assert set(re.findall(r'\sdata-attr="([^"]*)"', page)) <= STEPS, path
        for name, value in re.findall(r'\sdata-([\w-]+)="([^"]*)"', page):
            if name in ("key", "host"):  # the analytics script's own config (decision 2)
                continue
            assert "/mcp" not in value and "://" not in value, (path, name, value)


def test_privacy_says_what_is_counted(unset):  # AC 7
    privacy = unset.get("/privacy").text
    text = " ".join(privacy.split())
    for phrase in [
        "PostHog’s script, served from this site",
        "buttons clicked",
        "never what you type or copy",
        "sets no cookie",
        "stores nothing on your device",
        "changes every day",
        "14 days",
        "pages viewed and buttons clicked on this site, pages viewed in the web app",
    ]:
        assert phrase in text, phrase
    assert "The website sets no cookies" not in text


@pytest.mark.parametrize("path", CONNECT_PAGES)
def test_connect_pages_say_clicks_are_counted(unset, path):  # AC 7
    page = unset.get(path).text
    assert "We count visits and clicks anonymously" in page
    assert "We count page views anonymously" not in page


# Spec 043 decisions 3-4: analytics.js run in Node against a stub posthog-js and DOM (skipped where
# Node is missing; QA's Playwright run checks real requests).

ANALYTICS_JS_HARNESS = r"""
const vm = require("vm");
const script = require("fs").readFileSync(process.argv[1], "utf8");
let options = null, listener = null;
const captured = [];
const posthog = {
  init(key, config) { options = { key, config }; },
  capture(name, props, how) { captured.push({ name, props, how }); },
};
const element = (dataset, parent = null) => ({ dataset, parent, closest(selector) {
  return "attr" in this.dataset ? this : this.parent?.closest(selector) ?? null; } });
class Element {}
const tile = Object.assign(Object.create(Element.prototype), element({ attr: "connector_copied",
  client: "claude", what: "url", setup: "phone", copy: "claude-url-phone", other: "x" }));
const inner = Object.assign(Object.create(Element.prototype), element({}, tile));
const plain = Object.assign(Object.create(Element.prototype), element({}));
const context = {
  Element, URL, location: { origin: "https://site.example" },
  document: {
    currentScript: { dataset: { key: "phc_test", host: "https://ph.example" } },
    addEventListener(type, handler, capture) {
      listener = { type, capture }; this.handler = handler; },
  },
};
context.window = { posthog };
vm.runInNewContext(script, context);
context.document.handler({ target: inner });
context.document.handler({ target: plain });
const send = options.config.before_send;
const kept = (event, properties = {}, extra = {}) => send({ event, properties, ...extra });
console.log(JSON.stringify({
  key: options.key,
  config: { ...options.config, before_send: typeof send },
  listener, captured,
  dropped: ["$pageleave", "$rageclick", "$dead_click", "$copy_autocapture", "$exception",
    "$web_vitals", "$identify", "$set", "signed_in"].filter((name) => kept(name) === null),
  pageview: kept("$pageview", {
    $current_url: "https://site.example/connect/claude?x=1#phone", $pathname: "/connect/claude",
    $referrer: "https://news.example/item?id=1", $initial_referrer: "https://site.example/a?b#c",
    $session_entry_referrer: "https://news.example/p", title: "Connect Claude", n: 3,
    nested: [{ href: "/connect#computer" }], $initial_current_url: "/x?y",
  }, { $set: { $referrer: "https://other.example/p?q" },
    $set_once: { $initial_current_url: "https://site.example/?a" } }),
  click: kept("$autocapture", { $external_click_url: "https://claude.ai/x?y", $el_text: "Add" }),
}));
"""


def analytics_js_result() -> dict:
    node = shutil.which("node")
    if not node:
        pytest.skip("node not installed")
    out = subprocess.run(
        [node, "-e", ANALYTICS_JS_HARNESS, str(SITE / "analytics.js")],
        capture_output=True, text=True, check=True, timeout=30,
    )  # fmt: skip
    return json.loads(out.stdout)


def test_analytics_script_init_and_named_clicks():  # decision 3
    result = analytics_js_result()
    assert result["key"] == "phc_test"
    config = result["config"]
    assert config["api_host"] == "https://ph.example"
    for name, value in {
        "cookieless_mode": "always", "persistence": "memory", "person_profiles": "never",
        "disable_session_recording": True, "enable_heatmaps": False, "capture_exceptions": False,
        "capture_dead_clicks": False, "disable_surveys": True,
        "disable_external_dependency_loading": True, "advanced_disable_flags": True,
        "disable_product_tours": True, "disable_conversations": True,
        "disable_web_experiments": True, "capture_pageleave": False, "capture_performance": False,
        "capture_pageview": True, "capture_copied_text": False, "rageclick": False,
        "mask_all_text": False, "before_send": "function",
    }.items():  # fmt: skip
        assert config[name] == value, name
    assert config["autocapture"] == {
        "dom_event_allowlist": ["click"],
        "element_allowlist": ["a", "button"],
        "element_attribute_ignorelist": ["href", "src", "srcset", "data-copy", "data-share"],
    }
    assert result["listener"] == {"type": "click", "capture": True}
    assert result["captured"] == [{
        "name": "connector_copied",
        "props": {"client": "claude", "what": "url", "setup": "phone"},
        "how": {"send_instantly": True, "transport": "sendBeacon"},
    }]  # fmt: skip


def test_analytics_script_before_send():  # decision 4
    result = analytics_js_result()
    assert len(result["dropped"]) == 9
    assert result["pageview"]["properties"] == {
        "$current_url": "https://site.example/connect/claude",
        "$pathname": "/connect/claude",
        "$referrer": "https://news.example",
        "$initial_referrer": "https://site.example/a",
        "$session_entry_referrer": "https://news.example",
        "title": "Connect Claude",
        "n": 3,
        "nested": [{"href": "/connect"}],
        "$initial_current_url": "/x",
        "app": "la-carte",
    }
    assert result["pageview"]["$set"] == {"$referrer": "https://other.example"}
    assert result["pageview"]["$set_once"] == {"$initial_current_url": "https://site.example/"}
    assert result["click"]["properties"] == {"$el_text": "Add", "app": "la-carte"}
