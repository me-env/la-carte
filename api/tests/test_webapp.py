"""Spec 034 A11: `/app` serves the built web app from `LA_CARTE_WEB_DIR` (a temporary dist folder
here: the API's tests never need Node)."""

import pytest
from fastapi.testclient import TestClient

from la_carte_api.app import create_app
from la_carte_api.config import Settings
from la_carte_api.webapp import HEADERS

INDEX = b"<!doctype html><title>la carte</title>"
ASSET = b"console.log('chunk')"
CSP = (
    "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' https:; "
    "connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
)


@pytest.fixture
def dist(tmp_path):
    folder = tmp_path / "dist"
    (folder / "assets").mkdir(parents=True)
    (folder / "index.html").write_bytes(INDEX)
    (folder / "theme.js").write_bytes(b"/* theme */")
    (folder / ".hidden").write_bytes(b"secret")
    (folder / "assets" / "index-AbC123.js").write_bytes(ASSET)
    (tmp_path / "pyproject.toml").write_bytes(b"[project]")  # next to the dist folder
    (tmp_path / "outside.js").write_bytes(b"outside")
    (folder / "linked.js").symlink_to(tmp_path / "outside.js")
    return folder


def _client(web_dir) -> TestClient:
    settings = Settings(database_url="sqlite://", web_dir=str(web_dir), _env_file=None)
    return TestClient(create_app(settings))


def _has_security_headers(response) -> bool:
    return all(response.headers.get(name) == value for name, value in HEADERS.items())


def test_the_security_headers_are_decision_6s():
    assert HEADERS == {
        "Content-Security-Policy": CSP,
        "X-Content-Type-Options": "nosniff",
        "Referrer-Policy": "no-referrer",
        "Permissions-Policy": "camera=(), microphone=(), geolocation=(), payment=(), usb=()",
        "Cross-Origin-Opener-Policy": "same-origin",
    }


def test_app_redirects_to_its_folder(dist):
    with _client(dist) as client:
        response = client.get("/app", follow_redirects=False)
        assert (response.status_code, response.headers["location"]) == (308, "/app/")
        assert _has_security_headers(response)


SPA_PATHS = ["/app/", "/app/callback", "/app/cards/12", "/app/index.html", "/app/settings/tokens",
             "/app/.hidden", "/app/assets"]  # fmt: skip
NOT_ASSETS = ["/app/assets/missing.js", "/app/assets/", "/app/assets/sub/x.js",
              "/app/assets/%2e%2e/index.html", "/app/assets/.hidden"]  # fmt: skip
OUTSIDE = ["/app/%2e%2e/pyproject.toml", "/app/..%2Fpyproject.toml",
           "/app/cards/%2e%2e/%2e%2e/outside.js", "/app/%2e%2e"]  # fmt: skip


@pytest.mark.parametrize("path", SPA_PATHS)
def test_every_other_path_is_the_spa(dist, path):
    with _client(dist) as client:
        response = client.get(path)
        assert response.status_code == 200
        assert response.content == INDEX
        assert response.headers["content-type"].startswith("text/html")
        assert response.headers["cache-control"] == "no-cache"
        assert _has_security_headers(response)


def test_hashed_assets_are_cached_forever(dist):
    with _client(dist) as client:
        response = client.get("/app/assets/index-AbC123.js")
        assert (response.status_code, response.content) == (200, ASSET)
        assert response.headers["content-type"].startswith("text/javascript")
        assert response.headers["cache-control"] == "public, max-age=31536000, immutable"
        assert _has_security_headers(response)


@pytest.mark.parametrize("path", NOT_ASSETS)
def test_a_missing_asset_is_a_404_never_the_spa(dist, path):
    with _client(dist) as client:
        response = client.get(path)
        assert response.status_code == 404
        assert response.content != INDEX
        assert _has_security_headers(response)


def test_top_level_files_are_revalidated(dist):
    with _client(dist) as client:
        response = client.get("/app/theme.js")
        assert (response.status_code, response.content) == (200, b"/* theme */")
        assert response.headers["cache-control"] == "no-cache"
        assert _has_security_headers(response)


@pytest.mark.parametrize("path", OUTSIDE)
def test_no_path_leaves_the_folder(dist, path):
    with _client(dist) as client:
        response = client.get(path)
        assert response.status_code == 404
        assert b"[project]" not in response.content and b"outside" not in response.content
        assert _has_security_headers(response)


def test_a_symlink_out_of_the_folder_is_not_followed(dist):
    with _client(dist) as client:
        response = client.get("/app/linked.js")
        assert response.content == INDEX  # not a file of the folder: the SPA


def test_no_build_answers_404(tmp_path):
    with _client(tmp_path / "missing") as client:
        for path in ("/app/", "/app/callback", "/app/assets/index-AbC123.js", "/app/theme.js"):
            response = client.get(path)
            assert response.status_code == 404
            assert response.text == "The web app isn't built."
            assert response.headers["content-type"].startswith("text/plain")
            assert _has_security_headers(response)


def test_a_build_made_after_the_start_is_served(tmp_path):
    with _client(tmp_path) as client:
        assert client.get("/app/").status_code == 404
        (tmp_path / "index.html").write_bytes(INDEX)
        assert client.get("/app/").content == INDEX


def test_the_default_folder_is_the_checkouts_web_build():
    settings = Settings(_env_file=None)
    assert settings.web_root.parts[-2:] == ("web", "dist")
    assert (settings.web_root.parent.parent / "api" / "pyproject.toml").is_file()
    assert Settings(web_dir="/app/web", _env_file=None).web_root.as_posix() == "/app/web"
