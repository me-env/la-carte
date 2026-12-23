# QA: 059 No stale "Can't reach your deck" on return (iOS)

Verdict: PASS
Date: 2026-12-23 · Simulator: iPhone 17 Pro / iOS 27 · Branch `feat/059-ios` (a56d8b5)
Round 2. Round 1 (81edc23, a3a660f) failed AC 2: iOS zoomed in a stale "Can't reach your deck" snapshot for ~0.3 s on
the return. Since then d90c1af turns offline into loading on `.inactive`, before iOS takes the app-switcher snapshot,
and a56d8b5 makes an edit save that answers during the loading state start a load.

Runs: `qa/screenshots/qa-059-r2/` (StudyUITests + RefreshUITests, split, recorded), `qa/screenshots/qa-059-cc/`
(new Control Center test, recorded). Round 1 runs: `qa-059-ac8/`, `qa-059-final/`, `qa-059/`.
Commands:
- `scripts/ios-ui-test.sh --record --split qa-059-r2 -only-testing:LaCarteUITests/StudyUITests -only-testing:LaCarteUITests/RefreshUITests`:
  ✅ 11 passed, 0 failed, 2 live-API skipped (2.2 min, 2 shards)
- `scripts/ios-ui-test.sh --record qa-059-cc -only-testing:LaCarteUITests/StudyUITests/testStudy_offlineControlCenterPeekReloads`:
  ✅ 1 passed (light + dark)
- `scripts/ios-test.sh`: see "Unit tests" below
- `scripts/e2e.sh`: not run. The flow needs an API that goes down and then comes back, and only the stub can do that.
  AC 8 asks for the mock. Full suite: CI's job (local runs cover the affected classes).

## UI tests
- `StudyUITests.testStudy_offlineBackgroundForegroundRecovers` (round 1, unchanged), light + dark. Down stub → offline
  → Home → stub back → `activate()`. `/cards/due` is held open, and the tree is sampled every 0.1 s for 3 s:
  "Can't reach your deck" must never show. Then the hold is released and the card must show.
- New: `StudyUITests.testStudy_offlineControlCenterPeekReloads`, light + dark. It covers the corner case of a trip
  that only goes `.inactive`. Down stub → offline → Control Center opened from the top-right corner (springboard drag)
  → stub back → Control Center closed. The card ("gratitude", "1 to review") must show within 8 s, well before
  the 30 s offline timer, so it can only come from the `.active` reload. Same class and shard, no new shard.
  Note: `study.card` exists on the blank loading screen too. The test waits for `study.front`'s label.

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1 | PASS | unit `StudyStaleOfflineTests.backgroundCancelsTheLoadInFlight` |
| 2 | **PASS** (on screen) | The return zoom now shows the loading state (blank Study, only the corner buttons) in every frame. Light: from `Activate` at 11.139 s, frames 11.252–11.732 s every ~17 ms. Dark: from `Activate` at 25.857 s, frames 25.952–26.433 s. No frame has "Can't reach your deck" or the retry button. `qa-059-r2/return-frames-light.png`, `return-frames-dark.png` (0.05–0.3 s steps), `return-frames-dense-light.png`, `return-frames-dense-dark.png` (every frame of the zoom). Round 1's flash (11.355–11.705 s) is gone. Other phases are unchanged: the `.inactive` change only applies when `phase == .offline` (unit tests) |
| 3 | PASS | unit `theReturnFromOfflineGoesStraightToTheCard`, `theReturnStillShowsOfflineWhenTheServerIsDown`. UI `qa-059-r2/study-foreground-loading-{light,dark}.png` → `study-foreground-recovered-{light,dark}.png`. Inactive-only trip: `qa-059-cc/study-control-center-{light,dark}.png` → `study-control-center-recovered-{light,dark}.png`, strip `qa-059-cc/control-center-frames.png`. Offline → Control Center → blank loading after close → card. Not stuck |
| 4 | PASS | unit `aQuickNetworkFailureIsRetriedQuietlyAfterOneSecond`, `aFailedRetryShowsOfflineAndLogsOneError` |
| 5 | PASS | unit `otherFailuresAreNotRetried`, `aReviewFailureIsNotRetried` |
| 6 | PASS | unit `backgroundCancelsAPendingRetry`, `aNewerLoadCancelsAPendingRetry`, `signingOutCancelsAPendingRetry` |
| 7 | PASS | existing unit suites green. UI `testStudy_offlineThenRetry` and RefreshUITests' offline tests pass |
| 8 | PASS | `testStudy_offlineBackgroundForegroundRecovers` green, light + dark: `qa-059-r2/study-offline-*.png`, `study-foreground-loading-*.png`, `study-foreground-recovered-*.png`. The tree never has the message after the return, and neither does the OS snapshot (AC 2) |

Spec wording: AC 2 says `scenePhaseChanged(.background)` sets loading. The app now does it on `.inactive` too. Every
trip to the background goes through `.inactive` first, so this meets the criterion's observable result. The extra
inactive-only case (Control Center, app-switcher peek) recovers through the `.active` reload, as checked above. The
architect may want to update the AC text to match. This is not a defect.

Corner case a56d8b5 (an edit save answers while the screen is loading): logic, covered by the engineer's unit tests
in `StudyStaleOfflineTests`. No UI test.

## Unit tests
`scripts/ios-test.sh` on a56d8b5: ✅ 831 passed, 0 failed, 25 skipped (3.0 min).

## Visual review (docs/design-system.md checklist)
- [x] background edge to edge, light + dark (`study-offline`, `study-foreground-loading`, `study-foreground-recovered`,
      `study-control-center-recovered`)
- [x] loading state is calm: the background and the two corner buttons only, no spinner, no error text
- [x] nothing competes with the centered text, no default blue tint
- [x] circle buttons aligned, 44 pt (`assertOffline` / `assertFront` measure them)
- [x] long text wraps, no truncation (n/a: short strings)
- Dynamic Type XL: deferred (no accessibility checks for now)

## Bugs
None.

## Notes
- The card fades in after the reload. A screenshot taken as soon as `study.front` reads "gratitude" catches it
  half-faded (`qa-059-cc` first attempt). The test waits for `assertFront` plus 0.5 s before the snapshot. This is a
  test timing issue, not a product issue.
- The simulator's Control Center is nearly empty (carrier, battery, power). Opening it still sends the app to
  `.inactive` only, which is the case under test.
- Tooling request: none. `image-ops.py strip --at/--every` on the recording gave the frame-by-frame proof for AC 2.
