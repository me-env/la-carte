# QA: 065 Map labels stay put while panning

Verdict: PASS (see "Runs" for the web regression run's environment note)
Date: 2027-01-01 · Simulator: iPhone 17 Pro / iOS 27 · Chromium + WebKit (Playwright) · code: int/fixed-labels 3ce7e947 merged with origin/main (063)
Runs: `qa/screenshots/065-mock/`, `qa/screenshots/065-e2e/`, `qa/screenshots/065-web/web/{chromium,webkit}/`,
`qa/screenshots/065-web-pre/` (existing specs before the QA edits), `qa/screenshots/065-web-sm*/` (station-map reruns)
Commands:
- `scripts/ios-ui-test.sh --split 065-mock -only-testing:…/PlaceMapUITests …/StationMapUITests …/GeoMapUITests` ✅ 26 passed, 0 failed, 4 skipped (`_liveAPI`)
- `scripts/e2e.sh 065-e2e` (the three map `_liveAPI` tests) ✅ 3 passed
- `scripts/ios-test.sh` ✅ (incl. `FixedMapLabelsTests`, 10 tests) · web vitest (`placeMap`, `StudyMapZoom`, `StudyPlaceCard`, `softMaps`) ✅ 158 passed
- `scripts/web-e2e.sh 065-web place.spec.ts station-map.spec.ts map-card-stage.spec.ts`: ❌ not green, environment only (below)
- Full UI suite: not run locally (UI test scope rule: affected classes only; CI runs the rest)

### Web run and the environment
- 065-web-pre (the existing specs, unmodified, on the 065 code): every test ran to the end; the only failures were the
  checks 065 supersedes (below, "Test updates") plus two WebKit flakes (`Failed to load resource: The network
  connection was lost` on a review POST; `study.back` box null once). No other assertion failed.
- Later runs (after the test updates): the new 065 tests pass in both browsers (`place_panLabels_390_{light,dark}`
  Chromium + WebKit, `map_panLabels_390_{light,dark}` Chromium + WebKit dark). Most `station-map.spec.ts` tests that
  import the 4-line Paris deck then failed at `signIn` (`study.card` not visible in 10 s). Cause measured, not the
  app: the API's `GET /cards/due` took 8–12 s (≤ 2 s in 065-web-pre on the same code; API untouched by 065); the Mac had
  14.4 of 15.4 GB swap used and a game running. A probe on that deck found the first card after 11.4 s with no
  long task in the page (the wait is the API). The tests of those files that got past sign-in passed
  (`map_lines_*`, `map_fallback_390`, `map_forest_390`, `map_roundels_390_light` Chromium, `map_menuEditor_390_dark`).
  A one-worker rerun of the failed set (`065-web-sm2`, stopped after 4 tests to give the Mac back): `place_hiddenInput_1280`
  ✅, `map_station_390_dark` ✅ end to end (the full 052 flow with the updated checks), `map_station_390_light` and
  `_1440_light` ❌ again at `signIn` (same API latency). To close: rerun `station-map.spec.ts` on an idle Mac.

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1 | PASS (unit) | iOS `FixedMapLabelsTests.twoCentresAtOneZoomGiveIdenticalLabels`, `theLabelKeyIgnoresTheCentre`; web `placeMap.test.ts` "layouts take the zoom bucket", "a layout doesn't depend on the view's centre" |
| 2 | PASS | Web `place_panLabels_390_*` (Chromium + WebKit): Châtelet hidden card at 386 %, drags 120 → / 240 ← / 120 → / 120 ↓ / 240 ↑: every landmark's text box moved by the dot's delta ± 0.5 px, same set each time (STADE DE FRANCE, BOIS DE BOULOGNE, BOIS DE VINCENNES), none removed while crossing an edge. iOS `testPlace_panLabelsFixed` (383 %): `qa/tools/rigid-shift.py` on each consecutive pair → 0 differing pixels outside the fades (light + dark, `place-pan-{start,moved,left,back,down,up}-*.png`). Revealed names on a pan: the revealed map is frozen (051 AC 16), so unit only (`aPanMovesEveryLabelByExactlyThePan`, web AC 2/3/5 test) |
| 3 | PASS | iOS `065-mock/stationmap-pan-edge-light.png` (Pyramides cut and faded at the top, Les Halles at the right), `stationmap-pan-right-*.png` (Les Halles, Cité, "AIS" cut at the edges), `place-pan-edge-dark.png` ("La Défense", the pick's name, cut by the left edge in the fade), `place-pan-moved-light.png` ("…NE" landmark cut on the left); web `web-stationmap-pan-edge-390-light.png` (Barbès–Rochechouart cut at the right, Pigalle fading bottom-left), `web-place-pan-edge-390-dark.png`; web notes list the names crossing edges (e.g. SACRÉ-CŒUR, NOTRE-DAME, PANTHÉON, GRAND PALAIS) |
| 4 | PASS | Web `map_panLabels_390_*`: Anvers (line 2) start at 952 %, target dragged to 30 px from the right, left, bottom and top edges: offered names (Barbès–Rochechouart, Pigalle, Blanche) and every landmark moved by the target's delta ± 0.5, same set. iOS `testStationMap_panLabelsFixed` (Châtelet 052, 955 %): target deltas measured on `study.map.target` (161, −332, 161, 187.7, −385.3, 187.7 pt), rigid-shift diff 0 px on every pair that overlaps; start → first move differs only by the roundels (they go on the first move, N11) and 1-px text rasterisation (Pyramides' ink box moved exactly +161.00 pt, Pont Neuf +161, −0.33) |
| 5 | PASS (unit) | revealed map is frozen in the UI; iOS `revealedNamesKeepTheirSidesWithinTheRevealBucket`, `zoomingOutOfTheRevealRelaysTheNames`; web "revealed names keep their sides through any pan and any pinch within a zoom step" |
| 6 | PASS | unit (`aPinchWithinABucketKeepsTheLayout`, `theStartBucketIsLaidOutAtTheStartZoom`, web "layouts take the zoom bucket"); UI: no pan changed the zoom value or the label set (above); landmarks shown at 383–386 % (layout zoom 3.36 ≥ 3) |
| 7 | PASS (unit) | iOS `labelsClearEachOtherAcrossTheBucket` (4, 5.66, 8, 11.3); web AC 7 test; on screen `expectCleanLayout`'s overlap check over every label (on or off the frame) passed in every station-map test that rendered |
| 8 | PASS | iOS `testStationMap_study` ✅, `study-linesmap-front-{light,dark}.png` (049 square, names and LOUVRE / SAINTE-CHAPELLE / NOTRE-DAME inside, unchanged); web `map_lines_*` ✅ (`expectLabelClearance` ≥ 24 px still asserted on the static square); 052 zoom: roundels still asserted ≥ 40 px in, names only noted |
| 9 | N/A | 062 (landmark markers) not merged on this branch |
| 10 | PASS (unit / review) | iOS `labelsAreLaidOutOncePerBucket` (a pan and a pinch within the bucket lay out once); web labels are `$derived` on `zoomBucket(zoom)` (`PlaceMap.svelte` `bucket`, `placeBucket`) |

## Test updates (this QA)
- New: iOS `PlaceMapUITests.testPlace_panLabelsFixed`, `StationMapUITests.testStationMap_panLabelsFixed` (existing
  classes and shards); web `place_panLabels_390_{light,dark}` (place.spec.ts), `map_panLabels_390_{light,dark}`
  (station-map.spec.ts); `qa/tools/rigid-shift.py` (shift one shot by the pan, diff outside the 40 pt fades, report
  blobs).
- Superseded by 065 decision 2 / AC 8, changed in `station-map.spec.ts`: `expectCleanLayout` no longer asserts labels
  inside the frame on the zoomable map (static square: unchanged); `expectEdgeClearance` (052 zoom) asserts roundels
  ≥ 40 only, names' distance is noted. These were the 065-web-pre failures (e.g. "EIFFEL TOWER leaves the square",
  "Opéra 11.3 px from the edge (≥ 24)").

