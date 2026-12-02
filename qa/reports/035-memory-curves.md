# QA: 035 Memory curves behind the caught-up logo

Verdict: **FAIL** (2 visual bugs; everything else passes)
Date: 2026-12-02 · Simulator: iPhone 17 Pro / iOS 27 · Branch `memory-curves` @ 9592ac9 (+ this commit's tests)
Runs: `qa/screenshots/035-mock/` (mock + stub API, light/dark/forest, recordings), `qa/screenshots/035-e2e/` (live API),
`qa/screenshots/035-renders/` (copies of `StudyRenders` curves PNGs, light)
Commands:
- `scripts/ios-ui-test.sh --record 035-mock -only-testing:LaCarteUITests/CurvesUITests`: ✅ 6 passed, 1 skipped (the live test); `testCurves_firstDayNowAtLeftEdge` (added after) ✅ in its own run
- `scripts/e2e.sh 035-e2e`: ✅ 12 passed (incl. new `testCurves_todayChart_liveAPI`)
- `scripts/api-test.sh`: ✅ 940 passed (6 in `tests/test_curves.py`), fake sign-in OK
- `scripts/ios-test.sh -only-testing:CurvesFeatureTests -only-testing:StudyFeatureTests -only-testing:APIClientTests`: ✅ 275 passed
- `scripts/ios-test.sh --render -only-testing:ScreenColorTests/StudyRenders`: ✅ 7 passed (`curvesAtScale` under 500 ms)
- Full UI suite: not run locally (CI's job, per manager brief); only the affected class.

New tests: `ios/LaCarteUITests/CurvesUITests.swift` (`StubCurves` serves `GET /cards/curves` behind `StubDeck`),
`testCurves_todayChart_liveAPI` added to `scripts/e2e.sh` (EMPTY API, net zero).

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1 | PASS | pytest `test_curves.py` (decay, order, never-reviewed absent); live: `GET /cards/curves` 200 in `testCurves_todayChart_liveAPI` |
| 2 | PASS | pytest; live test counts `?since=<local midnight>` cards = chart label |
| 3 | PASS | pytest |
| 4 | PASS | pytest |
| 5 | PASS | pytest `test_deleted_and_other_users_cards_are_absent`, invalid `since`/`from` → 422 |
| 6 | PASS | unit `MemoryPlotTests` (4 reference values, decay 0.5 fixture) |
| 7 | PASS | unit `MemoryPlotTests` (sawtooth, clipping, point cap) |
| 8 | PASS | unit `StudyCurvesTests`, `CurvesFeatureTests`; UI `testCurves_leavingCaughtUpResetsToLogo`: chart survives a foreground caught-up refresh (`study-curves-after-refresh-light.png`), a new due card → studying → rated → back to the 64 pt logo (`study-curves-left-caughtUp-light.png`, `study-curves-back-to-logo-light.png`), logo opens again |
| 9 | PASS (trait note below) | UI `testCurves_allOnly`: opens in all mode, label "Memory curves, 12 cards", no `curves.showAll` (`study-curves-allOnly-{light,dark}.png`). `testCurves_noReviewsOrFailureKeepsLogo`: empty and 500 → logo unchanged, tap opens nothing, screen pixel-identical (`study-curves-noReviews-*.png`, `study-curves-failure-*.png`) |
| 10 | PASS | `study.logo` becomes a button labelled "Memory curves"; tap → `curves.chart` within 1.5 s. Device frames `study-curves-morph-t0061…t1156-{light,dark}.png`: card releases, curve grows into the lead line, teeth and labels fade in, settled before 1.0 s, no bounce. Render frames `035-renders/screen-study-curvesMorph-normal-*` |
| 11 | PASS (render) | `035-renders/screen-study-curvesMorph-reduced-{0,25,50,75,100}-light-light.png`: logo fades out, chart fades in, no morph. XCUITest can't turn Reduce Motion on |
| 12 | **FAIL** | Chart look is right in light/dark/forest (`study-curves-today-*.png`, `study-curves-today-forest-light.png`, `study-curves-stub-*`): one pink lead line (asserted: no pink outside the chart), 55 % prediction, Now hairline, ≤ 3 labels per axis, no grid/legend/background/dashes, width = screen − 48, 4:3, lifted above centre. But **Bug 1**: the "Now" label is clipped when now sits at the window's left edge (`study-curves-firstDay-*.png`, `035-e2e/study-curves-live-today-light.png`) |
| 13 | **FAIL** | Toggle works: "Show all" → "Show today" → "Show all", label count 2 → 62 → 2, Show today and the second Show all make no request (cached), one fetch with `since` then one without (`testCurves_showAllOlderCards`, `study-curves-stub-today/all-*.png`). But **Bug 2**: during the 0.25 s transition today's lines don't follow the new scale, then snap (`evidence-toggle-*-strip.png`) |
| 14 | PASS (render) | `StudyRenders/curvesAtScale` passed (< 500 ms, 2,000 cards); `035-renders/screen-study-curves-2000-light-light.png` |
| 15 | PASS (Dynamic Type deferred) | `curves.chart` label "Memory curves, N cards" asserted for N = 3, 2, 62, 12 and live. AX-size check deferred (docs/testing.md) |

## Visual review (docs/design-system.md checklist)
- [x] background edge to edge, light + dark + forest
- [x] nothing competes with the centred text; the lead line is the only accent; no default blue tint
- [x] circle buttons unchanged, 44 pt; "Show all" is plain `.body` ink, its 44 pt row is tappable (a tap 8 pt above the text toggles)
- [ ] labels whole: **"Now" clipped on a first-day chart** (Bug 1)
- [ ] toggle animation consistent: **lines lag the axes, then jump** (Bug 2)
- [x] caught-up at rest unchanged (`study-caughtUp-light.png`, `study-caughtUp-forest-light.png`)
- Dynamic Type XL: deferred

Toggle-fade mid-frames captured: XCUIScreen frames `study-curves-toggle-t0070/t0133/t0197-light.png` (+ dark) and the
recording strips `evidence-toggle-showAll-strip.png`, `evidence-toggle-showToday-and-cached-strip.png`
(`image-ops.py strip` on `recordings/testCurves_showAllOlderCards.mp4`).

## Bugs
1. **"Now" axis label clipped at the left edge on a first-day chart.**
   Steps: caught up after rating cards that had no review before today (every curve card's first review is minutes
   ago, so `start ≈ now`), tap `study.logo`. Repro: `CurvesUITests/testCurves_firstDayNowAtLeftEdge` (stub), or live:
   `testCurves_todayChart_liveAPI`. Expected: "Now" fully visible (it's centred on the hairline, which sits on the
   plot's left edge, so it needs to shift right / lead-align, or not be clipped). Actual: the "N" is cut off: reads
   "low"/"ow" (`035-mock/study-curves-firstDay-light.png`, `-dark.png`, `035-e2e/study-curves-live-today-light.png`,
   zoom `035-mock/evidence-now-label-clipped-zoom.png`). This is decision 4's main case (a new user's first session).
2. **Show all / Show today: today's lines lag the scale change, then snap.**
   Steps: stub 2 cards today (with earlier reviews) + 60 older; open the chart; tap "Show all" (and later "Show
   today", and a cached "Show all"). Expected (AC 13): new lines fade in, the y range eases to the new low
   (`Motion.standard`), nothing jumps; every line stays consistent with the axes. Actual: for ~0.25 s the Now hairline,
   axis labels ("Nov 12", "53 %") and the older layer move to the new scale, but the lead (pink) and today's grey
   line stay drawn in the old x/y scale (the lead's reset sits left of the "Now" hairline, its prediction ends on the
   new floor), then both lines jump to their final place in one frame. Same in both directions and from cache.
   One frame also shows "Nov 12" and "Now" overlapping ("NovNow"). Evidence: `035-mock/evidence-toggle-showAll-strip.png`
   (6.10–6.33 s stale, 6.415 s snapped), `evidence-toggle-showToday-and-cached-strip.png`,
   `study-curves-toggle-t0133-light.png` (full screen), test log activity "toggle frames": changed points vs today
   ≈3 000 for 200 ms then 14 077 at once (no ramp).

## Notes (non-blocking)
- `study.logo` reports element type Button even when it can't open (label correctly "Alfred la Carte"; tap does
  nothing). AC 9 says "not a button"; this is a VoiceOver trait, deferred with the other accessibility checks
  (logged by `testCurves_noReviewsOrFailureKeepsLogo`, `logs/console.txt` "QA035").
- Mock deck: the 3 cards' predictions coincide (same canned stability), so only the lead line is visible on
  `study-curves-today-*`; distinct lines are covered by the stub screens.
- `scripts/e2e.sh` still lists `SettingsUITests/testSettings_setupOnDevice_liveAPI`, which no longer exists (run
  shows 12 cases); pre-existing, left as is.
