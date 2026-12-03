# QA: Person card description line breaking (EvenText), branch `ios-balance-fix` @ d3442ec

Verdict: **FAIL**
Date: 2026-12-03 · Simulator: iPhone 17 Pro / iOS 27
Rule: `docs/design-system.md` → "Line breaking", person-card description rows.
Runs: `qa/screenshots/person-even-1/` (new tests, with recordings), `qa/screenshots/person-even-2/` (existing person + Study tests)
Commands:
- `LACARTE_AGENT=qa-balance scripts/ios-ui-test.sh --split --record person-even-1 -only-testing:LaCarteUITests/StudyLineBreakUITests` ❌ 2 passed, 5 failed (all 5 new tests, one assertion: caption line wider than the one above)
- `scripts/ios-ui-test.sh --split person-even-2` with NotesUITests `personTextLayout`, `personCaption`, `personRevealMotion`, `personRevealMotionReduced`, `photoPromptMock`, `photoAnswerAndEmptyFieldSkipped` + `StudyUITests` ✅ 11 passed, 2 skipped (live-only)

## Test added
`StudyLineBreakUITests.testStudyLineBreak_personDescription_{light,dark,forest,typewriter_light,typewriter_forest}`
(widget shard, ≈ 22 s each). Stub deck of four synthetic person notes, one direction each, plus a plain card:
long description as the question (description → name + photo) and as the caption (name → photo + description), and a
description with a user newline both ways. Typewriter = `-cardFont americanTypewriter -cardFirstLetter <true/>`.
Asserts: text found by its full label; frame inside the screen; question: 3+ lines, left edges equal (± 4 pt), block
centred on the card (± 2 pt), last line ≥ 45 % of the widest (long text); caption: within the photo width, under the
photo, every line centred on the photo (± 3 pt), no line wider than the one above (+ 4 pt, long text only); one copy
of the text after reveal and on the past card; past caption frame = live caption frame. Ink lines measured on the
screenshot (`inkLines`, 1/3 pt).

Long text: "Solutions Engineer, Field Engineering EMEA, Lyon. — SE staffed full-time on the Northwind Assistant project
(Jul 2026–Feb 2027); joined Acme in Jun 2026." Newline text: "Head baker at the corner bakery since 2019.⏎Runs the
Saturday bread class for kids and the Sunday market stall by the river."

## Criteria
| # | Criterion | Result | Evidence (person-even-1/, line widths in pt) |
|---|---|---|---|
| 1 | Question: left-aligned, block centred | PASS | `person-even-long-q-light.png`: left edges equal, frame mid 201.0 = card mid 201.0 |
| 2 | Question: last line ≥ ~half, even rag (long) | PASS (system) / borderline (typewriter) | system [357, 332, 336, 274, 181]: last 0.51; typewriter [260, 325, 356, 337, 344]: first line 0.73 of widest, a notch at the top (`person-even-long-q-typewriter-light.png`) |
| 3 | Question with a newline: no stub | **FAIL** | system [311, 110 ⏎ 325, 342, 82]: "the river." alone, 0.24 of the paragraph (`person-even-newline-q-light.png`); typewriter [343, 115 ⏎ 355, 348, 126] |
| 4 | Caption: no line wider than the one above (no notch, no staircase) | **FAIL** | system [183, 205, 196, 208, 162, 190] (`person-even-long-caption-revealed-light.png`); typewriter [224, 232, 190, 158, 197, 216, 172] (`person-even-long-caption-revealed-typewriter-light.png`) |
| 5 | Caption within the photo width, centred | PASS | frame 211 / 234 pt in a 242 pt photo, lines centred ± 3 pt |
| 6 | Caption with a newline: even, no stub | **FAIL** | system [188, 139 ⏎ 185, 221, 178]; typewriter [227, 170 ⏎ 227, 190, 210, 82]: "the river." alone (`person-even-newline-caption-revealed-typewriter-light.png`) |
| 7 | Breaks only at spaces; no number cut from its word ("Feb / 2027") | PASS (system) / **FAIL** (typewriter) | system: no break inside "full-time" or the dates. Typewriter question: "(Jul 2026–Feb / 2027); joined" (`person-even-long-q-typewriter-light.png`); typewriter caption: "project (Jul / 2026–Feb 2027);" (`person-even-long-caption-revealed-typewriter-light.png`) |
| 8 | No line starting with a dash | **FAIL** (typewriter) | caption line 3 "— SE staffed full-time" (`person-even-long-q-revealed-typewriter-forest-light.png`, `person-even-long-caption-revealed-typewriter-light.png`); system font OK ("Lyon. —" ends line 2) |
| 9 | User newline kept | PASS | "since 2019." ends its line in every newline shot |
| 10 | VoiceOver string unchanged (label = full text) | PASS | label match on the question, caption and past card |
| 11 | Text inside the screen, nothing clipped | PASS | all frames inside the window; no clipping seen |
| 12 | No ghost copy on reveal / swipe back | PASS | one element with the label after reveal and on the past card; `*-revealing-*.png` (0.12 s) and `*-past-*.png` show one copy; past caption frame = live |
| 13 | Light, dark, forest, typewriter + heavier first letter | done | 5 variants, same layout per font |
| 14 | Existing person + Study UI tests | PASS | person-even-2: 11 passed |

