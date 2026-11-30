"""Specs 030h, 033c and 033d: landing, privacy, support and connect pages served by the API."""

import html
import re
from html.parser import HTMLParser

import pytest
from fastapi.testclient import TestClient

from la_carte_api.app import create_app
from la_carte_api.config import Settings
from la_carte_api.site import SITE, cursor_link, fill, page_values, vscode_link

PAGES = ["/", "/privacy", "/support"]  # no script
ALL_PAGES = [*PAGES, "/connect"]
MEDIA = sorted(p.name for p in (SITE / "media").iterdir() if not p.name.startswith("."))
CONTENT_TYPES = {".webp": "image/webp", ".mp4": "video/mp4", ".svg": "image/svg+xml"}
SET = {
    "support_email": "help@example.com",
    "app_store_url": "https://apps.apple.com/app/id0",
    "operator_name": "Example",
}


def make_client(**settings: str) -> TestClient:
    return TestClient(create_app(Settings(database_url="sqlite://", _env_file=None, **settings)))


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


@pytest.mark.parametrize("path", PAGES)
def test_pages_load_nothing_external(configured, path):
    page = configured.get(path).text
    assert "<script" not in page.lower()
    for src in re.findall(r'\b(?:src|srcset|poster)="([^"]*)"', page):
        assert src.startswith("/") and not src.startswith("//"), src
    for href in re.findall(r'href="([^"]*)"', page):
        ok = href.startswith("/") and not href.startswith("//")
        assert ok or href.startswith("mailto:") or href == SET["app_store_url"], href


def test_css_loads_nothing_external():
    css = (SITE / "site.css").read_text()
    assert "@import" not in css
    for url in re.findall(r"url\(([^)]*)\)", css):
        assert url.strip("'\"").startswith("/"), url


# AC 3


def test_configured_values_are_shown(configured):
    landing = configured.get("/").text
    assert 'href="https://apps.apple.com/app/id0"' in landing
    assert "Coming soon to the App Store" not in landing
    privacy = configured.get("/privacy").text
    assert "run by Example." in privacy
    assert 'href="mailto:help@example.com"' in privacy
    assert 'deletion at\n    <a href="mailto:help@example.com">' in privacy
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
        # The SVG namespace is an XML identifier, not a link (Apple badge files keep it).
        text = path.read_text().replace('xmlns="http://www.w3.org/2000/svg"', "")
        if path.name == "connect.html":  # 033d decision 8: the allowed off-site links
            for url in FIXED_LINKS:
                text = text.replace(f'href="{url}"', "")
        assert not re.search(r"https?://", text), path
        assert not re.search(r"[\w.+-]+@[\w-]+\.[\w.-]+", text), path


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


# Spec 033c, amended by 033d: /connect. The texts below are 033d's "Source of truth" table, copied
# word for word with `<url>` as written there; `table()` fills it in.

MCP_URL = "https://la-carte.example/mcp"


