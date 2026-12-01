# QA: 036 PostHog analytics (server events, MCP tool usage, site and web page views, log export)

Verdict: PASS
Date: 2026-12-01 · branch `posthog-api` @ f1cf383 (includes the review fixes 73dd415 web and f1cf383 API)
Browsers: Playwright Chromium + WebKit (desktop)
Runs: `qa/screenshots/036/` (Playwright logs in `logs/`), `qa/screenshots/036/web-privacy/` (privacy renders)
Commands: `scripts/api-test.sh` (✅ ruff, 934 pytest, fake sign-in) · `scripts/web-test.sh` (✅ 285 vitest, build,
lint:design) · `scripts/web-e2e.sh 036` (✅ 218 passed, full web suite, both browsers) ·
`scripts/web-render.sh --only privacy --width 390,1280x900` + `design-review.py --mode web` (✅ 4/4 PASS) ·
live-ish capture run (✅, below). No iOS change in this spec, so no XCUITest run.

## New tests
- `web/e2e/analytics.spec.ts`:
  - `analytics_on` (AC 16): an `analytics` API with `LA_CARTE_POSTHOG_KEY=phc_test` and host
    `https://posthog.invalid`; every request to a PostHog-like host is intercepted (`context.route`) and its body
    decoded (gzip / base64 / JSON). Flow: sign in through the UI (passes `/app/callback?code=…`), study a card,
    search a sentinel query, open the note (`/app/cards/<id>`), edit and save it. Asserts: config and CSP
    `connect-src 'self' https://posthog.invalid`; posthog-js chunks load; every request goes to the configured host and
    only to an event-ingestion path (no `/flags`, `/decide`, `/array/<key>/config`); only `$pageview` / `$web_vitals`,
    each with `app: "la-carte"`; `$pathname` is a route template and `$current_url` = origin + template; seen
    `/app/`, `/app/cards`, `/app/cards/:id`; no body (any request) contains the card text, query, edited text, note or
    card ids, email, PAT, access token, `code=`, `state=` or an `/app/…?` URL; cookies = `lc_web` only; no `ph_` /
    `__ph` / `posthog` key in `localStorage` / `sessionStorage` (both were empty).
  - `analytics_callbackStart` (AC 16, manager's extension): start on
    `/app/callback?code=CODESENTINEL42&state=STATESENTINEL42&iss=…`; the sign-in error shows; every request to the
    host is event ingestion and holds neither value nor `code=` / `state=` / `iss=`.
  - `analytics_off` (AC 17): main API, no key: `{"posthog": null}`, CSP `connect-src 'self';`, same flow, zero
    requests to any PostHog host, every request to the API's own origin, only the entry `index-*.js` loaded (the lazy
    posthog-js / web-vitals chunks never fetched), no cookie but `lc_web`, no `ph_` storage.
  - Every test also runs under helpers.ts's automatic guard: zero CSP violations, zero console errors.
- `scripts/web-e2e.sh`: a fourth API, `analytics` (`E2E_ANALYTICS_URL`), with the key and the `.invalid` host.
- Test-environment note: posthog-js drops every event when `navigator.webdriver` is true (its bot filter, a
  `console.warn` only). The AC 16 contexts hide that flag with an init script so the real capture path runs. Without
  it, a first run saw zero events.
- Sensitivity check: against the pre-fix commit d4ec4dc, the original assertions passed. The `/flags` request there held
  only `$lib`/`$lib_version` in this flow. The ingestion-path-only assertion added afterwards would have failed on
  d4ec4dc (it sent `/flags/?v=4` and `/array/phc_test/config`), and passes on HEAD (only `/e/`).

## Live-ish check (local API, real PostHog Python client and OTLP exporter)
Ran a local API with `LA_CARTE_POSTHOG_KEY=phc_test` and `LA_CARTE_POSTHOG_HOST` set to a local capture server
(uvicorn ASGI app that records and decompresses every request). Flow: fake sign-in (`api-fake-signin.sh`), add a
basic note and a person note whose fields and photo URL hold `ZEBRA-7-SENTINEL`, review, search `?query=<sentinel>`,
report with the sentinel as comment, MCP `add_notes` with the sentinel as an invalid `type` (the caller still gets
its error), MCP `find_notes` with the sentinel query, MCP `send_feedback` with the sentinel, then `/connect`,
`/connect/claude`, `/`, `/privacy` with `?q=<sentinel>` and a sentinel Referer, then graceful shutdown.
- Captured: `/i/v1/analytics/events` (1 batch: 4 `$pageview`, 3 `$mcp_tool_call`, 2 `notes_added`, 1 `signed_in`,
  1 `review_rated`) and `/i/v1/logs` (2 batches, OTLP protobuf).
- Sentinel (any case), the user's email, the PAT, `query=`: **0 matches** in any captured body. Not in the API's
  stdout log either.
- `$mcp_tool_call` for the bad argument: `$mcp_error_type: ValidationError`, `$mcp_error_fields: ["notes.*.type: enum"]`,
  `$mcp_client_name: "personal token"`, `$mcp_user_agent: "qa-agent/1.0"`, `auth: token`. No `$mcp_parameters` or
  `$mcp_response`.
