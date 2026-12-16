# QA: 052 Station map zoom (zoomable station map card)

Verdict: **PASS** (re-verified after fix 493e767; the only bug, iOS map texts in the accessibility tree, is fixed)
Date: 2026-12-16 · iOS: CI runner (`ui-only.yml`, iPhone 17 / latest iOS), local Xcode unusable · Web: local Playwright (macOS fonts), Chromium + WebKit
Branch: `feat/052` (PR #1), head `493e767` (first verdict FAIL on `4c836b1`)
Screenshots (local, git-ignored): `qa/screenshots/052/ios/` (CI artifacts, `4c836b1`), `qa/screenshots/052/ios-493e767/` (CI run 49888796025, after the fix), `qa/screenshots/052/web/{chromium,webkit}/`

## Runs
| Run | What | Result |
|---|---|---|
| CI 49835609857 (start) | PR CI before QA | Web E2E ❌ `station-map.spec.ts:238` (outdated 049 checks, see "Starting failure") |
| `scripts/web-e2e.sh 052-web e2e/station-map.spec.ts` | 15 tests, Chromium 390/1440 light/dark + WebKit 390 light | ✅ 15 passed, 9 skipped (WebKit-only skips) |
| ui-only 49852846945 | `StationMapUITests` + `PlaceMapUITests` (all) | ❌ `testStationMap_study` (bug 1), `testStationMap_zoom` (test error, fixed); PlaceMapUITests 5/5 ✅, StationMap fallback/forest/editor/gallery/menuNoEdit ✅ |
| ui-only 49863719176 | `testStationMap_zoom` | ✅ (the drag-to-rate step rated Forgot: test dragged down, fixed) |
| ui-only 49869107262 | `testStationMap_zoom` | ✅ light + dark, the map drag rated "Easy" |
| PR CI 49852868162 | full Web E2E (all specs) | ✅ Web E2E, API, web checks; iOS jobs runner-starved (0 steps) |
| PR CI 49869122419 (head `4c836b1`) | PR pipeline | ✅ all jobs (iOS unit, UI smoke, Web E2E, API, checks); UI shards skipped on PRs |
| ui-only 49888796025 (head `493e767`, re-verify) | `StationMapUITests` + `PlaceMapUITests` (all) | ✅ 12 passed, 2 skipped (the two `_liveAPI` tests, mock run). `testStationMap_study` passes with the unchanged `assertMapOneElement` check; `testStationMap_zoom` passes |

## Starting failure (CI 49835609857): the tests were outdated, not the app
- **338 vs 340 at 390** (`expectCleanLayout`): 052's card draws 051's frame (`rounded-sheet border border-hairline`) as a 340 px box
  around the map; `study.map` is the place map's SVG inside the 1 px border, so 338. The square on screen is 340 (frame
  measured: `mapSquare`), as the spec's design notes ask (049's 340 square, `map-fit`, hairline). iOS reports 340 for
  `study.map` (hairline overlaid). Test updated.
- **`study.map.stroke` > 5**: that test id is 049's renderer. 052 draws 051's strokes (`study.place.stroke`, 051 ids kept
  per spec). Test updated; `study.map.stroke` is still asserted on the fallback (049) map.
