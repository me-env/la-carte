"""Spec 034 phase 0: the web app's built-in client `la-carte-web` and its cookie session
(`/oauth/session*`), AC numbers A1-A10 and A14 in comments. The fake identity provider, or an
injected `httpx` transport for Apple: no test calls Google or Apple."""

import logging
from uuid import uuid4

import pytest
from conftest import add_user, bearer, token_for
from sqlmodel import Session, select
from test_apple import _apple_app
from test_apple_web import SERVICES, _apple_posts, _web_app
from test_oauth import AGENT_REDIRECT, PUBLIC, _app, _authorize, _later, _query, _register
from test_oauth import _sign_in as _browser_sign_in

from la_carte_api import auth
from la_carte_api.models import ApiToken, AuthRequest, TokenKind, TokenScope

WEB = "la-carte-web"
CALLBACK = f"{PUBLIC}/app/callback"
ORIGIN = {"Origin": PUBLIC}
FOREIGN_ORIGINS = [{}, {"Origin": "https://evil.example"}, {"Origin": "null"},
                   {"Origin": "http://localhost:8000"}, {"Origin": f"{PUBLIC}/"}]  # fmt: skip


def _code(client, email: str = "a@example.com") -> tuple[str, str]:
    """A `la-carte-web` sign-in through the fake provider → (code, PKCE verifier)."""
    callback, verifier = _browser_sign_in(client, WEB, CALLBACK, email)
    assert callback.headers["location"].startswith(f"{CALLBACK}?"), callback.text
    return _query(callback.headers["location"])["code"], verifier


def _exchange(client, code: str, verifier: str, headers: dict | None = None):
    body = {"code": code, "code_verifier": verifier}
    return client.post("/oauth/session", json=body, headers=ORIGIN if headers is None else headers)


def _signed_in(client, email: str = "a@example.com") -> str:
    """Signs the web app in; the cookie stays in the client's jar → the access token."""
    response = _exchange(client, *_code(client, email))
    assert response.status_code == 200, response.text
    return response.json()["access_token"]


def _refresh(client, headers: dict | None = None):
    return client.post("/oauth/session/refresh", headers=ORIGIN if headers is None else headers)


def _with_cookie(client, value: str) -> dict[str, str]:
    """Presents `value` as the `lc_web` cookie (and nothing from the jar)."""
    client.cookies.clear()
    return ORIGIN | {"Cookie": f"lc_web={value}"}


def _cookie_attributes(response) -> tuple[str, set[str]]:
    """`Set-Cookie: lc_web=…` → (value, its attributes as written)."""
    header = response.headers["set-cookie"]
    first, *attributes = (part.strip() for part in header.split(";"))
    name, _, value = first.partition("=")
    assert name == "lc_web", header
    return value, set(attributes)


def _cleared(response) -> bool:
    value, attributes = _cookie_attributes(response)
    return value in ("", '""') and "Max-Age=0" in attributes and "Path=/oauth/session" in attributes


def _token_count(client) -> int:
    with Session(client.app.state.engine) as session:
        return len(session.exec(select(ApiToken)).all())


# --- A1-A3: the client and /authorize ---------------------------------------------------------


def test_the_web_app_skips_consent():  # A1
    with _app() as client:
        client.cookies.set("lc_auth", "a-stale-agent-request", path="/oauth")  # must not matter
        response, _ = _authorize(client, WEB, CALLBACK)
        assert response.status_code == 302
        assert response.headers["location"].startswith(f"{PUBLIC}/oauth/fake/authorize?")
        callback, _ = _browser_sign_in(client, WEB, CALLBACK)
        location = callback.headers["location"]
        assert location.startswith(f"{CALLBACK}?")
        back = _query(location)
        assert set(back) == {"code", "state", "iss"}
        assert (back["state"], back["iss"]) == ("client-state", PUBLIC)


@pytest.mark.parametrize(
    "redirect",
    [
        f"{PUBLIC}/app/other",
        f"{CALLBACK}/",
        f"{CALLBACK}?next=x",
        "http://127.0.0.1:9000/app/callback",  # another loopback port: exact for this client
        "http://localhost:8000/app/callback",
        "https://127.0.0.1:8000/app/callback",
        "https://evil.example/app/callback",
        "lacarte://oauth",
    ],
)
def test_the_web_app_has_one_exact_redirect(redirect):  # A2
    with _app() as client:
        response, _ = _authorize(client, WEB, redirect)
        assert response.status_code == 400, response.headers.get("location")
        assert "location" not in response.headers


