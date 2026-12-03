# QA: web person-card description line breaking (branch web-balance-fix, baeb691)

Verdict: **PASS**
Date: 2026-12-03 · Chromium + WebKit (Playwright), 390×844, 1440×900, 1280×720, light + dark
Rule: `docs/design-system.md` → "Line breaking" (revised by manager decision, Dec 2026). Long chains (year chains, phone
numbers) are not kept together and wrap normally: a line starting with a dash or number is accepted there; only
overflow, lone words and extra scroll versus main fail.
Runs: `qa/screenshots/web-person-lines-4/web/` (branch); the same spec on `main` for the scroll baseline (scratch, not kept)
Command: `scripts/web-e2e.sh web-person-lines-4 person-lines.spec.ts study.spec.ts`: ✅ 65 passed, 1 skipped.

## Test change
`web/e2e/person-lines.spec.ts`: the `chain` case is flagged `chain: true`; for it the dash-start, number-start and
break-at-space checks and the 45 % evenness ratios are skipped. New for every case: no line is one word alone. Overflow
(element, lines, window, stage), text unchanged, newlines kept and the per-state stage-scroll JSON stay.

## Criteria
| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Question at 3+ lines: left-aligned, last line ≥ ~45 % | PASS | `se` 390: 280/263/237/223/192; `newline` 276 ⏎ 320/308/211 |
| 2 | Caption centred, balanced, no stub, notch ≤ ~15 % | PASS | `se` 390: 280/263/237/223/192; 1440: 480/467/509 (notch 8 %, last 100 %), `web/chromium/web-person-se-caption-1440-dark.png` |
| 3 | Breaks at spaces; no dash-led line; no number cut (non-chain) | PASS | "Lyon. —" ends its line; "(Jul 2026–Feb 2027);" whole |
| 4 | Chain: no overflow, no lone word | PASS | 390: 292/284/267/260, starts "– 2020" / "45 67 89" (allowed), `web/webkit/web-person-chain-caption-390-light.png`; 1440: 444/465/438 |
| 5 | Newlines kept; text unchanged | PASS | all states |
| 6 | Stage scrolls no more than on main | PASS | every state, browser, size, scheme: overflow ≤ main |
| 7 | study.spec.ts regression | PASS | all passed |

## Visual review
Light/dark edge to edge, no overflow or truncation. Pre-existing, same as main (not a regression): at 1440×900 / 1280×720
the revealed photo card's 3rd caption line sits below the stage's visible area (`web/chromium/web-person-se-caption-1440-dark.png`).

## Bugs
None.
