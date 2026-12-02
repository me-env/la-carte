# QA: No step notice on "All caught up" (iOS + web)

Verdict: PASS
Date: 2026-12-02 · Simulator: iPhone 17 Pro / iOS 27 · Web: Chromium + WebKit
Runs: `qa/screenshots/caughtup-notice-mock/`, `qa/screenshots/caughtup-notice-web/web/`
Commands: `scripts/ios-ui-test.sh --split caughtup-notice-mock` with `StudyMilestonesUITests` (3 tests) +
`ReportUITests/testReport_heldAfterRefresh` (✅ 4/4), `scripts/web-e2e.sh caughtup-notice-web study.spec.ts` (✅ 53 passed,
1 skipped as before: `study_ask`). Full suite not run (affected classes only; CI runs it).

## Change under test
The "<step> done" notice (`study.milestoneNotice`) no longer shows when the rating ends on "All caught up". It still
shows when a step finishes and cards remain.

## Criteria
| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | iOS: no notice over All caught up | PASS | `testStudyMilestones_atRiskLadder`, light/dark/forest: after the last rating, `study.milestoneNotice` is sampled for 4 s and never exists; `study.message` = "All caught up" (`study-caughtup-no-notice-{light,dark,forest}.png`) |
| 2 | iOS: notice still shows with cards left | PASS | same test: "At risk done" (`study-milestone-notice-*`), "Reviews done" with "ephemeral" next (`study-milestone-notice-reviews-*`) |
| 3 | iOS: no step notice after a report (021 regression) | PASS | `ReportUITests/testReport_heldAfterRefresh` (`study-report-counter-updated-light.png`) |
| 4 | Web: no notice over All caught up | PASS | `study_fullFlow` (15 cards, the last rating ends the 15-step and the deck) and `study_stepNotice_{light,dark}` (deck end): `study.milestoneNotice` count is 0 at every 100 ms sample for 3 s, both browsers (`web/{chromium,webkit}/study-caughtup-no-notice-{light,dark}.png`) |
| 5 | Web: notice still shows with cards left | PASS | `study_stepNotice_{light,dark}`: 16 cards, after 15 ratings "15 new done" with "word 16" on screen (`web/{chromium,webkit}/study-step-notice-{light,dark}.png`) |

Mutation check (web): with `web/src/state/study.svelte.ts` reverted to its pre-fix version, criterion 4 fails in
both browsers ("a step notice over All caught up"); restored afterwards. The first draft used a retrying
`toHaveCount(0)`, which waited for the 2 s notice to fade and passed against the old code; the sampling now uses
plain counts.

## Test changes
- `ios/LaCarteUITests/StudyMilestonesUITests.swift`: `testStudyMilestones_atRiskLadder` doc comment updated; the last step
  asserts no notice (4 s sampling) and shoots `study-caughtup-no-notice-*` (was `study-milestone-notice-caughtup-*`).
- `web/e2e/study.spec.ts`: `study_fullFlow` asserts no "15 new done" over All caught up; new
  `study_stepNotice_{light,dark}` (positive notice with a card left, then the deck's end without one, screenshots).
  These screenshot tests allow WebKit's screenshot-injected `<style>` CSP report, as `screens.spec.ts` does;
  `study_fullFlow` (no screenshots) still holds AC 4 at zero.

## Visual review (docs/design-system.md checklist)
- [x] background edge to edge, light + dark (iOS light/dark/forest, web light/dark)
- [x] nothing competes with the centered text: caught-up screen shows only the logo, title and "Next card in …"
- [x] circle buttons aligned, 44 pt (iOS list / plus unchanged)
- [x] notice text centred in the counter slot, secondary ink, card did not move
- [ ] Dynamic Type XL: deferred (no accessibility checks for now)

Observation (not from this change): on web caught-up, the Previous-card button sits alone left of centre in the
header (back + balancing spacer around an empty slot). Before the change the same layout showed for 2 s with the
notice between them, then the same state. Left for design if wanted.

## Bugs
None.
