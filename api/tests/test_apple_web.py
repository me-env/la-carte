"""Spec 030g: Sign in with Apple on the web consent page, for agents (AC numbers in comments).
Apple's token and revoke endpoints are an injected `httpx` transport: no test calls Apple."""

import hashlib
import json
import logging
import time
from urllib.parse import parse_qs, urlparse

import httpx
import jwt
import pytest
from conftest import bearer
from sqlalchemy import text
from sqlmodel import Session, select
from test_apple import (
    APPLE_SETTINGS,
    BUNDLE,
    GOOGLE,
    OUR_KEY,
    TEAM,
    _apple_app,
    _google_tokens,
    _me,
    _providers,
)
from test_apple import _sign_in as _sign_in_natively
from test_oauth import (
    AGENT_REDIRECT,
    PUBLIC,
    _app,
    _authorize,
    _counts,
    _mcp,
    _query,
    _register,
)

from la_carte_api.app import STATIC
from la_carte_api.identity import APPLE_ISSUER
from la_carte_api.models import AuthRequest, Identity

SERVICES = "com.example.lacarte.web"


class AppleWeb:
    """Apple's token and revoke endpoints for the web flow. The `id_token` carries `nonce` (set
    by the test from the authorize URL) and `claims` on top of a valid default."""

    def __init__(self) -> None:
        self.nonce = ""
        self.claims: dict = {}
        self.requests: list[httpx.Request] = []

    def __call__(self, request: httpx.Request) -> httpx.Response:
        self.requests.append(request)
        assert request.url.host == "appleid.apple.com"
        if request.url.path == "/auth/revoke":
            return httpx.Response(200)
        assert request.url.path == "/auth/token"
        now = int(time.time())
        claims = {
            "iss": APPLE_ISSUER, "aud": SERVICES, "exp": now + 600, "iat": now,
            "sub": "apple-001", "nonce": self.nonce, "email": "Ann@Example.com",
            "email_verified": "true",
        } | self.claims  # fmt: skip
        return httpx.Response(200, json={
            "access_token": "apple-access", "token_type": "bearer", "expires_in": 3600,
            "refresh_token": "apple-web-refresh", "id_token": jwt.encode(claims, "x" * 32),
        })  # fmt: skip

    def form(self, path: str) -> dict[str, str]:
        request = [request for request in self.requests if request.url.path == path][-1]
        return {k: v[0] for k, v in parse_qs(request.content.decode()).items()}


def _web_app(**settings):
    client, _ = _apple_app(apple_services_id=SERVICES, **settings)
    web = AppleWeb()
    client.app.state.oauth.apple.transport = httpx.MockTransport(web)
    return client, web


def _consent(client) -> tuple[str, str, str]:
    """An agent's `/authorize` → (client id, PKCE verifier, the consent request id)."""
    client_id = _register(client)
    response, verifier = _authorize(client, client_id, AGENT_REDIRECT)
    return client_id, verifier, _query(response.headers["location"])["request"]


def _choose_apple(client, web: AppleWeb) -> tuple[str, str, httpx.Response]:
    """Consent with "Continue with Apple" → (client id, verifier, the 303 to Apple)."""
    client_id, verifier, request_id = _consent(client)
    chosen = client.post("/oauth/consent", data={"request": request_id, "provider": "apple"},
                         follow_redirects=False)  # fmt: skip
    assert chosen.status_code == 303, chosen.text
    web.nonce = _query(chosen.headers["location"])["nonce"]
    return client_id, verifier, chosen


def _apple_posts(client, state: str, cookie: str | None = None, **form) -> httpx.Response:
    """Apple's cross-site `form_post`. The browser sends the `SameSite=None; Secure` cookie (the
    test client's jar never sends a `Secure` cookie over http, so it goes in the header)."""
    client.cookies.clear()
    headers = {"Cookie": f"lc_auth={cookie or state}"} if cookie != "" else {}
    body = {"code": "apple-web-code", "state": state} | form
    return client.post("/oauth/callback", data=body, headers=headers, follow_redirects=False)


