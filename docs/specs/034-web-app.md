# 034 — Web app v1: study and edit the deck in a browser

Status: ready
Owners: api-engineer (034 API) → web-engineer (new agent, below) → code-reviewer → qa-validator; design-lead +
design-critic review the renders of every phase; cicd-lead (CI job, deploy gate)
Design reference: [docs/design/web-app.md](../design/web-app.md) (design-lead, 2026-11-30): the stylesheet (§2),
breakpoints (§3), input and motion (§4), screens (§5), component recipes (§6), desktop from 1024 px (§14, phase 4). Its mockups' renders are the
visual reference; iOS reference screenshots `docs/design/reference/` as for the app.
Behaviour is the iOS app's, from the specs cited per screen: 001, 009a–c, 010, 011, 014c, 014d, 015, 016, 017, 018,
021, 027, 028, 030c, 030d, 030f, 033.

## Goal
A signed-in user studies and edits their one deck in any modern browser, at `https://<api>/app`, with the iOS app's
behaviour and minimalism: sign in with Apple or Google, study (all caught up, milestones, reports, inline edit),
the card list with search, the note editor (basic and person), and settings (account, theme, access tokens, sign
out, delete account, a link to `/connect`). The API stays the single source of truth: the web app holds no
scheduling logic.

## User stories
- As the user at my laptop, I open `/app`, sign in with Google or Apple, and review my due cards with the keyboard
  (Space, then 1–4 or the arrows).
- As the user on my phone's browser, I study with Forgot / Got it, as in the app.
- As the user, I search my cards, fix a typo, add a person with a photo URL, and delete a note.
- As the user, I switch to the forest theme, create an access token for a script, sign out, or delete my account.

## Decisions (user decisions of 2026-11-30 are marked "user")

### 1. Stack (user)
Plain **Svelte 5** (runes) + **Vite** single-page app, TypeScript, **not SvelteKit**; **Tailwind CSS v4** through
`@tailwindcss/vite`, mobile first, exactly the setup of web-app.md §2 (one `src/app.css`, utilities in markup, no
component `<style>`). Its own codebase and stylesheet: nothing imported from `api/.../site/`, `site.css`,
`oauth.py`'s templates or `ios/`. No router library, no state library, no component library, no runtime
validation library, no CSS-in-JS: the app is small and Svelte's runes cover state.

### 2. Repo layout
```
web/                          the web app (own package.json, lockfile, Node pin)
├── .node-version             Node major, read by setup-node, fnm/nvm and the Dockerfile's ARG check
├── package.json              scripts: dev, build, check, lint, lint:design, test, e2e; "engines": {"node": …}
├── package-lock.json         npm (bundled with Node: no extra tool); CI and Docker use `npm ci`
├── vite.config.ts            base "/app/", build.assetsInlineLimit 0 (no data: URIs), modulePreload.polyfill false
├── index.html                <script src="/app/theme.js"> (blocking, before the CSS), then Vite's entry
├── public/theme.js           the tiny blocking theme script (web-app.md §2 "Themes"); copied unhashed
├── src/
│   ├── main.ts, App.svelte   mount, auth state, view switch
│   ├── app.css               THE stylesheet (web-app.md §2, verbatim; changes reviewed by design-lead)
│   ├── lib/                  plain TypeScript, no Svelte, unit-tested: api.ts, types.ts, session.ts, pkce.ts,
│   │                         router.ts, ladder.ts, cardText.ts, queueLabel.ts, keys.ts, askAI.ts, format.ts
│   ├── state/                *.svelte.ts stores (runes): study, deck, editor, settings, tokens
│   └── components/           *.svelte: the components of web-app.md §8, one recipe each (§6)
├── tests/                    vitest + @testing-library/svelte (jsdom): lib + stores + components
├── e2e/                      Playwright (owned by qa-validator), run by scripts/web-e2e.sh
└── scripts/lint-design.mjs   the design rules of decision 10
```
Reasoning: a root-level `web/` mirrors `api/` and `ios/` (one folder per deliverable, each with its own toolchain),
keeps Node out of `api/` (whose tests must not need Node), and lets the path filter in `ci/changes.sh` tell web
changes apart.

