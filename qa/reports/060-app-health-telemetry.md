# QA: 060 App health telemetry

Verdict: **PASS** (re-verified after iOS fix 5848094: a cold launch now logs `queue_fetched` with `trigger: appear`, `ms` from `onAppear`)

First verdict (5d2727b): FAIL on one AC 23 item, bug 1 below, now fixed.
Date: 2026-12-24 · Simulator: iPhone 17 Pro / iOS 27
Tree: `qa/060` = `origin/spec/060-telemetry` (b3d5fe2, re-verify ab2559b) + `origin/feat/060-api` (5f6a87b) + `origin/feat/060-ios` (de514f0, re-verify 5848094)
Runs: `qa/screenshots/qa060/` (mock), `qa/screenshots/qa060-gap/` (rerun), `qa/screenshots/qa060-e2e/`,
`qa/screenshots/qa060-e2e2/` (live; `logs/api/` holds the API logs and the activity API's database).
Re-verify runs: `qa/screenshots/qa060-e2e3/` (live), `qa/screenshots/qa060b/` (mock, cancel-path regression)
Commands:
- `scripts/ios-ui-test.sh --split 2 qa060 -only-testing:…/StudyUITests …/DeckUITests …/InstantFrameUITests
  …/RefreshUITests …/ActivityUITests/testActivity_studyLooksAndTimesTheSame`: 45 passed, 1 failed, 5 skipped (live
  tests). The failure was `DeckUITests/testDeck_listGap`; it passed when rerun alone (`qa060-gap`). See AC 22.
- `scripts/e2e.sh qa060-e2e` with Study, Deck and InstantFrame live tests plus the new 060 test: 5 passed, 1 failed (the new
  060 test, see AC 23). `scripts/e2e.sh qa060-e2e2` (the 060 test alone): it failed the same way.
- Re-verify: `scripts/e2e.sh qa060-e2e3 -only-testing:…/ActivityUITests/testActivity_healthTelemetry_liveAPI` (test
  unchanged, `["appear", "foreground"]`): 1 passed. `scripts/ios-ui-test.sh --split 2 qa060b -only-testing:…/StudyUITests
  …/RefreshUITests` (the fix changes the load-cancel paths): 12 passed, 0 failed, 2 skipped (live tests).
- `scripts/api-test.sh`: 1331 passed, 2 skipped.
- Full UI suite: not run locally. CI runs it (local QA runs only the affected classes).

## Acceptance criteria
ACs 1–21 are pytest/unit criteria (engineers' tests; `api-test.sh` is green here). QA owns 22 and 23.

| # | Result | Evidence |
|---|---|---|
| 22 | PASS | Study, Deck/Cards, InstantFrame, Refresh and the Activity identity test pass unchanged. The screens match earlier runs (`qa060/contact-sheet-*.png`). `testDeck_listGap` failed once in the split run: its last row was off screen at y 859–956 while the swipes were still scrolling. It passed alone, light + dark (`qa060-gap/deck-gap-bottom-*.png`). That is a flaky scroll in spec 058's test, not a 060 change. |
| 23 | PASS (re-verify `qa060-e2e3`; first run FAIL) | New `ActivityUITests/testActivity_healthTelemetry_liveAPI` (launch → Cards → close → background → foreground → `GET /activity` within 15 s). Passes: `request` for `/cards/due`, `/stats` and `/notes`, each with a UUID `request_id` and no query; `screen_state` for `study` and `cards`; `queue_fetched` with `ms`, `trigger`, `attempts` and `changed`, `trigger: foreground`; server lines ending ` s=<8 hex> r=<uuid>` that join on `request_id`; the raw session never appears in any log. First runs failed: no `queue_fetched` had `trigger: appear` (2/2, bug 1). After 5848094 the launch logs `trigger: appear`, `ms 228`, and the foreground logs `trigger: foreground` (see the re-verify timeline below). Re-verify screens: `qa060-e2e3/study-health-live-launch-light.png`, `deck-health-live-open-light.png`, `study-health-live-foreground-light.png` (home screen, taken while the app is in the background). Screens: `qa060-e2e2/study-health-live-launch-light.png`, `deck-health-live-open-light.png`, `study-health-live-foreground-light.png`. |

### AC 23 re-verify (run `qa060-e2e3`, `health-events-live.json`, ids cut to 8 characters)
```
11:32:18.240 1f1163f9 screen_state {study, loading, previous: null}            (onAppear)
11:32:18.304 1f1163f9 screen_state {study, loading, previous: null}            (.active)
11:32:18.304 1f1163f9 app_foreground
11:32:18.318 1f1163f9 request GET /stats     status 0 error cancelled ms 77 r=5EBF99D5   <- onAppear's load
11:32:18.318 1f1163f9 request GET /cards/due status 0 error cancelled ms 77 r=012FCDC0
11:32:18.399 1f1163f9 request GET /cards/due 200 ms 94  r=06957424
11:32:18.422 1f1163f9 request GET /stats     200 ms 117 r=E48414F9
11:32:18.581 1f1163f9 queue_fetched {count 4, ms 228, trigger appear, attempts 1, changed true}
11:32:18.581 1f1163f9 screen_state {study, studying, previous loading, previous_ms 154}
...
11:32:29.751 a80c3339 queue_fetched {count 4, ms 17, trigger foreground, attempts 1, changed false}
```
- The trigger is `appear`. The `.active` load replaces the onAppear load (the two `cancelled` requests) and keeps
  its trigger.
- `ms` counts from `onAppear`. A request's `at` is when it ends, so subtracting its `ms` gives its start: the
  onAppear load started at about 18.241 and the `.active` load at about 18.305. The Study `screen_state`, timed
  from the `.active` `loading`, reads `previous_ms 154`. The `queue_fetched` `ms` is 228, about 74 ms more, which
  matches the 64 ms gap between onAppear and `.active` plus a few ms of logging. A value timed from `.active`
  would be about 154, as in the first run (157). The three events at 18.581 share one late stamp, so I compare
  durations, not `at`.
- `screen_state`'s `previous_ms` still counts from the second `loading` state (logged at `.active`). The spec
  only requires `queue_fetched` to keep the first start, so this is not a failure (note 4).

### AC 23 evidence, first run (`qa060-e2e2`, ids cut to 8 characters)
Client events of the test, in `at` order. Session `cb7e8031` is the launch; `9f6da604` starts at the foreground:
```
11:23:06.894 cb7e8031 screen_state {study, loading, previous: null}            (onAppear)
11:23:06.994 cb7e8031 app_foreground
11:23:06.994 cb7e8031 screen_state {study, loading, previous: null}            (.active)
11:23:07.012 cb7e8031 request GET /cards/due status 0 error cancelled ms 117 r=7E465AA7   <- onAppear's load
11:23:07.012 cb7e8031 request GET /stats     status 0 error cancelled ms 117 r=3AAD0BB5
11:23:07.088 cb7e8031 request GET /cards/due 200 ms 94  r=B4080617 search false error ""
11:23:07.092 cb7e8031 request GET /stats     200 ms 98  r=ABC1520A
11:23:07.234 cb7e8031 queue_fetched {count 4, due 4, new 4, total 4, ms 157, trigger foreground, attempts 1, changed true}
11:23:07.234 cb7e8031 screen_state {study, studying, previous loading, previous_ms 157, provisional false}
11:23:08.520 cb7e8031 screen_state {cards, loading, previous: null}
11:23:08.531 cb7e8031 request GET /notes 200 ms 9 r=A0C0020B search false
11:23:08.571 cb7e8031 screen_state {cards, list, previous loading, previous_ms 156}
11:23:13.517 cb7e8031 app_background
11:23:16.306 9f6da604 app_foreground
11:23:16.306 9f6da604 screen_state {study, studying, previous: null}
11:23:16.322 9f6da604 request GET /cards/due 200 ms 15 r=3ED2CAD0
11:23:16.328 9f6da604 request GET /stats     200 ms 22 r=3816CC4B
11:23:16.336 9f6da604 queue_fetched {ms 31, trigger foreground, attempts 1, changed false}
```
Event counts in the test window: request 7, screen_state 6, app_foreground 2, queue_fetched 2, app_background 1,
card_shown 1, deck_loaded 1. Run `qa060-e2e` gave the same picture; there the second foreground's `queue_fetched`
had not been uploaded 15 s later (029's lazy flush).

Server lines (`qa060-e2e2/logs/api/api-activity.log`), one per completed client request, and the `r=` values match:
```
GET /cards/due 200 … s=<8 hex> r=B4080617-…
GET /stats 200 …     s=<8 hex> r=ABC1520A-…
GET /notes 200 …     s=<8 hex> r=A0C0020B-…
GET /cards/due 200 … s=<8 hex> r=3ED2CAD0-…
GET /stats 200 …     s=<8 hex> r=3816CC4B-…
```
- The two cancelled requests have no server line. Every ` r=` line in the 4 e2e API logs (42 lines) has the form
  ` s=[0-9a-f]{8} r=<uuid>`. `POST /activity` lines have no suffix (the uploader uses `trace: nil`).
- None of the session UUIDs stored in the database appears in any API log.
- The first request after `.active` carries the launch session (the manager's note): `s=` matches between the launch
  and the foreground lines.

### Health check on the day's events
I ran `health.findings` and `health.check_day(day=2026-12-24)` on a copy of the `qa060-e2e` activity database (370
events, also uploaded from this simulator's earlier mock runs, see note 2). It stored 1 `bug` feedback, and a second
run stored 0 (idempotent):
```
App health 2026-12-24 (iOS 1.0 (1))
- duplicate_request: 32 bursts; worst GET /cards/due ×3 at 11:11:27Z; sessions 328db250-…, d61595dc-…, 2b0721f1-…
- slow_loading: 7; worst 2915 ms at 11:12:41Z; sessions 0b95d28c-…, 6ee8a794-…, ec5b277e-…
Read activity_log(session=…) around each time.
```
(the stored message has the full UUIDs; cut here). Each live launch adds a `/cards/due` ×2 and a `/stats` ×2 burst:
onAppear's load is cancelled and resent by `.active`. These are #167's expected bursts; I report them and don't fail
on them. The `slow_loading` hits are mock-run sessions with delayed stubs. No `offline_while_reachable` or
`cards_blank` findings.

## Visual review
No visible change in the spec. The reused screens (Study, Cards, InstantFrame, Refresh, light + dark) look as before.
The live screens show a normal Study card and the Cards list. No checklist item fails.

## Bugs
1. **FIXED in 5848094 (re-verified in `qa060-e2e3`).** **AC 23: a cold launch never logs `queue_fetched` with `trigger: appear`.** Steps: `scripts/e2e.sh <run>
   -only-testing:LaCarteUITests/ActivityUITests/testActivity_healthTelemetry_liveAPI`.
   - Expected (AC 23): `queue_fetched` with `trigger: appear` and with `trigger: foreground`.
   - Actual (2/2 runs): the launch logs only `foreground`. `onAppear` starts a load
     (`ios/LaCarteKit/Sources/StudyFeature/StudyFeature.swift:374`, `fetchQueue(&state, trigger: .appear)`). Then
     `.active` (`StudyFeature.swift:379-388`) calls `fetchQueue` again, which overwrites
     `activityTrail.load` (`StudyFeature.swift:995`) and cancels the first load. You can see this as the two
     `cancelled` requests above.
   - Also, the launch's `ms`/`previous_ms` (157) counts from `.active`, not from `onAppear` (340 ms to the card).
   - Only a run where the appear load answers before `.active` logs `appear` (seen once on a fast mock launch).
   - Needs a decision (architect): either AC 23 accepts `foreground` only until #167 removes the double load, or
     the launch keeps the `appear` trigger and start time when `.active` replaces the load. The QA test asserts the
     AC as written; change its `["appear", "foreground"]` check if the AC is amended.

## Notes (not failures)
1. `testDeck_listGap` (spec 058) failed once under split load (the swipes didn't reach the end) and passed alone.
   It is a flake candidate if it repeats on CI.
2. The activity buffer survives across test launches on one simulator and uploads to whatever server the app points
   at next. This run's live database holds a mock run's events and `request` events for the stub server. This is
   spec 029 behaviour, not new in 060, but it makes live health checks noisy.
3. The second foreground's `queue_fetched` arrived within 15 s in one run out of two (it is logged just after the
   foreground flush; otherwise it waits for the 60 s flush). It arrived in time in `qa060-e2e3`.
4. On a cold launch Study logs `screen_state {study, loading}` twice (onAppear and `.active`), and the
   `studying` state's `previous_ms` counts from the second one (154 vs `queue_fetched` 228). The spec doesn't
   require otherwise; #167 (one launch load) would remove both the duplicate and the gap.
5. Cancel-path regression (`cancelLoad` on inactive, background, edit start, review, report and sign-out): Study and
   Refresh pass (`qa060b`, 12/12). Their screens match the earlier runs (`qa060b/contact-sheet-*.png`).

## QA changes
- `ios/LaCarteUITests/ActivityUITests.swift`: `testActivity_healthTelemetry_liveAPI` (AC 23). It sits in the
  existing Activity class and shard, uses the activity API's own deck and is read-only.
- `scripts/e2e.sh`: runs the test by default and keeps `e2e-activity.db` in `logs/api/` so the health check can be
  run on it.