def table(texts: dict[str, str]) -> dict[str, str]:
    return {id_: text.replace("<url>", MCP_URL) for id_, text in texts.items()}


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
# 033d decision 8: the only off-site links, in connect.html only (plus `{{source_url}}`).
FIXED_LINKS = [
    "https://claude.ai/customize/connectors",
    "https://chatgpt.com/plugins",
    "https://chat.mistral.ai/chat/",
    "claude://claude.ai/customize/connectors",
    "lechat://app/connections",
]
ALLOWED_LINKS = [*FIXED_LINKS, VSCODE_WEB_LINK, CURSOR_LINK]
LINKS = {
    "claude-app-link": "claude://claude.ai/customize/connectors",
    "claude-web-link": "https://claude.ai/customize/connectors",
    "chatgpt-web-link": "https://chatgpt.com/plugins",
    "vibe-app-link": "lechat://app/connections",
    "vibe-web-link": "https://chat.mistral.ai/chat/",
    "vscode-link": VSCODE_WEB_LINK,
    "cursor-link": CURSOR_LINK,
}
LINK_TEXTS = {
    "claude-app-link": "Open in the Claude app",
    "claude-web-link": "Open in the browser",
    "vibe-app-link": "Open in the Vibe app",
    "vibe-web-link": "Open in the browser",
    "vscode-link": "Add to VS Code",
    "cursor-link": "Add to Cursor",
}
CSP = (
    "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self'; connect-src 'none'; "
    "base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
)
APP_URLS = ["connect-url", "claude-url", "chatgpt-url", "vibe-url"]
VIBE_TOKEN_COMMAND = (
    "mkdir -p ~/.vibe && touch ~/.vibe/.env && chmod 600 ~/.vibe/.env && printf 'Paste your"
    " La Carte token: ' && read -rs t && printf 'LA_CARTE_TOKEN=%s\\n' \"$t\" >> ~/.vibe/.env"
    " && unset t && echo && vibe mcp add la-carte --url <url> --api-key-env LA_CARTE_TOKEN"
)
# Every copy target besides the URLs: the commands.
COMMANDS = table(
    {
        "claude-open": "open 'claude://claude.ai/customize/connectors'",
        "vibe-open": "open 'lechat://app/connections'",
        "claude-code-command": "claude mcp add --transport http --scope user la-carte <url> ;"
        " claude mcp login la-carte",
        "claude-code-token-command": "claude mcp add-json --scope user la-carte"
        """ '{"type":"http","url":"<url>","""
        """"headers":{"Authorization":"Bearer ${LA_CARTE_TOKEN}"}}'""",
        "codex-command": "codex mcp add la-carte --url <url>",
        "codex-token-command": "codex mcp add la-carte --url <url> --bearer-token-env-var"
        " LA_CARTE_TOKEN",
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
# Section id -> its note (none for Cursor), as the reader sees it.
NOTES = {
    "claude": "Add it once: it works in Claude on the web, desktop and iPhone, and in Claude Code."
    " The free plan allows one custom connector. On Team and Enterprise plans, an owner adds it.",
    "chatgpt": "ChatGPT adds MCP servers on the web only. On Business and Enterprise plans, an"
    " admin may need to allow it. On Plus and Pro, ChatGPT can't add cards: use Codex, below.",
    "vibe": "Add it once: it works in Vibe on the web, the Mac app and your phone. On a Team plan,"
    " an admin may need to add it.",
    "claude-code": "Already added the Claude connector and signed in to Claude Code with the same"
    " account? Skip this: Claude Code has it.",
    "codex": "Works in the Codex CLI, the Codex IDE extension and Codex in the ChatGPT desktop app."
    " Codex in the cloud doesn't use it.",
    "pi": "Needs a recent Pi with built-in MCP. Update Pi if pi mcp isn't found.",
    "vibe-cli": "Mistral's terminal agent; the Vibe Mac app's Code sessions share its settings. For"
    " Vibe chat, use Vibe under Apps.",
    "vscode": "Needs VS Code with GitHub Copilot's agent mode.",
}
OAUTH_STEPS = [
    "Copy the command and run it in a terminal on your computer.",
    "Sign in to La Carte in the browser that opens.",
]
# Section id -> its first list of steps (the page's wording: "click", step 1 "Copy the URL.").
STEPS = {
    "claude": [
        "Copy the URL.",
        "Open Connectors in the Claude app or in your browser, click + and choose Add custom"
        " connector.",
        "Name it La Carte, paste the URL and click Add.",
        "Click Connect and sign in to La Carte.",
    ],
    "vibe": [
        "Copy the URL.",
        "Open the Vibe app or Vibe in your browser, then Connectors in the sidebar.",
        "Click New connector, choose Custom MCP Connector, name it LaCarte and paste the URL.",
        "Click Connect, sign in to La Carte, then turn LaCarte on in a chat's tools.",
    ],
    "claude-code": OAUTH_STEPS,
    "codex": [*OAUTH_STEPS, "Using the IDE extension or the ChatGPT desktop app? Restart it."],
    "pi": OAUTH_STEPS,
    "vibe-cli": OAUTH_STEPS,
    "vscode": [
        "Click Add to VS Code, or run the command in Terminal.",
        "VS Code shows La Carte: click Install, then sign in to La Carte when it asks.",
    ],
    "cursor": [
        "Click Add to Cursor, or run the command in Terminal.",
        "Cursor shows La Carte: click Install, then Connect, and sign in to La Carte.",
    ],
}
VIBE_TOKEN_STEPS = [
    "Copy the token, then run the command on your computer.",
    "Paste the token when it asks and press Return. It isn't shown.",
    "Added la-carte before? Remove it first: vibe mcp remove la-carte.",
]
PRIVACY_NOTE = (
    "This page sends nothing back. It has no forms, no analytics and no cookies, and its browser"
    " policy blocks it from sending data anywhere. The commands run on your computer: every change"
    " they make to a config file is shown above, and they talk only to the AI agent and, when you"
    " sign in, to La Carte. No file from your computer is sent to La Carte."
)
SOURCE_SENTENCE = " This page is connect.html in the La Carte source code."


@pytest.fixture
def public():
    with make_client(public_url="https://la-carte.example", db_key="0" * 64) as client:
        yield client


def text_of(page: str, id_: str) -> str:
    """The element's `textContent`: its content, tags stripped, entities unescaped."""
    found = re.findall(rf'<(\w+)[^>]*\bid="{id_}"[^>]*>(.*?)</\1>', page, re.DOTALL)
    assert len(found) == 1, id_
    return html.unescape(re.sub(r"<[^>]+>", "", found[0][1]))


def plain(fragment: str) -> str:
    return " ".join(html.unescape(re.sub(r"<[^>]+>", "", fragment)).split())


def section(page: str, id_: str) -> str:
    return re.search(rf'<section id="{id_}">(.*?)</section>', page, re.DOTALL)[1]


def tag_with_id(page: str, id_: str) -> str:
    return re.search(rf'<\w+\b[^>]*\bid="{id_}"[^>]*>', page)[0]


def connect_page(**settings: str) -> str:
    with make_client(public_url="https://la-carte.example", db_key="0" * 64, **settings) as client:
        return client.get("/connect").text


# 033c AC 1, 033d AC 11


def test_connect_headers_and_copy_script(unset):
    page = unset.get("/connect")
    assert page.headers["content-security-policy"] == CSP
    assert page.headers["x-content-type-options"] == "nosniff"
    assert page.headers["referrer-policy"] == "no-referrer"
    assert page.headers["permissions-policy"] == (
        "camera=(), microphone=(), geolocation=(), clipboard-read=()"
    )
    assert "set-cookie" not in page.headers
    for directive in CSP.split(";"):
        for banned in ["unsafe-inline", "unsafe-eval", "*", "data:", "http"]:
            assert banned not in directive, directive
    script = unset.get("/site/copy.js")
    assert script.status_code == 200
    assert script.headers["content-type"].startswith("text/javascript")
    assert "set-cookie" not in script.headers


@pytest.mark.parametrize("path", PAGES)
def test_other_pages_have_no_csp(unset, path):
    assert "content-security-policy" not in unset.get(path).headers


# 033c AC 2


def test_connector_url_is_the_mcp_resource(public):
    page = public.get("/connect").text
    resource = public.get("/.well-known/oauth-protected-resource/mcp").json()["resource"]
    assert resource == MCP_URL
    for id_ in APP_URLS:
        assert text_of(page, id_) == MCP_URL, id_
    assert "{{" not in page and "<!-- if" not in page


def test_connector_url_unset_is_the_local_address(unset):
    page = unset.get("/connect").text
    base = unset.app.state.settings.base_url
    for id_ in APP_URLS:
        assert text_of(page, id_) == f"{base}/mcp", id_


# 033d AC 3, 5: the page equals the table


@pytest.mark.parametrize("id_", [*COMMANDS, *DIFFS, *DIFF_NOTES])
def test_texts_match_033d(public, id_):
    assert text_of(public.get("/connect").text, id_) == {**COMMANDS, **DIFFS, **DIFF_NOTES}[id_]


def test_links_match_033d(public):
    page = public.get("/connect").text
    for id_, href in LINKS.items():
        tag = tag_with_id(page, id_)
        assert html.unescape(re.search(r'href="([^"]*)"', tag)[1]) == href, id_
    for id_, text in LINK_TEXTS.items():
        assert text_of(page, id_) == text, id_


def test_link_builders_match_033d():
    assert vscode_link(MCP_URL) == VSCODE_LINK
    assert cursor_link(MCP_URL) == CURSOR_LINK
    values = page_values(Settings(public_url="https://la-carte.example", _env_file=None))
    assert values["vscode_web_link"] == VSCODE_WEB_LINK


def test_notes_and_steps_match_033d(public):
    page = public.get("/connect").text
    for id_, note in NOTES.items():
        found = re.findall(r'<p class="note">(.*?)</p>', section(page, id_), re.DOTALL)
        assert [plain(found[0])] == [note], id_
    assert '<p class="note">' not in section(page, "cursor")
    for id_, steps in STEPS.items():
        first = re.search(r"<ol>(.*?)</ol>", section(page, id_), re.DOTALL)[1]
        assert [plain(step) for step in re.findall(r"<li>(.*?)</li>", first, re.DOTALL)] == steps
    token = re.search(r"<details>.*?<ol>(.*?)</ol>", section(page, "vibe-cli"), re.DOTALL)[1]
    assert [plain(step) for step in re.findall(r"<li>(.*?)</li>", token, re.DOTALL)] == (
        VIBE_TOKEN_STEPS
    )
    for id_ in ["vscode", "cursor"]:  # editors: no token mode
        assert "<details>" not in section(page, id_)


def test_diffs_follow_their_commands(public):
    """Each command is followed by "What it changes", its diff, then the diff note (033d AC 10)."""
    page = public.get("/connect").text
    for diff in DIFFS:
        command = diff.replace("-diff", "-command")
        after = page[page.index(f'id="{command}"') :]
        label, block = after.index("What it changes"), after.index(f'id="{diff}"')
        assert label < block < after.index(f'id="{diff}-note"'), diff


def test_toc_lists_editors(public):
    toc = re.search(r'<nav class="toc".*?</nav>', public.get("/connect").text, re.DOTALL)[0]
    assert '<p>Editors: <a href="#vscode">VS Code</a> · <a href="#cursor">Cursor</a></p>' in toc


# 033c AC 4, 033d AC 4: no token anywhere


def test_connect_shows_no_token(public):
    page = html.unescape(re.sub(r"<[^>]+>", "", public.get("/connect").text))
    assert "lc_pat_" not in page
    bearers = [page[match.end() :] for match in re.finditer("Bearer ", page)]
    assert bearers
    for rest in bearers:
        assert rest.startswith("${LA_CARTE_TOKEN}"), rest[:40]
    for id_, text in {**COMMANDS, **DIFFS}.items():
        if "-token-" in id_:
            assert "LA_CARTE_TOKEN" in text, id_
    assert DIFFS["vibe-cli-token-diff"].endswith("+LA_CARTE_TOKEN=<your token>")


# 033d AC 6, 7


def test_copied_text_is_one_safe_line():
    for id_, text in COMMANDS.items():
        for banned in ["cat >>", "<<", "curl", "| sh", "\n", "\r"]:
            assert banned not in text, (id_, banned)


def test_config_disclosure_is_gone(public):
    page = public.get("/connect").text
    assert not re.search(r'id="[\w-]+-(?:config|config-path|token-config)"', page)
    assert "Config file" not in page and "&lt;&lt;" not in page


# 033d AC 13: pastejacking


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


def test_copy_targets_copy_exactly_their_visible_text(public):
    """The text the copy script copies is the table's, and nothing inside a copy target is hidden
    (no pastejacking): its only elements are the bare `<span class="tok">` token wraps, whose only
    CSS rule sets layout and wrapping, and no rule about code blocks hides or replaces text."""
    expected = {**dict.fromkeys(APP_URLS, MCP_URL), **COMMANDS}
    parser = CopyTargets(list(expected))
    parser.feed(public.get("/connect").text)
    assert parser.text == expected
    for id_, inner in parser.inner.items():
        assert inner, id_  # token-wrapped
        assert {(tag, tuple(attrs.items())) for tag, attrs in inner} == {
            ("span", (("class", "tok"),))
        }
        assert not parser.text[id_].endswith("\n"), id_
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


def test_diffs_are_not_copy_targets(public):
    page = public.get("/connect").text
    for id_ in DIFFS:
        assert f'data-copy="{id_}"' not in page
        assert f'<pre class="diff"><code id="{id_}">' in page  # no select-all


def test_diff_lines_wrap_with_their_gutter(public):
    """QA 033cd bug 1: each diff line is its own `.line` (hanging indent past the `+`), its
    newline inside, so the diff's text is unchanged."""
    page = public.get("/connect").text
    for id_, diff in DIFFS.items():
        block = re.search(rf'id="{id_}">(.*?)</code>', page, re.S)[1]
        lines = re.findall(r'<span class="line">(.*?)</span>(?=<span class="line">|$)', block, re.S)
        assert [html.unescape(re.sub(r"<[^>]+>", "", line)) for line in lines] == (
            diff.splitlines(keepends=True)
        ), id_
    block = re.search(r'id="claude-code-diff">(.*?)</code>', page, re.S)[1]
    assert '<span class="tok">"https://la-carte.example/mcp"</span>' in block
    css = (SITE / "site.css").read_text()
    hanging = r"pre\.diff \.line \{ display: block; padding-left: 2ch; text-indent: -2ch;"
    assert re.search(hanging, css)


def test_code_blocks_wrap_only_at_spaces(public):
    page = public.get("/connect").text
    block = re.search(r'<code id="claude-code-command">(.*?)</code>', page)[1]
    assert block.startswith('<span class="tok">claude</span> <span class="tok">mcp</span>')
    assert (
        '<span class="tok">la-carte</span>' in block
        and '<span class="tok">--transport</span>' in block
    )


# 033c AC 5


def test_copy_buttons(unset):
    page = unset.get("/connect").text
    buttons = re.findall(r"<button\b([^>]*)>(.*?)</button>", page, re.DOTALL)
    targets = []
    for attributes, label in buttons:
        assert 'type="button"' in attributes and re.search(r"\bhidden\b", attributes), attributes
        assert label == "Copy"
        target = re.search(r'data-copy="([^"]+)"', attributes)[1]
        assert f'id="{target}"' in page, target
        targets.append(target)
    assert sorted(targets) == sorted([*APP_URLS, *COMMANDS])


# 033d AC 10, 12: links, scripts, no input


def test_connect_loads_nothing_external(public):
    page = public.get("/connect").text
    assert re.findall(r"<script\b[^>]*>.*?</script>", page, re.DOTALL) == [
        '<script src="/site/copy.js" defer></script>'
    ]
    assert not re.search(r"\son\w+=", page)
    for src in re.findall(r'\b(?:src|srcset|poster)="([^"]*)"', page):
        assert src.startswith("/") and not src.startswith("//"), src
    for tag in re.findall(r"<link\b[^>]*>", page):
        assert not re.search(r"\brel=\"[^\"]*(?:preload|prefetch|preconnect)", tag), tag
        href = re.search(r'href="([^"]*)"', tag)[1]
        assert href.startswith("/") and not href.startswith("//"), href
    external = []
    for tag in re.findall(r"<a\b[^>]*>", page):
        href = html.unescape(re.search(r'href="([^"]*)"', tag)[1])
        if href.startswith("#") or (href.startswith("/") and not href.startswith("//")):
            continue
        assert href in ALLOWED_LINKS, href
        if href.startswith("https://"):
            assert 'target="_blank"' in tag and 'rel="noopener noreferrer"' in tag, tag
        else:
            assert 'rel="noreferrer"' in tag and "target=" not in tag, tag
        external.append(href)
    assert sorted(set(external)) == sorted(ALLOWED_LINKS)


def test_connect_has_no_input(public):
    page = public.get("/connect").text.lower()
    for banned in [
        "<form",
        "<input",
        "<textarea",
        "<select",
        "contenteditable",
        "<iframe",
        "<object",
        "<embed",
        " ping=",
        'type="file"',
        "dropzone",
        "draggable",
    ]:
        assert banned not in page, banned


# 033d AC 14


def test_copy_script_rules():
    script = (SITE / "copy.js").read_text()
    assert len(script.encode()) <= 1536
    banned = ["fetch", "XMLHttpRequest", "import", "eval", "Function(", "localStorage"]
    banned += ["sessionStorage", "indexedDB", "cookie", "http", "sendBeacon", "WebSocket"]
    banned += ["EventSource", "postMessage", "Worker", "open(", "location", "innerHTML"]
    banned += ["outerHTML", "insertAdjacentHTML", "document.write", "src", "href", "readText"]
    banned += [".read(", "FileReader", "showOpenFilePicker"]
    for word in banned:
        assert word not in script, word


# 033d AC 15


@pytest.mark.parametrize("path", ALL_PAGES)
def test_links_to_connect_have_no_query(unset, path):
    for href in re.findall(r'href="(/connect[^"]*)"', unset.get(path).text):
        assert "?" not in href, href


# 033d AC 16


def test_privacy_note_without_source_url(public):
    page = public.get("/connect").text
    assert text_of(page, "privacy-note") == PRIVACY_NOTE
    assert "source code" not in page and "{{" not in page and "<!-- if" not in page
    footer = page.index('<footer class="site-footer">')
    assert page.index('id="cursor"') < page.index('id="privacy-note"') < footer


def test_privacy_note_with_source_url():
    page = connect_page(source_url="https://example.com/src")
    assert text_of(page, "privacy-note") == PRIVACY_NOTE + SOURCE_SENTENCE
    note = re.search(r'id="privacy-note">(.*?)</p>', page, re.DOTALL)[1]
    assert re.findall(r"<a\b[^>]*>", note) == [
        '<a href="https://example.com/src" target="_blank" rel="noopener noreferrer">'
    ]


# 033d AC 22: nothing is ever sent back


@pytest.mark.parametrize("method", ["post", "put", "patch", "delete"])
def test_connect_takes_only_get(unset, method):
    assert getattr(unset, method)("/connect").status_code in {404, 405}


# 033c AC 8


@pytest.mark.parametrize("path", ALL_PAGES)
def test_footer_links(unset, path):
    page = unset.get(path).text
    footer = re.search(r"<footer\b.*?</footer>", page, re.DOTALL)[0]
    links = re.findall(r'<a href="([^"]*)"([^>]*)>', footer)
    assert [href for href, _ in links] == ["/connect", "/privacy", "/support"]
    for href, rest in links:
        assert ('aria-current="page"' in rest) == (href == path), href


def test_landing_and_support_link_connect(unset):
    landing = unset.get("/").text
    item = re.search(r"<li><strong>Your AI agent can add cards\.</strong>.*?</li>", landing)[0]
    assert item.endswith(' <a href="/connect">How to connect</a></li>')
    support = unset.get("/support").text
    paragraph = re.search(r"<p>Follow the steps.*?</p>", support, re.DOTALL)[0]
    assert '<a href="/connect">Connect page</a>' in paragraph
    assert plain(paragraph) == (
        "Follow the steps on the Connect page: it has the address to paste and the command for"
        " each agent."
    )
