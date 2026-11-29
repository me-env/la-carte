# QA: 017 #18 Lighter light `recededInk` (#8A8A88)

Verdict: PASS
Date: 2026-11-29 · Simulator: iPhone 17 Pro / iOS 27 · Branch: `receded-light`
Runs: `qa/screenshots/017-18-mock/` (local, git-ignored)
Commands: `LACARTE_AGENT=qa-validator scripts/ios-ui-test.sh --split 017-18-mock -only-testing:LaCarteUITests/StudyAnswerAlignUITests -only-testing:LaCarteUITests/NotesUITests -only-testing:LaCarteUITests/ThemeUITests`
(exit 0: 20 passed, 0 failed, 3 skipped = the `_liveAPI` tests, which skip in a mock run). No e2e run: #18 is a colour token change, no API flow. Full suite left to CI (affected classes only).

## Test changes
- `StudyAnswerAlignUITests.swift:36`: `recededLight` 0x6F6F6D → 0x8A8A88.
- `NotesUITests.swift:436` (light look) and `:723` (Reduce Motion person prompt): 0x6F6F6D → 0x8A8A88.
- No UI test asserted ≥ 4.5:1 on the revealed light question (grep for contrast/4.5/6F in `ios/LaCarteUITests`), so nothing to relax; the 3:1 is measured below.
- The other colour-probing classes (StudyRevealLift, StudyLengths, Deck, Report, Refresh, Logo) don't measure the prompt's receded colour.

## Acceptance criteria (#18)
| # | Result | Evidence |
|---|---|---|
| Light: revealed question pixels match #8A8A88 (± 3) | PASS | Asserted in `testStudyAnswerAlign_light` (la mer, Westphalia, Edit field) and `NotesUITests` person tests (name / description prompts, Reduce Motion). `screen-sample.py contrast` reads text **#8A8A88** exactly on `study-axis-d-short-back-light.png` (la mer), `study-axis-a-westphalia-back-light.png`, `study-person-description-prompt-revealed-light.png` |
| Light: ≥ 3:1 on `background` | PASS | 3.3:1 on #F9FAF5 on all three screenshots above |
| Person description prompt (`.body`) recedes to the same colour | PASS | `study-person-description-prompt-revealed-light.png`: "repairs bicycles" #8A8A88, name "Nora Vale" in ink |
| Dark (#8A8A88) and forest (#83938A) unchanged | PASS | `testStudyAnswerAlign_dark`, `_forest`, `NotesUITests` dark/forest looks, `ThemeUITests` (forest reveal colours) all green |
| Everything else in #17 unchanged (answer ink, crossfade, Reduce Motion, position) | PASS | `testStudyAnswerAlign_reduceMotion`, `testNotesStudy_personRevealMotion(Reduced)`, `testNotesStudy_personTextLayout` green |

## Visual review (full screens)
- la mer revealed (light): question clearly receded, answer "the sea" in ink is the focus; still legible.
- Westphalia revealed (light): 4-line leading question in #8A8A88 reads fine at `.cardFaceSmall`; answer stands out.
- Person description prompt revealed (light): name in ink, description lighter; hierarchy reads correctly.
- Background edge to edge, no blue tint, rating row unchanged.

## Bugs
None.
