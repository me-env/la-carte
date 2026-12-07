# QA: 049 No corner credit on station map cards (decision 17, owner 2026-12-07)

Verdict: **FAIL**. The credit removal itself passes on iOS and web. The only failure is bug 1: on the web at 1440 px,
the answer text under the map is cut off. That bug was already there before this branch (it shows in the original 049
run, `la-carte-wt/feat-049/qa/screenshots/049-web/web/chromium/web-study-map-front-1440-light.png`), and the
earlier 049 report missed it.
Date: 2026-12-07 · Simulator: iPhone 17 Pro / iOS 27 · Branch `fix/049-no-corner-credit` (merge 3224799 of iOS ba3a8aa + web ba19f23)
Runs: `qa/screenshots/049-no-credit-mock/`, `qa/screenshots/049-no-credit-web/web/{chromium,webkit}/`
Commands:
- `scripts/ios-ui-test.sh 049-no-credit-mock -only-testing:LaCarteUITests/StationMapUITests` ✅ 5 passed, 0 failed,
  1 skipped (`testStationMap_importedMap_liveAPI`, needs `scripts/e2e.sh`; not run: this change has no API side).
- `scripts/web-e2e.sh 049-no-credit-web station-map.spec.ts` ✅ 13 passed, 0 failed, 7 skipped (WebKit runs 390 light
  only, by design).
- Full UI suite: not run (scope: affected class only; full suite is CI's job).

## Test changes
- `ios/LaCarteUITests/StationMapUITests.swift`: `assertMapBlock` now asserts that `study.map.credit` does not exist and
  that no element's label contains "© OpenStreetMap · IDFM". It runs on every map state, light and dark. The gallery
  asserts 0 `study.map.credit`. The credit was dropped from the "nothing moved" frame set. The menu row
  (`study.menu.mapCredit`) and footer (`editor.station.mapCredit`) checks are unchanged.
- `web/e2e/station-map.spec.ts`: `expectCleanLayout` asserts `study.map.credit` count 0 and no "© OpenStreetMap · IDFM"
  text inside `study.card`. The credit was dropped from `mapItems` and from the overlap/bounds set. The menu
  (`study.menu.mapCredit`, ATTRIBUTION, href) and footer checks are unchanged.

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 19 (no credit on the map card) | PASS | iOS `study-map-front-{light,dark}.png`, `study-map-{terminus,shared,republique,sentier}-{light,dark}.png`; web `chromium/web-study-map-{front,terminus,shared,republique,sentier}-{390,1440}-{light,dark}.png`, `webkit/web-study-map-*-390-light.png`. Asserted absent (element and text) in every state. |
| 21 (lines map, no credit) | PASS | iOS `study-linesmap-front-{light,dark}.png`, `study-linesmap-forest-light.png`; web `chromium/web-study-linesmap-front-*.png` |
| Decision 17: credit in the Study menu | PASS | iOS `study-map-menu-{light,dark}.png` (row shows the full ODbL / IDFM attribution); web `chromium/web-study-map-menu-390-{light,dark}.png` (text + openstreetmap.org/copyright link asserted) |
| 27 / decision 17: station view footer | PASS | iOS `editor-station-map-{light,dark}.png`; web `chromium/web-editor-station-map-390-{light,dark}.png` ("Map data © OpenStreetMap contributors (ODbL)" under the IDFM line) |
| 20 (reveal, nothing moves) | PASS | still asserted (frames + map pixels on iOS, boxes on web) without the credit |

## Visual review
- [x] The freed bottom-right corner is clean in every state. République: roundels 1 and 5 sit on the bottom edge, 9 is
  just above, and nothing collides (`study-map-republique-light.png`). Sentier: the bottom edge has roundel 1, and
  roundel 3 on the right edge is clear (`study-map-sentier-dark.png`). No leftover halo or ghost text where the credit
  used to be, light or dark.
- [x] Labels: no overlaps (asserted on web with a 4 px gap). On iOS, labels in the corner area (Parmentier, Pont Marie,
  Hôtel de Ville) read cleanly.
- [x] Background edge to edge, light and dark. No default blue tint.
- [ ] Long text, no truncation: **fails on web at 1440 px** (bug 1). This bug was already there before this branch.
- Dynamic Type / VoiceOver: deferred (docs/testing.md).

## Bugs
1. **Web, 1440 px wide: the answer under the map is cut in half** (already there before this branch, unrelated to
   the credit). Steps: `scripts/web-e2e.sh <run> station-map.spec.ts`, then open
   `chromium/web-study-map-front-1440-light.png` and `web-study-map-revealed-1440-light.png`. Expected: the "?" (front)
   and the station name "Châtelet" (revealed) are drawn whole under the map, as at 390 px
   (`web-study-map-front-390-light.png`). Actual: only the top half of the glyphs shows. The bottom half is cut along a
   horizontal line just above "Show answer" and the rating row. This happens in every 1440 map state, light and dark:
   front, revealed, terminus, shared, République, Sentier. The `study.map.answer` slot seems too short, or clips its
   overflow, at the desktop size. It also shows in `la-carte-wt/feat-049/qa/screenshots/049-web/`. Owner:
   web-engineer. Test gap: `expectAnswer` reads `innerText` only. QA will add a check that the slot's text is not
   clipped (the text box's height fits inside the slot box) once this is fixed.
