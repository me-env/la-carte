import re
from ipaddress import ip_address
from pathlib import Path
from typing import Literal
from urllib.parse import urlsplit

from pydantic import SecretStr, field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

REPO = Path(__file__).resolve().parents[3]  # in a checkout: api/src/la_carte_api -> the repo


def is_local_host(host: str | None) -> bool:
    """This machine: `localhost` or a loopback IP (127.0.0.0/8, ::1). The one definition of
    "local" (tests, e2e, dev servers, OAuth loopback redirects); `None` (no host) is not local."""
    if host == "localhost":
        return True
    try:
        return bool(host) and ip_address(host).is_loopback
    except ValueError:  # a domain name
        return False


class Settings(BaseSettings):
    """Configuration, read from `LA_CARTE_*` environment variables (or `api/.env`)."""

    model_config = SettingsConfigDict(env_prefix="LA_CARTE_", env_file=".env")

    database_url: str = "sqlite:///./la-carte.db"
    # The email of the owner's account (spec 030a): owns the deck of a pre-030 database, and reads
    # every user's feedback over MCP. Required when the database has pre-030 data or `api_token`.
    owner_email: str | None = None
    # Legacy static token: imported as the owner's personal access token `legacy` on the start
    # that creates the accounts tables only, then ignored (spec 030a). Every request needs
    # `Authorization: Bearer <a token of a user>`.
    api_token: str | None = None
    # The API's public base URL (e.g. https://carte.example.com): the OAuth issuer and MCP
    # resource (`<public_url>/mcp`), and where MCP serverInfo lists the icon (/icon.png).
    public_url: str | None = None
    # The SQLCipher key of the whole database file (spec 032a): 64 hex characters. Required for a
    # database file on a production server (`public_url` set and not loopback); unset elsewhere =
    # plain SQLite. `db_key_new` rekeys the file at start (rotation). Never logged.
    db_key: SecretStr | None = None
    db_key_new: SecretStr | None = None
    # Web pages (spec 030h), all optional: the support address (support and privacy pages), who runs
    # the service (privacy page; unset -> "the developer of la carte"), the App Store link (landing;
    # unset -> the TestFlight join link; neither -> "Coming soon to the App Store").
    support_email: str | None = None
    operator_name: str | None = None
    app_store_url: str | None = None
    testflight_url: str | None = None
    # The public source code (spec 033d): /connect's privacy note links to it; unset -> no link.
    source_url: str | None = None
    host: str = "127.0.0.1"
    port: int = 8000
    # Sign-in (spec 030b). Google "Web application" client; neither set and not `fake`: the
    # server runs with personal access tokens only.
    google_client_id: str | None = None
    google_client_secret: str | None = None
    identity_provider: Literal["google", "fake"] = "google"  # `fake`: tests and e2e only
    fake_email: str = "e2e@example.com"  # who the fake provider signs in
    # `open`: any verified account gets a deck; `allowlist`: only `allowed_emails` + the owner.
    signup: Literal["open", "allowlist"] = "open"
    allowed_emails: str = ""  # comma-separated; read only in `allowlist` mode
    # Sign in with Apple (spec 030e): all four or none. The key is the `.p8` file, base64 on one
    # line (secret, never logged); the bundle id is the `aud` of the app's identity tokens.
    apple_team_id: str = ""
    apple_key_id: str = ""
    apple_private_key_b64: SecretStr | None = None
    apple_bundle_id: str = ""
    # Sign in with Apple for agents on the web consent page (spec 030g): the Services ID, grouped
    # with the app's App ID (same `sub`). Needs the four above; unset: Google only on the web.
    apple_services_id: str = ""
    # The built web app (spec 034), served at /app. Unset: `<repo>/web/dist` (a checkout); the
    # Docker image sets /app/web. No folder there: /app answers 404 "The web app isn't built."
    web_dir: str = ""
    # PostHog (spec 036): the project key (`phc_…`, not secret but env only) switches on usage
    # events, server log export and the site's and web app's browser events (specs 036, 043).
    # Unset or empty: none of it runs.
    posthog_key: str | None = None
    posthog_host: str = "https://eu.i.posthog.com"
    # Anki import (spec 053): the largest upload, in MB (the unpacked collection may be 2.5x it,
    # AnkiWeb's own ratio).
    import_max_mb: int = 100

    @property
    def web_root(self) -> Path:
        return Path(self.web_dir.strip()) if self.web_dir.strip() else REPO / "web" / "dist"

    @field_validator("public_url")
    @classmethod
    def _shell_safe_url(cls, url: str | None) -> str | None:
        """http(s), host, optional port and path, no query: /connect pastes it unquoted into shell
        commands, so no quotes, whitespace, `;`, `$`, `&` or backticks. Empty (Compose) = unset."""
        url = (url or "").strip() or None
        if url and not PUBLIC_URL.fullmatch(url):
            raise ValueError(
                "LA_CARTE_PUBLIC_URL: http(s)://host[:port][/path], e.g. https://carte.example.com"
            )
        return url

    @field_validator("source_url")
    @classmethod
    def _https_url(cls, url: str | None) -> str | None:
        """https only, RFC 3986 characters only (/connect links to it). Empty (Compose) = unset."""
        url = (url or "").strip() or None
        if url and not SOURCE_URL.fullmatch(url):
            raise ValueError("LA_CARTE_SOURCE_URL: an https:// URL")
        return url

    @field_validator("testflight_url")
    @classmethod
    def _testflight_or_none(cls, url: str | None) -> str | None:
        """A public TestFlight join link (https://testflight.apple.com/join/<code>); anything else
        is treated as unset (the landing then says "Coming soon")."""
        url = (url or "").strip()
        return url if TESTFLIGHT_URL.fullmatch(url) else None

    @field_validator("posthog_key")
    @classmethod
    def _key_or_none(cls, key: str | None) -> str | None:
        return (key or "").strip() or None

    @field_validator("posthog_host")
    @classmethod
    def _host_origin(cls, host: str) -> str:
        """An http(s) origin, without a trailing slash. Empty (Compose) = the EU default."""
        host = host.strip().rstrip("/") or "https://eu.i.posthog.com"
        if not PUBLIC_URL.fullmatch(host):
            raise ValueError("LA_CARTE_POSTHOG_HOST: http(s)://host, e.g. https://eu.i.posthog.com")
        return host

    @field_validator("owner_email")
    @classmethod
    def _casefolded(cls, email: str | None) -> str | None:
        return (email or "").strip().casefold() or None

    @property
    def allowed(self) -> set[str]:
        """Who may create an account in `allowlist` mode: the listed emails and the owner."""
        listed = {email.strip().casefold() for email in self.allowed_emails.split(",")}
        return {email for email in listed | {self.owner_email} if email}

    @property
    def is_loopback(self) -> bool:
        """The server is reached on this machine only (tests, e2e, local dev)."""
        return is_local_host(urlsplit(self.base_url).hostname)

    @property
    def base_url(self) -> str:
        """`public_url`, else this server's local address."""
        return (self.public_url or f"http://{self.host}:{self.port}").rstrip("/")

    @property
    def is_production(self) -> bool:
        """`public_url` is set and not local (`is_loopback`)."""
        return bool(self.public_url) and not self.is_loopback

    def database_keys(self) -> tuple[str | None, str | None]:
        """(`db_key`, `db_key_new`), checked (spec 032a): each unset or 64 hex characters, and
        `db_key` set for a database file in production. Raises `RuntimeError` otherwise (the
        message never holds a key)."""
        key, new_key = (_secret(value) for value in (self.db_key, self.db_key_new))
        file_database = self.database_url != "sqlite://"
        if any(value and not HEX_KEY.fullmatch(value) for value in (key, new_key)) or (
            file_database and self.is_production and not key
        ):
            raise RuntimeError(DB_KEY_HELP)
        if new_key and not key:
            raise RuntimeError("LA_CARTE_DB_KEY_NEW is set: set LA_CARTE_DB_KEY to the current key")
        return key, new_key


# RFC 3986 subsets. The public URL: unreserved characters, `%` and `/` in the path; an IPv6 host
# in brackets. The source URL: any RFC 3986 character but `'` (it goes in an href).
PUBLIC_URL = re.compile(
    r"https?://(?:[A-Za-z0-9.-]+|\[[0-9A-Fa-f:.]+\])(?::[0-9]{1,5})?(?:/[A-Za-z0-9._~%/-]*)?"
)
SOURCE_URL = re.compile(r"https://[A-Za-z0-9._~%:/?#\[\]@!$&()*+,;=-]+")
TESTFLIGHT_URL = re.compile(r"https://testflight\.apple\.com/join/[A-Za-z0-9]+")
HEX_KEY = re.compile(r"[0-9a-fA-F]{64}")
DB_KEY_HELP = "Set LA_CARTE_DB_KEY: 64 hex characters, e.g. openssl rand -hex 32"


def _secret(value: SecretStr | None) -> str | None:
    """The value, `None` when unset or empty (Docker Compose passes unset variables as "")."""
    return (value.get_secret_value().strip() if value else "") or None