def _refusal(response: httpx.Response) -> dict[str, str]:
    assert response.status_code == 302, response.text
    location = response.headers["location"]
    assert location.startswith(AGENT_REDIRECT)
    return _query(location)


def _apple_identity(client) -> Identity | None:
    with Session(client.app.state.engine) as session:
        return session.get(Identity, ("apple", "apple-001"))


# --- AC 1-2: the consent page ------------------------------------------------------------------


def test_the_consent_page_offers_apple_only_when_configured():  # AC 1
    client, _ = _web_app()
    with client:
        _, _, request_id = _consent(client)
        body = client.get("/oauth/consent", params={"request": request_id}).text
        assert 'id="continue-apple"' in body and 'id="continue"' in body
        assert body.index('id="continue-apple"') < body.index('id="continue"')
        assert "Continue with Apple" in body
        assert '"/apple-logo-white.svg"' in body and '"/apple-logo-black.svg"' in body
        assert body.count('name="provider"') == 2
    without, _ = _apple_app()  # 030e set up (the app's native sign-in), no Services ID
    with without:
        _, _, request_id = _consent(without)
        body = without.get("/oauth/consent", params={"request": request_id}).text
        assert 'id="continue"' in body and "continue-apple" not in body
        assert "apple-logo" not in body


def test_apples_logo_files_are_unmodified():
    """Apple's artwork may not be altered (HIG, Sign in with Apple): the bytes of the download."""
    expected = {
        "apple-logo-black.svg": "c94282c5541e24cab648a26d38c2fb072a3e767b8ffe13c5407feda6090a76ce",
        "apple-logo-white.svg": "2505c872a05dab5ff1fc02864a1ccd7ede01c0379c1c396849dc7b873902aee7",
    }
    for name, digest in expected.items():
        assert hashlib.sha256((STATIC / name).read_bytes()).hexdigest() == digest


def test_the_google_button_shows_googles_logo():
    """With Google as the provider, its button carries Google's "G" (the light file, the dark one
    in dark mode); a provider that isn't Google gets a plain "Continue"."""
    google = _app(identity_provider="google", google_client_id="id", google_client_secret="secret")
    with google:
        _, _, request_id = _consent(google)
        body = google.get("/oauth/consent", params={"request": request_id}).text
        assert 'id="continue" class="google"' in body and "Continue with Google" in body
        assert '"/google-logo-light.svg"' in body and '"/google-logo-dark.svg"' in body
        for logo in ("/google-logo-light.svg", "/google-logo-dark.svg"):
            assert google.get(logo).headers["content-type"] == "image/svg+xml"
    with _app() as fake:
        _, _, request_id = _consent(fake)
        body = fake.get("/oauth/consent", params={"request": request_id}).text
        assert ">Continue</button>" in body and "google-logo" not in body


def test_googles_logo_files_are_unmodified():
    """Google's "G" may not be altered (Sign in with Google branding guidelines): the bytes of
    signin-assets.zip, Android + Web/SVG/{Light,Dark}, Show text=No, Shape=Pill."""
    expected = {
        "google-logo-light.svg": "01485c12740ba7b0eecb07f74a83d46d9e328d496c8e610640e6a705590ac325",
        "google-logo-dark.svg": "8c31eec914c553c267055e7739a583ded02ef03cf49ef6b9b5f12a217fd5258d",
    }
    for name, digest in expected.items():
        assert hashlib.sha256((STATIC / name).read_bytes()).hexdigest() == digest


