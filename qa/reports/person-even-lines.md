# QA: Person card description line breaking (EvenText), branch `ios-balance-fix` @ 68c7d0e

Verdict: **PASS**
Date: 2026-12-03 · Simulator: iPhone 17 Pro / iOS 27
Rule: `docs/design-system.md` → "Line breaking" (revised by manager decision, Dec 2026): caption width = photo +
2 × `Theme.Spacing.l` (288 pt); centred, even, no stub, no dash-led line, no number cut from its word, a notch only where
unbreakable words force it and ≤ ~15 % of the width. Question (3+ lines): left-aligned, block centred, last line ≥ ~45 %.
Run: `qa/screenshots/person-even-v2/` (logs in `logs/`)
Command: `LACARTE_AGENT=qa-balance2 scripts/ios-ui-test.sh --split 3 person-even-v2 -only-testing:LaCarteUITests/StudyLineBreakUITests`
plus NotesUITests `personTextLayout`, `personCaption`, `personRevealMotion`, `personRevealMotionReduced` and `StudyUITests`:
✅ 16 passed, 0 failed, 2 skipped (live-only).

## Test change
`StudyLineBreakUITests` person tests (light, dark, forest, typewriter light, typewriter forest): the caption bound is now
the caption width (photo ± 24 pt, `captionInset` = `Theme.Spacing.l`), not the photo width; the notch assertion is
"a line may be wider than the one above by at most 15 % of the caption width" instead of "never wider". Everything
else unchanged (question left-aligned + centred block + last ≥ 45 %, lines centred on the photo ± 3 pt, one copy after
reveal and on the past card, past frame = live frame).

## Criteria (line widths in pt)
| # | Criterion | Result | Evidence (person-even-v2/) |
|---|---|---|---|
| 1 | Question: left-aligned, block centred | PASS | `person-even-long-q-dark.png`: left edges equal, block centred on the card |
| 2 | Question: last line ≥ ~45 % of the widest | PASS | system [357, 332, 336, 274, 181] (0.51); typewriter [260, 292, 269, 298, 298, 198] (0.66) |
| 3 | Caption within the caption width (288), centred on the photo | PASS | widest 277 (system), 258 (typewriter); all lines centred ± 3 pt |
| 4 | Caption even, no stub | PASS | system [277, 260, 261, 212, 139] (last 0.50) `person-even-long-caption-revealed-light.png`; typewriter [224, 252, 233, 257, 258, 171] (0.66) |
| 5 | Notch ≤ 15 % of the width | PASS | system +1 pt; typewriter +28 / +24 pt (≤ 10 % of 288), where "Engineering EMEA, Lyon. —" and "(Jul 2026–Feb 2027); joined" can't break further (`person-even-long-caption-revealed-typewriter-forest-light.png`) |
| 6 | No line starting with a dash; no number cut from its word | PASS | "Lyon. —" ends its line in every font; "(Jul 2026–Feb 2027)" and "Jun 2026." stay whole |
| 7 | User newline kept, no stub per paragraph | PASS | system [188, 139 ⏎ 228, 178, 178]; typewriter [227, 170 ⏎ 276, 215, 224] (`person-even-newline-caption-revealed-typewriter-light.png`) |
| 8 | VoiceOver label = full text; inside the screen; one copy on reveal and past card | PASS | test assertions, `*-revealing-*`, `*-past-*` shots |
| 9 | Light, dark, forest, typewriter + heavier first letter | PASS | 5 variants |
| 10 | Existing person + Study UI tests | PASS | 16 passed |

## Visual review
Backgrounds edge to edge in all themes; receded name colour after reveal OK; no clipping. The system caption reads as a
clean taper; the typewriter caption has two small notches (≤ 10 %), within the revised rule.

## Bugs
None.