def test_provider_apple_uses_apples_web_flow():  # A3
    client, apple = _web_app()
    with client:
        response, verifier = _authorize(client, WEB, CALLBACK, provider="apple")
        assert response.status_code == 302
        location = response.headers["location"]
        assert location.startswith("https://appleid.apple.com/auth/authorize?")
        query = _query(location)
        assert (query["client_id"], query["response_mode"]) == (SERVICES, "form_post")
        with Session(client.app.state.engine) as session:
            assert session.exec(select(AuthRequest)).one().provider == "apple"
        apple.nonce = query["nonce"]
        callback = _apple_posts(client, query["state"], cookie="")  # no lc_auth cookie at all
        assert callback.status_code == 302, callback.text
        back = _query(callback.headers["location"])
        assert callback.headers["location"].startswith(f"{CALLBACK}?")
        assert (back["state"], back["iss"]) == ("client-state", PUBLIC)
        session_ = _exchange(client, back["code"], verifier)
        assert session_.status_code == 200, session_.text
        me = client.get("/me", headers=bearer(session_.json()["access_token"])).json()
        assert me["provider"] == "apple"


def test_provider_apple_without_a_services_id_is_unavailable():  # A3
    for client in (_app(), _apple_app()[0]):
        with client:
            response, _ = _authorize(client, WEB, CALLBACK, provider="apple")
            assert response.status_code == 302
            location = response.headers["location"]
            assert location.startswith(f"{CALLBACK}?")
            back = _query(location)
            assert back["error"] == "temporarily_unavailable"
            assert (back["state"], back["iss"]) == ("client-state", PUBLIC)


def test_provider_is_ignored_for_other_clients():  # A3
    client, _ = _web_app()
    with client:
        response, _ = _authorize(client, _register(client), AGENT_REDIRECT, provider="apple")
        assert response.headers["location"].startswith(f"{PUBLIC}/oauth/consent?request=")
        response, _ = _authorize(client, "la-carte-ios", "lacarte://oauth", provider="apple")
        assert response.headers["location"].startswith(f"{PUBLIC}/oauth/fake/authorize?")


# --- A4: /token refuses the web app ------------------------------------------------------------


def test_token_refuses_the_web_app():  # A4
    with _app() as client:
        code, verifier = _code(client)
        before = _token_count(client)
        for form in (
            {"grant_type": "authorization_code", "code": code, "redirect_uri": CALLBACK,
             "code_verifier": verifier},
            {"grant_type": "refresh_token", "refresh_token": "lc_rt_anything"},
        ):  # fmt: skip
            response = client.post("/token", data=form | {"client_id": WEB})
            assert response.status_code == 400
            assert response.json()["error"] == "unauthorized_client"
            assert "access_token" not in response.json()
        assert _token_count(client) == before
        # Nor does another client get the web app's code.
        response = client.post("/token", data={
            "grant_type": "authorization_code", "code": code, "redirect_uri": "lacarte://oauth",
            "client_id": "la-carte-ios", "code_verifier": verifier,
        })  # fmt: skip
        assert response.json()["error"] == "invalid_grant"
        assert _token_count(client) == before


# --- A5: POST /oauth/session -------------------------------------------------------------------


def test_the_session_exchange_sets_the_cookie():  # A5
    with _app() as client:
        code, verifier = _code(client)
        response = _exchange(client, code, verifier)
        assert response.status_code == 200, response.text
        assert response.headers["cache-control"] == "no-store"
        body = response.json()
        assert set(body) == {"access_token", "token_type", "expires_in", "scope"}
        assert (body["token_type"], body["expires_in"], body["scope"]) == ("Bearer", 3600, "deck")
        assert body["access_token"].startswith("lc_at_")
        value, attributes = _cookie_attributes(response)
        assert value.startswith("lc_rt_") and value not in response.text
        assert attributes == {
            "HttpOnly", "Max-Age=7776000", "Path=/oauth/session", "SameSite=Strict"
        }  # loopback: no Secure  # fmt: skip
        assert client.get("/notes", headers=bearer(body["access_token"])).status_code == 200
        me = client.get("/me", headers=bearer(body["access_token"])).json()
        assert me["email"] == "a@example.com"


def test_the_cookie_is_secure_on_a_public_url():  # A5
    with _app(public_url="https://carte.example.com", identity_provider="google") as client:
        user = add_user(client.app.state.engine, "a@example.com")
        with Session(client.app.state.engine) as session:
            _, refresh = auth.mint_pair(session, user, WEB, uuid4())
        headers = _with_cookie(client, refresh) | {"Origin": "https://carte.example.com"}
        response = client.post("/oauth/session/refresh", headers=headers)
        assert response.status_code == 200, response.text
        _, attributes = _cookie_attributes(response)
        assert {"Secure", "HttpOnly", "SameSite=Strict", "Path=/oauth/session"} <= attributes


