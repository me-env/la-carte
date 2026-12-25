# QA 061: one map-card layout, Revision 1

Verdict: **FAIL** (5 app bugs, below). The R1 layout itself is right on both platforms: one fixed block, the same y
on every map card, "?" in the name row, nothing moves on reveal, `study.front` present.

Tree: `qa/061` = main + `feat/061-ios` fb8a7c7b + `feat/061-web` 61e7bb78 + spec `design/map-card-layout` e296d59.
Runs (all on that tree unless noted):
- iOS `scripts/ios-ui-test.sh --split 061-mock` (PlaceMap, StationMap, GeoMap, Transit, Marketing/testMarketing_5_appStore):
  22 passed, 6 failed, 4 skipped (`_liveAPI`). 4 of the 6 were a test-side check of mine (removed); rerun of those 4
  as `061-mock-b`: 2 passed, 2 failed (bugs 2 and 4). Remaining iOS failures: bugs 1, 2, 4.
- iOS baseline on main 50c4f7f2, `061-geo-main`: `testGeo_tour` 1 passed (76.7 s).
- Web `scripts/web-e2e.sh 061-web-final` (place, geo, station-map, transit, large-screen, map-card-stage, tap-edit;
  Chromium + WebKit): 190 passed, 34 failed, 42 skipped. 12 of the 34 (`mapFade_*_lines_*`) are the 049 square's
  unmasked roundels/labels, accepted by the manager (2026-12-25): the check is now logged, not asserted, and
  `061-web-lines` reran them: 12 passed. Remaining web failures: bugs 3 and 5 (22 tests).
- Earlier web runs by the QA sub-agent: `061-web` (six specs), `061-web-full` (whole web suite: 779 passed, 34 failed,
  the same 34); `tapEdit_stationNotEditable` passes on main (`--baseline main`).
- Not run this round: `scripts/e2e.sh` (the 4 `_liveAPI` tests), the full iOS suite (CI), iPhone SE (AC7: no SE in
  the UI pool).

## App bugs

1. **iOS, AC8a: the back swipe from the screen edge (x = 0) over a zoomed full-width map pans the map instead of
   showing the past card.** Place card (Châtelet, pinch ×6, drag x 0 → 0.7 W at mid-screen) and 052 zoom card
   (Châtelet, pinch ×2, same drag): no `study.rated`. Tests: `PlaceMapUITests.swift:270`,
   `StationMapUITests.swift:431`, 3 of 3 runs. Geo cards' x = 0 swipe works. Likely cause: the 20 pt
   `backSwipeEdge()` strip is attached before the map is widened by `-Spacing.m`, so it sits 16–36 pt in:
   `ios/LaCarteKit/Sources/StudyFeature/StudyCardView.swift:649` (inside `PlaceMapSlot`, widened by
   `mapCardFrame()` at `ios/LaCarteKit/Sources/DesignSystem/PlaceMap.swift:220` / `GeoMap.swift:105`) and
   `StudyCardView.swift:591-593` (052: `.backSwipeEdge()` then `.padding(.horizontal, -Theme.Spacing.m)`).
2. **iOS, AC6 / N4: the revealed place card's reframe reaches the outermost column.** `testPlace_study`, wrong-pick
   reveal: right edge at (401.5, 349.2) is (248, 249, 240), paper (249, 250, 245). `PlaceMapUITests.swift:150`, 3 of 3
   runs. Small, but the outermost column must be paper (the front passes).
3. **iOS + web, AC6 / N5: edge roundels within 24 of the frame edge, half inside the 40 fade** (the iOS engineer's
   note; a design question for design-lead whether the rule or the walk changes).
   - iOS, Châtelet 052 front, 402 × 340 (`qa/screenshots/061-mock/study-map-zoom-front-light.png`, full screen):
     roundel "5" box x 366.7–386.7, 15.3 pt from the right edge, centre 25.3 in (outside `inner`); "10" box bottom
     624.6, 21.7 pt from the frame bottom 646.3. Both render partly faded. The unit table
     `StationMapZoomTests.chateletRoundelsOnEveryFrame` codifies these lines; placement:
     `ios/LaCarteKit/Sources/DesignSystem/PlaceMapViewport.swift:522-528`, `StationMapLayout.swift:94`.
   - Web: Châtelet 390 "5" 9.3 px, "10" 21.6; 1440 "8" 20.4, "14" 21.3; lines map revealed "4" 20.6 (390) / 15.5
     (1280 × 800). Candidates at and 10 px outside `inner` with a frame-inset-2 validity check:
     `web/src/lib/transitMap.ts:349-350`, `:372`, `:650`. Tests `map_roundels_*` (8), `mapStage_*` (12).
     Screens: `qa/screenshots/061-web-final/web/chromium/web-study-mapstage-station-front-390-light.png`,
     `…/web-study-mapstage-lines-revealed-1280-light.png`.
4. **iOS regression: the app hangs after a left-edge swipe while a location pin is held.** Geo mock, Eiffel Tower
   place-it card: tap its point (pin, held), swipe from x = 0 → 0.7 W: the main thread is busy > 30 s and every query
   times out ("Checking existence of study.rated", retries at +31 s, +62 s). `GeoMapUITests.testGeo_tour`, 2 of 2 on
   fb8a7c7b (and once on ca8b01a9); passes on main in 76.7 s. Logs: `qa/screenshots/061-mock-b/logs/GeoMapUITests_testGeo_tour.txt`.
