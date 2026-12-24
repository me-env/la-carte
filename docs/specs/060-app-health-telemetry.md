# 060 — App health telemetry

Status: ready
Owners: api-engineer ∥ ios-engineer (the contract below is fixed, both can start at once) → code-reviewer →
qa-validator
Depends on: 029 (activity log), 037 (request log line), 040 (Study snapshot), 058 (Cards spinner, `deck_loaded.ms`),
059 (quiet retry). All merged.
Supersedes: backlog #115 (resume metric): `screen_state` + the new `queue_fetched` fields answer it.
Design reference: none (no screen, no visible change). Adds the loading rule to `docs/design-system.md`
("Loading and waiting").
Touches: iOS `APIClient/LiveAPIClient.swift` (HTTP), new `APIClient/RequestTrace.swift`, `ActivityClient/**`,
`StudyFeature/StudyActivity.swift` + `StudyFeature.swift` (load trigger, attempts), `DeckFeature/DeckFeature.swift`
(logging only), the app entry (install the trace at launch), unit tests. API `app.py` (request log line, daily
task), new `health.py`, `mcp_server.py` (two descriptions), pytest. No web change (backlog row 170).

## Goal
Agents can see, from the user's own activity log and server logs, when the app misbehaves in ways the user only
feels: the same request sent several times, a long blank or loading screen, "Can't reach your deck" while the server
answers, an empty Cards list. A daily server check turns those into one `list_feedback` item per user and day, so
nobody has to look.

## What exists today (checked 2026-12-24)
- `queue_fetched` (029) is logged on success only, with counts and no timing, trigger or attempt count. Requests
  are not logged one by one: a cancelled or duplicate request leaves no trace on the device. The 2026-12-23 return
  to Study (feedback 812d6cef, #167) sent 3× `GET /cards/due` and 4× `GET /stats` in parallel; the client log shows
  one `queue_fetched`. Visible callers on `.active`: Study `fetchQueue` (`StudyFeature.swift:378`), the reminder
  sync's `/stats` (`AppFeature.swift:63`, also on `.background`), Deck `loadNotes` when open
  (`DeckFeature.swift:179`); at launch Study's `onAppear` and `.active` both start a load (the first is cancelled
  but already sent). The widget reads `/stats` from its own process.
- Nothing records what was on screen while waiting: Study's `.loading` draws nothing (`StudyView.swift:298`), Cards
  shows `deck.loading` (058). The owner's phone shows 1.5–4.4 s from `app_foreground` to `queue_fetched`.
- The server's `la_carte_api.http` line (037, `app.py:156`) has method, route template, status and `duration_ms`,
  but nothing that ties a line to a session or to a client request: bursts can't be attributed.
- `activity_log` (MCP) returns raw events, at most 1,000 per call; PostHog receives only `study_latency` and the
  log lines. No scheduled agent exists in the repo.