def test_bad_codes_get_no_cookie():  # A5
    with _app() as client:
        code, verifier = _code(client)
        wrong = _exchange(client, code, "x" * 64)
        assert (wrong.status_code, wrong.json()["error"]) == (400, "invalid_grant")
        reused = _exchange(client, code, verifier)  # the wrong try spent it
        assert (reused.status_code, reused.json()["error"]) == (400, "invalid_grant")

        code, verifier = _code(client)
        assert _exchange(client, code, verifier).status_code == 200
        client.cookies.clear()
        again = _exchange(client, code, verifier)
        assert (again.status_code, again.json()["error"]) == (400, "invalid_grant")

        code, verifier = _code(client)
        _later(client, 5.1)
        expired = _exchange(client, code, verifier)
        assert (expired.status_code, expired.json()["error"]) == (400, "invalid_grant")
        _later(client, 0)

        ios_callback, ios_verifier = _browser_sign_in(client, "la-carte-ios", "lacarte://oauth")
        ios_code = _query(ios_callback.headers["location"])["code"]
        other = _exchange(client, ios_code, ios_verifier)  # another client's code
        assert (other.status_code, other.json()["error"]) == (400, "invalid_grant")

        for body in ({}, {"code": "x"}, {"code_verifier": "x"}, {"code": 1, "code_verifier": 2}):
            bad = client.post("/oauth/session", json=body, headers=ORIGIN)
            assert (bad.status_code, bad.json()["error"]) == (400, "invalid_request")
        garbage = client.post("/oauth/session", content=b"not json", headers=ORIGIN)
        assert garbage.status_code == 400
        for response in (wrong, reused, again, expired, other, garbage):
            assert "set-cookie" not in response.headers
            assert response.headers["cache-control"] == "no-store"


def test_a_code_needs_its_own_requests_verifier():  # A9: login CSRF
    with _app() as client:
        code_r, _ = _code(client, "attacker@example.com")
        _, verifier_other = _code(client, "victim@example.com")
        response = _exchange(client, code_r, verifier_other)
        assert (response.status_code, response.json()["error"]) == (400, "invalid_grant")
        assert "set-cookie" not in response.headers


# --- A6-A7: refresh and sign out ---------------------------------------------------------------


def test_refresh_rotates_the_cookie():  # A6
    with _app() as client:
        first = _signed_in(client)
        old = client.cookies.get("lc_web")
        response = _refresh(client)
        assert response.status_code == 200, response.text
        assert response.headers["cache-control"] == "no-store"
        body = response.json()
        assert set(body) == {"access_token", "token_type", "expires_in", "scope"}
        assert body["access_token"] != first
        new, attributes = _cookie_attributes(response)
        assert new != old and new.startswith("lc_rt_")
        assert {"HttpOnly", "SameSite=Strict", "Path=/oauth/session", "Max-Age=7776000"} == (
            attributes
        )
        assert client.get("/me", headers=bearer(body["access_token"])).status_code == 200

        reused = _refresh(client, _with_cookie(client, old))  # the old one again: theft
        assert (reused.status_code, reused.json()["error"]) == (401, "invalid_grant")
        assert _cleared(reused)
        assert client.get("/me", headers=bearer(body["access_token"])).status_code == 401
        newest = _refresh(client, _with_cookie(client, new))  # the family is revoked
        assert newest.status_code == 401 and _cleared(newest)


def test_refresh_without_a_live_cookie_is_401():  # A6
    with _app() as client:
        client.cookies.clear()
        for headers in (ORIGIN, _with_cookie(client, "lc_rt_unknown"), _with_cookie(client, "")):
            response = _refresh(client, headers)
            assert (response.status_code, response.json()["error"]) == (401, "invalid_grant")
            assert _cleared(response)
            assert response.headers["cache-control"] == "no-store"
        # The app's refresh token in the web cookie: not this client's.
        user = add_user(client.app.state.engine, "a@example.com")
        with Session(client.app.state.engine) as session:
            _, ios_refresh = auth.mint_pair(session, user, "la-carte-ios", uuid4())
        assert _refresh(client, _with_cookie(client, ios_refresh)).status_code == 401


def test_an_idle_session_dies():  # A6 (90-day idle, as the app)
    with _app() as client:
        _signed_in(client)
        _later(client, 90 * 24 * 60 + 1)
        response = _refresh(client)
        assert response.status_code == 401 and _cleared(response)


