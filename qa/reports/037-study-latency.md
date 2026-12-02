# QA: 037 Study latency

Verdict: **PASS** (re-validation of 21a9ec7: bug 1 fixed, see "Re-validation" below)
Date: 2026-12-02 · Simulator: iPhone 17 Pro / iOS 27 · Branch `study-latency` @ 21a9ec7 (first run @ 9cbb803)
Runs: `qa/screenshots/037b-e2e/` (live, re-validation), `qa/screenshots/037-e2e/` (live, first run),
`qa/screenshots/037-mock/` (Study regression)

## Re-validation @ 21a9ec7 (route templates for OAuth/mount routes; `uvicorn.access` no longer exported)
- `scripts/e2e.sh 037b-e2e` ✅ 13 passed, 0 failed, 0 skipped (2.4 min), including
  `StudyLatencyUITests/testStudyLatency_loggedAndForwarded_liveAPI`
- `scripts/api-test.sh` ✅ 960 passed, fake sign-in OK
- **Route templates (bug 1)**, `037b-e2e/logs/api/api.log` (the e2e sign-in): `GET /authorize 302`,
  `GET /oauth/fake/authorize 302`, `GET /oauth/callback 302`, `POST /token 200`, `POST /me/tokens 201`; 0 `unmatched`
  in `api.log`, `api-empty.log`, `api-activity.log`. The only `unmatched` in the run is `api-latency.log`'s
  `GET unmatched 404` for the test's deliberate `GET /no-such-route`.
- **Supplementary run** (fake-provider API with `phc_test` and `qa/tools/posthog-capture.py`, outside the repo run
  folder): `scripts/api-fake-signin.sh`, then curl. Logged templates: `/.well-known/oauth-authorization-server` 200,
  `/.well-known/oauth-protected-resource/mcp` 200, `/.well-known/oauth-protected-resource` 200, `/authorize` 400,
  `POST /token` 401, `POST /register` 400, `POST /mcp` 401, `/privacy`, `/support`, `/` 200,
  `/app/{path:path}` 404 (a matched route answering 404: correct, it is not `unmatched`),
  `POST /cards/{card_id}/review` 200 and 404 (unknown id). `unmatched 404` appears only for `/nope`,
  `/cards/<uuid>/nothing` and `POST /cards//review`, which are real no-route 404s.
