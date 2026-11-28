"""The public web pages (spec 030h): landing, privacy policy, support, filled once at startup."""

import html
import re
from pathlib import Path

from starlette.staticfiles import StaticFiles
from starlette.types import Scope

from la_carte_api.config import Settings

SITE = Path(__file__).parent / "site"
# The privacy policy's "Last updated": change it whenever the policy text changes.
PRIVACY_UPDATED = "28 November 2026"
DEFAULT_OPERATOR = "the developer of la carte"
PAGES = {"/": "index.html", "/privacy": "privacy.html", "/support": "support.html"}

# `<!-- if name -->kept when name is set<!-- else -->kept when unset<!-- end -->` (else optional).
BLOCK = re.compile(r"<!-- if (\w+) -->(.*?)(?:<!-- else -->(.*?))?<!-- end -->", re.DOTALL)
PLACEHOLDER = re.compile(r"\{\{(\w+)\}\}")


def page_values(settings: Settings) -> dict[str, str]:
    """Placeholder values from config; an unset (or empty) value is ''."""
    return {
        "support_email": settings.support_email or "",
        "app_store_url": settings.app_store_url or "",
        "operator": settings.operator_name or DEFAULT_OPERATOR,
        "updated": PRIVACY_UPDATED,
    }


def fill(template: str, values: dict[str, str]) -> str:
    """Resolves the if/else blocks, then replaces `{{name}}` with its HTML-escaped value."""

    def block(match: re.Match[str]) -> str:
        name, then, otherwise = match.groups()
        return then if values[name] else otherwise or ""

    resolved = BLOCK.sub(block, template)
    return PLACEHOLDER.sub(lambda match: html.escape(values[match[1]]), resolved)


def render_pages(settings: Settings) -> dict[str, str]:
    """Route path -> filled HTML for every page."""
    values = page_values(settings)
    return {path: fill((SITE / name).read_text(), values) for path, name in PAGES.items()}


class MediaFiles(StaticFiles):
    """`site/media/*`, cacheable for a day."""

    def file_response(self, full_path, stat_result, scope: Scope, status_code: int = 200):
        response = super().file_response(full_path, stat_result, scope, status_code)
        response.headers["Cache-Control"] = "public, max-age=86400"
        return response
