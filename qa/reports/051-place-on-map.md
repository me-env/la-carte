# QA: 051 Place a station on a zoomable network map

Verdict: **PASS** (re-validated at `41509d6` after the fix for bug 1; first run's FAIL kept below for the record)
Date: 2026-12-14 · Simulator: iPhone 17 Pro / iOS 27 · Web: Chromium + WebKit (Playwright)
Branch `feat/051-place` at `3bba2db` (design commits `366016a`, `3bba2db` landed during the run; the final runs below
were made after them).
Runs: `qa/screenshots/051-mock/` (iOS mock, light + dark + forest), `qa/screenshots/051-e2e/` (iOS live API),
`qa/screenshots/051-web/web/{chromium,webkit}/` (web, real API)
Commands:
- `scripts/ios-ui-test.sh --split 051-mock -only-testing:LaCarteUITests/PlaceMapUITests -only-testing:LaCarteUITests/StationMapUITests -only-testing:LaCarteUITests/TransitUITests` ✅ `TESTS: 14 passed, 0 failed, 3 skipped` (the skips are the `_liveAPI` tests)
- `scripts/e2e.sh 051-e2e -only-testing:…PlaceMapUITests/testPlace_importedPlace_liveAPI -only-testing:…StationMapUITests/testStationMap_importedMap_liveAPI` ✅ `TESTS: 2 passed, 0 failed`
- `scripts/web-e2e.sh 051-web e2e/place.spec.ts` ✅ `20 passed, 2 skipped` (forest and load/error run in Chromium only, by design)
- Full UI suite: not run locally (owner rule: local QA runs only the affected classes; the full suite is CI's job).
  `PlaceMapUITests` is in the `transit-maps` CI shard (`.github/workflows/ci.yml`; skipped in `rest`).

New tests: `ios/LaCarteUITests/PlaceMapUITests.swift` (6 tests), `web/e2e/place.spec.ts` (11 tests × 2 browsers).
Updated: `StationMapUITests` steps past the mock's two new place cards (`skipPlaceCards`), and its editor
readability check ignores the station view roundels' hidden "?" face (XCUITest lists it as a text over the line
number; not drawn). `scripts/e2e.sh` runs the new live test by default.

## Re-validation 2026-12-14 at `41509d6` (fix for bug 1: diagonal sides, least-overlap fallback, result gap +4)
Runs: `qa/screenshots/051b-mock/` (iOS mock, light + dark + forest), `qa/screenshots/051b-web/web/{chromium,webkit}/`
- `LACARTE_AGENT=qa-051b scripts/ios-ui-test.sh --split 051b-mock -only-testing:LaCarteUITests/PlaceMapUITests` ✅ `TESTS: 5 passed, 0 failed, 1 skipped` (the skip is `_liveAPI`)
- `scripts/web-e2e.sh 051b-web e2e/place.spec.ts` ✅ `20 passed, 2 skipped` (Chromium-only tests, by design)

Revealed-name placement, every reveal opened full screen:
| Screen | Label side | Touches a track? |
|---|---|---|
| iOS wrong, light/dark (`051b-mock/study-place-wrong-{light,dark}.png`) | "Châtelet" upper-right of the ring | No: between line 4 (left) and line 11 (right), above line 1 |
| Web 390 wrong, light/dark, Chromium + WebKit (`web-study-place-wrong-390-*.png`) | upper-right | No (4x zoom of the label region: clear of line 4 and line 11) |
| Web 1280 wrong, light/dark (`web-study-place-wrong-1280-*.png`) | lower-left | No: under line 7, over the river only (river and roads are not tracks) |
| iOS gave-up, light/dark (`study-place-gaveup-*.png`) | "La Défense" above | No |
| Web 390 / 1280 gave-up, light/dark (`web-study-place-gaveup-*.png`) | above (390), left (1280) | No |

Note for the manager: at the real 1280×800 frame the client found a fully clear diagonal (lower-left), so the
accepted least-overlap fallback (upper-right, ~6 px of line 11) is not used there. That meets the spec better than
the accepted fallback; not a bug. The result line sits visibly lower under the map (gap +4) on all frames, still on
one line, nothing clipped.

## Acceptance criteria (UI side; ACs 1-10, 21, 22, 25 are API/unit and were not re-judged here)
| # | Result | Evidence |
|---|---|---|
| 11 | PASS | Name, filled roundels, the map fitted (`Zoom 100%`, label "Map of Paris metro"), Show answer under it, no station text on the map: `051-mock/study-place-front-{light,dark}.png`, `study-place-front-ladefense-*.png`; web asserts 321 `study.place.dot`, no station name in the SVG's DOM before the reveal. Loading: `051-mock/study-place-loading-light.png` (`LA_CARTE_LATENCY_MS=4000`), error + Try again → map: `study-place-error-light.png` (`-mapFails 1`); web `web-study-place-{loading,error}-390-light.png` (route held / 503). |
| 12 | PASS | iOS pinch 6× → `Zoom 558%` (`study-place-zoomed-light.png`), pinch out back to `Zoom 100%`; a drag at 1× moves nothing (selection frame identical), a drag at 5.6× pans. Web: `+` → 200 %, `-` → 100 %, `-` at 1× stays 100 %; the wheel zooms at the pointer (worst error ≤ 1 px against the anchored model over six steps, up to 16×; pointer rounded to integers as browsers deliver it); drag pans the zoomed map > 20 px. |
| 13 | PASS | `study.place.selected` centred within 2 pt of the tapped dot (Pont de Neuilly, Les Halles, La Défense). Tint measured with `screen-sample.py at` at left margin (4,435), under the map (4,870), top-right corner (398,4): light `#F9FAF5` → `#E8EBE1`, dark `#1A1A1A` → `#252525`, forest `#0E1913` → `#16241B`, exact tokens, at all three points (`study-place-selected-ladefense-{light,dark}.png`, `study-place-selected-forest-light.png`). Web 390: the same values, read from the computed paper at the left edge, bottom-left and top-right. |
| 14 | PASS | Tapping another dot moves the selection; an empty spot (no dot within 130 pt) and a tap on the station name change nothing; a drag and two pinches keep the selection (iOS) / select nothing (web). |
| 15 | PASS | `doubleTap()` on Esplanade de La Défense: selected there, still hidden (iOS); web double-click / two touch taps: same. The same dot ≥ 0.3 s later confirms. |
| 16 | PASS | Right: answer ring at La Défense's dot (2 pt), named, "Right", no pick, normal paper (`#F9FAF5`), ratings: `study-place-right-ladefense-{light,dark}.png`, web `web-study-place-right-ladefense-*`. Frozen: pinch, `+`, wheel and taps change neither the zoom nor the answer's position, and make no pick. |
| 17 | PASS (bug 1 fixed, see re-validation) | Les Halles confirmed on Châtelet: answer "Châtelet" and pick "Your pick: Les Halles", both inside the map frame, framed at `Zoom 1600%` (iOS) and 103 pt apart, "You picked Les Halles · 0.4 km away" (fixture: 0.443 km): `051-mock/study-place-wrong-{light,dark}.png`, web `web-study-place-wrong-{390,1280}-{light,dark}.png`. |
| 18 | PASS | Show answer / Space without a selection: answer named, no pick, no result text (`study-place-gaveup-{light,dark}.png`, web `web-study-place-gaveup-*`); with a selection it confirms (iOS Show answer, web Enter → "You picked …"). Web keeps an empty `study.place.result` element on a give-up (no visible text); iOS has none. |
| 19 | PASS | Got it / Forgot buttons and the rating drag (iOS: a drag starting on the frozen map) move to the next card, which starts unselected at `Zoom 100%`. Live: Got it posts La Défense's review (`last_review` set over REST, iOS and web). |
| 20 | PASS | Hidden card: tap off the map reveals nothing; long press on the map (iOS) / right-click (web) opens the app section (Settings, Connect, Send Feedback, plus 049's map-data row), no card rows, selects nothing (`study-place-hidden-menu-{light,dark}.png`). Revealed: double tap → quick report (`study-place-quickreport-*.png`), long press / right-click → full menu with Report a problem (`study-place-revealed-menu-*.png`); left-edge swipe (iOS) / `b` (web) → past card, revealed, answer only, no pick (`study-place-past-*.png`). |
| 23 | PASS | Light, dark, forest screenshots above; line colours unchanged; paper, tint, marks in tokens (measured, see 13). |
| 24 | PASS | Station view lists "Place": `051-mock/editor-station-place-{light,dark}.png`, web `web-editor-station-place-390-light.png` (Chromium + WebKit). |
| 26 | PASS | `StationMapUITests` (6) and `TransitUITests` green. `screen-sample.py compare` of `study-map-front-light`, `study-map-revealed-dark`, `study-linesmap-revealed-light`, `study-map-terminus-revealed-light`, `study-map-shared-dark` against the 049 run (`la-carte-wt/049-no-corner-credit/qa/screenshots/049-no-credit-mock/`, region 0,120–402,874): every band offset 0 pt. |
| live | PASS | iOS: Paris line 1 imported with `["place"]` into the empty API (25 cards), map version `1ed318636b85` from `GET /networks/{id}/map`, La Défense tapped twice → Right → Got it → Esplanade de La Défense next: `051-e2e/study-place-live-{front,right}-light.png`. Web: every test runs on the real API with a `place` deck. |

## Visual review (docs/design-system.md checklist)
- [x] background edge to edge, light + dark (+ forest); the tint covers the whole phone screen, status bar area included
- [x] nothing competes with the centred name; no default blue tint (Try again is ink on a bordered button)
- [x] circle buttons aligned, 44 pt (unchanged chrome)
- [x] texts fit: "You picked Les Halles · 0.4 km away" on one line at 390 and 1280
- [x] revealed name clear of the tracks (re-validation: upper-right on phones, lower-left at 1280, all clear)
- deferred: Dynamic Type and VoiceOver (owner rule)

Observations (not bugs):
- Web ≥ 1024 px: the tint covers the whole study pane, not the app's sidebar (sidebar is chrome, not the card;
  spec says "the whole card background"). `web-study-place-selected-ladefense-1280-light.png`.
- Web 1280×800: the map is 590 × 276 px, as the design notes now specify (desktop height exception, `366016a`).
- On iOS a plain `pinch(withScale: 0.05)` didn't bring the map back to 1× in one gesture (stopped at 558 %); two
  gentle pinches did. That is XCUITest gesture synthesis, not a product issue as far as I can tell; the test uses
  repeated pinches.

## Bugs
None open. Fixed in `41509d6` (re-validated above):
1. ~~**Revealed answer name laid across the tracks at a hub (design must-fix, spec "Revealed names: diagonal sides",
   second pass 2026-12-14, not implemented).** Steps: mock deck, Châtelet card, select Les Halles, confirm. Expected:
   "Châtelet" placed on the first side clear of every track, trying the four diagonals after right/left/above/below
   (expected upper-right at 16× on the 390 and 1280 frames). Actual: "Châtelet" sits to the right of the ring,
   across line 1 (yellow) and line 11 (brown): iOS `qa/screenshots/051-mock/study-place-wrong-dark.png`, web
   `qa/screenshots/051-web/web/chromium/web-study-place-wrong-1280-dark.png`. Where: iOS
   `ios/LaCarteKit/Sources/DesignSystem/PlaceMapViewport.swift:119` (`LabelSide` has only right/left/above/below)
   and `:149`/`:250` (`labelRect`, side choice); web `web/src/lib/placeMap.ts:269-271` (`LabelSide`, `sides`,
   `opposite`), `:357` (`labelRect`), `:398-401` (side choice). Re-check renders after the fix: the wrong and
   gave-up reveals, iOS and web 390 / 1280.~~
