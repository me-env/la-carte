"""Specs 030h and 033c: landing, privacy, support and connect pages served by the API."""

import html
import re
from html.parser import HTMLParser

import pytest
from fastapi.testclient import TestClient

from la_carte_api.app import create_app
from la_carte_api.config import Settings
from la_carte_api.site import SITE, fill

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
        if path.name == "connect.html":  # 033c decision 6: the three connector pages
            for url in CONNECTOR_PAGES:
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


# Spec 033c: /connect

MCP_URL = "https://la-carte.example/mcp"
CONNECTOR_PAGES = [
    "https://claude.ai/customize/connectors",
    "https://chatgpt.com/plugins",
    "https://chat.mistral.ai/chat/",
]
CSP = (
    "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self'; connect-src 'none'; "
    "base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
)
APP_URLS = ["connect-url", "claude-url", "chatgpt-url", "vibe-url"]
VIBE_TOKEN_CONFIG = f"""[[mcp_servers]]
name = "la-carte"
transport = "streamable-http"
url = "{MCP_URL}"

[mcp_servers.auth]
type = "static"
api_key_env = "LA_CARTE_TOKEN"
api_key_header = "Authorization"
api_key_format = "Bearer {{token}}\""""
# 033b decisions 3-4, word for word, with the URL filled in.
EXPECTED = {
    "claude-code-command": f"claude mcp add --transport http --scope user la-carte {MCP_URL}"
    " && claude mcp login la-carte",
    "claude-code-config-path": ".mcp.json",
    "claude-code-config": f"""{{
  "mcpServers": {{
    "la-carte": {{ "type": "http", "url": "{MCP_URL}" }}
  }}
}}""",
    "claude-code-token-command": "claude mcp add-json --scope user la-carte "
    f"""'{{"type":"http","url":"{MCP_URL}","""
    """"headers":{"Authorization":"Bearer ${LA_CARTE_TOKEN}"}}'""",
    "claude-code-token-config": f"""{{
  "mcpServers": {{
    "la-carte": {{
      "type": "http",
      "url": "{MCP_URL}",
      "headers": {{ "Authorization": "Bearer ${{LA_CARTE_TOKEN}}" }}
    }}
  }}
}}""",
    "codex-command": f"codex mcp add la-carte --url {MCP_URL}",
    "codex-config-path": "~/.codex/config.toml",
    "codex-config": f'[mcp_servers.la-carte]\nurl = "{MCP_URL}"',
    "codex-token-command": f"codex mcp add la-carte --url {MCP_URL}"
    " --bearer-token-env-var LA_CARTE_TOKEN",
    "codex-token-config": f'[mcp_servers.la-carte]\nurl = "{MCP_URL}"\n'
    'bearer_token_env_var = "LA_CARTE_TOKEN"',
    "pi-command": f"pi mcp add la-carte --url {MCP_URL} && pi mcp login la-carte",
    "pi-config-path": "~/.pi/agent/mcp.json",
    "pi-config": f"""{{
  "mcpServers": {{
    "la-carte": {{ "url": "{MCP_URL}" }}
  }}
}}""",
    "pi-token-command": f"pi mcp add la-carte --url {MCP_URL}"
    " --bearer-token-env-var LA_CARTE_TOKEN",
    "pi-token-config": f"""{{
  "mcpServers": {{
    "la-carte": {{
      "url": "{MCP_URL}",
      "headers": {{ "Authorization": "Bearer ${{LA_CARTE_TOKEN}}" }}
    }}
  }}
}}""",
    "vibe-cli-command": f"vibe mcp add la-carte --url {MCP_URL}",
    "vibe-cli-config-path": "~/.vibe/config.toml",
    "vibe-cli-config": f"""[[mcp_servers]]
name = "la-carte"
transport = "streamable-http"
url = "{MCP_URL}"

[mcp_servers.auth]
type = "oauth\"""",
    "vibe-cli-token-command": f"cat >> ~/.vibe/config.toml <<'EOF'\n{VIBE_TOKEN_CONFIG}\nEOF",
    "vibe-cli-token-config": VIBE_TOKEN_CONFIG,
}


@pytest.fixture
def public():
    with make_client(public_url="https://la-carte.example", db_key="0" * 64) as client:
        yield client


def text_of(page: str, id_: str) -> str:
    """What the copy script copies: the element's content, tags stripped, entities unescaped."""
    found = re.findall(rf'<(\w+)[^>]*\bid="{id_}"[^>]*>(.*?)</\1>', page, re.DOTALL)
    assert len(found) == 1, id_
    return html.unescape(re.sub(r"<[^>]+>", "", found[0][1]))


def plain(fragment: str) -> str:
    return " ".join(html.unescape(re.sub(r"<[^>]+>", "", fragment)).split())


# AC 1


