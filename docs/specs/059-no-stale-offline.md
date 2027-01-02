# 059 — No stale "Can't reach your deck" after the app was away

Status: ready
Owners: ios-engineer → code-reviewer → qa-validator
Design reference: none new (Study's existing loading and offline states, specs 001, 009, 018).
Touches: iOS `StudyFeature/StudyFeature.swift` (`.scenePhaseChanged(.background)`, `fetchQueue`), unit tests;
QA `LaCarteUITests/` only if the mock API can fail one request then succeed (see Screens). No API change.
Amends: 018 #9 (`.background` now also cancels the queue load) and 001 #7 / 040 AC 7 (a quick transport
failure gets one quiet retry before `.offline`).
Amended by 067: requests now time out after 10 s (a shorter timeout was out of scope here).
Source: in-app feedback 812d6cef (2026-12-23 02:16 UTC, app 1.0.12 build 202612191631, iOS 27.3).

## Goal
Opening the app while online never shows "Can't reach your deck" left over from a request that failed while the
app was suspended, and a one-off network hiccup right after foregrounding is retried before the user sees it.

## Evidence (why)
- Activity log, session 233db58c: Study showed a card at 00:00:01 UTC; at 00:08:25 an `api_error` (request
  `queue`, status 0, `timedOut`) was logged, which is `queueResponse(.failure)` → `phase = .offline`. Both events
  only reached the server at 02:16:05, when the app came back (`app_foreground`).
- Prod API logs (La Carte compose): no app request between 00:00:43 and 01:55, so the timed-out queue fetch
  (URLSession's 60 s default, started ~00:07:25) never reached the server: the phone was asleep/suspended. No
  restart, no deploy, no 4xx/5xx, `/health` every ~30 s all night.
- At 02:16:05 the app came back still in `.offline` and showed "Can't reach your deck" while the `.active` reload
  was in flight; the reload's `/cards/due` and `/stats` took 1.4–3.4 s (three `/cards/due` and four `/stats` in
  parallel, backlog 167), and the same card was shown at 02:16:09. The feedback was sent at 02:16:33.
- Cause: an app bug. `.background` cancels only the auto-refresh timer (018 #9), not the queue load, so a request
  can fail while suspended and leave `.offline` for the next foreground; and `.active` keeps `.offline` on screen
  during its reload (the quiet rule of 018 #7 is meant for the 30 s timer, not for a return to the app).

## User stories
- As the user, when I open the app while online, I see my card (or the loading mark), never a stale error.
- As the user, when my server is really down, I still see "Can't reach your deck" with retry, as before.

## Acceptance criteria
| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | `scenePhaseChanged(.background)` cancels the queue load in flight (`CancelID.load`) as well as the timer: a `dueCards`/`stats` call that would fail after the app went to the background sends no `queueResponse`, logs no `api_error`, and leaves the phase unchanged | unit (TestStore: stub that throws after a clock sleep; background before it fires; `store.finish()` with no action) |
| 2 | `scenePhaseChanged(.inactive)` (every trip to the background passes through it; `.background` does the same, idempotently) while `phase == .offline` sets `phase = .loading` and cancels the load and timers, so the app-switcher snapshot (taken before `.background` is drawn) and the return show the loading state, not "Can't reach your deck"; `.active` reloads (spec 018), and an edit save answering while loading starts the load, so loading is never left with nothing in flight. Otherwise, the snapshot and the return show the loading state, not "Can't reach your deck". Other phases are unchanged (a studied card, caught up, empty stay on screen) | unit |
| 3 | Returning (`.inactive` → `.active`) after #2: the reload runs as today (018); on success the phase becomes `.studying` / `.caughtUp` / `.empty` without passing through `.offline`; on failure it becomes `.offline` as today | unit |
| 4 | A queue load that fails with a `URLError` other than `.timedOut` and `.cancelled` (e.g. `.networkConnectionLost`, `.notConnectedToInternet`, `.cannotConnectToHost`) is retried once, quietly, after 1 s (`clock` dependency); the phase does not change in between. The retry's result is handled as any `queueResponse` (a second failure → `.offline`). One `api_error` is logged only if the retry fails too | unit |
| 5 | No retry for `.timedOut` (it already waited the request timeout), for `APIError` (HTTP answers; 401/403 still → `unauthorized`), for decoding errors, nor for `reviewResponse` failures: those behave exactly as today | unit |
| 6 | A newer load (`cancelInFlight`), `.background` or sign-out cancels a pending retry: no request after cancellation | unit |
| 7 | `study.retry` and the 30 s offline timer are unchanged (018 #7): a tapped retry shows `.loading`; the timer reload stays quiet in `.offline` | unit (existing tests still pass) |
| 8 | UI: launch with the mock API unreachable → `study.message` "Can't reach your deck"; send the app to the background and back with the API reachable → `study.message` never reads "Can't reach your deck" after the return, and a card (`study.card`) appears | UI (only if the stub can switch from down to up, as 006 #2 does; else unit only and say so in the QA report) |

## Screens & states
No new screen. Study's existing states only: the loading state now also shows on a return from the background
that was offline. QA screenshots (light + dark): `study-offline` (before backgrounding, unchanged) and
`study-foreground-recovered` (after the return, the card).

## TCA shape (iOS)
- Module: `StudyFeature` (unchanged composition).
- State: no new field.
- Actions: no new action (the retry stays inside the `fetchQueue` effect).
- `.scenePhaseChanged(.background)`: `if state.phase == .offline { state.phase = .loading }`; return
  `.merge(.cancel(id: CancelID.autoRefresh), .cancel(id: CancelID.load))`. Cancelling `.load` also drops a pending
  `fetchUpcoming` (same id); `.active` asks again. `CancelID.ladder` and the review effect are left alone (a review
  in flight still lands; `isReviewing` keeps guarding `.active` as today).
- `fetchQueue`: inside the existing `.run`, on a `URLError` whose code is not `.timedOut` / `.cancelled`,
  `try await clock.sleep(for: .seconds(1))` and load once more; send `queueResponse` with the last result. Keep it a
  few lines (a local `load()` closure called at most twice), no retry policy type.
- Dependencies: `apiClient`, `continuousClock` (already used for the timer).
- Delegate actions: none.

Accepted edge: if the app is backgrounded during a provisional reconcile (040) and `.active` is then guarded
(editing, saving), the reconcile waits for the next reload trigger, the same as a guarded `.active` today.

## API / MCP changes
None. The API was healthy; the fix is client-side.

## Accessibility identifiers
None new. Existing: `study.message`, `study.retry`, `study.card`.

## Out of scope
- The duplicate parallel requests on foreground and the slow cold `/cards/due` (backlog 167).
- A shorter request timeout, `waitsForConnectivity`, or an `NWPathMonitor` gate.
- Deck's "Can't reach your deck" (a sheet, opened by the user, reloads on open) and the widget's (007).
- Web (`web/src/state/study.svelte.ts`): a browser tab is not suspended mid-request the same way; revisit only if
  feedback shows it.
- Backlog 116 (a failed reconcile replacing a shown provisional card): related, separate decision.