- **Exported PostHog log records** (OTLP protobuf decoded from the capture): e2e has 31 records
  (25 `la_carte_api.http`, matching the 25 non-health request lines in `api-latency.log`, plus 6 `uvicorn.error`);
  the supplementary run has 37 + 17. There are **0 `uvicorn.access` records and 0 card UUIDs** in any record body or
  attribute (the reviewed card's id `602fb7ac-…` is absent). The only IP-shaped string is uvicorn's startup line
  `Uvicorn running on http://127.0.0.1:<port>`: that's the server's bind address, not a client's. No client
  IP is present.
- **`study_latency` captures** (`037b-e2e/study-latency-posthog.json` against `study-latency-activity.json`): 2
  captures for 2 ratings. `next_card`: review 42, refill null, request 42, render 8, total 50, server 20 (log
  `review 200 20.0ms`), `refill: false`. `caught_up`: review 16 + refill 27 = request 43, + render 18 = total 61,
  server 11 (log `10.9ms`), `refill: true`. `timestamp` equals `at`, `process_person_profile: false`,
  `app: la-carte`, `source: ios`, one daily `distinct_id`. There is no `card_id`, `session`, `tz` or event id.
  `review_rated.duration_ms` 9 and 6 (int).
  The fixture logged 0 `PostHog send failed` warnings.
- Screens: `037b-e2e/latency-live-{revealed,next-card,caught-up}-light.png` look the same as the first run.
  The revealed shot is taken mid crossfade ("Show answer" fading under "Forgot / Got it"), the same frame as
  `037-e2e`. That's the snapshot timing, not an app change (21a9ec7 touches only `api/` and docs).

## First run @ 9cbb803
Commands:
- `scripts/e2e.sh 037-e2e` ✅ 13 passed, 0 failed (2.7 min), including the new
  `StudyLatencyUITests/testStudyLatency_loggedAndForwarded_liveAPI`
- `scripts/ios-ui-test.sh --split 037-mock` for StudyUITests, RatingsUITests, StudyLengthsUITests,
  StudyLineBreakUITests, CurvesUITests ✅ 39 passed, 0 failed, 3 skipped (`_liveAPI` in a mock run), 7.8 min, 3 shards
- `scripts/api-test.sh` ✅ 958 passed, fake sign-in OK
- `scripts/ios-test.sh` ✅ 519 passed, 0 failed, 17 skipped
- Full UI suite: not run (local QA runs the affected classes; the full suite is CI's job)

## What the live run does (new)
`scripts/e2e.sh` now starts a fourth API, the *latency* API: a fresh database seeded with 2 one-direction cards
(`anchor`, `compass`), with `LA_CARTE_POSTHOG_KEY=phc_test` and `LA_CARTE_POSTHOG_HOST` pointing at a local
capture server (`qa/tools/posthog-capture.py`, uvicorn, records every request and serves `GET /captured`). On exit
the script copies every API log and the captures to `037-e2e/logs/api/`.

The test checks `Server-Timing` on 4 live responses. Then it studies both cards in the app: the first is rated by an
upward drag (`swipeEnded`), which shows the next card, and the second with the Good button, which triggers the refill
and then "All caught up". It sends the app to the background, which flushes the activity buffer. It then reads
`GET /activity` and `GET /captured` and asserts on both.

## Measured latencies (simulator + local API on loopback, context only)
| Outcome | total_ms | request_ms | review_ms | refill_ms | server_ms | render_ms | network (review − server) |
|---|---|---|---|---|---|---|---|
| `next_card` (drag) | 44 | 36 | 36 | null | 15 | 8 | 21 |
| `caught_up` (button) | 41 | 20 | 8 | 12 | 3 | 21 | 5 |

- `server_ms` matches the API's own log line for the same request: `POST /cards/{card_id}/review 200 15.1ms` → 15
  and `… 3.3ms` → 3. So the header is parsed end to end and rounded as specified.
- `review_rated.duration_ms` (handler body only) was 4 and 1 ms for those two ratings.
- The first review includes the first-request warm-up (15 ms server time against 3 ms for the second one).
- Both measures were well under the owner's complaint. As the spec expected, the simulator doesn't reproduce the
  slowness.

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1 | PASS | pytest `test_every_response_carries_server_timing`. Live: `/health` `app;dur=3.0`, `/cards/due` 200 `app;dur=14.3`, 404 `app;dur=1.6`, 401 `app;dur=1.3`, all matching `^app;dur=\d+(\.\d)?$` (`037-e2e/logs/StudyLatencyUITests_*.txt`, `SERVER-TIMING` lines). A manual pre-check also covered `POST /mcp` 401 (`app;dur=0.1`) and a review (`app;dur=4.3`) |
| 2 | PASS (see bug 1 for routes outside the AC) | pytest `test_one_log_line_per_request_with_route_templates`, `test_the_log_line_reaches_posthog_logs`. Live `037-e2e/logs/api/api-latency.log`: 23 `la_carte_api.http` lines for 23 non-health requests (25 access lines, 2 of them `/health`), with templates `/cards/{card_id}/review`, `/cards/due`, `/stats`, `/activity`, `/cards/curves`, `/me`, `/cards`. The OTLP export (decoded from `posthog-capture.jsonl`) has the same 23 records, with attributes `http.method`, `http.route`, `http.status_code` and `duration_ms` (float), and 0 UUIDs in any of them |
| 3 | PASS | pytest `test_review_rated_has_an_integer_duration`. Live capture: `review_rated` `duration_ms` 4 and 1 (int) |
| 4 | PASS | pytest `test_a_study_latency_event_is_forwarded_anonymized`, `test_refill_is_true_when_refill_ms_is_set`. Live `037-e2e/study-latency-posthog.json`: 2 `study_latency` captures. Their values equal `data`, `refill` is false/true, and `app_version`/`build`/`os` come from the event. `timestamp` equals `at` (to the ms), `options.process_person_profile: false`, `app: la-carte`, `source: ios`, one daily `distinct_id` that matches no `/me` value. No `session`, `card_id`, `tz` or event id |
| 5 | PASS | pytest `test_only_newly_stored_valid_study_latency_is_forwarded`, `test_study_latency_data_is_strict`, `test_without_a_key_nothing_is_forwarded_and_the_event_is_stored`. Pre-check against the real client: the same batch posted twice returned `duplicates: 1`, and 1 capture arrived. Live: exactly 2 captures for 2 ratings |
| 6 | PASS | `DecodingTests.readsTheServerTimingAppDuration`, `LiveAPIClientTests` (ios-test.sh green). Live: `server_ms` 15/3 against the header's 15.1/3.3 |
| 7 | PASS | `StudyLatencyTests.ratingWithACardLeftEndsWhenTheNextCardAppears` |
| 8 | PASS | `ratingTheLastCardEndsWhenCaughtUpAppears`, `aRefillThatBringsCardsEndsOnTheNextCard` |
| 9 | PASS | `aDragRatingStartsAMeasure`, `aFailedReviewLogsNoLatency`, `aFailedRefillLogsNoLatency`, `goingToTheBackgroundBeforeTheEndLogsNoLatency`, `overSixtySecondsLogsNoLatency`, `aCardAppearingWithoutARatingLogsNothing`. Live: a drag rating produced the `next_card` measure |
| 10 | PASS | Diff of the existing StudyFeatureTests against the merge base: only `apiClient.review` stubs that return `Reviewed(card: …)` (19 lines), nothing else. ios-test.sh green |
| 11 | PASS | `ActivityLogTests.studyLatencyEncodesTheContractKeys`. Live: stored `data` keys are exactly the contract's 7, `refill_ms: null` present on `next_card`, `card_id` null |
| 12 | PASS | `testStudyLatency_loggedAndForwarded_liveAPI`: 2 `study_latency` in `GET /activity` (`037-e2e/study-latency-activity.json`). `next_card`: `server_ms` 15, `refill_ms` null. `caught_up`: `server_ms` 3, `refill_ms` 12. `request_ms = review_ms + refill_ms`, `total_ms = request_ms + render_ms`. The UI looks and behaves as before: `latency-live-revealed-light.png`, `latency-live-next-card-light.png` (the good-release overlay, the same frame as `study-release-good-overlay-light.png` on main), `latency-live-caught-up-light.png`, plus the 12 other live tests green |
| 13 | PASS | pytest `test_privacy_page_mentions_study_latency`. The three sentences are present in `site/privacy.html`. `PrivacyInfo.xcprivacy` declares PerformanceData (linked, not tracking, App Functionality + Analytics) |

Owner action (spec, Privacy): the App Store privacy label must be checked before the iOS build ships. QA can't
check this.

## Study regression (no visible change)
Pixel diff of `037-mock` against `study-perf-mock` (main + BalancedLines cache, 2026-12-02). Status bar and
home-indicator band are excluded, and the channel threshold is 8/255. Result: **146 shared shots, 130 identical, 16
differ**. I opened each differing shot side by side, as full screens. Each difference comes from capture timing,
not from the app:
- Keyboard: `study-doubletap-edit-{light,dark}` caught the keyboard mid-slide. The text is identical; only the
  avoidance offset is mid-animation. `study-lengths-long-editing*`, `-newline-editing`,
  `layoutD-wide1line-long-editing-back` differ in the QuickType suggestions or the blinking caret (6 px wide).
- Animated mark and curves: `study-caught-up-light`, `study-wrap-caught-up-{light,dark}`,
  `study-curves-morph-t0062-light`, `-t0125-dark` show a different stroke phase or morph frame. The labels are
  identical ("All caught up", "Next card in …").
- Crossfade and overlay frames: `study-release-good-overlay-light`, `study-long-45deg-rated-light`,
  `study-release-easy-overlay-light` (8 px).
- `study-curves-left-caughtUp-light` was captured while the app window was still in its launch zoom (rounded
  corners, wallpaper visible). The content is identical.
- `study-lengths-verylong-front-light`: 167 px in the counter pill ("4 new"), visually identical.

No changed line break, truncation, layout shift or colour. The design-system checklist is unaffected: the spec has
no visible change, and the light and dark screens match main.

## Bugs
None open. Bug 1 below is **fixed in 21a9ec7** (verified above).

1. ~~**Routes outside FastAPI's router log as `unmatched` with real statuses (spec 037 decision 2).**~~ Fixed.
   Steps: start the API (`LA_CARTE_OWNER_EMAIL=e2e@example.com LA_CARTE_API_TOKEN=tok LA_CARTE_PORT=18913 uv run
   la-carte-api`), then `curl /.well-known/oauth-authorization-server`, `/.well-known/oauth-protected-resource/mcp`,
   `/authorize`, `POST /token`, or run `scripts/api-fake-signin.sh` (`/authorize`, `/oauth/fake/authorize`,
   `/oauth/callback`, `POST /token`).
   Expected: decision 2 says the route template is logged, and `unmatched` is only for a 404 with no route.
   Actual: `GET unmatched 200`, `GET unmatched 302`, `GET unmatched 400`, `POST unmatched 200`/`401` (also in
   `037-e2e/logs/api/api.log` for the e2e sign-in). The whole sign-in and OAuth flow can't be filtered by route in
   PostHog Logs, and it gets mixed with real 404s. Cause: `route_template` (`api/src/la_carte_api/app.py`) reads
   `scope["route"]`, which isn't set for routes served through the catch-all `/` mount (the MCP SDK's auth routes
   and our `oauth.py` routes).
   Fix: resolve the template for those routes too, or fall back to the mounted app's route path. Add a pytest case
   for one OAuth route (e.g. `/.well-known/oauth-authorization-server` → its path, `POST /token` → `/token`).

## Observations (not blocking)
- ~~The exported `uvicorn.access` records still hold raw paths with card ids.~~ Resolved in 21a9ec7:
  `uvicorn.access` isn't exported any more (it stays on stdout), so 036 observation 1 is closed too.
- `qa/tools/posthog-capture.py` first answered `{"status":"Ok"}`, which posthog-python 8 (capture v1) treats as an
  unreadable success, so it logged `PostHog send failed: CaptureError` once (`037-e2e/logs/api/api-latency.log`).
  The events had been delivered, and nothing was re-sent. The fixture now answers `{"results":{}}`; re-checked:
  0 warnings.

Tooling: the reusable PostHog capture fixture that 036 asked for now exists (`qa/tools/posthog-capture.py`, used by
`scripts/e2e.sh`). An OTLP decoder for its log bodies is still hand-written per run: a `--decode` mode in the fixture
would save it.