### 3. Serving at `/app` (user: same origin, one deploy)
The API serves the built files (`web/dist`) itself; the directory is `LA_CARTE_WEB_DIR` (Docker: `/app/web`;
default for `uv run`: `<repo>/web/dist`). New module `api/src/la_carte_api/webapp.py`, routes registered before
the MCP mount (like the site's):
- `GET /app` → 308 to `/app/`.
- `GET /app/assets/{file}` → the hashed file, `Cache-Control: public, max-age=31536000, immutable`. **A missing
  asset is a 404**, never `index.html` (a stale tab loading an old chunk must fail visibly, not parse HTML as JS).
- `GET /app/{path:path}` → a file that exists at the top of the dist folder (`theme.js`, `favicon` if any) with
  `Cache-Control: no-cache`; anything else → `index.html` with `Cache-Control: no-cache` (the SPA fallback, for
  `/app/`, `/app/callback`, `/app/cards/12`, …). No path outside the dist folder is ever read (resolved path
  checked; `..` → 404).
- No dist folder (the API run without a web build: pytest, a dev who never built it) → `/app/*` answers 404 "The
  web app isn't built." (plain text). The API's tests never need Node.
- Every `/app` response carries the headers of decision 6. All `/app` paths are public (the files hold no data:
  the data comes from the bearer-authenticated REST API).
Caching reasoning: hashed assets never change, so they are cached forever; `index.html` and `theme.js` are
revalidated on every load, so a deploy reaches every user on their next load.

### 4. Build, Node, CI (user: build in Docker/CI, never commit the build output)
- **Node**: the current Active LTS major (26 when this was written; web-engineer confirms on nodejs.org and writes
  it) in `web/.node-version`, `package.json` `engines` (`>=26 <27`), the Docker stage's image tag
  (`node:26-trixie-slim`) and CI's `actions/setup-node` (`node-version-file: web/.node-version`). One major, one
  lockfile; `npm ci` everywhere.
- **Docker** (multi-stage, `api/Dockerfile`): a first stage `FROM node:26-trixie-slim AS web` copies
  `web/package.json` + `package-lock.json`, runs `npm ci` (cached layer), copies `web/`, runs `npm run build`;
  the runtime stage copies `/web/dist` to `/app/web` (owned by root and read-only: `chmod -R a-w`, so a compromised
  API process can't rewrite the JS it serves) and sets `LA_CARTE_WEB_DIR=/app/web`. The
  build context becomes the repo root: `docker-compose.yml` `build: {context: ., dockerfile: api/Dockerfile}`, and
  a root `.dockerignore` (allow-list style: `api/` sources and `web/`'s build inputs file by file; never `ios/`,
  `qa/`, `docs/`, `marketing/`, `node_modules`, `.npmrc`, `.env`, `*.db`, tests or e2e). `api/.dockerignore` moves into it. Dokploy builds the compose
  file as before (cicd-lead confirms on a test deploy).
- **Checks** (`scripts/web-test.sh`, the one command for engineers and CI): `npm ci` (if `node_modules` is stale) →
  `prettier --check` (with `prettier-plugin-svelte` + `prettier-plugin-tailwindcss`) → `eslint` (typescript-eslint,
  `eslint-plugin-svelte`, `svelte/no-at-html-tags` as an error) → `svelte-check` (typecheck, zero errors and
  warnings) → `vitest run` → `vite build` → `npm run lint:design` (decision 10, which reads the build output).
- **E2E** (`scripts/web-e2e.sh <run>`, qa-validator; mirrors `scripts/e2e.sh`): builds the web app, starts a fresh
  API on a free port with `LA_CARTE_IDENTITY_PROVIDER=fake`, `LA_CARTE_OWNER_EMAIL=e2e@example.com`,
  `LA_CARTE_WEB_DIR=<the build>`, seeds the deck through a PAT from `scripts/api-fake-signin.sh` (the same seed as
  `e2e.sh`; share it as `scripts/_e2e-seed.sh` if it isn't already one place), plus a second never-seeded API for
  the empty state; runs Playwright (**Chromium and WebKit**) against them; screenshots go to
  `qa/screenshots/<run>/web/`, logs to `qa/screenshots/<run>/logs/`. Every Playwright test signs in through the UI
  (`signIn.google` → fake provider → back to `/app/`), so the whole OAuth path runs in every run.
- **CI** (cicd-lead): `ci/changes.sh` gets `web=true` for `web/*` (and `api/Dockerfile`, `.dockerignore`). A `web`
  job on ubuntu (`scripts/web-test.sh`, then `scripts/web-e2e.sh ci`, screenshots uploaded) runs when `web` or
  `api` changed (an API change can break the web app). A web change also runs the API image job (the image now
  contains the web build) and, on main, the deploy, which **also needs the `web` job**. `docs/ci-cd.md` updated by
  cicd-lead.

### 5. Auth: built-in client `la-carte-web`, tokens in memory, refresh token in an HttpOnly cookie
**Client.** A second built-in first-party client, like `la-carte-ios` (030b decision 2), never stored: public
(`token_endpoint_auth_method: none`), PKCE S256, `grant_types: [authorization_code, refresh_token]`, one redirect
URI, exactly `<PUBLIC>/app/callback` (`<PUBLIC>` = `LA_CARTE_PUBLIC_URL`, else the local base URL), scope `deck`.
Like the app, it **skips the consent page** (it is la-carte itself; the consent page guards third parties), and its
callback ignores `lc_auth` (as the app's does). That stays safe without the cookie binding: the redirect URI is our
own origin, so an attacker never receives a code, and a code delivered to a victim's tab is useless without the
`state` and PKCE verifier that tab stored (AC A9).
**Provider choice.** `/authorize` for `la-carte-web` accepts one extra query parameter, `provider=apple`; absent →
the default browser provider (Google; the fake provider in tests). Apple uses the web flow of 030g (Services ID,
`form_post`), so it needs `LA_CARTE_APPLE_SERVICES_ID`; without it the request ends at
`/app/callback?error=temporarily_unavailable`. `provider` from any other client is ignored (their user picks on the
consent page).
**Where tokens live (decided: memory + HttpOnly cookie).** Weighed:
| | sessionStorage refresh token | localStorage refresh token | **access token in memory, refresh token in an HttpOnly cookie** |
|---|---|---|---|
| XSS can read the long-lived token | yes | yes | **no** (script can only use the session while the page runs) |
| Survives reload | yes | yes | yes |
| New tab / browser restart | signs in again each time | yes | **yes** (90-day idle, as the app) |
| API work | none | none | three small routes (below) |
| CSRF exposure | none | none | the three routes only; closed by `SameSite=Strict` + Origin check |
The deck's text is written by agents that read untrusted web pages, so stored XSS is this app's realistic threat,
and this client's refresh token is first-party: it can delete the account and mint PATs. sessionStorage would make
users sign in in every new tab (bad for a daily habit), localStorage would hand a 90-day credential to any injected
script. The cookie costs three routes and keeps the credential out of reach of script. It is **not** the main XSS
defence (an injected script can still act while the page is open): that is decision 6's CSP plus "no raw HTML"
(`{@html}` banned by lint, text rendered only through Svelte's escaping). Following the OAuth browser-based-apps
BCP's "token-mediating backend" pattern, the refresh token never reaches JavaScript at all:
- `/token` refuses `client_id=la-carte-web` (400 `unauthorized_client`): its codes are exchanged only here.
- **`POST /oauth/session`** JSON `{code, code_verifier}` → runs the same exchange as `/token` (`authorization_code`,
  `client_id=la-carte-web`, `redirect_uri=<PUBLIC>/app/callback`, PKCE, single-use code, 5 min) → 200
  `{access_token, token_type: "Bearer", expires_in: 3600, scope}` and `Set-Cookie: lc_web=<lc_rt_…>; HttpOnly;
  Secure (unless loopback); SameSite=Strict; Path=/oauth/session; Max-Age=7776000`. Errors: 400 `{error,
  error_description}` as `/token`.
- **`POST /oauth/session/refresh`** (no body) → rotates the cookie's refresh token exactly as `/token`'s
  `refresh_token` grant does (030b decision 7: same family, reuse revokes the family) → the same 200 body and a new
  cookie. No cookie, or a dead token → 401 `{error: "invalid_grant"}` and the cookie cleared.
- **`DELETE /oauth/session`** → revokes the cookie's refresh token family (030b `/revoke` semantics), clears the
  cookie, 204 (also with no cookie or a dead one: sign-out always succeeds locally).
- **CSRF**: the cookie is `SameSite=Strict` and scoped to `Path=/oauth/session`, so no cross-site request carries it
  and no other route ever sees it; all three routes also require `Origin` to equal `<PUBLIC>`'s origin (403
  otherwise; browsers send `Origin` on every POST/DELETE) and send no CORS headers. The REST API stays bearer-only
  (the access token travels in `Authorization`, never in a cookie), so it has no CSRF surface.
- `/oauth/session*` are public paths (they authenticate with the cookie) and answer `Cache-Control: no-store`.
**First-party permissions.** `auth._app_only` (`DELETE /me`, `POST /me/tokens`) accepts an access token of either
built-in client: `FIRST_PARTY = {"la-carte-ios", "la-carte-web"}`. PATs and agents' tokens stay refused (403).
**Client side** (`lib/session.ts`):
- Sign-in: `pkce.ts` makes a 64-char verifier (`crypto.getRandomValues`) and its S256 challenge (`crypto.subtle`),
  a 256-bit `state`; `{state, verifier}` go to **sessionStorage** for the round trip only (same tab; deleted at the
  callback, never a token), then `location.assign("/authorize?response_type=code&client_id=la-carte-web&
  redirect_uri=<origin>/app/callback&code_challenge=…&code_challenge_method=S256&state=…&scope=deck[&provider=apple]")`.
- `/app/callback`: `state` must equal the stored one and `iss` must equal `location.origin`, else "Couldn't sign
  in. Try again." with no request; `error` → the 030c/030f message (Screens); else `POST /oauth/session`, then
  `history.replaceState` to `/app/` (the code leaves the address bar and history).
- The access token and its expiry live in a module variable only (never storage). At startup the app calls
  `POST /oauth/session/refresh`: 200 → signed in; 401 → the sign-in screen; network error → "Can't reach your deck"
  with retry (not signed out).
- Before a request, a token expiring within 60 s is refreshed; a 401 on a REST call → one refresh, one retry (030c
  decision 4). Refreshes are serialized **across tabs** with the Web Locks API (`navigator.locks.request(
  "la-carte-refresh", …)`) and shared within a tab (one in-flight promise): two tabs refreshing at once would
  present the same rotated cookie twice and the server would revoke the family. Under the lock, each call presents
  the cookie the previous call's response just set, so every tab gets its own fresh pair.
- A refresh answering 401 after the user was signed in → the sign-in screen with "You were signed out. Sign in
  again."
- Sign out: `DELETE /oauth/session`, drop the memory token, the sign-in screen. Delete account: `DELETE /me`; on 204
  `DELETE /oauth/session` (clears the cookie), then the sign-in screen.

### 6. Security headers on `/app` (CSP: `script-src 'self'`, no inline, `connect-src 'self'`)
```
Content-Security-Policy: default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' https:;
  connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'
X-Content-Type-Options: nosniff
Referrer-Policy: no-referrer
Permissions-Policy: camera=(), microphone=(), geolocation=(), payment=(), usb=()
Cross-Origin-Opener-Policy: same-origin
```
- `img-src https:`: person photos are arbitrary public https URLs (014). `'self'` covers the logo and the e2e
  photo (the API's `/icon.png`). No `data:`: Vite inlines nothing (`assetsInlineLimit: 0`); icons and the logo are
  inline `<svg>` elements, which `img-src` doesn't govern.
- `style-src 'self'` without `'unsafe-inline'`: Tailwind emits one file; components may not use `style=` attributes
  or `style:` directives (lint, decision 10). Script may set `element.style.*` properties (CSSOM, allowed by CSP)
  where a measured value is unavoidable; the design needs none today.
- No inline script: the theme script is the external `/app/theme.js`.
- `Referrer-Policy: no-referrer`: photo hosts and the AI apps opened by "Ask about this card" learn nothing.
- `form-action 'none'`: no native form submission (Svelte handlers call `preventDefault`).
- `clipboard-write` is not restricted (Copy token, Ask AI). Trusted Types: out of scope (below).
- AC P1-4 proves the built app raises **zero** CSP violations in both browsers.

### 7. Routing: the History API with the server fallback
Real paths because the OAuth redirect needs one anyway (`/app/callback`; a URI fragment is not allowed in a redirect
URI) and because Back must close a sheet on a phone browser. A ~60-line `lib/router.ts` (no library): `route` =
`parse(location.pathname)`, `navigate(path)` (`pushState`), `replace(path)`, a `popstate` listener.
| Path | View |
|---|---|
| `/app/` | Study |
| `/app/callback` | the OAuth return (decision 5), then `replace("/app/")` |
| `/app/cards` | Study + the Cards sheet |
| `/app/cards/new` | Study + the editor for a new note (from Study's Add or the sheet's Add) |
| `/app/cards/<noteId>` | Study + the editor for that note |
| `/app/settings` | Study + Settings (its back chevron goes to `/app/cards`) |
| `/app/settings/tokens` | Study + Access tokens |
Closing a sheet = `history.back()` when the previous entry is ours (a `depth` kept in `history.state`), else
`replace(<parent path>)`; so a deep link opened cold closes to its parent, not out of the app. When wide (phase 4)
the same paths render in the shell instead of over Study (web-app.md §14.4); the table is unchanged. Unknown `/app/*` →
`replace("/app/")`. Leaving a **dirty editor** by Back re-pushes the editor's path and opens "Discard changes?";
closing the tab with a dirty editor triggers the browser's `beforeunload` prompt. Signed out, every path shows the
sign-in screen and is kept: after signing in, the user lands on it (the path goes in sessionStorage with the
verifier).

### 8. API changes: none for data
No change to any data route, model or MCP tool: the web app uses the REST contract of `docs/architecture.md`
exactly as `APIClient` does. Auth and serving only:
1. Built-in client `la-carte-web` + `provider=apple` on `/authorize` (decision 5).
2. `/token` refuses `la-carte-web`.
3. `POST /oauth/session`, `POST /oauth/session/refresh`, `DELETE /oauth/session` (decision 5).
4. `_app_only` → first-party set (decision 5).
5. `/app`, `/app/assets/*`, `/app/*` static serving + headers (decisions 3, 6); `LA_CARTE_WEB_DIR`.
6. Dockerfile multi-stage + compose build context (decision 4).
7. `/privacy` (030h rule "must match what is collected"): one sentence that the web app keeps a sign-in cookie
   (`lc_web`, strictly necessary, the session only) and stores the theme and AI app choice in the browser
   (`localStorage`); nothing else. The user approves the wording (manager).

### 9. The data layer: a typed client mirroring `APIClient`
`lib/types.ts`: hand-written types for exactly the JSON of `docs/architecture.md`'s REST table: `Card`, `Note`
(with `next`), `NoteCard`, `DeckStats`, `Report`, `PersonalToken`, `Me`, `Rating`, `ReportReason`, `NoteDraft`.
`lib/api.ts`: `createApi(fetchFn, session)` returning one function per `APIClient` endpoint, same names:
`dueCards(limit)` (`GET /cards/due?limit=100`), `stats()` (`GET /stats?tz=<Intl zone>`), `review(id, rating)`,
`updateCard(id, front, back)`, `reportCard(id, reason, comment?)`, `notes(query?)`, `addNote(draft)`,
`updateNote(id, draft)`, `deleteNote(id)`, `me()`, `deleteMe()`, `listTokens()`, `createToken(name,
expiresInDays|null)` (scope always `deck`), `revokeToken(id)`. Errors map to one `ApiError` kind each:
`unauthorized` (after the retry), `offline` (network), `invalid` (422, with `detail`), `notFound`, `failed`. No
codegen, no runtime schema library: the same origin serves both sides of one commit, the types are small, and
`tests/decoding.test.ts` (the web's `DecodingTests`) parses fixture JSON copied from real API responses.
**Contract rule** (architecture.md updated): an API contract change now updates `api/` models + `APIClient` +
`DecodingTests` **+ `web/src/lib/types.ts` + `api.ts` + `decoding.test.ts`** in the same feature.
Stores take the `api` object as a constructor argument: tests pass a fake (the web's equivalent of TCA
dependencies). Device-only preferences live in `localStorage`: `theme` (`system|light|dark|forest`, the iOS
storage key) and `aiApp` (`vibe` default, as on iOS). They belong to the device, not the account: sign out and
delete account leave them in place.

### 10. The design rules, enforced in CI
`npm run lint:design` (`web/scripts/lint-design.mjs`, part of `scripts/web-test.sh`), each rule from web-app.md §2:
1. **No arbitrary values or variants** (rule 2): the built CSS (`dist/assets/*.css`) contains no escaped `\[`
   (Tailwind writes every arbitrary value `w-[37px]`, property `[mask:…]` or variant `[&>*]:` as a class selector
   with `\[`; tokens and Tailwind's own variants such as `aria-pressed:` never produce one). Authoritative because
   it reads what Tailwind generated, whatever string tricks the source uses. A source scan of `.svelte` class
   attributes for `-[`/`[&` gives the file and line in the error message.
2. No default palette/scale classes: guaranteed by the `@theme` resets (they don't compile); rule 1's build check
   plus `svelte-check` keep it so.
3. In `src/**/*.svelte`: no `<style>` block, no `style=` attribute, no `style:` directive, no `@apply`, no `max-*:`
   variant (mobile first, rule 1), no `{@html}` (also ESLint), and `text-accent` only in `Counter.svelte` and the
   inline caret/selection of `app.css` (the accent rule).
4. `@apply` only in `app.css`'s `@layer components` (the sign-in buttons).
Each rule has a fixture that must fail (`web/scripts/lint-design.test.mjs`, run by vitest), so a broken check is
caught. A missing value becomes a named token in `app.css`, reviewed by design-lead (web-app.md §2 rule 2); e.g.
`--spacing-sheet-max` (§6 `<dialog>` note) is added that way.

### 11. Who builds it
No agent owns a TypeScript/Svelte codebase today. The manager creates **`web-engineer`** (owns `web/**` except
`web/e2e/**`, plus vitest; never `api/`, `ios/`), and gives qa-validator `web/e2e/**` + `scripts/web-e2e.sh`;
instructions-keeper then updates `CLAUDE.md` (monorepo table, commands, agent table, scripts owners) and the agent
files. `scripts/web-test.sh` and `scripts/web-dev.sh` (API with the fake provider + `vite build --watch`, served at
`:8000/app`) are web-engineer's. This spec doesn't edit `CLAUDE.md` or `.claude/agents/` itself.

## Phases
Each phase merges on its own, is reviewed and gets its own QA report (`qa/reports/034-<phase>.md`) with screenshots
at **390 × 844, 768 × 1024 and 1440 × 900** (CSS px, 2× device scale), **light and dark** (forest on Study only),
in **Chromium and WebKit**, full window (never crops). Names: `web-<screen>-<state>-<width>-<scheme>.png`.
design-lead compares them with the mockups; design-critic judges before the user sees them.

### Phase 0 — API (api-engineer; before or alongside phase 1)
| # | Criterion (observable) | Validated by |
|---|---|---|
| A1 | `/authorize?client_id=la-carte-web&redirect_uri=<PUBLIC>/app/callback&…` (S256) skips consent: 302 straight to the provider (fake: `/oauth/fake/authorize`); the full flow ends at `<PUBLIC>/app/callback?code&state&iss` | pytest |
| A2 | Any other `redirect_uri` for `la-carte-web` (other path, host, port, trailing slash, query) → 400, no redirect | pytest |
| A3 | `provider=apple` (Apple web configured, injected transport) → Apple's authorize URL with the Services ID and `form_post`; the `POST /oauth/callback` without any `lc_auth` cookie succeeds for `la-carte-web`; without a Services ID → `/app/callback?error=temporarily_unavailable&state&iss`; `provider=apple` from a DCR client is ignored (consent page as before) | pytest |
| A4 | `/token` with `client_id=la-carte-web` (code or refresh grant) → 400 `unauthorized_client`, no tokens | pytest |
| A5 | `POST /oauth/session {code, code_verifier}` with `Origin: <PUBLIC>` → 200 `{access_token, token_type, expires_in: 3600, scope}`, no `refresh_token` in the body, `Set-Cookie: lc_web=lc_rt_…` with `HttpOnly`, `SameSite=Strict`, `Path=/oauth/session`, `Max-Age=7776000`, and `Secure` unless loopback; the access token reads the user's deck; wrong verifier, reused or expired code → 400 `invalid_grant`, no cookie | pytest |
| A6 | `POST /oauth/session/refresh` with the cookie → a new access token and a new cookie; the old refresh token is dead; presenting the old cookie again revokes the family (the newest access token then gets 401); no cookie or a dead one → 401 `invalid_grant` and the cookie cleared | pytest |
| A7 | `DELETE /oauth/session` → 204, cookie cleared, the family's access token gets 401; with no cookie → 204 | pytest |
| A8 | All three `/oauth/session` routes with a missing or foreign `Origin` → 403, nothing exchanged, rotated or revoked; none sends `Access-Control-Allow-Origin` | pytest |
| A9 | A code minted for request R (client `la-carte-web`) can't be exchanged with another request's verifier (`invalid_grant`): the login-CSRF case of decision 5 | pytest |
| A10 | `DELETE /me` and `POST /me/tokens` accept a `la-carte-web` access token (204 / 201); PATs and DCR clients' tokens still get 403 | pytest |
| A11 | Serving: `/app` → 308 `/app/`; `/app/`, `/app/callback`, `/app/cards/12` → `index.html` with `Cache-Control: no-cache`; `/app/assets/<hashed>` → the file, `immutable`; `/app/assets/missing.js` → 404; `/app/theme.js` → the file, `no-cache`; `/app/../pyproject.toml`-style paths → 404; every `/app` response has decision 6's headers exactly; no dist folder → 404 "The web app isn't built." | pytest (temp dist folder) |
| A12 | The cross-user matrix (030a AC 4) and its "every route has a case" check stay green: `/app*` and `/oauth/session*` are listed as public | pytest |
| A13 | The production image built from the repo root contains `/app/web/index.html`, and the CI image job's container answers `/app/` with the SPA and `/health` as before; the image holds no `node_modules` | CI (API image) |
| A14 | No access token, refresh token or code appears in logs (030a AC 12 extended to `/oauth/session*`) | pytest |

### Phase 1 — Auth and Study (web-engineer)
Screens: Sign-in, Study (front, revealed, long card, person card, report menu, Other comment, inline edit,
milestones popover, notices), All caught up, No cards yet, Can't reach your deck, Loading, the `?` shortcuts sheet.
Theme: System by default; `theme.js` honours `localStorage.theme` already (QA sets it to capture dark/forest; the
Settings control is phase 3).
| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | Signed out, `/app/` shows the sign-in screen: logo mark, "la carte", "Sign in to get your deck.", `signIn.apple` above `signIn.google` (44 px pills to Apple's and Google's colours, web-app.md §5), the error slot reserving one line (an error never moves the buttons; Privacy sits 8 px under it), `signIn.privacy` linking `/privacy`; no other control | UI |
| 2 | `signIn.google` shows a spinner in that button, goes through the fake provider and lands on Study at `/app/`; the address bar never keeps `code` or `state`; sessionStorage holds nothing afterwards | UI |
| 3 | Callback errors show in `signIn.error` with the iOS copy: `not_allowed` "This account can't be used yet."; `unverified_email` "Use a Google account with a verified email."; `use_google` "This email already has an account. Use Continue with Google."; `use_apple` "… Use Continue with Apple."; `cancelled` → no message; `temporarily_unavailable` "This sign-in isn't available on this server."; anything else, or a `state`/`iss` mismatch, "Couldn't sign in. Try again." (no request sent on a mismatch) | unit + UI (`not_allowed` via `LA_CARTE_SIGNUP=allowlist`) |
| 4 | The built app raises **zero** `securitypolicyviolation` events and zero console errors through every phase-1 test, in Chromium and WebKit | UI |
| 5 | Reload and a second tab of `/app/` stay signed in (refresh through the cookie); `localStorage`/`sessionStorage`/`document.cookie` hold no token (the cookie is invisible to script) | UI |
| 6 | Two tabs whose access tokens expired both refresh at once → both stay signed in (Web Locks serialize them; the family is not revoked) | unit (fake lock + fake API) + UI (two pages, clock moved) |
| 7 | A REST 401 → one refresh + one retry; the refresh answering 401 → sign-in screen with "You were signed out. Sign in again."; a network failure → "Can't reach your deck" and still signed in | unit |
| 8 | Study shows the first due card's question (spec 017 tiers and alignment, web-app.md §5): ≤ 24 chars `text-card-1`, 25–60 `text-card-2`, longer or with a line break `text-card-3`; 1–2 rendered lines centred, 3+ leading; the counter reads the ladder (021) with only its number in accent | unit (`cardText`, `ladder` with 021's five fixtures + edge rows) + UI |
| 9 | `study.reveal`, a click on the card, Space or Enter reveals: the answer appears in its reserved slot, the question goes receded and doesn't move (its bounding box is unchanged), the row shows the rating buttons | UI |
| 10 | Below 720 px the row shows `study.rate.again` "Forgot" and `study.rate.good` "Got it"; from 720 px also `study.rate.hard` "Hard" and `study.rate.easy` "Easy" in the order Forgot · Hard · Got it · Easy (user) | UI (390 and 768) |
| 11 | Keys (only when no text field has focus, never with a modifier): 1/← again, 2/↓ hard, 3/→ good, 4/↑ easy; a rating commits on **keyup** of the same key (auto-repeat ignored); below 720 px, while ↓ or ↑ is held the Forgot / Got it labels read "Hard" / "Easy"; ratings before reveal do nothing | unit (`keys`) + UI |
| 12 | A rating posts `POST /cards/{id}/review {rating}`, then shows the next card (question only) and refreshes the counter with one `/stats`; a failure → "Can't reach your deck" (as iOS); a notice from the ladder ("At risk done", "Reviews done", "15 new done") shows for its time in `study.milestoneNotice` | unit + UI |
| 13 | Key caps show only with a fine pointer and ≥ 600 px (`keys:sm:`): Space under Show answer, ← → under two buttons, 1 2 3 4 under four; never on a touch-emulated 390 px page | UI (Playwright `hasTouch` vs mouse) |
| 14 | `study.remaining` (or the click) opens `study.milestones` (a `popover`) with the 021 rows `study.milestone.*`; Esc and an outside click close it; with no ladder yet it does nothing | unit + UI |
| 15 | Person cards (014d): the photo (at most 240 px wide, capped to the stage height, never under 120 px: below that the stage scrolls; web-app.md §5 `photo-fit`) with `study.answerHint` under it before reveal; revealed: photo → name → description; a photo that fails to load shows the placeholder and files `POST /cards/{id}/report {reason: broken_photo}` once, silently | unit + UI |
| 16 | After reveal, R or a double-click on the card outside the text opens the report menu (a `<dialog>` action sheet: at the bottom below 720 px, centred from 720 px, never anchored to the card; web-app.md §5): `study.report.ask`, `.wrong`, `.drop`, `.doubt`, `.rephrase`, `.other`, Cancel, with the iOS titles; a reason posts the report, the card leaves, notice "Reported" (`study.reportNotice`); `.other` opens "What's wrong?" with `study.report.comment` and `study.report.send` (disabled while blank) | unit + UI |
| 17 | `study.report.ask` copies the spec 016 prompt (`AskText`) to the clipboard, opens the chosen AI app's web URL (iOS `AIApp.link`: Claude and ChatGPT with `?q=`, Vibe / Perplexity / Grok their home page, Copy only none) in a new tab with `noopener`, copying first in the same handler; the notice in `study.reportNotice` (web-app.md §5): copy succeeded → "Copied" (every app, Copy only too); copy rejected and the app is Claude or ChatGPT (the prompt travels in the URL) → "Opened in Claude" / "Opened in ChatGPT"; copy rejected otherwise → "Couldn't copy" | unit (`askAI`, all three notices) + UI ("Copied" with clipboard permission granted in Chromium) |
| 18 | Inline edit (010): E (question before reveal, answer after) or a double-click on a single-field text turns it into `study.frontField`/`study.backField` in the same font and place; Enter saves (`PATCH /cards/{id}`), Shift+Enter is a newline, Esc cancels; a failure restores the text with `study.editError` "Couldn't save the edit"; multi-field sides (person) are not editable | unit + UI |
| 19 | All caught up: launch mark (`study.logo`, fades in once, 0.25 s; no draw-in, no tilt, web-app.md §4), "All caught up", `study.nextDue` "Next card in …" (iOS wording); No cards yet: "No cards yet" / "Ask your agent to add some"; offline: "Can't reach your deck" + `study.retry`; loading shows nothing for 0.5 s, then the loading mark pulsing its opacity (1.6 s loop) | unit + UI (the empty API for "No cards yet") |
| 20 | Auto-refresh (018): the queue reloads when the tab becomes visible, at `next_due`, and every 30 s while caught up / empty / offline; the visible card is never swapped | unit (fake clock) |
| 21 | In phase 1 the bar's Deck and Add buttons and the D / N keys don't exist yet (they arrive with phase 2); `?` opens `study.shortcuts` listing web-app.md §4's table (phase-2 keys added in phase 2); Esc closes any sheet, popover or edit | UI |
| 22 | `prefers-reduced-motion: reduce`: no reveal lift, no sheet rise, the launch mark appears without its fade; the loading mark's opacity pulse, the colour crossfade and the answer fade remain (they move nothing) | UI (emulated) |
| 23 | Every phase-1 interactive element has its `data-testid` (list below); every icon button has an accessible name; Tab reaches every control in visual order with the 2 px ink focus ring | UI |
| 24 | `scripts/web-test.sh` passes (format, lint, svelte-check, vitest, build, `lint:design` with its failing fixtures) | script |
Screenshots (each at the 3 widths × light/dark, Chromium; WebKit at 390 and 1440 light): `web-signin-idle`,
`web-signin-error`, `web-study-front`, `web-study-revealed`, `web-study-long`, `web-study-person-front`,
`web-study-person-revealed`, `web-study-milestones`, `web-study-report` (+ `-other`), `web-study-edit`,
`web-study-caughtup`, `web-study-empty`, `web-study-offline`, `web-study-shortcuts`; forest: `web-study-front`,
`web-study-revealed` at 3 widths.

### Phase 2 — Cards and the note editor (web-engineer)
| # | Criterion (observable) | Validated by |
|---|---|---|
| 25 | `study.deck` or D opens `/app/cards` (Back or `deck.close` closes it to Study): "Cards" title, `deck.search` always visible, one `deck.row.<id>` per note from `GET /notes` newest first: meta line with the 028 queue label (`deck.row.<id>.due`) and "N directions" (`deck.row.<id>.state`, only for notes with 2+ cards, as iOS), front in ink, back in secondary ink, one line each with an ellipsis; person rows with `deck.row.<id>.photo` (44 px circle); footnote `deck.count` "9 notes · 14 cards"; the `deck.settings` gear is not in phase 2 (it arrives with Settings in phase 3, AC 36) | unit (`queueLabel` = 028's table) + UI |
| 26 | Typing in `deck.search` queries `GET /notes?query=` after 0.3 s of no typing (one request per pause, the last answer wins); `/` focuses it (cap shown with `keys:sm:`); empty results "No matches"; empty deck "No cards yet"; failure "Can't reach your deck" + `deck.retry` | unit + UI |
| 27 | A row's click opens `/app/cards/<id>`; right-click or long-press opens its menu with `deck.row.<id>.edit` and `deck.row.<id>.delete`; Delete/Backspace on a focused row deletes; delete is immediate (`DELETE /notes/{id}`, as iOS's swipe), the row leaves, a failure restores it with "Couldn't delete the card. Try again." | unit + UI |
| 28 | `study.add`, `deck.add` or N opens the editor "New card" with `editor.type` Basic \| Person (`aria-pressed`); Basic fields `editor.front`, `editor.back`; both directions `editor.direction.front-back` and `editor.direction.back-front` checked by default (027); Person fields `editor.photo` (URL), `editor.name`, `editor.description` with the hint "Role, or how you know them", no direction checked (014c) | unit + UI |
| 29 | `editor.save` (and ⌘/Ctrl+Enter) is disabled until valid (basic: front and back; person: name; at least one direction, else `editor.directionsHint` "Choose at least one direction"); it posts `POST /notes {type, fields, directions}`, closes, and the list / Study pick up the change (Study reloads its queue as on iOS's `deckChanged`); a 422 shows its `detail` in `editor.error` | unit + UI |
| 30 | Editing an existing note ("Edit card" / "Edit person") fills the fields and checks its directions; save sends `PATCH /notes/{id} {fields, directions}` (only changed fields; `""` clears); `editor.delete` "Delete card" (destructive) deletes the note and closes | unit + UI |
| 31 | A photo URL shows `editor.photoPreview` (88 px circle) above the fields; none while empty | UI |
| 32 | Closing a dirty editor (`editor.close`, Esc, Back) opens "Discard changes?" with `editor.discard` and `editor.keepEditing` (focus on Keep Editing); a clean editor closes at once; closing the tab with a dirty editor triggers `beforeunload` | unit + UI |
| 33 | Deep links: loading `/app/cards` or `/app/cards/<id>` cold opens that sheet over Study; closing returns to the parent path, not out of the app; an unknown note id shows "Couldn't load this card." with a close button | UI |
| 34 | From 720 px the sheets float (640 wide, at most 760 tall, radius 20, 40 px from the window's edges) over a dimmed Study; below they fill the window | UI |
| 35 | Zero CSP violations and console errors in phase-2 tests; new testids present; `scripts/web-test.sh` passes | UI + script |
Screenshots: `web-deck-list`, `web-deck-search`, `web-deck-nomatch`, `web-deck-menu`, `web-editor-new-basic`,
`web-editor-new-person`, `web-editor-edit-person` (with preview), `web-editor-invalid`, `web-editor-discard`.

### Phase 3 — Settings and access tokens (web-engineer)
| # | Criterion (observable) | Validated by |
|---|---|---|
| 36 | `deck.settings` opens `/app/settings` (`settings.back` returns to `/app/cards`), groups in web-app.md §5's order: Account (`settings.account.email` from `GET /me` + "Signed in with Google/Apple", `settings.tokens`, `settings.signOut`); Connect an AI App (`settings.connect`, footer "Let Claude, ChatGPT or Vibe read and add cards in your deck."); Appearance (`settings.theme`); Ask AI (`settings.aiApp`); `settings.privacy` and `settings.deleteAccount` with its footer | UI |
| 37 | `settings.connect` navigates the same tab to `/connect`; the browser's Back returns to `/app/settings`, still signed in | UI |
| 38 | `settings.theme` segments `settings.theme.system`, `.light`, `.dark`, `.forest` apply at once (`data-theme` on `<html>`, none for System) and persist in `localStorage.theme`; a reload in dark/forest never paints light first (theme.js before the CSS) | UI |
| 39 | `settings.aiApp` (`<select>`: Vibe, Claude, ChatGPT, Perplexity, Grok, Copy only; default Vibe) persists in `localStorage.aiApp` and drives AC 17 | unit + UI |
| 40 | `settings.signOut` (no confirmation) calls `DELETE /oauth/session` and shows the sign-in screen; a reload stays signed out; `localStorage.theme` and `localStorage.aiApp` survive (device preferences, decision 9) | UI |
| 41 | `settings.deleteAccount` opens the alert "Delete your account?" / "Your deck, reviews, activity and feedback are deleted from the server. This can't be undone." with `settings.deleteAccount.cancel` (focused) and `settings.deleteAccount.confirm` "Delete Account"; confirm → `DELETE /me` → 204 → cookie cleared → sign-in screen, and signing in again with the same fake email starts an empty deck; a failure shows "Couldn't delete your account. Try again." (`settings.error`) and nothing changes; `localStorage.theme` and `localStorage.aiApp` survive (device preferences, decision 9) | unit + UI |
| 42 | `settings.tokens` opens `/app/settings/tokens` (030d): rows `tokens.row.<id>` with name and "Created … · Last used …/Never used · Expires …"; `scope = stats` tokens (the iOS widget's) not listed; `tokens.row.<id>.revoke` "Revoke" (destructive text button) sends `DELETE /me/tokens/{id}` and removes the row; a failure restores it with "Couldn't revoke the token. Try again." | unit + UI |
| 43 | `tokens.add` → form `tokens.name` (1–60, Create disabled while blank), `tokens.expiry` (`<select>` Never / 30 days / 90 days / 1 year, default Never: user decision 2026-11-30, as 030d amended), `tokens.create` → `POST /me/tokens {name, scope: "deck", expires_in_days}` (null for Never) → the token once in `tokens.value` (monospace) with `tokens.copy` ("Copied") and "You won't see this token again."; `tokens.done` returns to the list, which never shows the value again; 422 → "You have 20 tokens. Revoke one first."; other errors "Couldn't create the token. Try again." | unit + UI |
| 44 | The token created on the web works as a PAT (`GET /notes` with it in the e2e script) | UI (e2e) |
| 45 | Zero CSP violations and console errors in phase-3 tests; new testids present; `scripts/web-test.sh` passes | UI + script |
Screenshots: `web-settings`, `web-settings-forest` (the forest theme selected), `web-settings-delete`,
`web-tokens-list`, `web-tokens-create`, `web-tokens-created`.

### Phase 4 — Desktop from 1024 px (web-engineer)
Design: web-app.md §14 (user, 2026-12-01: "pc format should look pc native"; blind A/B §14.11). **Wide** means
`matchMedia("(min-width: 64rem)")` (1024 CSS px): one rune in `App.svelte`, which renders `Shell` (sidebar + content)
and passes `inline={wide}` to `Sheet` (§14.4). Routes, stores, API calls and behaviour don't change; below 1024 px
nothing changes. QA's desktop sizes: **1440 × 900 and 1280 × 800** (plus 1024 × 768 for the boundary), light and
dark. "Mouse" = Playwright's default pointer (`keys:` matches); "touch" = a context with `hasTouch` (it doesn't).
| # | Criterion (observable) | Validated by |
|---|---|---|
| 46 | **Layout.** At 1024, 1280 and 1440 px every signed-in route renders the shell: a 232 px sidebar (`<aside>`, hairline on its right) and the content area filling the rest. Cards, the editor, Settings and Access Tokens render inline in the content area (a `<section>`, no modal `<dialog>`, no scrim, nothing of Study behind them). At 1023 px the same routes render the phase 1–3 layout. Resizing across 1024 on any route swaps layouts without a reload, and a dirty editor keeps its field values | UI |
| 47 | **Sidebar.** Top to bottom: the brand row (still logo mark + "la carte", 52 px tall, not a link); `<nav aria-label="la carte">` with `nav.study` "Study" and `nav.cards` "Cards" with `nav.cards.count` (the number of notes, absent until the list has loaded); `nav.add` "New card"; at the bottom `nav.settings` "Settings" and `nav.account` (the email from `GET /me`, truncated). No due count anywhere in the sidebar. Every chrome glyph and the logo are 18 px | UI |
| 48 | **Nav state.** Exactly one item has `aria-current="page"`: `nav.study` on `/app/`, `nav.cards` on `/app/cards`, `/app/cards/<id>`, `/app/cards/new`, `nav.settings` on `/app/settings` and `/app/settings/tokens`. Clicking `nav.study`, `nav.cards` or `nav.settings` pushes its route (`/app/`, `/app/cards`, `/app/settings`); `nav.add` pushes `/app/cards/new`. The browser's Back and Forward walk those entries and the current item follows | UI |
| 49 | **Not rendered when wide** (absent from the DOM, not hidden): `study.deck`, `study.add`, `deck.close`, `deck.settings`, `deck.menu.cancel`, `deck.row.<id>.state`, `editor.close`, `settings.back`. The sidebar replaces them. At 1023 px and below each one is present exactly as in phases 1–3 | UI |
| 50 | **Study when wide.** The card column is centred in the content area (its centre within 1 px of the content area's centre, not the window's). The counter keeps its 44 px slot, so the card's top is the same with the bar's buttons gone. With 4 rating buttons, each `study.rate.*` is 96 px wide with 8 px gaps, so the 1 2 3 4 caps align on one grid. All caught up, No cards yet, offline, loading, the report menu, `study.shortcuts` and `study.milestones` look and behave as in phase 1 | UI |
| 51 | **Cards when wide.** A 360 px list pane and, to its right, the detail pane. The list toolbar (52 px) shows "Cards", `deck.count` "N notes · M cards" (moved from under the list) and `deck.add` "New card". Below it are `deck.search` and the rows. Line 1 of a row: front or name, with the queue label `deck.row.<id>.due` on the right. Line 2: back or description. Person rows start with a 36 px `deck.row.<id>.photo`. On `/app/cards` the detail pane shows `deck.detail.empty` "No card selected". The list toolbar and the editor toolbar share one hairline (same bottom edge) | UI |
| 52 | **Selection is the route.** Clicking `deck.row.<id>` navigates to `/app/cards/<id>`. The editor opens in the detail pane and the list stays visible. That row has `aria-current="true"`, and no other row has it. Loading `/app/cards/<id>` cold selects the row the same way. On a focused row, ↓ and ↑ move focus and selection to the next and previous row with `replace`, so `history.length` doesn't grow. Enter focuses the editor's first field. Delete or Backspace deletes, as AC 27 | UI |
| 53 | **Row menu.** Right-clicking a row opens a menu (a `popover`, no scrim) whose top-left corner is at the pointer. It holds `deck.row.<id>.edit` and `deck.row.<id>.delete` (destructive) and no Cancel. Esc or a click outside closes it with nothing done. Edit and Delete act as AC 27 | UI |
| 54 | **Editor pane.** The toolbar shows the title on the left (the strings of ACs 28 and 30), then `editor.revert` "Revert" and `editor.save` "Save" on the right. `editor.revert` is present only while the editor is dirty, and it restores the loaded note's fields and directions (a new note: empties them; the pane goes clean). `editor.save` has `disabled` while the editor is clean or invalid, and is enabled once it is dirty and valid; saving acts as ACs 29–30. The form is left-aligned under the title. On an existing note the bottom row shows "Added <date>" (`created_at`, web-app.md §5's date format) on the left and `editor.delete` "Delete card" on the right | unit (`EditorStore.revert`) + UI |
| 55 | **Leaving a dirty editor** opens "Discard changes?" (`editor.discard`, `editor.keepEditing` focused): clicking another row, any sidebar item, Esc, or Back. `editor.discard` goes on to the target. `editor.keepEditing` stays on the editor with its edits and URL. A clean editor leaves at once | UI |
| 56 | **Settings and Tokens panes.** `/app/settings` renders in the content area: a 52 px toolbar with "Settings", then the groups of AC 36, left-aligned. `/app/settings/tokens` replaces it in the same pane. Its toolbar shows `tokens.back` "Settings" (returns to `/app/settings`), "Access Tokens", and `tokens.add` on the right. The create and created-token forms and every alert (delete account, revoke, discard) stay centred dialogs, as in phases 2–3. Sign-in is unchanged | UI |
| 57 | **Desktop keys** work only when no text field has focus and no modifier is held (⌘/Ctrl shortcuts excepted). S goes to Study. D goes to Cards. N opens `/app/cards/new` in the pane and focuses `editor.front`. `/` focuses `deck.search`, and from Study it first goes to `/app/cards`. ⌘S / Ctrl+S and ⌘Enter / Ctrl+Enter save a dirty, valid editor (even from inside a field), and ⌘S never opens the browser's Save dialog (the event's `defaultPrevented` is true). Esc in an editor field moves focus to the selected row. Esc on that row, with a clean editor, goes to `/app/cards`. Study's keys (Space, Enter, 1–4, arrows, E, R, ?) act only on Study: pressing 3 on Cards sends no review | unit (`keys`) + UI |
| 58 | `?` opens `study.shortcuts` with the rows of AC 57 added. Shortcuts show ⌘ when `navigator.userAgentData?.platform ?? navigator.platform` is Apple's, and Ctrl otherwise. With a fine pointer the `N` cap shows on `nav.add` and the `/` cap shows in `deck.search` (while empty). With touch, neither cap shows | unit + UI |
| 59 | **Fine pointer vs touch.** At 1440 × 900 with the mouse, these are 32 px tall: `nav.*` items, `nav.add`, `deck.add`, `deck.search`, `editor.save`, `editor.revert`, `editor.delete`, `tokens.back`. Row-menu items are 28 px. The same screens with touch measure 44 px for all of them, with the same layout otherwise (sidebar and list pane widths unchanged). Rows are at least 44 px tall in both modes | UI |
| 60 | **Phone and 768 unchanged.** The 390 × 844 and 768 × 1024 screenshots of every phase 1–3 screen are byte-identical to those of the branch's merge base with `main` (same names, light and dark, Chromium). The phase 1–3 Playwright tests at 390 and 768 pass unmodified | UI |
| 61 | Zero CSP violations and zero console errors in phase-4 tests, in Chromium and WebKit. The new testids are present. `scripts/web-test.sh` passes, and `design-review.py --mode web` passes on the desktop renders | UI + script |
Phase 1–3 tests that run at 1440 now run against the shell. Where they use an id that AC 49 removes, they switch to
the matching `nav.*` id (web-app.md §14.12): `study.deck` → `nav.cards`, `study.add` → `nav.add`, `deck.close` →
`nav.study`, `settings.back` → `nav.cards`, `deck.settings` → `nav.settings`. `editor.close` has no replacement: the
test picks another row or presses Esc.
Screenshots at 1440 × 900 and 1280 × 800, light and dark (Chromium; WebKit at 1440 light), named as above
(`web-<screen>-<state>-<width>-<scheme>.png`): `web-study-front`, `web-study-revealed`, `web-deck-noselection`,
`web-deck-basic`, `web-deck-person`, `web-editor-dirty`, `web-editor-new-basic`, `web-deck-menu`, `web-settings`,
`web-tokens-list`. Also `web-deck-basic-1440-light-touch` (AC 59) and `web-deck-basic-1024-light` (the boundary).
These replace the phase 1–3 1440 renders of the same names.

## Screens & states
As web-app.md §5, per screen, with these precisions:
- **Sign-in**: both buttons always shown (a server without Apple answers `temporarily_unavailable`, AC 3). A
  signed-out deep link keeps its path for after sign-in.
- **Study** in phase 1 has no Settings entry (Settings is reached from Cards, as on iOS).
- **Sheets** are `<dialog>`s opened with `showModal()` (web-app.md §6 note); their open state comes from the route.
- **Copy**: every string comes from the iOS screens (specs cited) unless this spec gives a web-only one ("This
  sign-in isn't available on this server.", "Couldn't load this card.").

## Svelte shape (instead of TCA)
- `App.svelte`: `auth` (`unknown | signedOut(message?) | signedIn`), the route, the theme attribute; renders SignIn
  or Study + the route's sheet.
- `lib/` pure modules (no DOM, no Svelte; vitest): `pkce`, `session` (token, refresh, lock), `api` + `types`,
  `router` (`parse`, `navigate`, `replace`, back-or-parent), `ladder` (port of iOS `Ladder`, 021's fixtures as
  tests), `cardText` (017 tier + axis from character count and a measured line count), `queueLabel` (028),
  `keys` (key → command, keyup commit, held-arrow relabel), `askAI` (`AskText` + `AIApp.link` ports), `format`
  (relative dates as iOS).
- `state/*.svelte.ts` stores, one class per screen, `$state` fields and plain methods, `api` injected:
  - `StudyStore`: `phase: loading|studying|caughtUp(nextDue)|empty|offline`, `cards`, `isRevealed`, `isReviewing`,
    `ladder`, `notice`, `editing: {side, draft}|null`, `isReportMenuShown`, `reportComment`, `heldArrow`;
    `load()`, `reveal()`, `rate(r)`, `startEdit(side)`, `saveEdit()`, `cancelEdit()`, `report(reason, comment?)`,
    `ask()`, `photoFailed()`, `deckChanged()`.
  - `DeckStore`: `notes`, `query`, `phase`, `delete(id)`; `EditorStore`: `type`, `fields`, `directions`, `original`,
    `isDirty`, `isValid`, `save()`, `delete()`; `SettingsStore`: `me`, `theme`, `aiApp`, `signOut()`,
    `deleteAccount()`; `TokensStore`: `tokens`, `created`, `create()`, `revoke(id)`.
- Phase 4: `App.svelte` adds the `wide` rune and renders `Shell.svelte` (sidebar + content) when it is true;
  `Sheet.svelte` gets an `inline` prop (a `<section>` instead of the modal `<dialog>`); `EditorStore` gets
  `revert()`; `NoteRow` a `wide` variant (web-app.md §14.4–14.8).
- Parent/child: sheets report changes upward with callbacks (`onSaved`, `onDeleted` → `study.deckChanged()`), the
  delegate pattern of the app. Components own markup and recipes only; logic sits in stores and `lib/`.

## Accessibility identifiers (`data-testid`, the iOS ids)
Playwright's default `data-testid`. Names follow the iOS `accessibilityIdentifier`s exactly where iOS has the
element (this replaces web-app.md §5's illustrative `study.forgot`/`study.gotIt`).
- Shell (phase 4, wide only): `nav.study`, `nav.cards`, `nav.cards.count`, `nav.add`, `nav.settings`, `nav.account`.
- Sign-in: `signIn.apple`, `signIn.google`, `signIn.error`, `signIn.privacy`.
- Study: `study.deck`, `study.add`, `study.remaining`, `study.milestones`, `study.milestone.atRisk|reviews|newDone|new`,
  `study.milestoneNotice`, `study.reportNotice`, `study.card`, `study.front`, `study.back`, `study.frontField`,
  `study.backField`, `study.editError`, `study.photo`, `study.answerHint`, `study.reveal`,
  `study.rate.again|hard|good|easy`, `study.report.ask|wrong|drop|doubt|rephrase|other`, `study.report.comment`,
  `study.report.send`, `study.report.cancel`, `study.message`, `study.nextDue`, `study.retry`, `study.logo`,
  `study.shortcuts` (the `?` sheet).
- Cards: `deck.close`, `deck.settings` (phase 3, AC 36), `deck.add`, `deck.search`, `deck.row.<noteId>`,
  `deck.row.<id>.due` (queue label), `deck.row.<id>.state` ("N directions", 2+ cards only), `deck.row.<id>.photo`,
  `deck.row.<id>.edit`, `deck.row.<id>.delete`, `deck.menu.cancel` (closes the row menu), `deck.message`,
  `deck.error` (delete failure), `deck.retry`, `deck.count`, `deck.detail.empty` (phase 4, wide only).
- Editor: `editor.close`, `editor.save`, `editor.type` (segments `editor.type.basic|person`), `editor.<field>`
  (`front`, `back`, `photo`, `name`, `description`), `editor.photoPreview`, `editor.direction.<prompt>-<answer>`
  (`front-back`, `back-front`, `photo-name+description`, `name-photo+description`, `description-name+photo`, as iOS: answer
  fields in name, photo, description order), `editor.directionsHint`, `editor.error`, `editor.message` (note load
  failure), `editor.retry`, `editor.delete`, `editor.discard`, `editor.keepEditing`, `editor.revert` (phase 4, wide only).
- Not rendered when wide (AC 49): `study.deck`, `study.add`, `deck.close`, `deck.settings`, `deck.menu.cancel`,
  `deck.row.<id>.state`, `editor.close`, `settings.back`.
- Settings: `settings.back`, `settings.account.email`, `settings.tokens`, `settings.signOut`, `settings.connect`,
  `settings.theme` (+ `.system|.light|.dark|.forest`), `settings.aiApp`, `settings.privacy`,
  `settings.deleteAccount`, `settings.deleteAccount.confirm`, `settings.deleteAccount.cancel`, `settings.error`.
- Tokens: `tokens.back`, `tokens.add`, `tokens.row.<id>`, `tokens.row.<id>.revoke`, `tokens.name`, `tokens.expiry`,
  `tokens.create`, `tokens.cancel`, `tokens.value`, `tokens.copy`, `tokens.done`, `tokens.error`.

## Docs changed with this spec
- `docs/architecture.md`: a "Web app (`web/`)" section, the `/app` and `/oauth/session` rows in the REST table, the
  `la-carte-web` client and first-party set in "Accounts and auth", the public paths, the contract rule (decision 9).
- `docs/design/web-app.md` §10: the open questions marked answered (user, 2026-11-30), pointing here; §5's id
  sentence points to this spec's list.
- `docs/specs/backlog.md`: rows #80 (this spec) and #81 (web activity log).
- Left to their owners: `docs/ci-cd.md` (cicd-lead), `docs/deploy.md` (build context; api-engineer),
  `docs/testing.md` (web tests; qa-validator), `CLAUDE.md` + agent files (instructions-keeper, decision 11).

## Out of scope
- The 96-dot rating drag (spec 019) at any width (user). Haptics.
- The activity log (029) from the web: backlog #81 (needs an `app_version`/`os` story for browsers).
- A providers discovery endpoint (hiding Apple on servers without it); the widget; share sheets; native Ask AI
  handoffs (the web opens the AI app's web page).
- PWA / offline / service worker / install banner; push notifications; Trusted Types (`require-trusted-types-for`,
  a hardening step once Svelte's output is checked against it).
- Server-side rendering, SvelteKit, a separate static host or subdomain, CORS on REST.
- Localisation, text-size and VoiceOver test passes (project rule until release); accessibility basics stay in (AC 23).
- Undo, stats, multiple decks, import: nothing the iOS app lacks (web-app.md §9).
- Rate limiting of `/oauth/session*` (with backlog #61's).
