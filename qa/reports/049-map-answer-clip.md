# QA: 049 Web station map answer clip at 1440 (fix 5cd645d, spec amended 7223d54)

Verdict: **PASS**. At 1440 × 900 the answer under the map now shows in full, front and revealed, on the station card
and on the lines card. The map is 340 px at most and shrinks in a short stage, like `photo-fit`. At 390 px wide it is
still exactly 340. Nothing moves on reveal. The new "inside the stage" check fails on the old code (negative control
below), so it really catches the bug.
Date: 2026-12-07 · Branch `fix/049-map-answer-clip` (5cd645d web fix + 7223d54 spec amendment)
Run: `qa/screenshots/049-map-clip/web/{chromium,webkit}/`
Commands:
- `scripts/web-e2e.sh 049-map-clip station-map.spec.ts` ✅ 13 passed, 0 failed, 7 skipped (WebKit runs only 390 light, by
  design).
- Negative control: the same updated spec on a temp worktree of 6225c95 (before the fix),
  `--project=chromium -g 1440` ❌ 4 failed, as expected. Example:
  `Châtelet front: study.map.answer {"y":606,"height":48.9} not inside the stage {"y":242,"height":392}`. The lines
  card failed the same way: `study.lines.station` and all 5 `study.lines.roundel` were outside the stage, front and
  revealed.
- iOS: not affected (web-only fix). Full web suite: not run (scope is the affected spec; the full suite is CI's job).

## Test changes (`web/e2e/station-map.spec.ts`)
- `expectCleanLayout`: the exact 340 × 340 check is replaced by four checks:
  - the map is square (within 0.5 px);
  - its side is between 200 and 340;
  - at 390 px wide it is exactly 340.
- New clip check: every box of the answer must lie fully inside the card stage's visible box (`study.card`, the scroll
  box). On the station card that is `study.map.answer`. On the lines card it is `study.lines.station` and each
  `study.lines.roundel`.
- `expectCleanLayout` now also runs on the revealed Châtelet station card, so the clip check covers the front and the
  revealed state on both card kinds. The lines card was already checked after reveal.
- "Nothing moves on reveal" is unchanged: `expectSame` on the map box, labels, places and roundels, plus the lines
  row and name boxes.

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 19 (map size, amended: ≤ 340, ≥ 200, the answer always fits; 340 at 390 px wide) | PASS | Asserted in every map state, at both widths and in both schemes. At 1440 the map is about 294 px on the station card and about 244 px on the lines card (screenshots; this matches the spec's measured values). At 390 it is exactly 340: `chromium/web-study-map-revealed-390-light.png`. |
| Answer whole inside the stage (the bug) | PASS | `chromium/web-study-map-front-1440-dark.png` ("?" whole), `chromium/web-study-map-revealed-1440-{light,dark}.png` ("Châtelet" whole, clear of the rating row), `chromium/web-study-linesmap-revealed-1440-light.png` (name + 5 roundels whole, above Forgot/Hard/Got it/Easy) |
| 20 / 22 (nothing moves on reveal) | PASS | `expectSame` on the station card and the lines card at both widths. The lines row and name boxes are equal. |
| 24 (labels inside the square, no overlap) | PASS | Unchanged checks, all green. They measure with getBBox in viewBox units, so they hold at the smaller size. |

## Visual review
- [x] 1440 light and dark: the answer ("?" / "Châtelet" / the lines row) shows in full. There is a clear gap above the
  rating row, and nothing overlaps.
- [x] 1440: the map is centred in the column. The fades, roundels and labels all scale together, and nothing is
  clipped at the square's edge.
- [x] 390 light and dark: no change from before. The map is 340, the answer and roundels sit under it, and the rating
  row is well clear (`chromium/web-study-map-revealed-390-light.png`, `chromium/web-study-linesmap-revealed-390-dark.png`).
- Observation (not a failure, for design-lead): the SVG scales as a whole, so at 1440 the map labels shrink with it.
  The lines map is at about 72 % (244/340), so the caption-size labels draw at roughly 9 px CSS. They are legible on
  the 2× screenshot (`web-study-linesmap-revealed-1440-light.png`) but small next to the 44 px roundels below.
  Labels that keep their size while the square shrinks would need a re-layout per size. That is a design question,
  not part of this fix.

## Bugs
None.