## Visual review
- Backgrounds edge to edge, light, dark, forest: OK. Receded prompt colour after reveal: OK.
- The long caption (system font) reads as a zigzag: lines 2 and 4 stick out past lines 1 and 3, line 6 past line 5.
- Typewriter caption: 7 lines that narrow to 158 then widen to 216, plus a dash-led line.
- Newline texts: each paragraph is broken on its own, and the last paragraph ends on a short stub, the exact look the user
  reported.

## Bugs
1. **Caption lines are not non-increasing (notches).** Study a person card name → photo + description with the long text
   above (system font, any theme). Expected (design-system "Person card description, caption"): even centred lines,
   none wider than the line above. Actual: widths 183, 205, 196, 208, 162, 190 pt. Typewriter: 224, 232, 190, 158, 197,
   216, 172. Same after reveal of a description prompt. `person-even-long-caption-revealed-light.png`.
2. **Text with a user newline ends on a stub.** Description "Head baker at the corner bakery since 2019.⏎Runs the
   Saturday bread class for kids and the Sunday market stall by the river." As the question (system): last line "the
   river." 82 pt under lines of 325/342 pt. As the caption (typewriter): last line 82 pt under 210. Expected: last line ≥
   about half the width (question), even lines (caption), per paragraph. Looks like paragraphs after a newline fall back
   to plain wrapping. `person-even-newline-q-light.png`, `person-even-newline-caption-revealed-typewriter-light.png`.
3. **Typewriter caption starts a line with a dash.** Long text, `-cardFont americanTypewriter -cardFirstLetter <true/>`,
   name → photo + description (or description prompt revealed): line 3 is "— SE staffed full-time". Expected: the spaced
   dash ends line 2 ("Lyon. —"), as it does with the system font. Probably the width measure misses the heavier first
   letter or the typewriter metrics. `person-even-long-caption-revealed-typewriter-light.png`.
4. **Typewriter breaks a number from its word.** Same setup, description as the question: line 4 ends "(Jul 2026–Feb",
   line 5 starts "2027); joined", the rule's own counter-example; as the caption, "(Jul / 2026–Feb 2027);".
   Expected: no line starts with a number cut from the word before it. `person-even-long-q-typewriter-light.png`.
5. (minor) **Typewriter question rag notch at the top**: first line 260 pt under lines of 325–356 pt
   (`person-even-long-q-typewriter-light.png`). Not a stub, but not an even right edge.

The new test encodes rule 1 (fails today); bugs 2–5 are visual findings (the test logs widths in `PE …` lines).