def test_continue_with_apple_goes_to_apple():  # AC 2
    client, web = _web_app()
    with client:
        _, _, chosen = _choose_apple(client, web)
        url = urlparse(chosen.headers["location"])
        assert (
            f"{url.scheme}://{url.netloc}{url.path}" == "https://appleid.apple.com/auth/authorize"
        )
        query = _query(chosen.headers["location"])
        with Session(client.app.state.engine) as session:
            request = session.exec(select(AuthRequest)).one()
        assert query == {
            "client_id": SERVICES, "redirect_uri": f"{PUBLIC}/oauth/callback",
            "response_type": "code", "response_mode": "form_post", "scope": "email",
            "state": request.id, "nonce": request.nonce,
        }  # fmt: skip
        assert request.provider == "apple"
        cookie = chosen.headers["set-cookie"]
        assert cookie.startswith(f"lc_auth={request.id};")
        for attribute in ("HttpOnly", "Path=/oauth", "SameSite=none", "Secure"):
            assert attribute in cookie


def test_the_provider_must_be_one_on_offer():
    client, _ = _web_app()
    with client:
        _, _, request_id = _consent(client)
        bad = client.post("/oauth/consent", data={"request": request_id, "provider": "github"})
        assert bad.status_code == 400 and "Sign-in expired" in bad.text
        default = client.post("/oauth/consent", data={"request": request_id},
                              follow_redirects=False)  # fmt: skip
        assert default.headers["location"].startswith(f"{PUBLIC}/oauth/fake/authorize")
    without, _ = _apple_app()
    with without:
        _, _, request_id = _consent(without)
        apple = without.post("/oauth/consent", data={"request": request_id, "provider": "apple"})
        assert apple.status_code == 400


# --- AC 3, 5: the full flow ----------------------------------------------------------------------


def test_an_agent_signs_in_with_apple():  # AC 3
    client, web = _web_app()
    with client:
        client_id, verifier, chosen = _choose_apple(client, web)
        state = _query(chosen.headers["location"])["state"]
        callback = _apple_posts(client, state)
        assert callback.status_code == 302, callback.text
        assert callback.headers["cache-control"] == "no-store"
        back = _query(callback.headers["location"])
        assert set(back) == {"code", "state", "iss"}
        assert (back["state"], back["iss"]) == ("client-state", PUBLIC)

        exchange = web.form("/auth/token")
        assert (exchange["client_id"], exchange["code"]) == (SERVICES, "apple-web-code")
        assert exchange["redirect_uri"] == f"{PUBLIC}/oauth/callback"
        secret = jwt.decode(exchange["client_secret"], OUR_KEY.public_key(), algorithms=["ES256"],
                            audience=APPLE_ISSUER)  # fmt: skip
        assert (secret["iss"], secret["sub"]) == (TEAM, SERVICES)

        tokens = client.post("/token", data={
            "grant_type": "authorization_code", "code": back["code"],
            "redirect_uri": AGENT_REDIRECT, "client_id": client_id, "code_verifier": verifier,
        })  # fmt: skip
        assert tokens.status_code == 200, tokens.text
        access = tokens.json()["access_token"]
        assert _mcp(client, access).json()["result"]["tools"]
        me = client.get("/me", headers=bearer(access)).json()
        assert (me["email"], me["provider"]) == ("ann@example.com", "apple")
        identity = _apple_identity(client)
        assert (identity.provider_token, identity.provider_client_id) == (
            "apple-web-refresh",
            SERVICES,
        )
        assert identity.user_id.hex == me["id"].replace("-", "")


def test_an_app_apple_account_reaches_the_same_deck_on_the_web():  # AC 5
    client, fake = _apple_app(apple_services_id=SERVICES)
    with client:
        native = _sign_in_natively(client).json()
        app_user = client.get("/me", headers=bearer(native["access_token"])).json()["id"]
        assert _apple_identity(client).provider_client_id == BUNDLE
        users = _counts(client)["user"]
        web = AppleWeb()
        client.app.state.oauth.apple.transport = httpx.MockTransport(web)
        client_id, verifier, chosen = _choose_apple(client, web)
        callback = _apple_posts(client, _query(chosen.headers["location"])["state"])
        tokens = client.post("/token", data={
            "grant_type": "authorization_code", "code": _refusal(callback)["code"],
            "redirect_uri": AGENT_REDIRECT, "client_id": client_id, "code_verifier": verifier,
        }).json()  # fmt: skip
        assert client.get("/me", headers=bearer(tokens["access_token"])).json()["id"] == app_user
        assert _counts(client)["user"] == users  # no second account
        assert _apple_identity(client).provider_client_id == SERVICES  # the newest grant


