"""Settings validation: URLs /connect pastes into shell commands and links to (review of 033cd)."""

import pytest
from pydantic import ValidationError

from la_carte_api.config import Settings


@pytest.mark.parametrize(
    "url",
    [
        "https://carte.example.com",
        "https://carte.example.com/",
        "https://la-carte.example/base_path/v1",
        "http://127.0.0.1:8000",
        "http://localhost:8000",
        "http://[::1]:8000",
    ],
)
def test_public_url_accepts_plain_http_urls(url):
    assert Settings(public_url=url, _env_file=None).public_url == url


@pytest.mark.parametrize(
    "url",
    [
        "carte.example.com",  # no scheme
        "ftp://carte.example.com",
        "javascript:alert(1)",
        "https://carte.example.com/a b",
        "https://carte.example.com/'x'",
        'https://carte.example.com/"x"',
        "https://carte.example.com/;rm",
        "https://carte.example.com/$HOME",
        "https://carte.example.com/`id`",
        "https://carte.example.com/$(id)",
        "https://carte.example.com/?a=1&b=2",
        "https://carte.example.com/#x",
        "https://user@carte.example.com",
        "https://carte.example.com/a\nb",
        "https://carte.exämple.com",
    ],
)
def test_public_url_rejects_shell_unsafe_or_non_http_urls(url):
    with pytest.raises(ValidationError, match="LA_CARTE_PUBLIC_URL"):
        Settings(public_url=url, _env_file=None)


@pytest.mark.parametrize("field", ["public_url", "source_url"])
def test_empty_url_is_unset(field):  # Docker Compose passes an unset variable as ""
    assert getattr(Settings(**{field: ""}, _env_file=None), field) is None


def test_source_url_accepts_https():
    url = "https://github.com/example/la-carte/blob/main/api/src/la_carte_api/site/connect.html"
    assert Settings(source_url=url, _env_file=None).source_url == url


@pytest.mark.parametrize(
    "url",
    [
        "http://example.com/src",
        "javascript:alert(1)",
        "//example.com/src",
        "example.com/src",
        "https://example.com/a b",
        "https://example.com/'onmouseover",
        'https://example.com/"x',
        "https://example.com/<x>",
    ],
)
def test_source_url_is_https_only(url):
    with pytest.raises(ValidationError, match="LA_CARTE_SOURCE_URL"):
        Settings(source_url=url, _env_file=None)
