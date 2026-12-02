from contextlib import asynccontextmanager
from uuid import UUID

import pytest
from fastapi.testclient import TestClient
from mcp import Client
from mcp.server.auth.middleware.auth_context import auth_context_var
from mcp.server.auth.middleware.bearer_auth import AuthenticatedUser
from mcp.server.auth.provider import AccessToken
from sqlalchemy.engine import Engine
from sqlmodel import Session

from la_carte_api import analytics, auth
from la_carte_api.app import create_app
from la_carte_api.config import Settings
from la_carte_api.db import make_engine
from la_carte_api.mcp_server import build_mcp
from la_carte_api.models import TokenKind, TokenScope, User

# The user every single-user test acts as (spec 030a: every deck call is scoped to a user).
USER = UUID("00000000-0000-4000-8000-000000000001")
USER_EMAIL = "user@example.com"


def tiny_network() -> dict:
    """A small network as an agent would send it (spec 039): line 1 is one chain A-F; line 2
    forks after C (G-C-H and G-C-I). C is the interchange. Stations about 1 km apart."""
    names = "ABCDEFGHI"
    return {
        "city": "Testville",
        "source": "https://example.org/gtfs.zip",
        "licence": "ODbL 1.0",
        "attribution": "Testville Transit",
        "lines": [
            {"line": "1", "color": "#FFCD00", "paths": [list("ABCDEF")]},
            {"line": "2", "color": "#003CA6", "text_color": "#FFFFFF",
             "paths": [list("GCH"), list("GCI")]},
        ],
        "stations": [
            {"name": n, "lat": 48.80 + 0.009 * i, "lon": 2.30 + (0.01 if n in "GHI" else 0)}
            for i, n in enumerate(names)
        ],
    }  # fmt: skip


def add_user(engine: Engine, email: str, user_id: UUID | None = None) -> UUID:
    with Session(engine) as session:
        user = User(email=email) if user_id is None else User(id=user_id, email=email)
        session.add(user)
        session.commit()
        return user.id


def token_for(engine: Engine, user_id: UUID, scope: TokenScope = TokenScope.deck) -> str:
    """A fresh personal access token of the user."""
    with Session(engine) as session:
        return auth.mint(session, user_id, TokenKind.pat, scope, name="test")


def app_token_for(engine: Engine, user_id: UUID) -> str:
    """A fresh access token of the signed-in app (`la-carte-ios`), as `DELETE /me` needs."""
    with Session(engine) as session:
        return auth.mint(
            session, user_id, TokenKind.access, TokenScope.deck, client_id="la-carte-ios"
        )


def bearer(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}


@asynccontextmanager
async def mcp_client(engine: Engine, user_id: UUID = USER, settings: Settings | None = None):
    """An in-process MCP client whose calls run as `user_id`, as if it sent that user's token
    (the HTTP bearer check itself is covered in test_accounts)."""
    token = AccessToken(token="test", client_id="test", scopes=["deck"], subject=str(user_id))
    reset = auth_context_var.set(AuthenticatedUser(token))
    try:
        async with Client(build_mcp(engine, settings)) as client:
            yield client
    finally:
        auth_context_var.reset(reset)


class RecordingClient:
    """A fake PostHog client (spec 036): records what would be sent, sends nothing."""

    def __init__(self) -> None:
        self.events: list[dict] = []

    def capture(self, event: str, **kwargs) -> None:
        self.events.append({"event": event, **kwargs})

    def shutdown(self) -> None:
        pass

    def named(self, name: str) -> list[dict]:
        return [event for event in self.events if event["event"] == name]


@pytest.fixture(autouse=True)
def no_posthog(monkeypatch):
    """No test ever reaches PostHog: with a key, the app gets a recording client and an in-memory
    log exporter instead of the real ones."""
    from opentelemetry.sdk._logs.export import InMemoryLogRecordExporter

    monkeypatch.setattr(analytics, "make_client", lambda settings: RecordingClient())
    monkeypatch.setattr(
        analytics, "make_log_exporter", lambda settings: InMemoryLogRecordExporter()
    )


@pytest.fixture
def engine():
    engine = make_engine("sqlite://")
    add_user(engine, USER_EMAIL, USER)
    return engine


@pytest.fixture
def session(engine):
    with Session(engine) as session:
        yield session


@pytest.fixture
def client():
    """REST as `USER`, with a deck-scoped token."""
    with TestClient(create_app(Settings(database_url="sqlite://", _env_file=None))) as client:
        engine = client.app.state.engine
        add_user(engine, USER_EMAIL, USER)
        client.headers.update(bearer(token_for(engine, USER)))
        yield client
