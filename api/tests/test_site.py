"""Spec 030h: landing, privacy and support pages served by the API."""

import re

import pytest
from fastapi.testclient import TestClient

from la_carte_api.app import create_app
from la_carte_api.config import Settings
from la_carte_api.site import SITE, fill

PAGES = ["/", "/privacy", "/support"]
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


@pytest.mark.parametrize("path", PAGES)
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


@pytest.mark.parametrize("path", PAGES)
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
    return [p for p in SITE.rglob("*") if p.suffix in {".html", ".css", ".svg"}]


def test_committed_site_text_has_no_urls_or_emails():
    for path in text_files():
        # The SVG namespace is an XML identifier, not a link (Apple badge files keep it).
        text = path.read_text().replace('xmlns="http://www.w3.org/2000/svg"', "")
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
