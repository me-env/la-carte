# QA: 057 Soft maps everywhere (iOS)

Verdict: **PASS** (re-verdict 2026-12-24: the one bug, 049 Grands Boulevards without "Opéra", is accepted by spec 057
manager decision (d) as a label-width difference only; first verdict was FAIL)
Date: 2026-12-24 · Simulator: iPhone 17 Pro / iOS 27 · Branch: `qa/057-ios` = `origin/feat/057-ios` @ 7699023 (review
fixes: reveal roundels latched, names avoid served roundels only) + these tests
Runs: `qa/screenshots/qa057i-r3/` (final mock run), `qa/screenshots/qa057i-e2e2/` (final live run); earlier rounds
`qa057i/`, `qa057i-r2/`, `qa057i-e2e/` (6aefdf7, same results)
Commands:
- `scripts/ios-ui-test.sh --split 3 qa057i-r3 -only-testing:…/PlaceMapUITests …/StationMapUITests …/GeoMapUITests …/TransitUITests`:
  ✅ 26 passed, 0 failed, 4 skipped (the `_liveAPI` tests); each test runs light and dark itself, forest in its `_forest` test
- `scripts/e2e.sh qa057i-e2e2 -only-testing:…/testGeo_placeLyon_liveAPI -only-testing:…/testPlace_importedPlace_liveAPI`: ✅ 2 passed
- `scripts/ios-test.sh -only-testing:DesignSystemTests/{StationMapZoomTests,StationMapLayoutTests,PlaceMapViewportTests,GeoShapeTests}`: ✅ 78 passed
- Full UI suite: not run locally (the affected classes only; the full suite runs on CI)
- Round 1, `testGeo_tour`, failed once on "Failed to get screenshot: Timed out" (simulator load, not the app); it passed in r2 and r3

## Test changes (ios/LaCarteUITests)
- `PlaceMapUITests.assertFront`: AC 1. `study.place` spans 0…402 ± 1 pt (it was "≥ 8 pt from each edge"); new
  `assertEdgesPaper`: 36 points on the slot's outermost rows and columns (0.5 pt in) equal the paper. This runs on the front,
  zoomed and wrong states, in light, dark and forest.
- `point()`: 057's fit, `s = min(w − 2·fadeX, h − 2·fadeY) / 2` on the clear area's centre (fadeX = clamp(48, 0.1 w, 112),
  fadeY = min(80, max(24, 0.18 h))). Every station tap lands on its dot (La Défense, Les Halles, Pont de Neuilly).
