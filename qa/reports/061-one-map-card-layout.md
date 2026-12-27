# QA 061: one map-card layout, Revision 1

Verdict: **PASS** (round 4, 2026-12-27). The round-3 web N5 bug is fixed, and so is the iOS lost drag after a tap
on a revealed card (R3 bug B). Every 061 run is green on iOS mock, live API and web. Two iOS gesture bugs are known
and **already on main**, so they are not 061 regressions and don't block it (manager decision for A; C is new this
round, see Known issues).

Tree: `qa/061` 48820294 + `feat/061-web` 09594357 + `feat/061-ios` caeff2e9 + origin/main ab51246b (already merged).
Simulator: iPhone 17 Pro, iOS 27.

## Runs (round 4)

| Run | What | Result |
|---|---|---|
| `qa/screenshots/061-r4-mock/` | iOS `--split`: Rerate, PlaceMap, StationMap, GeoMap `testGeo_tour`, Transit (mock, light + dark) | **30 passed, 0 failed**, 4 skipped (`_liveAPI`) |
| `qa/screenshots/061-live/` | `scripts/e2e.sh`: the 5 `_liveAPI` tests of those classes (Rerate, PlaceMap, StationMap, GeoMap, Transit) | **5 passed, 0 failed** |
| `qa/screenshots/061-r4-web/web/` | web: map-card-stage, station-map, place, geo, transit, large-screen, tap-edit; Chromium + WebKit, light + dark | **224 passed, 0 failed**, 42 skipped (per-browser / live-only) |
| `061-r4-dbltap`, `061-r4-dbltap2`, `061-r4-dbltap3` | new `testRerate_dragRightAfterTapOnRevealedCard` (code-review check), plus `testRerate_edgeStripPansAndTaps` without the 1 s wait | edge strip passes; the drag-after-tap check: see Known issue C |
| `061-base-dbltap` (main ab51246b, scratch worktree, removed) | the drag-after-tap test on main | 6 of 6 lost, the same as the branch |

Not run: the full iOS suite (CI's job), iPhone SE (AC 7, there is no SE in the UI pool).

## Round-3 bugs: re-check

| R3 bug | Result | Evidence |
|---|---|---|
| 1. Web N5 on the 049 lines-map square (roundels at 40 viewBox units, not 40 px) | **Fixed.** `mapStage_1280_*` and `mapStage_1280x900_*` (roundel boxes inside `inner`, labels ≥ 24 px) pass in both browsers, light and dark. Label clearance minimum 27.8 px at 1280 × 800 and 32.1 px at 1280 × 900 | `061-r4-web/web/chromium/web-study-mapstage-lines-revealed-1280-light.png` (full screen: "1", "11", "4", "14", "7" roundels sit well inside the fade) |
| B. iOS: a drag right after a tap on a revealed card is lost (R3: the downward drag 0.4 s after the right-edge tap) | **Fixed for the single tap.** `testRerate_edgeStripPansAndTaps` passes with the 1 s wait removed (the drag now rates at once). The test comment is fixed: the right-edge tap on the already revealed card does nothing | `061-r4-mock/logs/RerateUITests_testRerate_edgeStripPansAndTaps.txt`, `061-r4-dbltap` |
| A. Forgot tap ignored after back + forward swipes | Pre-existing, logged by the manager as its own backlog item. `testRerate_edgeSwipesOtherSpeeds` passed this round | `061-r4-mock` |

The R1/R2 layout checks still pass on both platforms: one fixed block, nothing moves on reveal, "?" in the name row,
40 fades, N5 on the iOS maps and the web zoom card, N12 line sets, `testGeo_tour`, tap-edit.

## Bugs

None in 061.

## Known issues (already on main, not 061 regressions)

A. **iOS: after a back swipe and a forward swipe on a revealed live card, a Forgot tap can be ignored.** Rare (1 in 46
   to 0 in 60 locally), no root cause yet. Backlog item (manager). Full repro in round 3 (git history of this report).

C. **iOS: a rating drag right after a single tap on a revealed card is lost, every time.** The revealed card's double
   tap (edit / report, `StudyCardView.swift:56`) still holds the touch while it waits for a second tap.
   Repro (mock deck): reveal "serendipity", wait 1 s, tap the card once 100 pt above its centre, then at once drag
   down 300 pt from the same point (the Forgot drag). The card stays on "serendipity", revealed; nothing rates.
   Counts (`testRerate_dragRightAfterTapOnRevealedCard`, tap end to drag start ≈ 0.3 s, the fastest XCUITest allows):
   lost **6 of 6** on the 061 tree and **6 of 6 on main ab51246b**; then 3 of 3 in the trimmed test. Controls in the
   same runs: the same drag with no tap rated 6 of 6, and a tap then a 1 s wait then the drag rated 6 of 6.
   Full screen after a lost drag: `qa/screenshots/061-r4-dbltap/study-drag-after-tap-lost-4-light.png` (still
   revealed, Forgot / Got it showing). The test keeps the check under a non-strict `XCTExpectFailure`, so the shard
   stays green. Once fixed, the expectation can be dropped.
   It is the same mechanism as R3 bug B, through the double tap instead of the single tap. Whether it blocks 061 is
   the manager's call. It is on main already, so I don't fail 061 on it.

## Visual review (full screens)

Round 4: `061-r4-mock/study-place-wrong-dark.png` (Châtelet place, revealed: roundels and NOTRE-DAME clear of the
edges, edges fade to dark paper), `061-r4-mock/study-map-zoom-front-light.png` (052 front: "?" in the name row,
roundels well inside the fade), `061-r4-web/web/chromium/web-study-mapstage-lines-revealed-1280-light.png` (lines map at
1280: no roundel in the outer fade any more). No visual checklist item fails.

Round 3 (still valid):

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

## Test changes, round 4

- `RerateUITests.testRerate_edgeStripPansAndTaps`: the right-edge tap comment says it does nothing on a revealed
  card, and the 1 s wait before the rating drag is gone (that drag now also checks bug B).
- New `RerateUITests.testRerate_dragRightAfterTapOnRevealedCard` (existing Rerate class / shard, ≈ 55 s): the
  code-review check on known issue C, with two control modes, under a non-strict `XCTExpectFailure`.
