# QA: web person-card description line breaking (branch web-balance-fix, 4e76a12)

Verdict: **FAIL**
Date: 2026-12-03 · Chromium + WebKit (Playwright), 390×844, 1440×900, 1280×720, light + dark
Runs: `qa/screenshots/web-person-lines/web/` (branch), the same spec on `main` for the scroll baseline (scratch, not kept)
Commands: `scripts/web-e2e.sh web-person-lines person-lines.spec.ts study.spec.ts line-breaking.spec.ts card-font.spec.ts rerate.spec.ts`:
103 passed, 12 failed (all 12 = the new `person-lines.spec.ts`, one per browser × size × scheme). Existing study specs: no regression.

Spec: `web/e2e/person-lines.spec.ts`. Three synthetic descriptions, each as the question (description → name + photo)
and as the caption (photo → name + description). Lines measured from one-character `Range.getClientRects()`;
per-state lines, widths and `#study-stage` vertical overflow written to `web/person-lines/<browser>-<width>-<scheme>.json`.
- `se`: "Solutions Engineer, Field Engineering EMEA, Lyon. — SE staffed full-time on the Harbor Freight Assistant project (Jul 2026–Feb 2027); joined Acme in Jun 2026."
- `newline`: "Head of Design at Northwind, Berlin.⏎Previously led the mobile team at Contoso (2019–2023); speaks at design meetups across Europe every spring."
- `chain`: "Board seat 2016 – 2017 – … – 2026; office line +33 1 23 45 67 89 — ask for the front desk."

## Criteria
| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Question at 3+ lines: left-aligned, last line ≥ ~45% of the widest | **FAIL** | `se` at 390 (both browsers): widths 334/261/242/263/**94** ("in Jun 2026."), `web/chromium/web-person-se-question-390-light.png`; `chain` all sizes: last line 82/334 at 390. Alignment left: PASS |
| 2 | Caption under photo + name: centred, balanced | **FAIL** (chain) | `se`, `newline` PASS (e.g. `se` 390: 280/263/237/223/192). `chain` caption: "Board" alone on line 1, and WebKit 390 ends on "front desk." (82 of 334): `web/webkit/web-person-chain-caption-390-dark.png` |
| 3 | Breaks only at spaces; "full-time", "Jul 2026–Feb 2027" whole; no line starts with a dash | **FAIL** (chain) | `se`/`newline` PASS everywhere. `chain` question at 1280/1440 (both browsers): a line starts with "– 2023" / "– 2024": `web/webkit/web-person-chain-question-1440-dark.png` |
| 4 | User's newlines kept | PASS | `newline-*` all states |
| 5 | Very long joined runs wrap inside the column, no horizontal overflow | PASS (overflow) | No element/stage/window overflow in any state. But see bug 2: the run is pushed whole to a new line first |
| 6 | Text copy unchanged | PASS | `textContent` equals the source in every state |
| 7 | Card scrolls no more than on main (390, 1440, 1280) | **FAIL** (chain) | `chain` at 1280 and 1440, both browsers, both schemes: stage overflow 55 px vs 25 px on main (question revealed, caption front, caption). Everything else equal or less |

## Visual review
- Light/dark backgrounds edge to edge, no tint: OK. No truncation or overflow.
- Pre-existing (also on main, not a regression): at 1440×900 and 1280×720 the revealed photo card's 3rd caption line sits below
  the stage's visible area (stage overflow 25 px), so the rating row appears right under line 2 and the last line needs a scroll
  (`web/chromium/web-person-se-caption-1440-light.png`). Worth a follow-up.

## Bugs
1. **Stub last line on the user's own example (question, phone)**: 390×844, description-prompt person card with the `se` text →
   expected last line ≥ ~half the widest → actual "in Jun 2026." alone (94 px of 334 Chromium, 94 of 287 WebKit). `text-pretty`
   doesn't even the rag once "Jun 2026." / "(Jul 2026–Feb 2027);" are inline blocks. Main ended on a 246 px line here.
   `qa/screenshots/web-person-lines/web/chromium/web-person-se-question-390-light.png`
2. **Over-wide joined run leaves a one-word first line**: `chain` text, any size, question and caption → the run
   "seat 2016 – … – 2026;" is wider than the column, so the inline-block drops to line 2 and "Board" stands alone on line 1
   (45–55 px). Expected: a run wider than the line starts on the current line (falls back to normal inline wrapping).
   `web/webkit/web-person-chain-question-1440-dark.png`, `web/webkit/web-person-chain-caption-390-dark.png`
3. **Line starting with a dash inside an over-wide run**: `chain` question at 1280/1440 → line 3 begins "– 2023" (WebKit) /
   "– 2024" (Chromium). The browser breaks before the en dash inside the inline-block. Expected: no line starts with a dash.
4. **More scrolling than main**: consequence of bug 2, the `chain` card at 1280×720 and 1440×900 scrolls 55 px vs 25 px on main
   (all revealed / photo-prompt states, both browsers).