- `assertPaper`'s "left margin" probe moved to the map's outermost column (x = 0.5).
- The wrong state (Châtelet, pick Les Halles): the answer and pick are inside the clear area (decision 2). It was "inside the frame".
- `testPlace_forest`: adds Châtelet front, zoomed ×6 and wrong in forest.
- New `testPlace_edgeSwipeOverFullWidthMap` (AC 5).
- `StationMapUITests.assertMapBlock`: AC 6. The 340 square's outermost rows and columns equal the paper, so there is no
  hairline or radius. This covers B (zoomable) and C (static/fallback/live), light and dark.

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1 | PASS | `testPlace_study` / `_forest`: `study.place` frame (0, 258.7, 402, 475.3) (log `PlaceMapUITests_testPlace_study.txt`). All 36 edge probes equal the paper (#F9FAF5 / #1A1A1A / #0E1913) on front, zoomed and wrong. `qa057i-r3/study-place-front-light.png`, `-dark`, `study-place-front-chatelet-forest-light.png`. No box, hairline or corner is visible |
| 2 | PASS (unit) | `PlaceMapViewportTests`, 78/78. On screen: every 1× tap with 057's fit hits its dot |
| 3 | PASS (unit) | `PlaceMapViewportTests` |
| 4 | PASS | unit; on screen the answer and pick frames are inside the clear area (48, 338.7, 306, 315.3), `study-place-wrong-*.png` |
| 5 | PASS | `testPlace_edgeSwipeOverFullWidthMap`: Châtelet zoomed (not 100 %), then a left-edge swipe opens the past card (La Défense, `study.rated`). `study-place-edge-zoomed-light.png`, `study-place-edge-past-light.png`. Note: the back swipe is a `UIScreenEdgePanGestureRecognizer`, so a synthesized drag from x = 8 pt does not trigger it (round 1). From the edge, as in 038/056, it does |
| 6 | PASS | square edge probes = paper (B `study-map-zoom-front-*`, C `study-map-fallback-light`, live). Target, names and roundels are opaque on screen. 052 AC 5 start framing still passes (`testStationMap_zoom`, zoom 935.7 %) |
| 7 | PASS | water is a flat `mapSea` fill with no shore and no road across it: `study-place-zoomed-light/-dark/-forest`, `study-place-wrong-*`, `study-map-zoom-front-*`, `study-geo-paris-place-pinned-light`. A 4× crop of the 1× Seine shows a flat fill with no darker edge. Parks are `mapPark` with no outline. `mapWater` grep: none in the sources |
| 8, 9, 10 | PASS (unit) | `GeoShapeTests`, `StationMapLayoutTests`, `StationMapZoomTests` |
| 11 | PASS | a place-card dot tap reveals at once: `assertRevealedAtOnce` (no `study.place.selected`, corners keep the paper, no black backdrop) on La Défense and Les Halles in all 3 themes. Free pin: `testGeo_tour` `assertHeld` on Eiffel Tower, `study-geo-paris-place-pinned-light.png` (screen drawn in on black). Reduce Motion: `testGeo_reduceMotion` |
| 12 | PASS | `testPlace_loadingAndError`: `study-place-loading-light.png`, `study-place-error-light.png`, centred with no border |
| 13 | PASS | `TransitUITests` strips (`study-strip-*`), France location (`study-geo-place-front-*`) unchanged |
| 14 | **PASS** (labels: decision (d)) / roundels PASS | Roundels match N12 on screen and in the unit tests (`StationMapZoomTests.chateletRoundelsMatchTheWeb`, `otherCardsRoundelsMatchTheWeb`, `roundelsRideTheirStrokes…`; `StationMapLayoutTests` C lists). On screen: Châtelet B 1, 4, 7, 11, **14**, 3, 10 (`study-map-zoom-front-light.png`); Grands Boulevards B 8, 9, 1, 4, 5, **7**, 11, 12, 14 with **Opéra** and LOUVRE (`study-map-shared-zoom-front-light.png`). C Grands Boulevards has the right roundels but **no Opéra**: accepted by decision (d), see Re-verdict |
| 15 | n/a on iOS UI | web UI criterion; iOS unit tests pass. iOS draws reveal roundels (`study-place-wrong-*`: 3, 4, 7, 11, 1, 14), but has no `study.place.roundel` accessibility element (see notes) |
| 16 | PASS | B fade measured on `qa057i-r3/study-map-panned-{light,dark}.png`, which has no roundels after the pan (script below). 50 % falls at 31.3 / 29.7 / 33.7 / 32.0 pt (light: top, bottom, left, right) and 32.0 / 32.0 / 34.0 / 32.0 pt (dark). The 25 % point is at 23–26 pt and 90 % at 40–47 pt, as N14's stops give (24 / 32 / 48). The light edges spread over 4.3 pt, but the method is noisy (the 99th percentile of sparse diagonal strokes). The fade is one symmetric mask (`StationMap.squareFade`, stops at `mapFeatherFade / 340`) shared by B and C, so the edges cannot differ by construction. C has no roundel-free render, so its fade was not measured separately |
| 17 | PASS (iPhone) | fronts read `Zoom 100%` (`assertFront`); the web part is the web QA's |

Live: `testPlace_importedPlace_liveAPI` (full-width live map, `qa057i-e2e2/study-place-live-front-light.png`) and
`testGeo_placeLyon_liveAPI` both pass.

## Visual review (docs/design-system.md checklist)
- [x] Paper runs edge to edge in light, dark and forest. The place map melts into the page with no box on any side, and the slot edges equal the paper
- [x] Nothing competes with the station name. There is no default blue tint. Line colours are unchanged
- [x] Circle buttons unchanged
- [x] NOTRE-DAME is labelled in the place wrong state, light, dark and forest (N10): `study-place-wrong-{light,dark}.png`, `study-place-wrong-forest-light.png`
- [x] Water is flat with no shore (N6) in all three themes; parks are soft patches
- [ ] Not a blocker (backlog 165): at 1× the Seine's port basins west of Paris (Gennevilliers) show as sharp spikes on the water fill (`study-place-front-light.png`, upper left). This is the shaping the critic judges, not a 057 regression
- Dynamic Type / VoiceOver: deferred (docs/testing.md)

## Bugs
None open. Former bug 1, accepted by decision (d) (see Re-verdict):
1. ~~**049 static map (C), Grands Boulevards: the "Opéra" name is gone.** Open `LA_CARTE_SCREEN=…` gallery tile
   Grands Boulevards, or a 049 lines card (`qa057i-r3/gallery-station-map-5-light.png`). Expected (N12 table, "Labels (C),
   N11: unchanged (Bonne Nouvelle, Opéra, LOUVRE)", and main, where
   `StationMapLayoutTests.swift:86` expects `["Bonne Nouvelle", "Opéra"]`): Opéra is labelled under its dot (left of the
   target). Actual: only Bonne Nouvelle and LOUVRE. The Opéra dot is unlabelled even though the roundel there (14) is a
   non-served line, which N11 places after the names. Commit 4aecd20 changed the test expectation to
   `["Bonne Nouvelle"]` (`ios/LaCarteKit/Tests/DesignSystemTests/StationMapLayoutTests.swift:86`) without the report N12
   asks for ("if a client differs from a list only through a label width, report it with both boxes"). Where it is placed:
   `ios/LaCarteKit/Sources/DesignSystem/StationMapLayout.swift:163–168` (served roundels → `placeNeighbours` →
   others). The fix: find what drops Opéra (likely a served 8/9 roundel or stroke after N11's inward walk), and either
   restore it or report both boxes so the manager can accept it as a label-width difference, as Sentier was. The B
   (zoomable) Grands Boulevards card does show Opéra.~~

## Re-verdict (2026-12-24)
- Spec decision (d), end of `docs/specs/057-soft-maps-everywhere.md` (origin/design/057-check ab4ab93): iOS "Opéra" is
  38 pt at `.system(.large)`, web 28 pt; only Bonne Nouvelle fits on iOS. Accepted as a label-width difference, like Sentier.
- Web parity pinned by `StationMapLayoutTests.grandsBoulevardsGetsTheWebsLabelsWithTheWebsMeasure` (feat/057-ios a876a00):
  `scripts/ios-test.sh -only-testing:DesignSystemTests/StationMapLayoutTests` on feat/057-ios + design/057-check:
  25 passed, 0 failed.
- `git diff 33d9998 origin/feat/057-ios -- ios/LaCarteKit/Sources` is empty: the app code is the one the UI runs above
  validated, so no UI rerun; screenshots stay `qa/screenshots/qa057i-r3/` and `qa/screenshots/qa057i-e2e2/`
  (`qa057i-r3/gallery-station-map-5-light.png` shows the accepted state).

## Notes (not bugs)
- iOS has no `study.place.roundel` / `study.map.roundel` accessibility elements: the roundels are Canvas pixels, so the
  iOS roundel lists are checked through the unit tests and by eye on the screenshots. If iOS should carry N11's identifier,
  that needs a spec line. AC 15 is web-only for UI.
- Fade script (`qa057i` scratch, not committed): at each distance d from an edge (corners 60 pt excluded), the
  99th-percentile colour delta from the paper, divided by its plateau at d = 56–70 pt.

Tooling request: `screen-sample.py` has no fade-profile command. AC 16 (and 056/057 fades in general) needed a
hand-written script, and its percentile method is ±2 pt noisy on sparse strokes. Wanted: `screen-sample.py fade <png>
<rect> --bg HEX [--edge top|bottom|left|right]` that reports 25/50/90 % depths per edge, ideally by following strokes
(alpha = projection on the stroke's own opaque colour) rather than a percentile.