def test_apple_on_the_web_links_to_a_google_account():  # 030i AC 3
    client, web = _web_app(**GOOGLE)
    with client:
        ann = _me(client, _google_tokens(client, "ann@example.com"))["id"]
        client_id, verifier, chosen = _choose_apple(client, web)
        callback = _apple_posts(client, _query(chosen.headers["location"])["state"])
        tokens = client.post("/token", data={
            "grant_type": "authorization_code", "code": _refusal(callback)["code"],
            "redirect_uri": AGENT_REDIRECT, "client_id": client_id, "code_verifier": verifier,
        }).json()  # fmt: skip
        assert client.get("/me", headers=bearer(tokens["access_token"])).json()["id"] == ann
        assert _providers(client, _apple_identity(client).user_id) == ["apple", "google"]
        assert _apple_identity(client).provider_token == "apple-web-refresh"
        assert "/auth/revoke" not in [request.url.path for request in web.requests]


# --- AC 4: refusals ------------------------------------------------------------------------------


@pytest.mark.parametrize(
    "claims",
    [
        {"aud": BUNDLE},  # the app's token, not the Services ID's
        {"nonce": "another-sign-in"},
        {"exp": int(time.time()) - 1},
        {"iss": "https://accounts.google.com"},
        {"email_verified": "false"},
    ],
)
def test_a_wrong_id_token_is_refused(claims):  # AC 4
    client, web = _web_app()
    with client:
        _, _, chosen = _choose_apple(client, web)
        before = _counts(client)
        web.claims = claims
        callback = _apple_posts(client, _query(chosen.headers["location"])["state"])
        refused = _refusal(callback)
        assert (refused["error"], refused["error_description"]) == (
            "access_denied",
            "sign_in_failed",
        )
        assert (refused["state"], refused["iss"]) == ("client-state", PUBLIC)
        assert _counts(client) == before
        with Session(client.app.state.engine) as session:
            assert session.exec(select(AuthRequest)).all() == []  # spent
        revoke = web.form("/auth/revoke")  # the code was redeemed: its grant is ended
        assert (revoke["token"], revoke["client_id"]) == ("apple-web-refresh", SERVICES)


def test_a_cancelled_apple_sign_in_goes_back_to_the_client():  # AC 4
    client, web = _web_app()
    with client:
        _, _, chosen = _choose_apple(client, web)
        state = _query(chosen.headers["location"])["state"]
        callback = _apple_posts(client, state, code="", error="user_cancelled_authorize")
        refused = _refusal(callback)
        assert refused == {"error": "access_denied", "error_description": "cancelled",
                           "state": "client-state", "iss": PUBLIC}  # fmt: skip
        assert web.requests == []


def test_apples_user_field_is_never_stored():  # AC 4
    client, web = _web_app()
    user = json.dumps({"name": {"firstName": "Zelda", "lastName": "Quixote"},
                       "email": "ann@example.com"})  # fmt: skip
    with client:
        _, _, chosen = _choose_apple(client, web)
        callback = _apple_posts(client, _query(chosen.headers["location"])["state"], user=user)
        assert "code" in _refusal(callback)
        with Session(client.app.state.engine) as session:
            connection = session.connection().connection.driver_connection
            dump = "\n".join(connection.iterdump())
            assert session.exec(text("SELECT count(*) FROM identity")).one()[0] == 1
    assert "Zelda" not in dump and "Quixote" not in dump


