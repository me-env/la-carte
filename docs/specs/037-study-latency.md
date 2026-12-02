# 037 — Study latency: time each rating, server and app, into PostHog

Status: ready
Owners: api-engineer (037a) ∥ ios-engineer (037b), coding against the contract below → code-reviewer → qa-validator;
secrets-guard before the push. The owner checks the App Store privacy label before the iOS build ships (below).
Depends on: 036 (merged: `analytics.py`, OTLP log export). Amends: 029 (one new activity kind), 036 (one new event,
`review_rated.duration_ms`, the request log line, the `/privacy` text).
Touches: `api/` (`app.py`, `analytics.py`, `rest.py`, `mcp_server.py`, `deck.py`/`models.py`, `site/privacy.html`),
`ios/LaCarteKit/Sources/{APIClient,ActivityClient,StudyFeature}`, `ios/LaCarte/PrivacyInfo.xcprivacy`,
`docs/architecture.md` (done in this change). `web/`: nothing (it doesn't use `/activity` or read the header).
Design reference: none (no visible change).

## Goal
The owner reports that on 1.0.3 (TestFlight, iPhone) the next card takes much longer to appear after a rating, and
"All caught up" too. The simulator doesn't reproduce it (~17–18 ms main thread per rating on 1.0.2 and 1.0.3) and the
server logs hold no durations. After this ships, PostHog shows, per app version, how long a rating takes from tap to
the next card (or "All caught up") on real devices, split into network, server and on-device rendering, and every
API request's server duration.

## User stories
- As the developer, I open a PostHog insight and see p50/p95 of rating latency by `app_version`, and whether the
  time goes to the server, the network or rendering.
- As the developer, I filter PostHog Logs by route and see each request's `duration_ms`.

## Decisions
1. **Server time on every response.** A pure ASGI middleware (like `with_scope_challenge`; not `BaseHTTPMiddleware`,
   which would buffer `/mcp` streams) wraps the whole app, times each HTTP request from receipt to
   `http.response.start`, and adds `Server-Timing: app;dur=<ms>` (one decimal, e.g. `app;dur=12.4`) to every
   response. Always on, key or not.
2. **One request log line per request** (logger `la_carte_api.http`, INFO), always on, also exported to PostHog Logs
   when the key is set (036 decision 10): message `"%s %s %d %.1fms"` with method, **route template** (e.g.
   `/cards/{card_id}/review`; `/mcp` for the MCP mount; `/token` and the other OAuth routes; `unmatched` only for a
   404 with no route), status, duration; the
   same four as `extra` attributes `http.method`, `http.route`, `http.status_code`, `duration_ms` (float) so PostHog
   Logs can filter and aggregate them. Route templates, never raw paths: no ids, no query. `/health` is not logged
   (health checks), but still gets the header. With this line exported, `uvicorn.access` (raw paths with card ids) is
   no longer exported to PostHog Logs (036 decision 10); it stays on stdout.
3. **`review_rated` gets `duration_ms`**: the server time of that rating (REST handler / MCP tool body, from entry to
   the rating committed), integer ms. No other 036 event changes.
4. **The app measures through the activity log, not a new endpoint.** The app already batches events to
   `POST /activity` with `app_version`, `build`, `os` (spec 029: 25 events, app background, an age timer). A new
   activity kind `study_latency` rides it: no new endpoint, no new request shape, no new batching code. It is stored
   like every activity event (90 days, linked to the account, visible to agents in `activity_log`, which helps when
   the user reports slowness) and **also forwarded to PostHog** (decision 6).
5. **What the app measures** (`StudyFeature`, clock = `activity.now()`, kept in the always-equal `ActivityTrail` so
   no existing TestStore assertion changes):
   - **start**: the rating that sends the review (`ratingTapped` or `swipeEnded`, the moment `rated` is logged today).
   - **review response**: `reviewResponse(.success)` → `review_ms` = start → now; `server_ms` = the review response's
     `Server-Timing` `app` duration (rounded, null if absent).
   - **refill** (only when the rated card was the last one, i.e. `fetchQueue(afterRating: true)` runs):
     `refill_ms` = `reviewResponse` → `queueResponse(.success, afterRating: true)` (`/cards/due` ∥ `/stats`,
     client round trip). No refill: `refill_ms` null.
   - **end**: the view reports the new screen on its `onAppear`: the card view keyed `.id(card.id)` sends
     `cardAppeared(Card.ID)`; the caught-up view sends `caughtUpAppeared`. `render_ms` = last response (review, or
     refill if it ran) → end.
   - `request_ms` = `review_ms + (refill_ms ?? 0)`; `total_ms` = start → end.
   - `outcome`: `next_card` (a card appeared) or `caught_up`.
   - The pending measure is dropped (nothing logged) when the review or the refill fails, the app goes to the
     background before the end, or `total_ms` > 60 000. A rating while one is pending can't happen (`isReviewing`).
   - The ladder fetch after a rating does not block the next card and is not measured.
6. **API forwards `study_latency` to PostHog.** For each `study_latency` event **newly stored** by a `POST /activity`
   (a retried batch forwards nothing twice), when its `data` validates against `StudyLatencyData` (below), capture
   PostHog event `study_latency` with `distinct_id` = 036's daily anonymized id of the user, `timestamp` = the
   event's `at`, `process_person_profile: False`, `app: "la-carte"`, `source: "ios"`, and properties
   `outcome, total_ms, request_ms, review_ms, refill_ms, server_ms, render_ms, refill (bool: refill_ms not null),
   app_version, build, os`. Nothing else: no `session`, no `card_id`, no `tz`, no event id. Invalid `data`: stored as
   today (029), not forwarded. Key unset: nothing forwarded.
7. **No PostHog SDK in the app.** Unchanged from 036; backlog #89 stays as it is.

## API / MCP changes
- **Header**, every response: `Server-Timing: app;dur=<float ms>`.
- **`POST /activity`**: request/response unchanged. New kind `study_latency`, `card_id` null, `data`:
  ```json
  {"outcome": "next_card", "total_ms": 412, "request_ms": 380, "review_ms": 380, "refill_ms": null,
   "server_ms": 18, "render_ms": 32}
  ```
  `StudyLatencyData` (pydantic, `extra="forbid"`): `outcome: Literal["next_card","caught_up"]`; `total_ms`,
  `request_ms`, `review_ms`, `render_ms`: int 0…60 000; `refill_ms`, `server_ms`: int 0…60 000 or null.
- **PostHog**: new event `study_latency` (decision 6); `review_rated` + `duration_ms`.
- **Logs**: `la_carte_api.http` line (decision 2).
- MCP: no tool or schema change (`activity_log` returns the new kind like any other).
- **iOS contract**: `APIClient.review` returns `Reviewed { card: Card; serverMs: Int? }` (was `Card`);
  `LiveAPIClient` reads `Server-Timing` from the `HTTPURLResponse` (the `app` metric's `dur`, rounded; missing or
  unparsable → nil). `InMemoryAPIClient` returns `serverMs: nil`. Other endpoints keep their signatures.
  `Activity.studyLatency(outcome:totalMs:requestMs:reviewMs:refillMs:serverMs:renderMs:)`, kind `study_latency`,
  `cardID` nil, `data` keys exactly as the JSON above (snake_case, nulls sent as JSON null).
- **Web**: none (no web code reads `/activity` or the header; web latency is 036's web vitals).

## Acceptance criteria
| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | Every response (`GET /health`, `GET /cards/due`, a 404, a 401, `POST /mcp`) carries `Server-Timing` matching `^app;dur=\d+(\.\d)?$` | pytest |
| 2 | A `GET /cards/due` logs one `la_carte_api.http` INFO record with message `GET /cards/due 200 <n>ms` and attributes `http.method`, `http.route`, `http.status_code`, `duration_ms` (float ≥ 0); a review logs route `/cards/{card_id}/review` and no card id anywhere in the record; `/health` logs none; with the key set the record reaches the in-memory OTLP exporter with `duration_ms` | pytest |
| 3 | A REST review and an MCP `review_card` each emit `review_rated` with an integer `duration_ms` ≥ 0 (recording fake client) | pytest |
| 4 | Key set: `POST /activity` with one valid `study_latency` event emits exactly one PostHog `study_latency` with decision 6's properties (values equal to `data`, `refill` true iff `refill_ms` not null, `app_version`/`build`/`os` from the event), `timestamp` = `at`, the user's daily anonymized `distinct_id`, `process_person_profile: False`, `app: "la-carte"`; no `session`, `card_id`, `tz` or event id in the properties | pytest |
| 5 | Posting the same batch again emits nothing (`duplicates: 1`); a `study_latency` with `total_ms: -1`, `total_ms: 60001`, an unknown `data` key or `outcome: "x"` is stored but not forwarded; other kinds are never forwarded; key unset: nothing forwarded and the event is stored | pytest |
| 6 | `LiveAPIClient.review` returns `serverMs: 12` for a response header `app;dur=12.4`, `nil` without the header or for `app;dur=abc`, and `serverMs` of the metric named `app` when several are listed (`db;dur=3, app;dur=7.6` → 8) | unit (APIClientTests, stubbed `load`) |
| 7 | Rating the first of two cards: with a test clock (tap t0, review response t0+300 ms with `serverMs: 20`, `cardAppeared(next)` at t0+340) logs `study_latency` `{outcome: next_card, total_ms: 340, request_ms: 300, review_ms: 300, refill_ms: null, server_ms: 20, render_ms: 40}`, after the existing `rated` event | unit (TestStore + activity spy) |
| 8 | Rating the last card: review at +300, queue (afterRating) at +450 empty → caught up, `caughtUpAppeared` at +480 logs `{outcome: caught_up, total_ms: 480, request_ms: 450, review_ms: 300, refill_ms: 150, render_ms: 30, …}`; a refill that brings cards ends on `cardAppeared` with `outcome: next_card` and `refill_ms` set | unit |
| 9 | Drag rating (`swipeEnded`) starts a measure like a button tap; a failed review, a failed refill, background before the end, or `total_ms` > 60 000 logs no `study_latency`; a `cardAppeared` with no pending measure (first load, refresh) logs nothing | unit |
| 10 | Existing Study tests pass unchanged except for the mechanical `Reviewed` wrap of `apiClient.review` stubs | unit |
| 11 | `Activity.studyLatency` encodes to kind `study_latency`, `card_id` null and exactly the `data` keys of the contract (nulls present) | unit (ActivityClient tests) |
| 12 | Live: rating a card with the real API logs a `study_latency` whose `server_ms` is not null (header parsed end to end); the study UI looks and behaves as before | UI (e2e.sh, live) |
| 13 | `/privacy` contains the new sentences below | pytest |

## Screens & states
No visible change. QA: AC 12 on the live run, plus the existing Study screenshots (`study-card`, `study-caughtup`) as
a no-regression check; no new screenshots.

## TCA shape (iOS)
- Module: `StudyFeature` (unchanged composition). `APIClient`: `Reviewed`, header parsing. `ActivityClient`: new
  `Activity` case.
- State: `ActivityTrail` (always equal) gains `latency: LatencyTrail?` with `startedAt`, `reviewedAt`, `reviewMs`,
  `serverMs`, `refilledAt`, `refillMs`. No other State field.
- Actions: `reviewResponse(Result<Reviewed, any Error>)` (was `Card`); new view actions `cardAppeared(Card.ID)`,
  `caughtUpAppeared`, sent from `onAppear` of the card view (`.id(card.id)`) and the caught-up view. Both are no-ops
  for the core reducer; only `activityLogging` reads them.
- Dependencies: `apiClient`, `activity` (its `now` is the clock). No new dependency.
- Delegate actions: none.

## Accessibility identifiers
None new.

## Privacy

### App Store privacy label: **yes, the owner checks it before the iOS build ships**
- What 036 says: the owner declared "anonymized logs, metrics, analytics and crashes, used to improve the app, no
  tracking". The repo's `PrivacyInfo.xcprivacy` declares Email, User ID, Other User Content, Product Interaction and
  Other Diagnostic Data (linked, App Functionality) — **no Performance Data**.
- What 037 adds: on-device timings, which Apple classes as **Diagnostics → Performance Data**. They are stored with
  the account's activity log (90 days), so they are **linked to the user** on our server, even though the PostHog
  copy is anonymized.
- So the owner, in App Store Connect → App Privacy, before submitting the build that contains 037b: make sure
  **Performance Data** is listed, **Linked to you: Yes**, **Tracking: No**, purposes **App Functionality** and
  **Analytics**. If it is already listed as linked with those purposes, no change. ios-engineer adds
  `NSPrivacyCollectedDataTypePerformanceData` (linked, not tracking, App Functionality + Analytics) to
  `ios/LaCarte/PrivacyInfo.xcprivacy` to match.
- The API part (037a: header, log line, `duration_ms`) needs no label change: it is server data, not collected by the
  app. It can ship first.

### Privacy page (`site/privacy.html`)
- "App activity" bullet: after "errors" add ", and how long the app took to show the next card after a rating".
- Usage statistics paragraph: replace "how fast the web app loads" with "how fast the web app loads and how long the
  iPhone app takes to show the next card (with the app and iOS version)".
- "Server logs" bullet: append "and how long the server took to answer".
- "Last updated" becomes the deploy date. The manager shows the text to the owner before deploy (as in 036).

## Dashboard (manager, PostHog MCP, once the key is live and the first iOS build with 037b reports)
In the existing EU project, a dashboard **"la-carte: study latency"** with, all filtered on `app = la-carte`, last 14
days, daily interval:
1. **Rating latency by version**: trends on `study_latency`, `outcome = next_card`, two series `total_ms` p50 and p95,
   breakdown `app_version`.
2. **Caught-up latency by version**: same with `outcome = caught_up`.
3. **Where the time goes (p95)**: `study_latency`, series p95 of `server_ms`, `review_ms - server_ms` (network; a
   HogQL series, or two series side by side if formulas on property math aren't available), `refill_ms`, `render_ms`,
   breakdown `app_version`.
4. **Server time by route (p95)**: a SQL insight on PostHog Logs (`service.name = la-carte-api`,
   `http.route` in `/cards/{card_id}/review`, `/cards/due`, `/stats`), p95 of `duration_ms` per route per day.
Reading it: high `render_ms` on 1.0.3 only → a device rendering regression (e.g. 1.0.3's balanced line breaking or
the caught-up chart); high `review_ms - server_ms` → network; high `server_ms` or route p95 → the API.

## Phases (both start now, in parallel worktrees; the contract above is fixed)
- **037a, api-engineer** (`api/**`): middleware + header + log line, `review_rated.duration_ms`, `StudyLatencyData` +
  forwarding of newly stored `study_latency`, privacy text. Can deploy alone (no label change).
- **037b, ios-engineer** (`APIClient/**`, `ActivityClient/**`, `StudyFeature/**`, `PrivacyInfo.xcprivacy`): `Reviewed`
  + header parsing, `Activity.studyLatency`, the trail and the two `onAppear` actions. Codes against the header in
  AC 6 with stubs; no API needed. `StudyFeature/**` lane: one at a time.
- **QA** (qa-validator) after both merge: AC 12 live + Study screenshots unchanged.
- **Ship**: API deploy (key set or not); the iOS build only after the owner confirms the label (Privacy above). Then
  the manager builds the dashboard.

## Out of scope
- The PostHog SDK in the app (#89), traces/spans, per-request client timing outside the rating flow (deck, editor,
  launch), `Timing-Allow-Origin` and web-app latency (036's web vitals cover the web), a fix for the slowness itself
  (a follow-up once the numbers say where it is).
