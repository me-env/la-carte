# QA 061: one map-card layout (round 1, stopped early)

Verdict: **FAIL**. The run was stopped at the coordinator's request because the spec is being revised
(the title gets pinned and the stage anchored from the top). A fresh QA run follows round 2.

Tree: `qa/061` = origin/main e8a3840 + `feat/061-ios` 86c5ea5 + `feat/061-web` e1c48ec.
iOS runs: `qa/screenshots/061-pre/` (first pass, 22 passed / 6 failed), `qa/screenshots/061-diag/`.
The second full pass (`061-mock`) was stopped. Its first attempt finished at 19 passed, 9 failed, 4 skipped, and those
results are quoted below. Web: worked on by a sub-agent. Its edits to `web/e2e/` are committed as work in progress,
not run green.

## App bugs

1. **`study.front` is missing on every map-card stage** (place, station map / 052 zoom, lines map, location). The
   accessibility tree on the 049 fallback card: `study.card > [study.map, study.map.answer]`, with no `study.front`
   (`061-diag`, `StationMapUITests_testStationMap_fallback.txt`). Main had this id, and main's
   `StationMapUITests.assertMapBlock` asserted it and passed. The spec's design note says to keep the ids. The
   `.accessibilityElement(children: .contain)` and `.accessibilityIdentifier("study.front")` on `MapCardStage` don't
   produce a container:
   `ios/LaCarteKit/Sources/StudyFeature/StudyCardView.swift:533-535` (station map), `:592-593` (place),
   `:670-671` (location).
2. **The back swipe from 10 pt in over the zoomed full-width 052 map pans the map instead of showing the past card.**
   The same swipe from x = 0 works. `testStationMap_edgeSwipeOverFullWidthZoomMap` fails: "an edge drag from 10 pt in
   over the zoomed 052 map: no past card". Cause: `.padding(.horizontal, -Theme.Spacing.m)` comes before
   `.backSwipeEdge()`, so the guard strip starts 16 pt in:
   `ios/LaCarteKit/Sources/StudyFeature/StudyCardView.swift:558-562`. On main the zoom map was a 340 square starting
   31 pt in, so this is a regression. The place card has the same order (`PlaceMapSlot` widens itself by
   2 × `Spacing.m`, `:610-623`). A 10 pt variant was added to `testPlace_edgeSwipeOverFullWidthMap` but not run yet.

## Measured (iOS, iPhone 17 Pro, light, mock deck; frames from the test logs)

| Card | Map frame | Centre y | Gaps |
|---|---|---|---|
| Place, La Défense front | 0, 265, 402 × 340 | 435 | name → badge 16.0; badge → map 24.0 |
| Location, Lyon / Eiffel front | 0, 265, 402 × 340 | 435 | name → map 24.0 |
| 052 zoom, Châtelet (past card) | 0, 265, 402 × 340 | 435 | — |
| Lines map (screenshot) | 340 square, centred | 435 | name and roundels above the map |

- AC 1: 340 tall and the same centre (435) on all the cards measured: PASS. The spec's "≈ 273–613" estimate was taken
  from the action row's ink, not its slot (the stage is 107 → 780).
- AC 2: place 16 / 24 and location 24: PASS. The lines-map gaps were never reached (the test stopped at bug 1).
- AC 3: the answer row (`study.back`) 24 under the map: PASS (first run). The location result *text* sits 25.17 pt
  under the map: it is centred in the reserved "Right" line.
- AC 4: lines map name and roundels above the map, filled on reveal: PASS by eye
  (`061-pre/study-linesmap-forest-revealed-light.png`).
- AC 5: no measured result (the run was stopped before the reveal comparisons).
- AC 6: zoom map, left edge at y 430: paper #F8FAF5 at 0.3 pt, the river fully opaque #C2D6E2 from 40 pt; bottom edge
  the same at 565 (`061-pre/study-map-edge-zoomed-light.png`): PASS for the full-width frame. The static square was
  not measured.
- AC 7 (iPhone SE): not checked, because there is no SE simulator in the UI pool.
- Web: no results.
