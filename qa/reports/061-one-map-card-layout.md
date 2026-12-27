# QA 061: one map-card layout, Revision 1

Verdict: **FAIL** (round 3, 2026-12-27). Round 2's five bugs are fixed on both platforms. One N5 gap is left on the
web (bug 1). Bug 2 is an iOS gesture bug that is **already on main**, so it is not a 061 regression; the manager
decides whether it blocks.

Tree: `qa/061` = round 2 + `feat/061-ios` 01884c6b, then 3a0621e8 (after code review) + `feat/061-web` f37f7c1f +
origin/main ab51246b. Simulator: iPhone 17 Pro, iOS 27. Pool simulators picked by UDID with no trouble.

## Runs

| Run | What | Result |
|---|---|---|
| `qa/screenshots/061-r3-final/` | iOS `--split` on 3a0621e8: PlaceMap, StationMap, GeoMap, Transit, Marketing `testMarketing_5_appStore`, Rerate | 38 passed, 1 failed (my new `testRerate_edgeStripPansAndTaps`, see bug 2), 5 skipped (`_liveAPI`) |
| `qa/screenshots/061-r3-mock/` | the same set on 01884c6b | 38 passed, 1 failed (my test's wrong assumption, fixed), 5 skipped |
| `061-r3-iter`, `061-r3-rerate` | `testRerate_edgeSwipesOtherSpeeds` repeated on 3a0621e8 (`-test-iterations`) | 1 failure in 6, then 2 in 5 (bug 2) |
| `061-base-iter` (main ab51246b, scratch worktree, removed) | the same test × 8 on main | 1 failure in 8: the same line, so it is already on main |
| `qa/screenshots/061-r3-web/web/` | web: place, geo, station-map, transit, large-screen, map-card-stage, tap-edit; Chromium + WebKit | 208 passed, 16 failed, 42 skipped. 8 failures were stale N12 fixtures (updated). 8 are bug 1 |
| `061-r3-web-c` | `map_roundels_*` after the fixture update | 8 passed |

Not run: `scripts/e2e.sh` (the 4 `_liveAPI` tests), the full iOS suite (CI), iPhone SE (AC 7, there is no SE in the UI pool).

## Round-2 bugs: re-check

| R2 bug | Result | Evidence |
|---|---|---|
| 1. AC 8a back swipe over a zoomed full-width map | **Fixed.** Works from x = 0 and from 10 pt in, on the place card (×6) and the 052 zoom card (×2) | `testPlace_edgeSwipeOverFullWidthMap`, `testStationMap_edgeSwipeOverFullWidthZoomMap` pass; `061-r3-final/study-place-edge-past-10pt-light.png`, `study-map-edge-past-10pt-light.png` |
| Manager decision: the back pan starts anywhere in the 20 pt strip, on every screen | **Pass.** Basic card: the back pan works from 10 pt in. The forward pan works from 10 pt inside the right edge, and also over a zoomed past place map. A tap 10 pt in from either edge reveals the card and never navigates. A downward drag in the strip is the rating drag (019), not the back pan. A drag from 40 pt in is the rating drag. Place map: taps at x 10 and 392 don't navigate and don't pick (there was no station under them at 100 %) | new `testRerate_edgeStripPansAndTaps`; the forward-pan and edge-tap steps added to `testPlace_edgeSwipeOverFullWidthMap`; `061-r3-final/study-place-edge-taps-light.png`, `study-edge-tap-left-light.png` |
| 2. AC 6 paper edge after the reveal reframe | **Fixed** | `testPlace_study` passes (9 points per side). Full screen: `061-r3-final/study-place-wrong-light.png` (edges fade to paper; the "1" roundel is 41 pt from the right edge; NOTRE-DAME is 25 pt from the bottom) |
| 3. N5 roundels / labels (iOS) | **Fixed.** Every map roundel box is ≥ 41 pt from every frame edge (inside `inner`). Labels are ≥ 24 pt | measured on full screens (roundel boxes from their fill colour): `061-r3-mock/study-map-zoom-front-light.png` (Châtelet: "1" right 41.0, "7" bottom 42.6, "3" top 42.7) and `study-map-shared-zoom-front-dark.png` (Grands Boulevards: "12" left 42.3, "11" bottom 41.0) |
| 3. N5 (web) | **Fixed on the 052 zoom card** (roundels ≥ 40.7 px, labels ≥ 33.5 px, all sizes, both browsers). **Not on the 049 lines-map square from `md`: bug 1** | `mapStage_*` clearance notes; `061-r3-web/web/chromium/web-study-mapstage-station-front-390-light.png` |
| 4. `testGeo_tour` hang | **Fixed:** passes in both iOS runs | `061-r3-final/logs/GeoMapUITests_testGeo_tour.txt` |
| 5. Web double-click on the revealed name opens the quick report | **Fixed:** `tap-edit` passes in both browsers | `061-r3-web` |

The R1 layout checks still pass on both platforms: one fixed block, nothing moves on reveal, "?" in the name row,
40 fades (`mapStage_*`, `mapFade_*`, and the iOS `assertNameRow` / map-card block checks).

## Bugs

1. **Web, N5: on the 049 static square (the lines map), roundels are placed 40 viewBox units in, not 40 px of screen.**
   From `md` the square is drawn at 255.9 px (1280 × 800) or 295.9 px (1280 × 900), so the 40 shrinks. Repro: import
   Paris, open Châtelet's `lines` map card at 1280 × 800 and reveal. Roundel "1" is 30.7 px and "11" is 32.1 px from
   the square's edge (at 1280 × 900: 35.5 and 37.1). N5 asks for every roundel box inside `inner` = the frame inset by
   40 in screen units. Chromium and WebKit, light and dark: `map-card-stage.spec.ts` `mapStage_1280_*` and
   `mapStage_1280x900_*` (8 tests). Screen: `qa/screenshots/061-r3-web/web/chromium/web-study-mapstage-lines-revealed-1280-light.png`.
   Cause: `web/src/lib/transitMap.ts:403` (`inner` = `feather` in the 340 viewBox). `placeInset` 24
   (`transitMap.ts:42`, used at `:613`) has the same unit problem: about 18 px at 255.9. Labels measure ≥ 27.8 px
   today, but only by luck. At 390 the square is 340 px and passes. The zoom card (`PlaceMap.svelte`) is right.
2. **iOS (already on main, not a 061 regression): after a back swipe and a forward swipe on a revealed live card, a
   tap on Forgot can be ignored for good.** Repro, mock deck: rate "serendipity" Got it, reveal "la carte", swipe back
   from x = 0, swipe forward from the right edge (card comes back revealed), tap `study.rate.again`. The screen stays
   on "la carte", revealed, with Forgot and Got it showing (recording frame
   `qa/screenshots/061-r3-rerate/recordings/testRerate_edgeSwipesOtherSpeeds.mp4` at 8.5 s; nothing changes after the
   tap at 9.2 s, through 19 s). Waiting 0.8 s before the tap doesn't help, so this is not test timing. It failed
   1 run in 8 on main ab51246b, 1 in 6 and 2 in 5 on 3a0621e8 (and the engineer's 1 in 3), all at
   `RerateUITests.swift:162` (now :165). Probably related: in `testRerate_edgeStripPansAndTaps`, after a back pan and
   a forward pan from 10 pt in and a reveal by a tap 10 pt inside the right edge, a downward rating drag 0.4 s later
   was ignored 7 of 7 times on 3a0621e8. It rates every time after a 1 s pause, and right after a plain reveal on
   both main and the branch. The test now waits 1 s there and says so. I could not tell which line is at fault.
   Where to start: the rating pan waits for both edge pans (`ios/LaCarteKit/Sources/StudyFeature/RatingPan.swift:74`),
   the edge pan's start bookkeeping (`BackSwipe.swift:167`), and `PopLayer` hit-testing
   (`BackSwipe.swift:78`).

## Visual review (full screens)

Looked at: `061-r3-mock/study-map-zoom-front-light.png`, `study-map-shared-zoom-front-dark.png`,
`061-r3-final/study-place-wrong-light.png`, `061-r3-web/web/chromium/web-study-mapstage-station-front-390-light.png`,
`web-study-mapstage-lines-revealed-1280-light.png`. Light and dark both read well. Edges fade to paper. No roundel
reads as clipped on iOS or on the web zoom card.
- **PLACE VENDÔME (R2 note): resolved.** On iOS the Grands Boulevards zoom front now shows only "Opéra" (landmarks too
  close to an edge are dropped, per N5). On the web, N12's Louvre landmark is dropped too (WebKit shows GRAND PALAIS
  instead). The test no longer requires Louvre, because N5 allows the drop.
- **Floating "?" (R2 note): unchanged, by design.** The "?" still sits 84 pt above the map with the empty, reserved
  badge row between them (N2). It reads a little detached on the hidden-station and name-it fronts. This is a
  design-lead question, not a bug.
- Web lines map at 1280: roundels "1" and "11" sit in the outer part of the fade (bug 1).

## Measured (round 2, still valid)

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

## Test changes, round 2

iOS: `Support.swift` (`MapCardStage` block constants, `assertNameRow`, `study.card` in `assertStudyFront`),
`StationMapUITests` (N3 "?" in the name row, lines name row), `GeoMapUITests` (name row, name-it "?" and answer in the
name row, `study.back` only revealed), `PlaceMapUITests` (name row). Web: `map-card-stage`, `place`, `station-map`,
`geo`, `large-screen`, `tap-edit` specs (sub-agent), lines-map mask check logged per the manager decision.

## Test changes, round 3

- Web `map-card-stage.spec.ts`, `station-map.spec.ts`: N5 is now "every roundel box inside `inner` (≥ 40 px from each
  edge), every name or landmark box ≥ 24 px". N12's Châtelet lists were re-derived (390 × 340: 1, 4, 7, 11, 14, 3, 10;
  640 × 296: 1, 4, 7, 11, 14, 3, 5, 8, 9). Grands Boulevards is unchanged and keeps line 7. Louvre is logged instead
  of required.
- iOS `RerateUITests.testRerate_edgeStripPansAndTaps` (new, in the existing Rerate class/shard): pans and taps in the
  20 pt strip. `PlaceMapUITests.testPlace_edgeSwipeOverFullWidthMap`: forward pan from 10 pt inside the right edge
  over the past zoomed map, and edge taps on the live map.
