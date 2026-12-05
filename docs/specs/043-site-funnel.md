# 043 — Site funnel: cookieless posthog-js on the site, named steps, web sign-in

Status: ready
Owners: api-engineer (043a: site HTML/JS, CSP, privacy text, server page views removed) ∥ web-engineer (043b:
`web_signed_in` in `/app`) → code-reviewer → qa-validator (Playwright) → secrets-guard before the push; the manager
shows the new `/privacy` text and the landing's new link to the user before deploy, then switches PostHog's
cookieless tracking on and creates the funnel (below).
Depends on: 036 (merged). Touches `api/src/la_carte_api/{site.py,app.py,analytics.py}`, `site/*.html`, new
`site/analytics.js` + `site/vendor/`, `api/tests/{test_site.py,test_analytics.py}`, `docs/architecture.md` ("Web
pages" and "Analytics" paragraphs); `web/src/lib/analytics.ts`, `web/src/App.svelte`, vitest; `web/e2e/**` (QA).
Amends: 036 decision 5 (the `$pageview` row), 7 (server-side site page views: dropped), 11 ("site pages count
server-side"), AC 9 and AC 12; 030h decision 1 ("no JavaScript, no analytics") and 033c/033d's "no network" for
`copy.js` pages (the site now runs one more same-origin script that talks to PostHog when the key is set).
Design reference: none new; the landing's added link reuses the `.store-soon` text style (`site.css`).

## Goal
The developer sees a real funnel in PostHog, the way PostHog is meant to be used: a visitor lands on `/`, clicks
the App Store badge or goes to connect their AI, copies the connector URL or opens the web app, and signs in on the
web. Still no cookie, no device storage, no banner, no card text, no token.

## User stories
- As the developer, I open one PostHog funnel and see how many landing visitors reach each step, and where they drop.
- As the developer, I see which AI client visitors pick on `/connect` and what they copy.
- As a visitor, the site stores nothing on my device and `/privacy` says exactly what is counted.

## Research (2026-12-05, read-only)
- Today: site page views are queued server-side by `page_route` (`app.py`) with `analytics.pageview` and a fresh
  UUID each (036 decision 3), so no two events share an id and no funnel is possible. `/`, `/privacy`, `/support` send
  no CSP; `/connect*` send `CONNECT_CSP` (`script-src 'self'`, `connect-src 'none'`) and run `/site/copy.js`.
- The landing has no link to `/app` today.
- PostHog cookieless mode (`cookieless_mode: 'always'`) computes the distinct id on PostHog's side from a daily
  rotating salt, the IP, the User-Agent and the host. Site and `/app` share one host, so a visitor's site events and
  `/app` events share an id for that day: the funnel joins with no `identify` and nothing stored. The server's
  `signed_in` uses our own HMAC id (036 decision 3), so it can't join: a client event is needed (decision 6).
- posthog-js `1.456.2` (pinned in `web/package.json`) ships `dist/array.no-external.js` (445 KB, 133 KB gzip, sets
  `window.posthog`, never loads code from PostHog's CDN). It supports `cookieless_mode`, `persistence: 'memory'`,
  `autocapture.{dom_event_allowlist,element_allowlist,element_attribute_ignorelist}`, `capture_copied_text`,
  `capture(..., { send_instantly, transport })`, and filters bot User-Agents itself (`opt_out_useragent_filter`
  default false). It holds no `phc_`/`phx_` string.

## Decisions
1. **posthog-js vendored, same origin.** `api/src/la_carte_api/site/vendor/posthog-<version>.js` is
   `posthog-js/dist/array.no-external.js` copied byte for byte from `web/node_modules` at the version pinned in
   `web/package.json`, plus `site/vendor/LICENSE-posthog-js` (posthog-js's LICENSE as shipped: Apache-2.0 AND MIT;
   upstream has no NOTICE). Served at `/site/vendor/posthog-<version>.js` (`text/javascript`, `Cache-Control: public,
   max-age=86400`; the version in the name busts caches). A pytest pins the two versions together, so bumping
   posthog-js in `web/` fails the API tests until the file is re-copied. No CDN, no build step for the site.
   (Rejected: a Vite entry in `web/` for the site: couples the site to the web build and to hashed names; a reverse
   proxy: still backlog #90.)
2. **Rendered only when the key is set.** `render_pages` gets a `{{{analytics}}}` placeholder in every page's
   `<head>` (all five templates). Key unset: empty, so the HTML is exactly today's (plus decision 7's ids/attributes).
   Key set:
   `<script src="/site/vendor/posthog-1.456.2.js" defer></script><script src="/site/analytics.js" data-key="phc_…"
   data-host="https://eu.i.posthog.com" defer></script>` (values HTML-escaped; the same `posthog_key`/`posthog_host`
   that `GET /analytics/config` answers, read at startup like every placeholder, so no extra request and no flash).
   `defer` keeps the order: posthog-js, then ours.
3. **`site/analytics.js` (ours, plain JS, no build, ≤ 80 lines).** Reads `document.currentScript.dataset`; returns
   if `window.posthog` is missing. Calls `posthog.init(key, options)` with 036 decision 8's privacy options
   (`cookieless_mode: 'always'`, `persistence: 'memory'`, `person_profiles: 'never'`,
   `disable_session_recording: true`, `enable_heatmaps: false`, `capture_exceptions: false`,
   `capture_dead_clicks: false`, `disable_surveys: true`, `disable_external_dependency_loading: true`,
   `advanced_disable_flags: true`, `disable_product_tours: true`, `disable_conversations: true`,
   `disable_web_experiments: true`, `capture_pageleave: false`, `capture_performance: false`) and the site's own:
   - `capture_pageview: true` (each site page is a full load);
   - `autocapture: { dom_event_allowlist: ['click'], element_allowlist: ['a', 'button'],
     element_attribute_ignorelist: ['href', 'src', 'srcset', 'data-copy', 'data-share'] }`,
     `capture_copied_text: false`, `rageclick: false`, `mask_all_text: false` (link and button labels are site copy);
   - `before_send` (decision 4).
   Then one capture-phase `click` listener on `document`: the nearest `[data-attr]` ancestor of the target sends
   `posthog.capture(el.dataset.attr, props, { send_instantly: true, transport: 'sendBeacon' })` (most of these
   clicks navigate away), where `props` holds only the element's `data-client`, `data-what`, `data-setup`,
   `data-placement` values that are present. It never reads `textContent`, `href` or a `<code>` block.
   `copy.js` is unchanged (it still makes no request).
4. **Site `before_send`: allowlist and scrub.** Keeps only `$pageview`, `$autocapture` and decision 5's event names;
   drops everything else (`$pageleave`, `$rageclick`, `$dead_click`, `$copy_autocapture`, `$exception`,
   `$web_vitals`, `$identify`, `$set`…). On kept events: adds `app: "la-carte"`; deletes `$external_click_url`;
   rewrites every string property that is an http(s) URL or starts with `/` to origin + path, no query, no `#`
   fragment (`/connect/claude#phone` → `/connect/claude`; per-user data only ever lives in `/connect` fragments,
   033d); a referrer (`$referrer`, `$initial_referrer`) from another origin becomes its origin only. Applies to
   `$set` / `$set_once` too, like 036's web `scrub`.
5. **Named steps** (one event per meaningful click; `data-attr` = the event name, so the attribute is also stable
   for PostHog actions):

   | Event | Element(s) | Properties |
   |---|---|---|
   | `app_store_clicked` | landing badge `a.store` (`id="app-store-link"`) | — |
   | `web_app_opened` | landing's new "Or use it in your browser" link to `/app/` (`id="web-app-link"`) | — |
   | `connect_clicked` | landing's "How to connect" (`id="connect-link"`) and footer "Connect" (`id="footer-connect"`) | `placement`: `features` \| `footer` |
   | `connect_client_chosen` | every `/connect` tile (`tile-<slug>[-phone]`) | `client`: slug, `setup`: `phone` \| `computer` |
   | `connector_copied` | every `[data-copy]` control on `/connect` and `/connect/<slug>` (Copy buttons, "Copy URL and open", "Copy command") | `client`: slug or `other`, `what`: `url` \| `command` \| `config` \| `token_config`, `setup` |
   | `connector_opened` | primary links that open the client without copying ("Add to Claude", "Add to VS Code", "Add to Cursor", phone "Open …", "Add it in the browser" / "Open it in the browser") | `client`, `setup` |
   | `connect_page_shared` | every `[data-share]` button ("Send this page to your computer") | `client` (slug or `home`), `setup: phone` |

   The attributes are rendered by `site.py` / the templates from values it already has (slug, setup, which code
   block), never from user input. Internal links between site pages (Phone/Computer segments, "All apps", footer
   Privacy/Support) get no `data-attr`: autocapture and page views cover them.
6. **Web app joins the funnel with `web_signed_in`.** Needed: the server's `signed_in` carries our HMAC id, not
   PostHog's cookieless id. In `App.svelte`, right after `session.exchange` succeeds on `/app/callback`, the app
   calls `track("web_signed_in")` from `analytics.ts`. `track(name)` waits for `startAnalytics` (the callback runs
   while posthog-js may still be loading) and is a no-op when analytics is off or failed. `before_send`'s `kept` set
   gains `web_signed_in`; no properties beyond `app` (the provider is on the server event). Its own name, not
   `signed_in`, so server and client events never mix in one step. **`/app` autocapture stays off**: the funnel needs
   only this event, and nothing in `/app` is clicked-and-captured, so card text can't leak by construction.
7. **Landing link to the web app** (the only visible change): under the App Store badge (or the "Coming soon"
   text), one line `<p class="store-soon"><a id="web-app-link" data-attr="web_app_opened" href="/app/">Or use it in
   your browser</a></p>`. Copy can be polished by marketing; the id and `data-attr` stay.
8. **Server-side site page views dropped.** `page_route` no longer captures; `analytics.pageview`,
   `counted_view` and `BOTS` go (and their tests). 036 decision 7 is void: the client sends `$pageview`, bots are
   dropped by posthog-js's User-Agent filter, and a visitor without JavaScript or with an ad blocker is not counted
   (accepted, backlog #90).
9. **CSP on every site page.** `SITE_CSP = "default-src 'none'; script-src 'self'; style-src 'self'; img-src
   'self'; media-src 'self'; connect-src <c>; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"` where
   `<c>` is the PostHog host's origin when the key is set, else `'none'`. `/`, `/privacy`, `/support` now send it (they
   sent none); `/connect*` keep their other headers (`Referrer-Policy`, `Permissions-Policy`, `nosniff`) and get the
   same CSP (today's `CONNECT_CSP` + `media-src` and the conditional `connect-src`). Built once at startup in
   `site.py`, like the `/app` CSP (036 decision 9).
10. **Privacy wording.** In `privacy.html`, replace "The website sets no cookies; …" with:
    > The website and the web app use PostHog's script, served from this site, to count pages viewed and buttons
    > clicked (for example the App Store link, a Copy button or the app you pick on Connect), never what you type or
    > copy. It sets no cookie and stores nothing on your device: PostHog groups one day's visits with a code it
    > computes from your IP address and browser, which it doesn't keep and which changes every day. Signing in an
    > AI agent uses one cookie for the length of that sign-in only. The web app (`/app`) keeps you signed in with
    > one strictly necessary cookie that holds your session only, and stores your theme and Ask AI app choice in
    > your browser; nothing else.

    In the "Usage statistics" paragraph, "pages viewed on this site and in the web app" becomes "pages viewed and
    buttons clicked on this site, pages viewed in the web app". `site.py`'s `PRIVACY` note on `/connect*` becomes
    "No forms, no cookies. We count visits and clicks anonymously. ". "Last updated" = deploy date.

## PostHog setup (manager, via the PostHog MCP, after deploy)
1. Project setting **cookieless tracking: on** (currently off; posthog-js drops events in `cookieless_mode:
   'always'` without it). Shared project: the other app's settings are otherwise untouched.
2. Two actions: **"la-carte site: intent"** = `app_store_clicked` OR `connect_clicked` OR `connect_client_chosen`;
   **"la-carte site: activation"** = `connector_copied` OR `connector_opened` OR `web_app_opened`.
3. One funnel insight **"la-carte site funnel"**, filter `app = la-carte`, conversion window 1 day (cookieless ids
   rotate daily), ordered steps: (1) `$pageview` where `$pathname = /` → (2) action "site: intent" → (3) action
   "site: activation" → (4) `web_signed_in`. The App Store branch naturally ends at step 2 (the iOS sign-in is on
   another device and is not linked).

## Acceptance criteria
| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | Key unset: no site page contains `posthog` or `analytics.js`; every page's CSP has `connect-src 'none'` | pytest |
| 2 | Key `phc_test`: every site page (`/`, `/privacy`, `/support`, `/connect`, `/connect/claude`) has exactly the two `<script defer>` tags of decision 2, in that order, with `data-key="phc_test"` and the host; the only `<script>` tags are those plus `/site/copy.js` on `/connect*` | pytest |
| 3 | `GET /site/vendor/posthog-<v>.js` → 200, `text/javascript`, `max-age=86400`, where `<v>` equals `posthog-js` in `web/package.json`; `GET /site/analytics.js` → 200 `text/javascript`; `site/vendor/LICENSE-posthog-js` exists | pytest |
| 4 | Every site page sends decision 9's CSP: `connect-src https://eu.i.posthog.com` with the key, `'none'` without; `/connect*` still send `Referrer-Policy: no-referrer` and the `Permissions-Policy` | pytest |
| 5 | With the key and a recording fake client, `GET` of each site page (any User-Agent) queues no `$pageview`; `analytics.pageview` / `counted_view` no longer exist | pytest |
| 6 | Decision 5's attributes are rendered: `a.store` has `data-attr="app_store_clicked"`; `#web-app-link` has `href="/app/"` and `data-attr="web_app_opened"` (shown with or without an App Store URL); `#connect-link` / `#footer-connect` have `connect_clicked` + `placement`; every `/connect` tile has `connect_client_chosen` + its `data-client` + `data-setup`; every `[data-copy]` has `connector_copied` + `data-client`, `data-what`, `data-setup`; every `[data-share]` has `connect_page_shared`; no `data-*` value contains `/mcp` or `://` | pytest |
| 7 | `/privacy` contains "PostHog's script, served from this site", "buttons clicked", "never what you type or copy", "sets no cookie", "stores nothing on your device", "changes every day", "14 days"; it no longer contains "The website sets no cookies"; `/connect` pages say "We count visits and clicks anonymously" (replaces 036 AC 12) | pytest |
| 8 | Web: `track("web_signed_in")` called before `startAnalytics` finishes is captured once it has started; with config `null` or a failed fetch it does nothing and imports nothing | vitest |
| 9 | Web: `beforeSend` keeps `web_signed_in` (with `app`), still drops `$autocapture`; `posthogOptions` still has `autocapture: false` | vitest |
| 10 | E2E, analytics API (`phc_test`, host `https://posthog.invalid`, intercepted; `LA_CARTE_APP_STORE_URL` set to a fake `https://apps.apple.com/app/id0000000000`): opening `/` sends a `$pageview` for `/` with `app: "la-carte"`; clicking the App Store badge sends `app_store_clicked` (navigation to apple.com blocked by the test) | UI (Playwright) |
| 11 | E2E: `/` → "How to connect" → the Claude tile → "Copy" on the URL block → the "Add to Claude" link sends, in order, `connect_clicked` (`placement: features`), `$pageview` `/connect`, `connect_client_chosen` (`client: claude`), `$pageview` `/connect/claude`, `connector_copied` (`client: claude`, `what: url`), `connector_opened` (`client: claude`); every event's `distinct_id` is posthog-js's cookieless placeholder `$posthog_cookieless` (PostHog computes the real id), never another id | UI (Playwright) |
| 12 | E2E: `/` → "Or use it in your browser" → fake sign-in sends `web_app_opened`, a `$pageview` of `/app/`, and `web_signed_in` | UI (Playwright) |
| 13 | E2E, **no leaks**: across ACs 10–12 plus every Copy/Share/primary control on `/connect/claude`, `/connect/chatgpt`, `/connect/claude-code` and `/connect` (both setups), no PostHog request body contains the page's MCP URL, `/mcp`, `LA_CARTE_TOKEN`, `claude.ai/`, `chatgpt.com`, `vscode:`, `apps.apple.com`, a `?` query of a site URL, a `#phone`/`#computer` fragment, or any `$copy_autocapture`/`$pageleave`/`$rageclick` event; only `/e`-style ingestion endpoints are called (036 E2E's `ingestion` rule) | UI (Playwright) |
| 14 | E2E, **no storage**: after ACs 10–12, no cookie except `lc_web`, and no `localStorage`/`sessionStorage` key starting with `ph_` or containing `posthog`; no CSP violation or console error on any site page (helpers' guard) | UI (Playwright) |
| 15 | E2E, key unset (main API): no request to any PostHog host and no `/site/vendor/` or `/site/analytics.js` request while visiting the five site pages and clicking the App Store badge, a tile and a Copy button | UI (Playwright) |
| 16 | 036's `/app` E2E (ACs 16, 17) still pass unchanged (amended 2026-12-05: web_signed_in allowed) | UI (Playwright) |
| 17 | After deploy (manager): cookieless tracking is on; the funnel insight shows step 1 counts from real visits and at least the owner's own pass through steps 1–4 on the web | manual |

## Screens & states
One visible change: the landing's "Or use it in your browser" line. QA captures `site-landing` (iPhone width +
desktop, light + dark) and `web-privacy` (same) after the text change.

## TCA shape (iOS)
None.

## API / MCP changes
- No REST/MCP endpoint or JSON change (`GET /analytics/config` unchanged). New static routes
  `/site/analytics.js` and `/site/vendor/posthog-<version>.js`.
- Server event `$pageview` removed (036 decision 5's table). No change to `web/src/lib/types.ts`, `api.ts` or decoding
  tests (no contract change).

## Accessibility identifiers (HTML `id`s, stable for Playwright)
`app-store-link` (badge), `web-app-link`, `connect-link`, `footer-connect`; existing `tile-<slug>[-phone]`,
`<slug>-link[-phone]`, `<slug>-copy`, `send-phone`, `<slug>-send-phone` stay. `data-attr` values: decision 5.

## Phases (both start now, separate worktrees; no key needed)
- **043a, api-engineer** (`api/**`, `docs/architecture.md`): vendor file + license, `analytics.js`, placeholder,
  attributes, `SITE_CSP`, drop server page views, privacy text, pytest ACs 1–7. Before merge, open
  `/connect/claude` with the key set in a local browser once to see `connect-src` allow the host (QA's E2E is the
  real check).
- **043b, web-engineer** (`web/**` except `e2e/`): `track`, `kept` + `web_signed_in`, the call in `App.svelte`,
  vitest ACs 8–9.
- **QA** after both merge: ACs 10–16 in `web/e2e/` (`scripts/web-e2e.sh`'s analytics API also needs
  `LA_CARTE_APP_STORE_URL`), screenshots above.
- **secrets-guard** before the push (a vendored third-party file and a key placeholder land in the public repo).
- **Deploy**, then the manager does "PostHog setup" and AC 17.

## Out of scope
- iOS events (#89), linking the App Store click to the iOS sign-in, unique visitors across days.
- Autocapture in `/app`, heatmaps, session replay, web vitals on the site, surveys, feature flags.
- A reverse proxy against ad blockers (#90); counting visitors without JavaScript.
- Dashboards beyond the one funnel.