## Visual review (docs/design-system.md checklist)
- [x] background edge to edge, light + dark (all shots above)
- [x] nothing competes with the centred text; no default blue tint
- [x] labels cut at an edge sit under the 40 pt fade (muted, not hard-clipped mid-contrast): iOS + web
- [x] iOS / web parity on the same state: `place-pan-edge` (Châtelet name left of its mark, La Défense cut left) matches on both
- Dynamic Type / VoiceOver: deferred (docs/testing.md)

Observations for the owner (by the spec, not bugs):
1. The opening view can now show cut names: Grands Boulevards 052 at 390 draws "Opéra" 11 px from the left edge, in the
   fade, and "…CE VENDÔME", "…'ORSAY" cut (`065-web-sm/web/chromium/web-study-map-roundels-grandsboulevards-390-light.png`).
   Before 065 the 24 px rule kept Opéra fully inside. Allowed by decision 2.
2. Landmarks between 3.36× and 4.76× are laid out at 3.36×, so central Paris landmarks (NOTRE-DAME, LOUVRE) collide
   with dots and are not drawn on the hidden place card at ≈ 3.8× (iOS `place-pan-up-dark.png`, web notes: only
   STADE DE FRANCE, BOIS DE BOULOGNE, BOIS DE VINCENNES). Decision 1's tightest-spacing rule.

## Bugs
None in the product.

Tooling request: the web e2e API (SQLite, one process) slows to 8–12 s per `GET /cards/due` under memory pressure, which
times out `signIn` (10 s) on the 4-line Paris deck; a run-level health line (API p95 latency, swap use) in
`scripts/web-e2e.sh` would tell an environment failure from a product one without manual log digging.