def test_connect_headers_and_copy_script(unset):
    page = unset.get("/connect")
    assert page.headers["content-security-policy"] == CSP
    assert page.headers["x-content-type-options"] == "nosniff"
    script = unset.get("/site/copy.js")
    assert script.status_code == 200
    assert script.headers["content-type"].startswith("text/javascript")
    assert "set-cookie" not in script.headers


@pytest.mark.parametrize("path", PAGES)
def test_other_pages_have_no_csp(unset, path):
    assert "content-security-policy" not in unset.get(path).headers


# AC 2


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


# AC 3


@pytest.mark.parametrize("id_", EXPECTED)
def test_commands_and_configs_match_033b(public, id_):
    assert text_of(public.get("/connect").text, id_) == EXPECTED[id_]


# AC 4


def test_connect_shows_no_token(public):
    page = html.unescape(re.sub(r"<[^>]+>", "", public.get("/connect").text))
    assert "lc_pat_" not in page
    bearers = [page[match.end() :] for match in re.finditer("Bearer ", page)]
    assert bearers
    for rest in bearers:
        assert rest.startswith(("${LA_CARTE_TOKEN}", "{token}")), rest[:40]
    for id_ in EXPECTED:
        if "-token-" in id_:
            assert "LA_CARTE_TOKEN" in EXPECTED[id_], id_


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
    """The text the copy script copies is the expected command, and nothing inside a copy target is
    hidden (no pastejacking): its only elements are the bare `<span class="tok">` token wraps, which
    site.css never hides."""
    expected = {**dict.fromkeys(APP_URLS, MCP_URL), **EXPECTED}
    parser = CopyTargets(list(expected))
    parser.feed(public.get("/connect").text)
    assert parser.text == expected
    for id_, inner in parser.inner.items():
        assert inner, id_  # token-wrapped
        assert {(tag, tuple(attrs.items())) for tag, attrs in inner} == {
            ("span", (("class", "tok"),))
        }
    css = (SITE / "site.css").read_text()
    for rule in re.findall(r"([^{}]*\.tok\b[^{}]*)\{([^}]*)\}", css):
        assert not re.search(
            r"display:\s*none|visibility|opacity|font-size:\s*0|clip|content:", rule[1]
        ), rule
        assert "::" not in rule[0] and ":before" not in rule[0] and ":after" not in rule[0], rule


def test_code_blocks_wrap_only_at_spaces(public):
    page = public.get("/connect").text
    block = re.search(r'<code id="claude-code-command">(.*?)</code>', page)[1]
    assert block.startswith('<span class="tok">claude</span> <span class="tok">mcp</span>')
    assert (
        '<span class="tok">la-carte</span>' in block
        and '<span class="tok">--transport</span>' in block
    )


# AC 5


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
    assert sorted(targets) == sorted([*APP_URLS, *EXPECTED])


# AC 6


def test_connect_loads_nothing_external(unset):
    page = unset.get("/connect").text
    assert re.findall(r"<script\b[^>]*>.*?</script>", page, re.DOTALL) == [
        '<script src="/site/copy.js" defer></script>'
    ]
    assert not re.search(r"\son\w+=", page)
    for src in re.findall(r'\b(?:src|srcset|poster)="([^"]*)"', page):
        assert src.startswith("/") and not src.startswith("//"), src
    external = []
    for tag in re.findall(r"<a\b[^>]*>", page):
        href = re.search(r'href="([^"]*)"', tag)[1]
        if href.startswith("#") or (href.startswith("/") and not href.startswith("//")):
            continue
        assert href in CONNECTOR_PAGES, href
        assert 'target="_blank"' in tag and 'rel="noopener noreferrer"' in tag, tag
        external.append(href)
    assert sorted(external) == sorted(CONNECTOR_PAGES)


# AC 7


def test_copy_script_rules():
    script = (SITE / "copy.js").read_text()
    assert len(script.encode()) <= 1536
    banned = ["fetch", "XMLHttpRequest", "import", "eval", "Function(", "localStorage"]
    banned += ["sessionStorage", "cookie", "http"]
    for word in banned:
        assert word not in script, word


# AC 8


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


def test_connect_has_no_network_and_no_forms(unset):
    """033c follow-up: nothing from the user's computer may reach the server from /connect."""
    response = unset.get("/connect")
    directives = [d.strip() for d in response.headers["content-security-policy"].split(";")]
    assert "connect-src 'none'" in directives
    assert "form-action 'none'" in directives
    page = response.text.lower()
    for tag in ["<form", "<input", "<textarea", 'type="file"']:
        assert tag not in page, tag
    script = (SITE / "copy.js").read_text()
    for word in [
        "fetch",
        "XMLHttpRequest",
        "sendBeacon",
        "WebSocket",
        "FileReader",
        "showOpenFilePicker",
    ]:
        assert word not in script, word