def test_a_refused_web_sign_in_revokes_the_apple_grant():  # decision 4 (030e's rule, on the web)
    client, web = _web_app(signup="allowlist")
    with client:
        _, _, chosen = _choose_apple(client, web)
        callback = _apple_posts(client, _query(chosen.headers["location"])["state"])
        assert _refusal(callback)["error_description"] == "not_allowed"
        revoke = web.form("/auth/revoke")
        assert (revoke["token"], revoke["client_id"]) == ("apple-web-refresh", SERVICES)
        assert _apple_identity(client) is None


# --- Security ------------------------------------------------------------------------------------


def test_apples_post_needs_the_consenting_browser():  # security: state bound to the cookie
    client, web = _web_app()
    with client:
        _, _, chosen = _choose_apple(client, web)
        state = _query(chosen.headers["location"])["state"]
        _, _, another = _consent(client)  # another browser's request
        for cookie in ("", another):  # absent, or another browser's
            response = _apple_posts(client, state, cookie=cookie)
            assert response.status_code == 400 and "Sign-in expired" in response.text
            assert "location" not in response.headers  # no redirect anywhere
        assert web.requests == []  # the code was never redeemed
        assert _refusal(_apple_posts(client, state)).get("code")  # the right browser still can


def test_the_apps_sign_in_cannot_switch_to_apple():  # the app signs in with Apple natively
    client, web = _web_app()
    with client:
        response, _ = _authorize(client, "la-carte-ios", "lacarte://oauth")
        request_id = _query(response.headers["location"])["state"]
        page = client.get("/oauth/consent", params={"request": request_id}).text
        assert "continue-apple" not in page
        headers = {"Cookie": f"lc_auth={request_id}"}
        chosen = client.post("/oauth/consent", data={"request": request_id, "provider": "apple"},
                             headers=headers, follow_redirects=False)  # fmt: skip
        assert chosen.status_code == 400 and "Sign-in expired" in chosen.text
        with Session(client.app.state.engine) as session:
            assert session.get(AuthRequest, request_id).provider != "apple"
        assert web.requests == []


def test_a_post_callback_is_for_apple_only():
    client, web = _web_app()
    with client:
        _, _, request_id = _consent(client)  # the default (fake) provider's request
        response = _apple_posts(client, request_id)
        assert response.status_code == 400
        assert web.requests == []


def test_an_unknown_state_gets_a_page_not_a_redirect():  # no open redirect
    client, _ = _web_app()
    with client:
        response = _apple_posts(client, "forged-state", redirect_uri="https://evil.example")
        assert response.status_code == 400 and "location" not in response.headers


def test_apple_web_configurations_that_must_not_start():  # decision 5
    with pytest.raises(RuntimeError, match="LA_CARTE_APPLE_SERVICES_ID is set"):
        _app(apple_services_id=SERVICES, apple_team_id=TEAM)
    with pytest.raises(RuntimeError, match="https://"):
        _app(public_url="http://carte.example.com", identity_provider="google",
             google_client_id="g", google_client_secret="s", apple_services_id=SERVICES,
             **APPLE_SETTINGS)  # fmt: skip


def test_the_access_log_has_no_apple_codes(caplog):
    client, _ = _web_app()
    with client:
        pass
    access = logging.getLogger("uvicorn.access")
    with caplog.at_level(logging.INFO, logger="uvicorn.access"):
        access.info('%s - "%s %s HTTP/%s" %d', "127.0.0.1:5000", "POST",
                    "/oauth/callback?code=c&state=s", "1.1", 302)  # fmt: skip
        access.info('%s - "%s %s HTTP/%s" %d', "127.0.0.1:5000", "POST",
                    "/oauth/consent?request=r", "1.1", 303)  # fmt: skip
    assert [r.getMessage() for r in caplog.records] == [
        '127.0.0.1:5000 - "POST /oauth/callback HTTP/1.1" 302',
        '127.0.0.1:5000 - "POST /oauth/consent HTTP/1.1" 303',
    ]