def test_sign_out_revokes_the_family():  # A7
    with _app() as client:
        access = _signed_in(client)
        cookie = client.cookies.get("lc_web")
        response = client.delete("/oauth/session", headers=ORIGIN)
        assert response.status_code == 204
        assert response.headers["cache-control"] == "no-store"
        assert _cleared(response)
        assert client.get("/me", headers=bearer(access)).status_code == 401
        assert _refresh(client, _with_cookie(client, cookie)).status_code == 401
        client.cookies.clear()
        for value in (None, "lc_rt_unknown", cookie):
            headers = ORIGIN if value is None else _with_cookie(client, value)
            response = client.delete("/oauth/session", headers=headers)
            assert response.status_code == 204 and _cleared(response)


def test_sign_out_leaves_other_sessions():  # A7: one family per sign-in
    with _app() as client:
        laptop = _signed_in(client)
        client.cookies.clear()
        phone = _signed_in(client)
        assert client.delete("/oauth/session", headers=ORIGIN).status_code == 204
        assert client.get("/me", headers=bearer(phone)).status_code == 401
        assert client.get("/me", headers=bearer(laptop)).status_code == 200


# --- A8: Origin and CORS -----------------------------------------------------------------------


def test_every_session_route_needs_our_origin():  # A8
    with _app() as client:
        access = _signed_in(client)
        cookie = client.cookies.get("lc_web")
        code, verifier = _code(client)
        before = _token_count(client)
        for headers in FOREIGN_ORIGINS:
            sent = {**headers, "Cookie": f"lc_web={cookie}"}
            client.cookies.clear()
            responses = [
                client.post("/oauth/session", json={"code": code, "code_verifier": verifier},
                            headers=headers),
                client.post("/oauth/session/refresh", headers=sent),
                client.delete("/oauth/session", headers=sent),
            ]  # fmt: skip
            for response in responses:
                assert response.status_code == 403, (headers, response.request.url)
                assert "set-cookie" not in response.headers
                assert "access-control-allow-origin" not in response.headers
                assert response.headers["cache-control"] == "no-store"
        assert _token_count(client) == before  # nothing exchanged or rotated
        assert client.get("/me", headers=bearer(access)).status_code == 200  # nothing revoked
        assert _exchange(client, code, verifier).status_code == 200  # the code was not spent
        assert _refresh(client, _with_cookie(client, cookie)).status_code == 200


def test_session_routes_send_no_cors_headers():  # A8
    with _app() as client:
        preflight = {"Origin": "https://evil.example", "Access-Control-Request-Method": "POST"}
        for path in ("/oauth/session", "/oauth/session/refresh"):
            response = client.options(path, headers=preflight)
            assert response.status_code >= 400  # no preflight answer (it falls through: 404)
            assert not any(name.startswith("access-control-") for name in response.headers)
        response = _exchange(client, *_code(client))
        assert not any(name.startswith("access-control-") for name in response.headers)


# --- A10: first-party permissions --------------------------------------------------------------


def test_the_web_app_may_create_tokens_and_delete_the_account():  # A10
    with _app() as client:
        access = _signed_in(client)
        engine = client.app.state.engine
        with Session(engine) as session:
            user = session.exec(select(ApiToken.user_id).where(ApiToken.client_id == WEB)).first()
            agent = auth.mint(session, user, TokenKind.access, TokenScope.deck, client_id="dcr")
        for refused in (token_for(engine, user), agent):
            created = client.post("/me/tokens", json={"name": "x", "scope": "deck"},
                                  headers=bearer(refused))  # fmt: skip
            assert created.status_code == 403
            assert client.delete("/me", headers=bearer(refused)).status_code == 403
        created = client.post("/me/tokens", json={"name": "script", "scope": "deck"},
                              headers=bearer(access))  # fmt: skip
        assert created.status_code == 201, created.text
        assert client.delete("/me", headers=bearer(access)).status_code == 204
        assert client.get("/me", headers=bearer(created.json()["token"])).status_code == 401


# --- A14: nothing secret in the logs -----------------------------------------------------------


def test_no_code_or_token_is_logged(caplog):  # A14
    caplog.set_level(logging.DEBUG)
    with _app() as client:
        code, verifier = _code(client)
        access = _exchange(client, code, verifier).json()["access_token"]
        first = client.cookies.get("lc_web")
        rotated = _refresh(client)
        second = rotated.json()["access_token"]
        cookie = client.cookies.get("lc_web")
        _refresh(client, _with_cookie(client, first))  # reuse
        _exchange(client, code, verifier)  # a spent code
        client.delete("/oauth/session", headers=_with_cookie(client, cookie))
        client.post("/oauth/session", json={"code": code}, headers={"Origin": "https://x.example"})
    assert caplog.text
    for secret in (code, verifier, access, second, first, cookie):
        assert secret not in caplog.text
        assert auth.token_hash(secret) not in caplog.text
