# QA: 167 Duplicate requests on foreground

Verdict: PASS
Date: 2026-12-25 · Simulator: iPhone 17 Pro / iOS 27 · Branch `qa/167` (from `fix/167-dup-requests` 64ef0fa)
Runs: `qa/screenshots/167-mock/`, `qa/screenshots/167-e2e/` (git-ignored, in the `qa-167` worktree)
Commands: `scripts/e2e.sh 167-e2e` with the 3 ActivityUITests live tests (✅ 3/3),
`scripts/ios-ui-test.sh --split 167-mock` with ActivityUITests, StudyUITests, DeckUITests, SettingsUITests and
StudyMilestonesUITests (✅ 48 passed, 0 failed, 8 skipped: the live-only tests). Full suite: left to CI.

New test: `ActivityUITests.testActivity_noDuplicateRequests_liveAPI`, added to `scripts/e2e.sh` DEFAULT_ONLY. It uses
the dedicated activity API. The run goes: cold launch, then background (4 s) and foreground, then background (4 s).
Next comes a foreground with a rating, then background right away (8 s), then foreground, then the final background
flush. It reads the `request` and `queue_fetched` events from `GET /activity`. A foreground window is its own
session. A background window holds the requests that started (`at - ms`) between `app_background` and the next
`app_foreground` (minus 100 ms).

## Request counts (green run, `167-e2e/167-events-live.json`)
| Window | Requests | queue_fetched |
|---|---|---|
| Cold launch | GET /cards/due 140 ms, GET /stats 141 ms | appear |
| Background 1 | none | none |
| Foreground 1 | GET /stats 13 ms, GET /cards/due 9 ms | foreground |
| Background 2 | none | none |
| Foreground 2 + rating | GET /cards/due, GET /stats (foreground); POST /cards/{id}/review; GET /cards/due + GET /stats (rating refill + ladder); GET /cards/due + GET /cards/curves (caught-up screen) | foreground, rating |
| Background 3 (right after rating) | none | none |
| Foreground 3 | GET /stats 11 ms, GET /cards/due 10 ms | foreground |

No request event in the run ended `timedOut` or with status 0. Before the fix (2026-12-23 prod) one return sent
3× /cards/due and 4× /stats.

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1 Cold launch: one /cards/due, one /stats, one queue_fetched `appear` | PASS | table above; `167-e2e/study-167-launch-light.png` |
| 2 Background → foreground: one of each, one queue_fetched `foreground` | PASS | Foreground 1 and 3 rows; `167-e2e/study-167-foreground-light.png` |
| 3 Background sends no request; none ends `timedOut` | PASS | Background 1–3 rows empty; 0 `timedOut` events |
| 4 Rate, then background at once: nothing left to end `timedOut` | PASS (weak) | every request of the rating session ended with 200 before the background; 0 `timedOut`; `167-e2e/study-167-after-rating-light.png`. Note: XCUITest pressed Home about 1.1 s after the tap, and the local API answers in under 30 ms, so no request was still in flight to cancel. The cancel path itself is covered by the engineer's unit tests (StudyStaleOfflineTests, StudyLadderTests, DeckFeatureTests) |
| 5 Reminder on: studying still moves the pending reminder | Covered by unit tests | A UI test can't read pending notifications without simctl/privacy access. `AppFeatureTests.aRatingsLadderRebuildsTheReminder` and `aForegroundSendsOneQueueLoadAndTheReminderReusesItsStats` cover it. SettingsUITests reminder tests are green |

## Visual review
- [x] Study front and caught-up screens render normally after the background/foreground cycles (light, full screen)
- n/a: dark mode, wrapping and Dynamic Type. This fix changes no visuals; live tests are light-only.

## Notes
- The first two runs of the new test failed because of the test, not the app. Run 1: the previous test's app logged
  an `app_background` when it was terminated, which shifted the windows (the test now terminates it before the
  window starts). Run 2: a foreground `/stats` started 1 ms before `app_foreground` was stamped (the test now groups
  foreground windows by session). The raw events of both runs showed the same clean counts.

## Bugs
None.