## Decisions
1. **Three additions to the activity log, nothing else on the device.** A `request` event per HTTP request, a
   `screen_state` event per visible-state change of Study and Cards, and four fields on `queue_fetched`. Same 029
   pipeline (buffer, lazy upload, user's own server), same rule: no user text.
2. **Requests are traced at the HTTP layer, once.** `HTTP.send(_:token:)` (every actual request, so a 401 refresh
   retry counts twice) reports `{method, route, status, ms, error, request_id, search}` to a `RequestTrace` and
   stamps two headers: `X-LaCarte-Session` (the current activity session) and `X-Request-ID` (a fresh UUID). One
   place covers Study, Deck, editor, Settings and the reminder sync without touching their reducers.
   - `RequestTrace` lives in the `APIClient` module (the activity client depends on `APIClient`, not the reverse):
     a `Sendable` holder of `session: UUID?` and `finished: (@Sendable (RequestRecord) -> Void)?`, with one
     `shared` instance. `APIClient.live` takes `trace: RequestTrace? = .shared`; the activity uploader's own client
     passes `nil` (logging its uploads would feed itself), as do the widget's client and OAuth (own `URLSession`).
     Unset holder → no headers, nothing reported (widget, previews, tests).
   - `ActivityClient.liveValue` installs itself: `finished` logs `.request`, and every session change updates
     `session`. The app resolves the activity client at launch, before the store is created, so the first request
     of a launch is traced.
   - `route` is the path template, never the query: each path segment is kept when it is one of the API's literals
     (`cards`, `due`, `review`, `report`, `feedback`, `stats`, `curves`, `notes`, `networks`, `map`, `maps`,
     `activity`, `me`, `tokens`), otherwise replaced by `{id}`; joined with a leading `/`
     (`/cards/{id}/review`, `/networks/{id}/map`). `search` is true when the query has a `query` item (the `/notes` search parameter, rest.py) (its text is never
     logged). `ms` = send → response or error. `status` = HTTP status, 0 without a response; `error` = the
     `URLError` code name (the record carries the `URLError.Code`; `Activity`'s existing private `name` maps it,
     incl. `cancelled`), empty with a response.
3. **`screen_state` is derived, not stored.** Each screen gets a computed `visibleState` from its existing state; the
   logging reducer compares it with the last one in its (always-equal) trail and logs on change. On `onAppear` and
   `.active` it logs the current state with `previous: null` and restarts the clock, so time in the background never
   counts. `previous_ms` = how long the previous state was on screen.
   - Study: `loading`, `studying`, `caught_up`, `empty`, `offline`, `signed_out` (`notSetUp`, `unauthorized`), plus
     `provisional` (the cards shown are the snapshot's or the upcoming promotion's, 040).
   - Cards: `loading` (no rows: the 058 spinner), `list` (rows shown, cached or fresh), `empty` (a no-cards / no-match
     message), `offline`, `signed_out`. A search that keeps rows on screen logs nothing.
4. **`queue_fetched` gains `ms`, `trigger`, `attempts`, `changed`.** `ms` = load start (first attempt) → response,
   including 059's 1 s retry wait. `trigger`: `appear` (`onAppear`), `foreground` (`.active`), `deck_changed`,
   `auto_refresh`, `retry` (`retryButtonTapped`), `rating` (`afterRating: true`), `other` (re-rate, report, broken
   photo, inline edit). `attempts`: 1, or 2 after the quiet retry; it travels with the response
   (`queueResponse(_:afterRating:attempts:)`). `changed`: the visible card id or `visibleState` differs after the
   response from before it (the 040 "was the instant frame wrong" question). Trigger and start time sit in
   `ActivityTrail`, set where `fetchQueue` starts a load (its signature takes the trigger).
5. **Server log line: hashed session, raw request id.** The 037 middleware reads both headers; each is used only
   when it parses as a UUID (headers are client input). The record gains `session_hash` = `Analytics.anonymous_id`
   of the session UUID (HMAC, daily salt, 32 hex; works without a PostHog key) and `request_id` (the UUID as sent),
   and the message ends with ` s=<first 8 of session_hash> r=<request_id>` when present, so plain `docker logs`
   show bursts. The raw session never reaches a log: PostHog Logs is a third party. The request id is a random
   per-request nonce: on its own it says nothing, and it is the join key between a server line and the client's
   `request` event (which is in the user's own database). No user id on the line: the middleware runs outside auth,
   and the join through the request id already gives the user.
6. **The detector runs on the server, daily, and files feedback.** Rejected: a PostHog alert (only `study_latency`
   reaches PostHog; alerts are thresholds on insights, not per-session sequences; their config lives outside the
   repo and can't file la-carte feedback) and a scheduled agent (nothing schedules agents unattended here; it would
   page through `activity_log`). `health.py` is pure: `findings(events) -> list[Finding]` over one user's events of
   one UTC day (by `at`), and `check_day(session, day)` stores one `Feedback` per user with findings. It runs at
   startup and in the existing daily task (`prune_daily`), on the previous UTC day. A failure is logged and never
   stops pruning or the next run.
7. **Rules** (constants in `health.py`). A request's start is `at − ms`.
   - `duplicate_request`: in one session, `GET` requests with the same `route` and `search: false`, sorted by
     start; a burst is a run whose consecutive starts are ≤ 2 s apart; a burst of 2+ is a finding. A request that
     starts after the previous one of its run ended with a failure (status 0 other than `cancelled`, or ≥ 400) is a
     retry (059, 401 refresh), not a duplicate.
   - `slow_loading`: a Study `screen_state` with `previous: loading` and `previous_ms > 1000`.
   - `offline_while_reachable`: a Study `offline` state, from its `screen_state` to the next Study `screen_state` of
     the session (else its next `app_background`, else its last event), during which a `request` with a 2xx
     status completed (`at`) more than 1 s before the offline state ended.
   - `cards_blank`: a Cards `screen_state` with `previous: loading` and `previous_ms > 300`.
8. **One feedback per user per day, idempotent, no free text.** `kind: bug`, message:
   ```
   App health 2026-12-23 (iOS 1.0.12 (202612191631))
   - duplicate_request: 2 bursts; worst GET /stats ×4 at 02:16:05Z; sessions 6f1c…, 9a02…
   - slow_loading: 3; worst 4400 ms at 02:16:09Z; sessions 6f1c…
   - offline_while_reachable: 1; at 02:16:05Z; sessions 6f1c…
   - cards_blank: 5; worst 620 ms at 08:41:12Z; sessions 2b7e…
   Read activity_log(session=…) around each time.
   ```
   One line per rule that fired, at most 3 full session UUIDs per line (the `…` above is only this example's
   shortening), app version/build of the day's latest event, ≤ 2000 chars (lines cut, never mid-UUID). Only rule
   names, counts, ms, UTC times, session UUIDs, versions, and routes that match `^/[a-z{}/]{1,64}$` (else
   `other`: `route` is client input). Before storing, `check_day` skips a user who already has a feedback whose
   message starts with `App health <day>`: deploys restart the server several times a day.
9. **Volume.** About one `request` per rating plus a handful per foreground: roughly doubles a study day's events.
   029's 5,000-event cap still covers several days offline. No sampling.

## Events (new and changed)
Envelope unchanged (029). `card_id` is null for all three.

| Kind | When | `data` |
|---|---|---|
| `request` | every traced HTTP request ends (response, error or cancellation) | `{method, route, status, ms, error, request_id, search}` |
| `screen_state` | `onAppear` / `.active` of Study or Cards (`previous: null`), then every `visibleState` change | `{screen: "study"\|"cards", state, previous, previous_ms, provisional}` (`provisional` false for Cards) |
| `queue_fetched` (changed) | as 029 | 029's fields + `{ms, trigger, attempts, changed}` |

```json
{"kind": "request", "data": {"method": "GET", "route": "/cards/due", "status": 200, "ms": 412, "error": "",
  "request_id": "0F9E5C8A-1B2C-4D3E-8F70-6A5B4C3D2E1F", "search": false}}
{"kind": "screen_state", "data": {"screen": "study", "state": "studying", "previous": "loading",
  "previous_ms": 1530, "provisional": false}}
{"kind": "queue_fetched", "data": {"count": 12, "due": 9, "new": 3, "total": 412, "next_due": null, "ms": 1530,
  "trigger": "foreground", "attempts": 1, "changed": true}}
```

## Privacy
- Same as 029 decision 2: ids, enums, counts, durations. `route` is a template from a fixed literal list; the query
  (search text, limits) is never logged; `search` is a boolean.
- Server logs: session hashed with the daily salt, request id raw (a nonce), no user id, no path ids beyond the
  route template (037 already logs templates).
- Feedback messages are built from the allowlist in decision 8, never from event data verbatim.
- No PostHog key, host or project id in the repo: the existing `LA_CARTE_POSTHOG_KEY` env var only. Nothing new is
  forwarded to PostHog.

## Acceptance criteria
| # | Criterion (observable) | Validated by |
|---|---|---|
| **API** | | |
| 1 | A request with valid `X-LaCarte-Session` and `X-Request-ID` UUIDs logs one `la_carte_api.http` record with `session_hash` = `Analytics.anonymous_id(session)` (32 hex) and `request_id` = the header, and a message ending ` s=<8 hex> r=<uuid>`; the raw session string appears nowhere in the record | pytest |
| 2 | Missing or non-UUID headers: the request is served as before, the record has neither attribute and no suffix | pytest |
| 3 | `duplicate_request`: 3 `GET /cards/due` starting within 2 s in one session → one burst ×3; two starting 2.5 s apart → none; `search: true` ones → none; one after a status-0 `timedOut` or a 401 → none; one after a `cancelled` → a duplicate; the same route in two sessions → none | pytest (`health.findings`) |
| 4 | `slow_loading`: Study `previous: loading, previous_ms: 1200` → a finding; `900` → none; a Cards one → none | pytest |
| 5 | `offline_while_reachable`: Study `offline` at T, next Study `screen_state` at T+5 s, a 200 `request` at T+2 s → a finding; the 200 at T+4.5 s → none; a 0-status request → none; no closing event → ends at the session's `app_background` | pytest |
| 6 | `cards_blank`: Cards `previous: loading, previous_ms: 350` → a finding; `250` → none | pytest |
| 7 | `check_day(day)` stores one `bug` feedback per user with findings, in decision 8's format (≤ 2000 chars); users without findings get none; events of other days are ignored; a second run for the same day stores nothing new | pytest (db test) |
| 8 | A `route` like `/notes/Paris` or 200 chars long is printed as `other`; no event `data` value other than allowlisted ones reaches the message (fixture with text in unknown keys) | pytest |
| 9 | The check runs at startup and in the daily task for the previous UTC day; an exception inside it is logged and pruning still runs, now and on the next tick | pytest |
| 10 | `activity_log`'s description lists `request` and `screen_state`; `list_feedback`'s says "App health" items come from the server's daily check and to read `activity_log(session=…)` | pytest |
| **iOS: requests** | | |
| 11 | With a trace installed, every HTTP send carries `X-LaCarte-Session` = the trace's session and a new `X-Request-ID` UUID; with `trace: nil` (activity uploader) or no trace installed, neither header is sent and nothing is reported | unit (`APIClientTests`, recording `load`) |
| 12 | Each send reports one record: `GET cards/due?limit=100` → `{GET, /cards/due, 200, ms, "", id, false}`; `POST cards/<uuid>/review` → `/cards/{id}/review`; `GET networks/paris-metro/map` → `/networks/{id}/map`; `GET notes?query=x` → `search: true` and no `x` anywhere; a 500 → status 500; a transport error → 0 + code name; a cancelled task → 0 + `cancelled`; a 401 then refreshed retry → two records; `request_id` equals the header sent | unit |
| 13 | `ActivityClient.live` installs into the trace: a record becomes a logged `request`; after `app_foreground` renews the session, the trace's session is the new one | unit (`ActivityClientTests`) |
| 14 | `request`, `screen_state` and the new `queue_fetched` fields encode exactly as the JSON above | unit (`DecodingTests`) |
| **iOS: Study** (TestStore, `ActivityClient.recording`) | | |
| 15 | `onAppear` with no snapshot logs `screen_state {study, loading, null, null, false}`; the queue answering 1.5 s later logs `screen_state {studying, previous: loading, previous_ms: 1500}` and `queue_fetched {ms: 1500, trigger: appear, attempts: 1, changed: true}` | unit |
| 16 | `onAppear` with a snapshot logs `screen_state {studying, provisional: true}`; a response serving the same first card logs `queue_fetched {changed: false}` and no `screen_state`; one serving another card logs `changed: true` | unit |
| 17 | `.background` then `.active` 10 min later logs `screen_state {…, previous: null}`; the next change's `previous_ms` counts from `.active`, not from before the background | unit |
| 18 | Triggers: `.active` → `foreground`, `deckChanged` → `deck_changed`, `autoRefreshFired` → `auto_refresh`, `retryButtonTapped` → `retry`, a refill after rating → `rating`, a re-rate → `other` | unit |
| 19 | A quick transport failure then success (059 retry) logs `queue_fetched {attempts: 2, ms ≥ 1000}`; a failure logs `screen_state {offline, previous: loading}` | unit |
| **iOS: Cards** | | |
| 20 | `onAppear` without cached rows logs `screen_state {cards, loading, null}`; notes arriving 550 ms later log `{list, previous: loading, previous_ms: 550}`; an empty deck → `empty`; a failure → `offline`; a filter change showing cached rows logs nothing | unit |
| 21 | Logging changes no state: every existing Study / Deck test passes with the no-op test client (029 AC 29 kept) | unit |
| **QA** | | |
| 22 | No visible change: the affected Study and Deck UI test classes pass unchanged | UI |
| 23 | Live (`scripts/e2e.sh`): launch, open Cards, close it, background and foreground the app; within 15 s `GET /activity` lists `request` events for `/cards/due`, `/stats` and `/notes` (each with a `request_id`), `screen_state` for `study` and `cards`, and `queue_fetched` with `trigger: appear` and `foreground`; the API's stdout has `la_carte_api.http` lines ending ` r=<those request ids>` | UI (e2e) |

## Screens & states
No new screen, no visible change. QA captures no new screenshots; AC 22 reuses the existing ones. AC 23 reports
the event counts per kind of the live run and lists any duplicate `request` bursts it saw (expected today, #167:
report them, don't fail on them).

## TCA shape (iOS)
- `APIClient`: new `RequestTrace` (`Sendable`, `shared`; `session`, `finished`) and `RequestRecord {method, route,
  status, ms, error: URLError.Code?, requestID, search}`; `HTTP` gets `trace: RequestTrace?`; `APIClient.live(…, trace:)` defaults
  to `.shared`. Route templating is a pure static function (tested on its own).
- `ActivityClient`: `Activity.request(RequestRecord)`, `Activity.screenState(screen:state:previous:previousMs:
  provisional:)` with `Screen` / state enums as `String` raw values; `queueFetched` gains `ms`, `trigger`, `attempts`,
  `changed` (`LoadTrigger` enum). `liveValue` installs into `RequestTrace.shared`; the uploader's client passes
  `trace: nil`. `Session` reports its id to the trace when it changes.
- `StudyFeature`: `State.visibleState` (computed); `ActivityTrail` gains `visibleState`, `visibleSince`, `load
  (trigger, startedAt)`, `cardBeforeLoad`; `fetchQueue(_:trigger:)`; `queueResponse(_:afterRating:attempts:)`.
  No new state a view reads, no new view action.
- `DeckFeature`: `State.visibleState` (computed) and its trail (always-equal) for `screen_state`; nothing else.
- App entry: resolve `@Dependency(\.activity)` (or `prepareDependencies`) before creating the store.
- No delegate actions, no new dependency keys.

## API / MCP changes
- New optional request headers on every route: `X-LaCarte-Session: <uuid>`, `X-Request-ID: <uuid>`. No response
  change, no new route, no model change: `web/src/lib/types.ts`, `api.ts`, `decoding.test.ts` are untouched (the web
  sends no headers and logs no activity today: backlog row 170).
- New activity kinds are stored by 029's lenient ingest as is; no ingest change.
- `health.py` (pure findings + `check_day`), wired into `app.py`'s startup and daily task.
- MCP: no new tool; `activity_log` and `list_feedback` descriptions updated (AC 10).
- Docs the engineers update when they build it: `docs/architecture.md` (api-engineer: the header attributes on the
  request log line, the daily health check, `health.py` in the module table; ios-engineer: `RequestTrace` in the
  `APIClient` module line).

## Docs changed with this spec
- `docs/design-system.md`: new "Loading and waiting" rule (< 300 ms nothing, 300 ms–1 s system spinner or skeleton,
  routinely > 1 s cached content). design-lead to confirm wording; screens that break it are backlog row 171.
- `docs/specs/029-activity-log.md`: event table gains `rerated`, `study_latency`, `reminder_changed` (built, never
  listed) and points to 060; retention (decision 11, AC 8) is by `received_at`, as the code does.
- `docs/architecture.md`: retention "by `at`" → "by `received_at`".

## Accessibility identifiers
None new.

## Out of scope
- Fixing the duplicates (#167) or the slow screens: 060 measures; #167 and row 171 fix.
- Web: activity log, headers, `screen_state` (row 170).
- Caching the Cards list on disk and applying the loading rule to Study and Cards (row 171).
- Forwarding the new kinds to PostHog, dashboards, alerts to the phone, an on-demand MCP `app_health` tool (add one
  if agents ask for it: `health.findings` is already pure).
- Widget requests (own process, no session: their server lines simply have no `s=`).

**Manager, 2026-12-24 (review).** Decision 2: on `.active` the session rotates when `app_foreground` is logged, concurrently with the first loads, so the first request after a foreground may carry the previous session in its header; join client and server by `request_id`, not by session. Detector `offline_while_reachable`: the window ends at the earlier of the next Study `screen_state` and the next `app_background`.

**Manager, 2026-12-24 (QA).** When a load replaces one still in flight (launch: `onAppear` then `.active`), the replacement keeps the first load's `trigger` and start time, so a cold launch logs `queue_fetched` with `trigger: appear` and `ms` measured from `onAppear` (time to first content). AC 23 stays as written.
