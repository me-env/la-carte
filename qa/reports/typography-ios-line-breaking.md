# QA: iOS line-breaking policy (typography)

Verdict: PASS
Date: 2026-12-02 · Simulator: iPhone 17 Pro / iOS 27 · Branch `typography` at e128a28
Runs: `qa/screenshots/typography-mock/` (local, git-ignored)
Commands: `scripts/ios-ui-test.sh --split 4 typography-mock` with `-only-testing:` StudyLineBreakUITests, StudyUITests,
StudyLengthsUITests, StudyAnswerAlignUITests, StudyEditUITests, RatingsUITests, StudyRevealLiftUITests, RefreshUITests:
51 passed, 3 skipped (`_liveAPI`, no API in a mock run), 0 test failures. Exit 65 came from one shard's runner failing
to install ("Failed to acquire termination assertion", simulator infra). The script re-ran that shard's 14 tests and
they passed. `scripts/e2e.sh`: not run. The change is client-side layout only, and the stub-deck test runs the real
REST path. Full suite: left to CI (affected classes only, per project rule).

Spec: `docs/design-system.md`, "Line breaking" (iOS column).
New tests: `ios/LaCarteUITests/StudyLineBreakUITests.swift` (`testStudyLineBreak_light`, `_dark`) on a stub deck. It
measures ink lines on screen at 1/3 pt.

## Acceptance criteria
| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Centred card text with a space is balanced | PASS | "What is the largest planet / in the Solar System?". Lines 312 / 250 pt (ratio 0.80) in a 370 pt column, both centred ±2 pt. Without balancing, the second line would be just "System?". `study-wrap-question-front-{light,dark}.png` |
| 2 | One-word side (German compound) not balanced; wraps and hyphenates; no clipping | PASS | "Donaudampfschifffahrtsge- / sellschaftskapitän". First line ink x 28.3–373.3 (93 % of the column, so not balanced). Frame 26.5–375.5 lies inside the card (16–386) and the window (0–402), and the ink stays inside the frame. `study-wrap-compound-{front,back}-{light,dark}.png` |
| 3 | Short phrase | PASS | "to run, ran, run": one line, centred. Its answer "courir, couru, courant (v., irregular)": one centred line. `study-wrap-phrase-{front,back}-{light,dark}.png` |
| 4 | Study message, detail and caught-up title use `.balancedLines()`; ids `study.message` / `study.detail` still resolve | PASS | Caught up: `study.message` resolves with label "All caught up", frame on screen. Empty: `study.message` "No cards yet", `study.detail` "Ask your agent to add some", detail below the message, both centred ±2 pt. RefreshUITests (message states) also pass. `study-wrap-caught-up-{light,dark}.png`, `study-wrap-empty-{light,dark}.png` |
| 5 | Layout D: answer under the centred question's widest line | PASS | "Which river flows through Vienna, / Budapest, Belgrade and Bratislava?". Widest line ink x 30.3–372.3, 92 % of the column. The 3 answer lines start at x 29.3 / 29.7 / 29.0 (within 1 pt of that edge) and end at most at 362.3 (≤ 372.3). `study-wrap-wide-back-{light,dark}.png` |
| 6 | No regression in the study card classes | PASS | StudyLengths (incl. `layoutD`), StudyAnswerAlign (light/dark/forest, reduce motion), StudyRevealLift, StudyEdit, Ratings, Study and Refresh all pass. Example: `study-axis-d-long2line-back-light.png` is now balanced ("…through Paris / to the sea at Le Havre, France?") and its short answer stays centred. |
| - | Dynamic Type / VoiceOver | deferred | docs/testing.md: no accessibility checks for now |

## Visual review (docs/design-system.md checklist)
- [x] Background edge to edge, light and dark (all `study-wrap-*` shots).
- [x] Nothing competes with the centred text, and there is no default blue tint.
- [x] Circle buttons aligned (unchanged chrome).
- [x] Long text wraps with no truncation. The compound hyphenates inside the margins, with even side margins.
- [x] Balanced lines read as one idea. No full line sits over a stub, and the reveal does not move the question.
- [ ] Dynamic Type XL: deferred.

The screenshots match the engineer's renders (`ios-engineer-typo2/renders/screen-study-wrap-*`) line for line.

## Bugs
None.

## Notes
- Infra: one shard hit "Failed to install or launch the test runner … Failed to acquire termination assertion". The
  script's retry recovered it, but it still turns the run's exit code into 65 although every test passed.
