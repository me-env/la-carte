# QA: rerate-after-back (fix dbc65b8a, backlog 173)

Verdict: PASS (the fix's scope). One pre-existing accessibility-frame bug on `study.reveal` is filed below as a follow-up, not caused by this fix.
Date: 2026-12-28 · Simulator: iPhone 17 Pro / iOS 27 · Branch `qa/rerate-after-back` (fix/rerate-after-back dbc65b8a + qa/rerate-live 90dacd1f)
Runs (gitignored, local): `qa/screenshots/rab-e2e/`, `rab-173/`, `rab-173b/`, `rab-classes/`, `rab-keep*/`, `rab-keep-main*/` (main a22dadac baseline; the screenshot folders say main, the logs are in the scratchpad), `rab-final/`, `rab-final2/`, frame strips in `rab-strips/`
Commands:
- `scripts/e2e.sh rab-e2e -only-testing:…/testRerate_rateBackRerate_liveAPI -test-iterations 10` (✅ 10/10, run concurrently with a mock run)
- `scripts/ios-ui-test.sh [--record] rab-173 / rab-173b …/testRerate_forgotAfterBackForward -test-iterations 5 / 20` (✅ 25/25)
- `scripts/ios-ui-test.sh --split 3 --record rab-classes` RerateUITests, TapEditUITests, StudyUITests, StudyEditUITests, StudyLineBreakUITests (✅ 51 passed, 4 skipped = `_liveAPI`)
- `scripts/ios-ui-test.sh --split 3 rab-final -only-testing:…/RerateUITests` on the final test code (✅ 13 passed, 1 skipped = live)
- Full suite: not run locally (CI's job, per the UI-test scope rule)

## Checks
| # | Check | Result | Evidence |
|---|---|---|---|
| 1 | `qa/rerate-live` merged: `testRerate_dragRightAfterTapOnRevealedCard` with no `XCTExpectFailure` | PASS | merge 36762d7c; passes in `rab-classes` and `rab-final` |
| 2 | Live repro `testRerate_rateBackRerate_liveAPI` ×10 under load (mock run `rab-173` on a 2nd simulator at the same time) | PASS 10/10 | `rab-e2e/logs/api/api-empty.log`: 10 `POST /cards/{id}/review`, 10 `PUT /cards/{id}/review` (each request is logged twice there, once by the app and once by uvicorn: 20 grep hits each); `rab-e2e/study-revisit-live-light.png`, `study-rerated-live-light.png` |
| 3 | Backlog 173: Forgot tap right after back + forward swipes: new mock test `testRerate_forgotAfterBackForward` (light + dark, fast and slow swipes, plus a re-rate tap on the past card), every tap must act within 3 s with no settle wait | PASS 100/100 | 25 iterations × (2 appearances × 2 back+forward→Forgot) = 100 repro taps (50 fast, 50 slow) + 50 past-card re-rate taps, 0 lost (it used to fail about 1 in 46). `rab-173/study-173-revealed-after-back-forward-{light,dark}.png`, `study-173-past-forgot-{light,dark}.png`, `study-173-done-{light,dark}.png` |
| 4 | Affected classes, light + dark | PASS | `rab-classes`: 51/51 (+4 live skips); `rab-final`: RerateUITests 13/13 |
| 5 | Rating row doesn't flash or jump when a pop starts or settles | PASS | measured on the recordings (`image-ops.py track` on the row 125,770–280,810 pt + per-frame strips), below |
| 5a | Non-finger pop (keep/re-rate a past card → `StudyView.swift:206-210` onChange), past row at pop start | PASS | `rab-173/recordings/testRerate_forgotAfterBackForward.mp4` 10.10–10.44 s (`rab-strips/rerate-pop.png`, `rerate-row.png`): the selection moves Forgot→Got it at 10.235–10.258 s (the tap's own emphasis change; one mid frame), the layer starts sliding at 10.335 s; from 10.318 s to 10.403 s the row is full black, same weight, and moves only with its layer: no cross-fade, no opacity dip |
| 5b | Non-finger keep pop onto a **revealed** live card (the arriving row's `.id` flips false→true at settle) | PASS | `rab-keep/recordings/testRerate_keepPopToRevealedCard.mp4` 6.80–7.45 s (`rab-strips/keep-pop.png`, `keep-row.png`): the pop starts at 6.960 s, the past row stays opaque while it leaves (6.960–7.043), the live row comes in at full opacity and lands at 7.303 s; 7.303→7.542 s track change ≤ 0.06 (pixel-stable): no fade-in, no jump at settle |
| 5c | Finger-driven back pop from a revealed live card | PASS | same mp4 5.45–6.75 s (`rab-strips/back-row.png`): the live row stays opaque from pop start (5.665 s), the past row settles under the shade at about 6.59 s with no dip; 5.460 s is the reveal's own fade-in |
| 6 | Rating buttons' accessibility frames after a pop | PASS | `testRerate_keepPopToRevealedCard` logs: after a keep pop onto a revealed card, `study.rate.again` (133,780,52.7×44) and `study.rate.good` (225.7,780,43.3×44), every sample (28 of each), fix branch and main |
| 7 | `study.reveal` / card frames after a pop | **Pre-existing bug, see Bug 1** | `rab-keep2`, `rab-keep3`, `rab-keep4` logs (`frames …` lines) |

## Visual review (docs/design-system.md checklist)
- [x] background edge to edge, light + dark (`rab-173/*`, `rab-final2/study-keep-pop-revealed-{light,dark}.png`)
- [x] nothing competes with the centered text, no default blue tint
- [x] rating row aligned, same place in light/dark, the past card's given rating emphasised (`study-173-past-forgot-dark.png`)
- [x] no flash/jump of the rating row on pop start/settle (check 5)
- [ ] Dynamic Type XL: deferred (no accessibility checks until release)

## Bugs
1. **`study.reveal` keeps the card's accessibility frame after any pop (pre-existing, also on main a22dadac; not a regression of this fix's target)**.
   Steps (mock): launch, rate serendipity Got it, back swipe, forward swipe (or a keep tap on a past card, which pops on its own), wait 1 s, read `study.reveal`'s frame.
   Expected: the "Show answer" button, as at launch: (150.7, 780, 101 × 44).
   Actual: (16, 122, 370 × 702) = the card (16,122,370×642) plus the button row.
   - after back + forward swipes: 10/10 on main, 13/13 on the fix branch;
   - after a keep pop: main 13/20 (6/10 + 7/10), fix branch 20/20 (10/10 + 10/10), plus 3/3 in `rab-keep4`.
   - Mid-pop (sampled right after `study.rated` disappears, while XCUITest already reports the app idle), `study.reveal` is 101×44 but `isHittable == false`. A `tap()` there computed hit point {-1, -1} and the tap was lost in 4 of 5 runs (`rab-keep/recordings/testRerate_keepPopToRevealedCard.activities.tsv` 9.520–9.575 s).
   Impact: a real touch on "Show answer" still reveals (coordinate tap, 20/20). An XCUITest `study.reveal` tap after a pop lands on the card centre, which happens to reveal, so tests only fail if they tap mid-pop. VoiceOver focus would frame the whole card (accessibility checks are deferred). It's the same class as backlog 173, but on the unrevealed card's button, which the `.id(isPopLayerShown)` on the rating row doesn't cover. Suggest the same treatment (or one at the card level) for `study.reveal`. `testRerate_keepPopToRevealedCard` checks this with a non-strict `XCTExpectFailure`; remove it when fixed.

## Tests added (ios/LaCarteUITests/RerateUITests.swift, existing class, same CI shard)
- `testRerate_forgotAfterBackForward`: backlog 173 repro (light + dark).
- `testRerate_keepPopToRevealedCard`: non-finger keep pops onto revealed and unrevealed live cards; logs rating/reveal frames, taps right after the pop, touch-path check on Show answer, Bug 1 as a non-strict expected failure (light + dark).

Tooling request: (1) `ios-ui-test.sh`'s `TESTS:` summary printed `0 passed, 0 failed, 0 skipped` for a run whose 2 iterations passed with a non-strict expected failure (`rab-final2`); it should count those as passed. (2) A one-command "measure this element's accessibility frame over time during a recording" helper would have made Bug 1 quicker to find than hand-written frame logging.
