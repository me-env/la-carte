# QA: 035 Memory curves, amendment 2026-12-06 (no toggle, tap closes, no y labels, explaining texts)

Verdict: FAIL (one bug: Reduce Motion close)
Date: 2026-12-06 · Branch `fix/curves-simple` @ 1de6717 · Simulators: iPhone 17 Pro / iOS 27, iPhone SE (3rd generation) / iOS 27
Runs: `qa/screenshots/035-simple-mock/`, `qa/screenshots/035-simple-e2e/`, `qa/screenshots/035-simple-se/`, `qa/screenshots/035-simple-rm/` (Reduce Motion, with recording)
Commands:
- `scripts/ios-ui-test.sh --split 035-simple-mock -only-testing:…/CurvesUITests -only-testing:…/InstantFrameUITests -only-testing:…/StudyUITests`: ✅ 16 passed, 0 failed, 4 skipped (live tests), 3 shards. This run used the RM test without the jump check that was added later (see Bug 1).
- `scripts/e2e.sh 035-simple-e2e`: ✅ 17/17 (including `testCurves_todayChart_liveAPI`)
- `SIMULATOR="iPhone SE (3rd generation)" scripts/ios-ui-test.sh 035-simple-se -only-testing:…/testCurves_mockOpenAndClose`: ✅ (after the test fix described under "Test changes")
- `scripts/ios-ui-test.sh --split 1 --record 035-simple-rm -only-testing:…/testCurves_reduceMotionOpenClose`: ❌ Bug 1 (reproduces the frames from the mock run)
- Full UI suite: not run locally. Per the run policy, local runs cover only the affected classes (Curves, plus InstantFrame and Study as regression); CI runs the full suite.

