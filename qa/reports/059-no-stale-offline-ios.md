# QA: 059 No stale "Can't reach your deck" on return (iOS)

Verdict: FAIL
Date: 2026-12-23 · Simulator: iPhone 17 Pro / iOS 27 · Branch `feat/059-ios` (a3a660f)
Runs: `qa/screenshots/qa-059-ac8/` (AC 8 test + recording, light + dark), `qa/screenshots/qa-059-final/` (StudyUITests +
RefreshUITests, split), `qa/screenshots/qa-059/` (first split run)
Commands: `scripts/ios-test.sh` (✅ 826 passed, 0 failed), `scripts/ios-ui-test.sh --record qa-059-ac8
-only-testing:…/testStudy_offlineBackgroundForegroundRecovers` (✅), `scripts/ios-ui-test.sh --split qa-059-final
-only-testing:LaCarteUITests/StudyUITests -only-testing:LaCarteUITests/RefreshUITests` (✅ 11 passed, 0 failed, 2 live-API skipped, 105 s, 3 shards).
`scripts/e2e.sh`: not run. The flow needs an API that is down and then comes back, and only the stub can do that. No
live variant (spec AC 8 asks for the mock). Full suite: CI's job (local runs cover the affected classes).

## New UI test
`StudyUITests.testStudy_offlineBackgroundForegroundRecovers` (existing class/shard, no new shard), light + dark. The
stub is down (port taken, then closed). The test checks for `study.message` "Can't reach your deck" and takes
`study-offline`. It presses Home, brings the stub back on the same port, then calls `activate()`. The return's
`/cards/due` is held open (`Response.hold`), so a stale offline screen would stay on screen. The test samples the
tree every 0.1 s for 3 s: `study.message` must never read "Can't reach your deck", a `/cards/due` request must have
come in, and no card may show yet (`study-foreground-loading`). Then it releases the hold and checks for "gratitude",
"1 to review", no message and no retry (`study-foreground-recovered`). XCUITest backgrounds and foregrounds
reliably, but `app.state` lags behind Home (as `backgroundAndReactivate` notes), so the test doesn't assert on it.

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1 | PASS | unit `StudyStaleOfflineTests.backgroundCancelsTheLoadInFlight` (ios-test green) |
| 2 | **FAIL** (on screen) | Unit `backgroundTurnsOfflineIntoLoading` / `backgroundKeepsAnyOtherPhase` pass: the phase becomes `.loading`. But the spec's observable result, "the app-switcher snapshot and the return show the loading state", does not hold. The OS snapshot still shows "Can't reach your deck" and iOS zooms it in on the return (bug 1). `qa-059-ac8/return-frames-light.png`, `return-frames-dark.png` |
| 3 | PASS | unit `theReturnFromOfflineGoesStraightToTheCard`, `theReturnStillShowsOfflineWhenTheServerIsDown`; UI `qa-059-ac8/study-foreground-loading-{light,dark}.png` → `study-foreground-recovered-{light,dark}.png` |
| 4 | PASS | unit `aQuickNetworkFailureIsRetriedQuietlyAfterOneSecond` (3 codes), `aFailedRetryShowsOfflineAndLogsOneError` |
| 5 | PASS | unit `otherFailuresAreNotRetried`, `aReviewFailureIsNotRetried` |
| 6 | PASS | unit `backgroundCancelsAPendingRetry`, `aNewerLoadCancelsAPendingRetry`, `signingOutCancelsAPendingRetry` |
| 7 | PASS | existing unit suites green (StudyAutoRefreshTests etc.); UI `testStudy_offlineThenRetry` and RefreshUITests' offline tests still pass with the extra ~1 s retry |
| 8 | PASS (accessibility tree) | `testStudy_offlineBackgroundForegroundRecovers` green, light + dark: `qa-059-ac8/study-offline-*.png`, `study-foreground-loading-*.png`, `study-foreground-recovered-*.png`. The live UI after the return never has "Can't reach your deck". The OS snapshot shown during the zoom does (bug 1) and is not in the tree |

## Visual review (docs/design-system.md checklist)
- [x] background edge to edge, light + dark (`study-offline`, `study-foreground-loading`, `study-foreground-recovered`)
- [x] nothing competes with the centered text, no default blue tint
- [x] circle buttons aligned, 44pt (`assertOffline` / `assertFront` measure them)
- [x] long text wraps, no truncation (n/a: short strings)
- Dynamic Type XL: deferred (no accessibility checks for now)

## Bugs
1. **The return zooms in a stale "Can't reach your deck" snapshot (AC 2)**. Steps: run
   `testStudy_offlineBackgroundForegroundRecovers` with `--record`, or by hand: launch with the API down → offline
   screen → Home → bring the API back → open the app. Expected (AC 2): the app-switcher snapshot and the return
   show the loading state (blank Study with only the corner buttons). Actual: the snapshot iOS took when the app
   left still shows "Can't reach your deck" and the retry button. iOS zooms it in on the return. Light: frames
   11.355–11.705 s, i.e. ~0.1–0.5 s after `Activate` at 11.219 s. Dark: 26.910–27.155 s, after `Activate` at 26.739 s.
   Then it cross-fades to the live loading screen (`qa/screenshots/qa-059-ac8/return-frames-light.png`,
   `return-frames-dark.png`; recording `qa/screenshots/qa-059-ac8/recordings/testStudy_offlineBackgroundForegroundRecovers.mp4`).
   The flash is short, but it is the message the owner reported. The phase change in `.scenePhaseChanged(.background)`
   is in place (unit test). iOS just snapshots the screen before that change renders. The engineer needs a way for the
   snapshot to show the new state: change the phase earlier, or make sure the change renders before the snapshot.
   The `.inactive` phase is one option, but the spec has to decide what happens on Control Center / app-switcher
   peeks. A spec decision may be needed (architect).

## Notes
- First split run (`qa-059`): my test failed only on a test-side `XCTAssertTrue(app.state != .runningForeground)`.
  `app.state` lags behind Home; the recording showed the Home Screen. Fixed in the test, not a product issue.
- Tooling request: none new. `image-ops.py frames` plus a strip made the snapshot flash easy to find. The tree-based
  test can't see OS snapshots, so a check like bug 1's can only be made from the recording.