- The 049 exact name sets no longer apply to the zoomable map (052 names rule); kept for the lines map (unchanged).

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1–4 | PASS (unit) | `api/tests/test_station_map_zoom.py` (AC 1–3), refreshed fixtures; PR CI API job ✅ |
| 5 | PASS | Web: z0 matches decision 4 within 1 % (Châtelet 935 % at 338 px; 926 % at 1440's smaller square; La Défense 449 %), target centred ±2 px (Châtelet, GB, République, Sentier), names only offered ones, each beside its own dot, no target name, no station name in the page, roundels (Châtelet > 3, La Défense ≥ 1), "?" under the map, `data-value`. iOS: 340 pt, `Zoom 936%`, target centred to 0 pt, La Défense `449%`, GB `936%`. Châtelet draws 7/7 names on iOS and web 390, 5/7 at web 1440 (≥ 5 bar). `ios/study-map-zoom-front-{light,dark}.png`, `web/chromium/web-study-map-front-390-light.png` |
| 6 | PASS | iOS pinch in `[1600, 1600, 1600]`, pinch out `[399, 100]`, another pinch stays 100. Web `+` → 1600 max, `-` → 100 min, wheel can't pass 100 %, wheel and ctrl+wheel (trackpad pinch) zoom in, Chromium touch two-finger pinch in/out. At 100 % every dot is inside the frame. `ios/study-map-zoomedout-*.png`, `web/chromium/web-study-map-zoomedout-390-dark.png` |
| 7 | PASS | iOS drag (60, 40) at 290 %: target moved (50, 32), no reveal. Web mouse drag (50, 30): target moved exactly with it, no reveal, no review posted (REST); Chromium touch pan. Roundels gone after `-`/`+` back at the exact start framing (web `study.map.roundel` = 0); no names at 100–200 %. `ios/study-map-panned-*.png`, `web/chromium/web-study-map-panned-390-light.png` |
| 8 | PASS | Tap on the hidden map (off any dot) reveals; target and zoom unchanged to 0.5 pt/px (iOS + web). `ios/study-map-zoom-revealed-*.png`, `web/chromium/web-study-map-revealed-390-light.png` |
| 9 | PASS | Revealed: iOS pinch + short drag, web wheel / ctrl-wheel / keys / mouse drag leave value and target unchanged. Double tap/click → quick report; long press / right-click → full menu (`study.report.reasons`). iOS: a drag starting on the map rates (dial up-right → "Rated Easy" on the past card). Note: 019's dial rates by direction (`dx − dy`), so a drag *down* to the Got it button rates Forgot; the AC's wording "released on Got it" is loose, the behaviour is 019's |
| 10 | PASS | iOS: after La Défense left at 180 %, GB starts at 936 % centred; past card (left-edge swipe) Châtelet revealed at `936%`, target centred, roundels shown (`ios/study-map-past-*.png`). Web: after La Défense zoomed out and rated, the next map card (Esplanade de La Défense) starts at its own z0 |
| 11 | PASS (unit) | `StationMapZoomTests` (iOS), `placeMap.test.ts` / `StudyMapZoom.test.ts` (web); PR CI ✅ |
| 12 | PASS | Web: held map request → 049's static map at once (049 strokes, no zoom value, no spinner), swap with no move of the square or the answer; 503 → 049 map stays, no retry, tap reveals (`web-study-map-fallback-{loading,failed,revealed}-390-light.png`). One `/networks/{id}/map` request over two map cards. iOS: `-mapFails 1` → static map, no retry, reveals (`ios/study-map-fallback*.png`). Unit: `StudyStationMapZoomTests` |
| 13 | PASS (unit) | `DecodingTests`, `decoding.test.ts`; PR CI ✅ |
| 14 | PASS | Lines map card unchanged (web `map_lines_*` ✅, iOS lines card has no zoom value ✅), place cards ✅ (`PlaceMapUITests` 5/5, web `place.spec.ts` in full Web E2E ✅), left-edge swipe ✅. `testStationMap_study` ✅ on 493e767 (run 49888796025): the map's names and roundels are no longer in the accessibility tree (bug 1 fixed) |
| 15 | PASS | Light, dark, forest: line colours unchanged, target/names/dots/frame in theme tokens (`ios/study-map-forest-light.png`, `web/chromium/web-study-map-front-390-forest.png`) |
| a11y | deferred | VoiceOver / text size (owner rule) |

## Visual review (docs/design-system.md checklist)
- [x] Background edge to edge, light + dark + forest (iOS and web)
- [x] Nothing competes with the "?"/name; no default blue tint
- [x] Circle buttons unchanged
- [x] Names one line, never truncated
- [ ] Dynamic Type XL: deferred (owner rule)

Observations (design-lead, not blocking):
- Grands Boulevards draws only "Opéra" of its 5 offered names (049 drew Bonne Nouvelle + Opéra): the nearest
  neighbours sit within the target-margin rule (d). Same on iOS and web (`ios/study-map-shared-zoom-front-dark.png`).
- At ≈ 3–4× (Châtelet panned) no names show at all: every candidate side collides with dense dots/target margin
  (`web/chromium/web-study-map-panned-390-light.png`).
- "Louvre–Rivoli"'s last letter touches line 7's stroke on both clients (least-track fallback allows it; 049 dropped
  this name for the same reason, QA 049 bug 1) (`ios/study-map-zoom-front-light.png`).
- La Défense starts centred (not "slightly off-centre" as decision 4 predicted) on both clients: the clamp doesn't
  bite at z0 4.49; consistent and the target is inside the frame (AC 5 holds).

## Re-verification after fix 493e767 (Canvas names and roundels)
- Tests unchanged since the FAIL (`git diff 33184dc 493e767` touches only `PlaceMap.swift`), so the same
  `assertMapOneElement` check that found 127 loose texts now passes for Châtelet, La Défense, GB, République, Sentier.
- Visual, full screens from CI run 49888796025 vs the 4c836b1 run (`ios/` vs `ios-493e767/`, same names):
  - `study-place-wrong-light`, `study-place-selected-dark` (051 place card pick/answer names, "You picked … km
    away") and `study-map-zoomedout-light`: **pixel-identical** in the content area (0 px with Δ > 40).
  - `study-map-zoom-front-{light,dark}`, `study-map-past-dark`: ≈ 5 000 px differ, only anti-aliasing edges of the
    name and roundel glyphs. Same names (Pyramides, Les Halles, Louvre–Rivoli, Hôtel de Ville, Pont Neuf, Cité,
    Pont Marie), same positions, halos intact, roundels 1/3/4/5/8/10/11/14 same place and colour, light and dark.
  - `screen-sample.py compare` on all five: max offset 0 pt (nothing moved).
  - Fades: zoomed out (100 %) and panned (≈ 290 %) show no names or roundels, as before (`study-map-zoomedout-light`,
    `study-map-panned-dark`); `testStationMap_zoom` (roundels gone after `-`/`+`, names hidden at 100–200 %) passes.

## Bugs
None open.

Fixed:
1. ~~**iOS: the zoomable map's names and roundels are in the accessibility tree as loose texts (049 QA bug 2
   regression).** `StationMapUITests.testStationMap_study` (`assertMapOneElement`, StationMapUITests.swift:52/97/100/103/105),
   CI run 49852846945: "127 map label texts in the accessibility tree (study.map is one element): ["1", "10", "11",
   "14", "3", "4", "5", "8", "Cité", "Hôtel de Ville", …]" (Châtelet), 18 for La Défense, 24 GB, 95 République, 42
   Sentier. Cause: `ios/LaCarteKit/Sources/DesignSystem/PlaceMap.swift:224-226` (names via `label(...)`,
   :364-383, 1 text + 16 halo copies each) and :228-233 (`LineRoundel`) rely on `.accessibilityHidden(true)`, which
   XCUITest still sees inside this hosting view, exactly what 049 had to fix in `StationMap.swift:38/113`
   (`.accessibilityElement(children: .ignore)`). Expected: only `study.map` (label, "Zoom n%") and
   `study.map.target` are exposed. Repro: `gh workflow run ui-only.yml --ref feat/052 -f
   tests="LaCarteUITests/StationMapUITests/testStationMap_study"`. Not caught on the PR: UI shards only run on main,
   so it would turn main's CI red. Owner: ios-engineer.~~ Fixed in 493e767, verified in run 49888796025.

## Tests changed (qa-validator)
- `web/e2e/station-map.spec.ts`: `map_station_*` rewritten for 052 (start framing, zoom limits, wheel/trackpad/touch,
  pan, tap reveal, frozen, menus, next card, one map request, shared 8+9 on 051 strokes); new `map_fallback_390`,
  `map_forest_390`; `expectCleanLayout` measures the frame.
- `ios/LaCarteUITests/StationMapUITests.swift`: new `testStationMap_zoom`, `testStationMap_fallback` (same class and
  shard as before).

Tooling request: local Xcode/simulator unusable (license not accepted), so every iOS iteration is a ~20-min CI round
trip on one runner (three were needed here, and they starved the PR's iOS jobs). A working local simulator, or a
second macOS runner for `ui-only.yml`, would cut that to minutes.