- `$pageview`s: `$current_url` without query, `$referrer: "https://ref.example"` (origin only), a fresh UUID
  `distinct_id` each.
- Exported access lines: paths only, no query, no client address (no `127.0.0.1:<client port>`). The only IP-like
  string in the logs is the server's own listen address in uvicorn's startup line.

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1 | PASS | `test_no_key_no_client_no_exporter_no_request`: socket/DNS guard on any "posthog" target, client and exporter constructors refused, full flow incl. MCP, site pages, `DELETE /me`; `test_an_empty_key_is_unset`. AC 17 E2E agrees in a browser |
| 2 | PASS | `test_config_with_a_key_is_public_and_cached` (no token, `Cache-Control`), `test_the_host_can_be_overridden` (env); E2E reads `{"posthog":{"key":"phc_test","host":"https://posthog.invalid"}}` |
| 3 | PASS | `test_review_rated_by_source`: ios / mcp / token with `has_confidence` |
| 4 | PASS | `test_notes_added_counts_never_content`: MCP 2 notes, 1 duplicate → `count 1, cards 2, skipped 1, types ["basic"]`. The REST side is asserted on a non-duplicate call only (minor gap, the same code path) |
| 5 | PASS | `test_signed_in_and_account_deleted`: fake/web/true then false; `account_deleted` with provider |
| 6 | PASS | `test_daily_salted_ids` (injected clock across UTC midnight, user id / hex / sha256 checks, UUID page views, `process_person_profile` + `app`) |
| 7 | PASS | `test_no_card_text_email_token_or_query_leaves` (fields, photo, search, report, feedback, failed MCP validation, logged exception, access log; IP check added in f1cf383) + the live-ish capture run above |
| 8 | PASS | `test_mcp_tool_call_events`, `test_a_dict_key_is_never_an_error_field`, `test_mcp_replies_are_unchanged_by_counting` (byte-for-byte replies with key on/off) |
| 9 | PASS | `test_site_page_views`: 5 paths, Referer origin only, own-site Referer dropped, HEAD / Googlebot / css / health none, HTML identical with the key off |
| 10 | PASS | `test_app_csp_allows_posthog_only_with_a_key`; E2E checks the live header both ways |
| 11 | PASS | `test_logs_are_exported_without_exception_messages` (in-memory exporter, `service.name`, `app`, type + stack, no message); live run shows OTLP batches arriving |
| 12 | PASS | `test_privacy_page_says_what_is_counted`; text read on the renders below |
| 13 | PASS | vitest (`web/tests`), green in `scripts/web-test.sh`; AC 17 E2E: chunks never fetched |
| 14 | PASS | vitest, green |
| 15 | PASS | vitest, green; E2E confirms the templates on the wire |
| 16 | PASS | `analytics_on` + `analytics_callbackStart`, Chromium and WebKit (`qa/screenshots/036/logs/playwright.log`, lines `AC16 …`) |
| 17 | PASS | `analytics_off`, Chromium and WebKit |
| 18 | n/a (manual) | After deploy with the owner (spec: manager) |

## Visual review
`web-privacy` (spec "Screens & states"): `qa/screenshots/036/web-privacy/privacy-390-{light,dark}-unset.png`,
`privacy-1280x900-{light,dark}-unset.png`, full pages. The new "Usage statistics and server logs." paragraph matches
the spec text. "There are no ads and no tracking." is in place. The PostHog sentence is in "Who can see it" and
"usage statistics as above." in "How long". The paragraph follows the page's bold run-in style. Nothing overflows and
the light and dark themes are both correct. `design-review.py --mode web`: 4/4 PASS (contrast ≥ 5.03, no overflow, no
broken image). Text sizes and VoiceOver deferred (docs/testing.md).

## Observations (not blocking)
1. Exported access-log lines keep resource ids in paths (`POST /cards/<uuid>/review`). No text, query or IP, and
   decision 10 only asks for query stripping. Worth a conscious yes from the architect, since logs now leave the
   server.
2. On the wire (posthog-python 8, capture v1), `process_person_profile: false` travels in each event's `options`,
   not as a `$process_person_profile` property. The fake client records both. That PostHog honours it can only be
   seen in AC 18.
3. Signing in produces two `/app/` page views (the page loads before and after the provider round trip). This is
   expected with `history_change`.
4. No `$web_vitals` event arrived within the test's window. They are allowed, not required, and the assertions cover
   them if they come.

## Bugs
None open. The two review leaks (access-log IP, posthog-js `/flags`) were fixed in f1cf383 / 73dd415 and are covered
by pytest and by the ingestion-path assertion above.

Tooling request: a reusable local "PostHog capture" fixture (ASGI recorder plus a decoder for capture-v1 and OTLP
bodies) under `scripts/` for live-ish privacy checks. Today it is hand-written per run. A plain
`http.server` on this Mac never accepted connections from the sandbox, so it had to be uvicorn.
