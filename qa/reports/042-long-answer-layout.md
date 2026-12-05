# QA: 042 Long answer layout

Verdict: **PASS**. All criteria pass, including AC 5 as amended by the manager on 2026-12-05 ("centred, line widths
unchanged from main"). The wider second line of a 2-line centred answer is an older defect that main shares; it is
now a backlog follow-up and is logged by the tests, not failed (first run: FAIL on the original AC 5, see "Bugs").
Date: 2026-12-05 · Simulator: iPhone 17 Pro / iOS 27 · Web: Chromium + WebKit, 390 × 844 (touch) and 1440 × 900, 2×
Branch: `long-answer-qa` = main 181b9e9 + `long-answer-ios` (3509b29) + `long-answer-web` (59f803e) + these tests
Runs:
- iOS: `qa/screenshots/042-mock/`. Run on main for comparison: `qa/screenshots/042-main-ios/` (the same test file on
  main 7915749, light only).
- Web: `qa/screenshots/042-web/web/{chromium,webkit}/web-study-*.png`, plus metrics in `042-web/web/long-answer/*.json`.
  Main baseline: `qa/screenshots/042-web-base/`.

Commands:
- `scripts/ios-ui-test.sh --split 042-mock -only-testing:LaCarteUITests/StudyLineBreakUITests`: 9 passed, 0 failed
  (after the AC 5 amendment; the first run was 7 passed, 2 failed on the original AC 5).
- `scripts/web-e2e.sh --baseline <main + long-answer.spec.ts> 042-web long-answer.spec.ts person-lines.spec.ts
  line-breaking.spec.ts`: 0 regressions vs main (the 8 failures then were the original AC 5 notch, failing on main
  too). After the amendment, `scripts/web-e2e.sh 042-web long-answer.spec.ts`: 8 passed, 0 failed.
- `scripts/e2e.sh`: not run. 042 is view-only with no API change, and the stub and fresh-API decks above carry the
  spec's synthetic cards. The full UI suite is left to CI (local QA runs only the affected classes).

Tests:
- iOS: `ios/LaCarteUITests/StudyLineBreakUITests.swift`
  - new `testStudyLineBreak_longAnswer_{light,dark}`;
  - the layout D assertion in `run()` now follows AC 3 (the block centred on the widest line, no longer on its left
    edge).
- Web: new `web/e2e/long-answer.spec.ts`. All the spec's synthetic cards are created inside the tests.

## Acceptance criteria
iOS numbers are from the light run (dark is identical). The column is `study.card`, 16–386 pt, centre 201.
Web numbers are Chromium. WebKit is within 1 px, except where noted.

| # | Result | Evidence |
|---|---|---|
| 1 | PASS | iOS: 3 lines, widths 302.7 / 287.7 / 224.0, one left edge (x 49.3–50.0), last line 74 % of the widest. `042-mock/study-basic-long-answer-{light,dark}.png`. On main: 344 / 352 / 120, last 34 % (bug reproduced, `042-main-ios/study-basic-long-answer-light.png`). Web 390: 272 / 267 / 284, one left edge, last line is the widest. `web-study-basic-long-answer-390-*.png`. |
| 2 | PASS | iOS: block centre 200.7 vs 201 (main: 192.8). Web 390: 195.0 vs 195 (main: Chromium 176.4, WebKit 166.0). The box is fitted to the widest line (284 px). |
| 3 | PASS | iOS layout D: the question's widest line is 350.3 pt (≥ 85 % of 370). The answer spans x 49.3–352.0, inside the question line (25.7–376.0), and its centre is 200.7 vs the line centre 200.8. `study-basic-long-answer-layoutD-*.png`, plus the existing `study-wrap-wide-back-*`, now on AC 3. Unit test: `StudyCardTextTests` covers `referenceWidth` and `answerUsesEvenText`. |
| 4 | PASS | iOS: answer frame minX 16.0 = question frame minX 16.0, ink edge 16.7 = 16.7. Web: answer edge 24 = question edge 24 at 390, 547 = 547 at 1440. `study-basic-leading-question-*`, `web-study-basic-leading-question-*`. |
| 5 | PASS (amended) | "The shared configuration repository and its build system", a 2-line answer under "Config repo?". Lines centred (±4), line count and widths equal to main's (±2): iOS 189.3 / 229.7 pt, web 390 191 / 232 px (WebKit 233), web 1440 one line. The notch (second line wider: iOS 40.3 pt, web 41 px) is logged, not failed. `study-basic-short-answer-*`, `web-study-basic-short-answer-*`. |
| 6 | PASS | iOS: 6 lines, max 303.0 (> caption width 288), one left edge 49.0–50.3, last line 77 %, centre 200.5. On main: 7 centred lines inside 288, last 48 % (bug reproduced). Web 390: 6 lines, one left edge 42, last ≥ 50 %, centre 194.6/195, `max-width` = card column (578px), not the caption width. Web 1440: 4 lines, centre 835.7/836. `study-person-nophoto-description-long-*`, `web-study-person-nophoto-description-long-*`. |
| 7 | PASS | iOS: 1 line of 182.3 pt, centre 200.5. Web: 1 line, centre 195.0 at 390 and 836.0 at 1440, full column. `study-person-nophoto-description-short-*`, `web-study-person-nophoto-description-short-*`. |
| 8 | PASS | iOS: 7 lines centred on the photo, inside photo + 24 pt, notch ≤ 15 %. Widths 282.3 / 250 / 271.3 / 264.7 / 244 / 234.3 / 135, **identical to main**. Web: `text-align: center`, `max-width` = caption width, every line centred ±4. Line texts identical to main at both widths in both browsers. `study-person-photo-description-*`, `web-study-person-photo-description-*`. The existing `personDescription` tests (5 variants: light, dark, forest, typewriter) pass. |
| 9 | PASS | Web (B and P, plus Pq and the caption): breaks only at spaces, no line ends mid-word (so no hyphenation), no line starts with a dash or a cut number, text unchanged, no overflow, no sideways scroll. iOS: ink is inside the column, the text is found by its full label, one copy. Vision OCR of the screenshots shows every line break at a space with no hyphen ("…repository and / build system… / releases, and cluster settings."; "…audio/video / distribution projects, North Radio group. / …"). `person-lines.spec.ts` and `line-breaking.spec.ts` pass with 0 regressions vs main. |
| 10 | PASS | All of the above in light and dark, on iPhone 17 Pro and on web at 390 × 844 and 1440 × 900, in Chromium and WebKit. |

### Manager decisions
| Decision | Result | Evidence |
|---|---|---|
| (1) iOS, no photo, description as the prompt: keeps the full column after reveal | PASS | Before reveal: 7 lines in the prompt font, left-aligned, max 360.7. After reveal: 6 lines in body (revealed prompts use body), left edge 49, max 303 > 288, last 77 %, centre 200.5. `study-person-nophoto-description-prompt{,-revealed}-*`. On main after reveal: 7 centred lines inside the caption width. |
| (1) With a photo, it is still a caption | PASS | `testStudyLineBreak_personDescription_*` case long-q. After reveal the caption is centred on the photo and within photo + 24 (`person-even-long-q-revealed-*`). |
| (2) Web: the prompt description's box is fitted to its widest line | PASS | Pq at 390: box 306 vs widest 305, box left = text edge 42, centre 194.6/195. At 1440: box 537 vs widest 536, centre 835.7/836 (main: 815.2). Same lines before and after reveal. `web-study-person-nophoto-description-prompt{,-revealed}-*`. |

### Web at 1440: B is 2 lines
At 1440, B fits in 2 lines (489 / 507 px), so it falls under AC 5 (1–2 lines). The lines are centred (835.7 vs
836) and their widths equal main's; the 18 px notch is logged like AC 5's (`web-study-basic-long-answer-1440-*`).
AC 1 is specified at 390, where B passes.

## Visual review (docs/design-system.md checklist)
- [x] Background runs edge to edge, light and dark (all `study-*` and `web-study-*` screens).
- [x] Nothing competes with the centred text, and there is no blue tint.
- [x] The long answer and the no-photo description read as one centred block, left-aligned, with an even rag and no
  stub. This matches the reference feel of the prompt description.
- [x] Long text wraps with no truncation. No hyphenation shows in B or P.
- Dynamic Type and VoiceOver: deferred (docs/testing.md).

Observation (not a failure): the iOS prompt description "Pq" (description → name, no photo) has a last line of
173 / 360.7 = 48 %. That meets the design system's ≥ 45 % prompt rule; AC 6's 50 % applies to the revealed text.

## Bugs
None open. Resolved by the AC 5 amendment (option a); the defect below is a backlog follow-up:

1. **AC 5 (original wording): a 2-line centred answer has a notch (the second line is wider than the first), on iOS and web.**
   This is pre-existing: main draws the identical lines.
   - Repro:
     1. Make a basic card, front "Config repo?", back "The shared configuration repository and its build system".
     2. Reveal it on iPhone 17 Pro, or on web at 390 × 844.
   - Expected (AC 5): no line wider than the one above.
   - Actual: iOS 189.3 → 229.7 pt; web 191 → 232 px.
   - The web 2-line B at 1440 × 900 has the same defect: 489 → 507 px.
   - Screens: `042-mock/study-basic-short-answer-light.png`, `042-web/web/chromium/web-study-basic-short-answer-390-dark.png`,
     `042-web/web/webkit/web-study-basic-long-answer-1440-light.png`.
   - Cause: iOS draws 1–2 line answers with `Text` + `.balancedLines()`, and web uses `text-balance`. Neither stops a
     notch (only `EvenLines`' balanced goal penalises one).
   - Fix options:
     - (a) The architect amends AC 5 to "unchanged from main". 042 then passes as is.
     - (b) Draw centred 1–2 line answers with the balanced `EvenText` (iOS) and an equivalent on web, as a follow-up.

## Notes
- The iOS comparison with main built a temporary main worktree. Its Xcode DerivedData is still in the default
  location (a few GB); the manager can clear it.
- Tooling request: iOS has no per-line text from a render, so QA judges "breaks only at spaces" by running Vision OCR
  on screenshots with a throwaway script. It would help to have `design-review.py --mode text --ocr`, or line texts in
  the iOS render boxes.