## Amendment criteria
| # | Result | Evidence |
|---|---|---|
| A1 No Show all / Show today toggle | PASS | No `curves.showAll` on any chart screen: `035-simple-mock/study-curves-today-{light,dark}.png`, `study-curves-allOnly-*.png`. All-only still opens on every reviewed card ("Memory curves, 12 cards") |
| A2 Tap closes: reverse morph, ends on the still logo, no refetch | PASS (normal motion) / **FAIL (Reduce Motion, Bug 1)** | Reverse-morph frames `study-curves-close-t0061…t1394-{light,dark}.png` (mid-close: `t0549-light`, `t0544-dark`). In the logo region, the change from the final frame drops to 0 at 0.91 s and stays at 0 until 3.2 s. There is no draw-in replay (`logs/CurvesUITests_testCurves_mockOpenAndClose.txt`, "QA035 close"). Closed equals at rest: `screen-sample compare study-caughtUp-X study-curves-closed-X 0,100,402,800` → max offset 0 pt (light and dark). No refetch: `testCurves_closeReopenNoRefetch`. After close and reopen, the `/cards/curves` count is unchanged and the requests are `[since]` only. Reopen: `study-curves-reopened-*.png` |
| A3 No y labels, plot centred | PASS | Plot ink `bbox 0,200,402,470` = x 23…379 on a 402 pt screen (23 pt each side), light, dark, live and stub. On SE: x 23…352 on a 375 pt screen. No "100%" and no low label in any chart screenshot. x labels are flush with the plot edges (`study-curves-allOnly-light.png`: Nov 24 · Now · Jan 5) |
| A4 Title / caption replace the texts, back on close | PASS | `curves.title` "Forgetting curves" and `curves.caption` "The chance you recall each card, fading over time." are present, and `study.message` / `study.nextDue` are absent while the chart shows. All four come back after close (`assertChartTexts` / `closeChart`, every test). The cross-fade runs in the morph (`study-curves-close-t0549-light.png`) |
| A4 caption one line, iPhone SE width | PASS | iPhone 17 Pro: caption 304.7 × 15.7 pt (one `.meta` line = 15.7). iPhone SE: 305 × 16 pt (line 16) at x 35…340 on 375 pt: `035-simple-se/study-curves-today-{light,dark}.png` |
| AC 12 tokens in light, dark and forest; lead line the only pink | PASS | `assertAccentOnlyInChart` on mock (light and dark), forest (`study-curves-today-forest-light.png`) and all-only |
| AC 13 chart layout (width − 48, 4:3, centred, lifted, above `curves.title`) | PASS | `assertChartLayout` (now measured against `curves.title`) on iPhone 17 Pro and SE |
| AC 13 (Reduce Motion: reverse of AC 11's fades) | **FAIL** | Bug 1 |
| AC 8 / AC 9 regression (leaving caught-up, all-only, no reviews / failure) | PASS | `study-curves-back-to-logo-light.png`, `study-curves-allOnly-*`, `study-curves-{noReviews,failure}-*` |
| AC 15 VoiceOver button + hint | deferred | Accessibility checks are deferred (docs/testing.md). The chart's label "Memory curves, N cards" is asserted |
| Live API | PASS | `035-simple-e2e/study-curves-live-{caughtUp,today,closed}-light.png` |

## Visual review (docs/design-system.md checklist)
- [x] Background edge to edge, light and dark (all screenshots)
- [x] Nothing competes with the centred text, and there is no default blue tint. Pink appears only on the lead line (measured)
- [x] Circle buttons aligned, 44 pt (unchanged)
- [x] No truncation. The caption is one line on the SE
- [ ] Dynamic Type XL: deferred
- Note (not a bug, for design): mid-morph, the outgoing "All caught up" and the incoming "Forgetting curves" cross at different heights while the group slides (`study-curves-close-t0549-light.png`, `study-curves-morph-t0512-light.png`). This lasts about 0.3 s and is what the amendment asks for ("cross-fade in the chart's own animation"). Flagged only so design can confirm it reads well.

## Bugs
1. **Reduce Motion close: the chart vanishes without fading, then the logo and the texts jump into place.**
   Steps: turn on Settings › Accessibility › Motion › Reduce Motion. Reach caught-up with curves (stub: 2 today, 60 older), tap the logo, then tap the chart.
   Expected (AC 13 / amendment 2): the reverse of AC 11's fades. The chart (with the lifted layout) fades out while the logo, "All caught up" and the next-due line fade in at their resting places (`Motion.standard`). There is no slide and no jump.
   Actual (recording `035-simple-rm/recordings/testCurves_reduceMotionOpenClose.mp4`, tap at about 23.86 s; `screen-sample bands` per frame):
   - About 30 ms after the tap, the chart is gone. Chart region `10,220,392,335` has no ink from the first sampled frame (`035-simple-mock/study-curves-reduceMotion-close-t0064-light.png`).
   - From 23.93 s to 24.01 s, the logo fades in at y 337–401, which is the lifted position, with "All caught up" at y 534 (`…close-t0064-light.png`, `…close-t0125-light.png`).
   - At 24.03 s, everything snaps: the logo moves to y 397–461 (+60 pt) and the title to y 493 (−41 pt) (`…close-t0185-light.png` = `study-curves-reduceMotion-closed-light.png`).

   Opening under Reduce Motion is a correct cross-fade at the final positions (`…open-t0056-light.png`).
   The test that catches this is `CurvesUITests/testCurves_reduceMotionOpenClose`. It now fails with: "Reduce Motion close: the logo shows above its rest place, then jumps down: [(ms: 127, n: 1832)]".

## Test changes (`ios/LaCarteUITests/CurvesUITests.swift`)
- `testCurves_mockTodayAndShowAll` → `testCurves_mockOpenAndClose`: open, texts, layout and accent, then close (reverse-morph frames attached, no draw-in replay, back to the resting screen), then reopen. Light and dark.
- `testCurves_mockForest`: toggle steps replaced by a close check.
- `testCurves_showAllOlderCards` → `testCurves_closeReopenNoRefetch` (stub, light and dark).
- `testCurves_toggleColdRuns` and `testCurves_startLabelAcrossThreshold` deleted. Both only measured the toggle. The start label is still shown by `allOnly`, and its absence by `firstDayNowAtLeftEdge`.
- `testCurves_reduceMotionToggleInstant` → `testCurves_reduceMotionOpenClose`: frames attached, plus a check that no card ink shows in the 58 pt above the logo's resting place during the close.
- The trivial `curves.showAll` checks are dropped. In the no-reviews case, the check now asserts that `curves.title` is absent.
- Live test: the toggle steps are replaced by a close.
- `assertChartLayout` now measures against `curves.title`. The new helpers are `restingState`, `assertChartTexts` and `closeChart`.
- `assertAccentOnlyInChart`: the "outside" region above the chart now stops 2 pt clear of the frame, matching the region below it. On the SE, the lead line's round cap at 100 % reaches about 1 pt above the chart frame (6 px).
- The class stays in the `curves-lines` CI shard.