5. **Web regression: double-click on a revealed hidden-station name no longer opens the quick report** (050 #22).
   Import Paris line 1 (`neighbours`, `lines`), La Défense's map card, Space, double-click `study.back`
   "La Défense" (now in the name row): `dialog[aria-label='Menu']` stays hidden. `tap-edit.spec.ts:379`, both
   browsers; passes on main. Handler `web/src/components/CardFace.svelte:96-102`.

## Measured

iOS, iPhone 17 Pro 402 × 874, light and dark identical (element frames from the test logs):

| | name row top | badge row | map | result top | name → badges | badges → map | map → result |
|---|---|---|---|---|---|---|---|
| All five cards (place, 052 / 049 hidden station, lines map, location place-it, name-it) | 181.7 | 238.3–282.3 | 306.3–646.3 | 670.3 | 16.0 | 24.0 | 24.0 |

- Name-row bottom → map: 84 on every card (badge row reserved). The spec's ≈ 195 / ≈ 308 assumed a 36 pt badge row and a
  37 pt name; the app's map-card roundels are `roundelLarge` 44 and the name line 40.7, so 181.7 / 306.3. Spec slip in
  N2 ("iOS 36"), not an app bug; tests pin the measured values.
- AC5: every frame equal ± 0.5 front → revealed (name rows compared by centre, top, height: "?" and the name differ in
  width).
- AC3a: "?" in the name row on the hidden-station and location name-it fronts, `study.back` absent there, the name in
  the same row once revealed, no roundels in the badge row.
- AC8a ids: `study.front` and `study.card` present on every map-card front; `study.map.answer` holds "?" → name;
  `study.back` only once revealed on name-it cards.
- AC6 fades (`screen-sample.py at`), 052 front left edge at y 450: #F9FAF5 (paper) at 0.3, #F7F8F3 at 10, #EBF1F0 at
  20, #D6E3E9 at 30, #C2D6E2 (river, opaque) at 40. Top edge 306.6: paper. Map edges paper on every card in the
  tests (9 points per side) except bug 2.
- 057 AC14 / N12 (iOS unit tables, `StationMapZoomTests`): Grands Boulevards 8, 9, 1, 3, 4, 5, 7, 11, 12, 14 on
  402 × 340 and 390 × 340, line 7 drawn (`qa/screenshots/061-mock-b/study-map-shared-zoom-front-dark.png`).
- 057 AC17 iPhone: place front at `Zoom 100%`.

Web, Chromium and WebKit, light and dark, all five cards, front and revealed (CSS px; spread across cards 0):

| window | name row top | badge row top | map top | map height | map width | result top | gaps |
|---|---|---|---|---|---|---|---|
| 390 × 844 | 140 | 195 | 263 | 340 | 390 (lines square 340) | 627 | 16 / 24 / 24 |
| 1280 × 800 | 152 | 207.1 | 275.1 | 255.9 | 640 (square 255.9) | 555 | 16 / 24 / 24 |
| 1280 × 900 | 182 | 237.1 | 305.1 | 295.9 | 640 (square 295.9) | 625 | 16 / 24 / 24 |

- Fades: outermost pixel opacity ≤ 0.03, ≥ 0.98 at 40 px in, front, after pan + zoom, revealed, at all three sizes.
- 057 AC17 / N8 start zoom: 100 % at 390, 227 % at 1280 × 800, 185 % at 1280 × 900: N15's formula on the accepted
  255.9 / 295.9 frames (N8's 2.23 / 1.83 were computed on 259 / 299).
- N12 web: Châtelet 390 × 340: 1, 4, 7, 11, 14, 3, 5, 8, 10; 640 × 295.9: 1, 4, 7, 11, 14, 3, 5, 8, 9, 10. Grands
  Boulevards: 8, 9, 1, 3, 4, 5, 7, 11, 12, 14 on both (line 7 present).

## Visual review (full screens)

Looked at: `061-mock/study-place-front-light.png`, `study-map-zoom-front-light.png`, `study-linesmap-front-dark.png`,
`study-geo-name-front-light.png`, `061-mock-b/study-map-shared-zoom-front-dark.png`, and the web sub-agent's
390/1280 grids. Name, badges, map and result line up across cards in both schemes; dark reads well.
- Bug 3's edge roundels read as clipped/faded badges (052 front "5", "10").
- The "?" sits 84 above the map with an empty badge row between: by design (N2), but it floats; worth a design-lead
  look (web `large-screen` §15 gap rule now counts the reserved badge row as a band).
- Grands Boulevards 052 front: the landmark label "PLACE VENDÔME" starts ≈ 11 pt from the left edge, inside the fade
  (N5 names station names only).

## Test changes this round

iOS: `Support.swift` (`MapCardStage` block constants, `assertNameRow`, `study.card` in `assertStudyFront`),
`StationMapUITests` (N3 "?" in the name row, lines name row), `GeoMapUITests` (name row, name-it "?" and answer in the
name row, `study.back` only revealed), `PlaceMapUITests` (name row). Web: `map-card-stage`, `place`, `station-map`,
`geo`, `large-screen`, `tap-edit` specs (sub-agent), lines-map mask check logged per the manager decision.
