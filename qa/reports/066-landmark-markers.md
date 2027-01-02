# QA: 066 Landmarks get a marker

Verdict: PASS (re-check 2027-01-02 after the spec amendment int/landmarks 245c0f97: AC 4 now keeps 049's static
square in its pre-066 order, and AC 13 names the 052 card's ids; no product code changed)

Previous verdict (same day, before the amendment): FAIL on AC 4 for 049's static square only (bug 1, now closed
by the amendment).
Date: 2027-01-02 · Simulator: iPhone 17 Pro / iOS 27 · Chromium + WebKit (Playwright)
Code: int/landmarks 5dc071b4 (iOS round 6) + ece658b4 (web: CSS fades back, landmarks in an overlay SVG), merged with
origin/main ad4a8018, on branch qa/landmarks.
Runs: `qa/screenshots/066-mock/`, `066-mock-lm2/` (the new place test, final), `066-e2e/`, `066-web/web/{chromium,webkit}/`,
`066-web2/`, `066-web3/`, `066-web4/` (reruns after the test updates), `066-web5/web/{chromium,webkit}/` (re-check
after the amendment)

Commands:
- `scripts/ios-ui-test.sh --split 2 066-mock -only-testing:…/PlaceMapUITests …/StationMapUITests …/GeoMapUITests`:
  26 passed, 1 failed, 5 skipped (`_liveAPI`). The failure was the new `testPlace_landmarks` (its ≈ 6.8× pinch settled
  at 670 %, 3 % under the bucket); pinch aim fixed, rerun alone `066-mock-lm2` ✅ 1 passed.
- `scripts/e2e.sh 066-e2e` with the four map `_liveAPI` tests (incl. the new `testStationMap_landmarks_liveAPI`) ✅ 4 passed.
- `scripts/web-e2e.sh 066-web place.spec.ts station-map.spec.ts map-card-stage.spec.ts --workers=2`: 136 passed,
  19 failed, 11 skipped. Every failure was a test this QA was updating (below); reruns of the updated tests:
  `066-web2` (mapFade, map_lines, map_landmarks, place_landmarks: 68 passed, 9 failed), `066-web3`
  (place_landmarks_390 ✅ 4), `066-web4` (place_landmarks_1280 ✅ 4). Still failing at the end: only
  `map_lines_390_{light,dark}` (Chromium + WebKit) on AC 4, bug 1.
- Re-check: `scripts/web-e2e.sh 066-web5 station-map.spec.ts --workers=2` ✅ 35 passed, 9 skipped (the file's usual
  WebKit skips), 0 failed. `map_lines_390_light` (Chromium + WebKit) and `map_lines_390_dark` (Chromium):
  "Châtelet square order: 2 markers before 25 dots, 2 names after the mask" (Louvre, Sainte-Chapelle); at 1440 the
  square draws no landmark (0 / 0), as before.
- No sign-in timeouts this time (2 workers; swap was 13.2 of 14.3 GB at the start): nothing environmental to report.
- Full UI suite: not run locally (affected classes only; CI runs the rest).

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1 | PASS | Owner's card: iOS `066-e2e/stationmap-landmark-{light,dark}.png` (Anvers, live API, lines 2 + 12): "Sacré-Cœur" in ochre sentence case above an ochre columns badge on its point; `landmark-check.py`: badge (182.8, 430.7), name above, gap 7.0 pt (glyph bearings), no ink in the gap, 0 dot-ring px within 4.5 pt. Web `066-web/web/chromium/web-stationmap-landmark-390-{light,dark}.png` + WebKit: same side (above), marker 16 × 16 at (177.4, 374.4), badge–dot 44.7 px, opacity 1/1, fill `rgb(138, 106, 46)` / `rgb(207, 174, 110)`. Abbesses `stationmap-landmark-abbesses-*` (iOS + web): Sacré-Cœur dropped (allowed). No landmark name uppercased on any web map (`expectNoPlacesUppercased`, all names compared to the served names); iOS shots: every name sentence case (Louvre, Sainte-Chapelle, Notre-Dame, Panthéon, Luxembourg Gardens, Stade de France, Bois de …) |
| 2 | PASS (UI part) | Web: every marker measured 16.00 × 16.00 px at 344–353 %, 522–576 %, 678 %, 994–1049 % and on the static square (`expectLandmarkUnits`); iOS: badges 16 pt at 371, 576, 744, 1082 % and on the 052 card (`landmark-check.py` component 16 ± 1.5 pt). One glyph for all (shots). Size per zoom: engineers' unit tests |
| 3 | PASS (UI part; unit) | On screen, no marker without its name and no name without its marker on any web map state measured (place card 4 zooms + 2 pans, 390 + 1280, revealed wrong state in `place_study_*`; 052 Anvers / Abbesses; static square). iOS: every badge paired with a name outside the fades in all shots (`landmark-check.py`; in the 40 pt fades faded lines can't be told from faded ochre, judged by eye: paired) |
| 4 | PASS | Faded maps: on the place card and the 052 card every marker and name comes after every dot, mark and name in the DOM and is outside the fade wrappers / masks (`expectLandmarksOnTop`, all states, both browsers). 049's static square, amended AC 4 (pre-066 order): web `expectSquareLandmarkOrder` in `map_lines_390_*` (066-web5): every `study.map.placeMarker` inside the feather mask and before all 25 station circles, every `study.map.place` outside the mask and after the masked group (Chromium light + dark, WebKit light; `web/chromium/web-study-linesmap-front-390-light.png`: Louvre and Sainte-Chapelle badges clear of the dots, names crisp). iOS, code review: `StationMap.swift` body draws `markers(layout.markers)` before `dots(…)` inside `.mask(featherMask)` and the place labels after the mask (`drawn(layout.labels, …)`), as the amended text asks. iOS `PlaceMap`: `drawing.mask(fade.mask)` then the landmark `Canvas` on top |
| 5 | PASS (UI invariant; unit) | Web badge–dot distances (badge = box + 1.5): min 8.5 px (Louvre 10×), all ≥ 3; no name over a dot. iOS: 0 dot-ring px within 4.5 pt of any badge in every shot |
| 6–8 | unit | Not UI-validated (engineers' unit tests) |
| 9 | PASS | UI invariant on the hidden Châtelet place card: web `place_landmarks_{390,1280}_*` (Chromium + WebKit) at ≈ 3.8× (344–353 %), ≈ 6× (522 %), ≈ 6.8× (678 %) and ≈ 10× (994–1049 %): every marker named, badges ≥ 3 px from every dot, no dot box and 0 stroke px (isPointInStroke, 0.5 px grid) in any name–badge gap. iOS `066-mock-lm2/place-landmarks-central-{3p8x,6x,6p8x,10x}-*.png`, `place-landmark-scan-*`, `place-landmarks-6x-*`: `landmark-check.py` OK on all (Panthéon [left] at 744 %; Louvre, Sainte-Chapelle, Notre-Dame [below], Panthéon at 1082 %). Which landmarks show is not asserted (AC 9) |
| 10 | PASS (UI part) | Web: two pans (into the fade, across the edge) moved every marker and name by the dot's delta ± 0.5 px, same set, same sides (`place_landmarks_*`); iOS scans: Stade de France keeps its side (right) and gap (4.5 pt) through the pans |
| 11 | PASS | Web `map_lines_*`: Louvre and Sainte-Chapelle markers and names ≥ 24 px inside the square (assert ≥ 23.5); iOS `066-mock/study-linesmap-front-*.png` |
| 12 | unit | Parity on identical frames is the engineers' unit test. On the real frames the same cards agree: Anvers Sacré-Cœur above (iOS + web), Abbesses dropped (both) |
| 13 | PASS | Web (amended ids): markers `study.place.landmarkMarker` (051 place map and 052 card) / `study.map.placeMarker` (square); names `study.place.landmark` (051 and 052) / `study.map.place` (square), as the amended AC 13 lists; place-map markers and names `pointer-events: none`. A click on a marker's centre is a map tap: 1280 Chromium / 390 both: Louvre / Eiffel Tower with no dot within 22 px → empty tap, the card stays hidden (as any empty tap) |
| 14 | PASS | Web: marker and name opacities equal (< 0.002 apart) in every state; a landmark panned 15 px inside an edge: Stade de France (390, top) 0.141 / 0.141, Bois de Boulogne (1280, left) 0.141 / 0.141 (WebKit 0.130 / 0.130); across the edge 0 / 0; clear area 1. Shots `066-web3/…/web-place-landmark-fade-pan-390-*`, `-pan-edge-390-*`, `066-web4/…/web-place-landmark-fade-pan-1280-*`. iOS: `066-mock-lm2/place-landmark-scan-4-{light,dark}.png` (Stade de France in the top fade: badge alpha 0.69, name 0.72; light 0.69 / 0.72), `scan-5` (0.81 / 0.84), `066-mock/stationmap-pan-start-*.png` (Panthéon and Luxembourg Gardens in the bottom fade, badge 0.14 / name 0.16–0.18). The 0.03 gap is text anti-aliasing in the measure, not two opacities |

## Test updates (this QA)
- New iOS: `PlaceMapUITests.testPlace_landmarks` (light + dark: ≈ 3.8×, pans into the fades, ≈ 6×, ≈ 6.8×, ≈ 10×),
  `StationMapUITests.testStationMap_landmarks_liveAPI` (Anvers + Abbesses, lines 2 + 12, light + dark; added to
  `scripts/e2e.sh`). Existing classes and shards.
- New web: `web/e2e/landmarks.ts` (geometry, pairing, badge–dot, gap strip with isPointInStroke, layer order, shared
  opacity); `place_landmarks_{390,1280}_{light,dark}` (place.spec.ts), `map_landmarks_390_{light,dark}` (station-map.spec.ts).
- Updated by design: `mapFade_*` (map-card-stage): the landmark overlay SVG is exempt from "drawn over the mask" and is
  hidden in the feather probe (decision 8); `expectNames` (station-map): pre-066 uppercase place sets no longer
  asserted, landmarks checked by rule (served name, marker, 24 px, layer order); `place_study_*`: 057 N10's
  NOTRE-DAME replaced by the 066 invariant on the revealed wrong state.
- Re-check (amendment 245c0f97): `map_lines_*` square check now `expectSquareLandmarkOrder` (web/e2e/landmarks.ts):
  markers in the feather mask before the dots, names after the mask; `expectLandmarksOnTop` stays for the faded maps.
- New tool: `qa/tools/landmark-check.py` (iOS shots: badges, names, pairing, dot rings within 4.5 pt, ink in the gap,
  alphas).

## Visual review (docs/design-system.md checklist)
- [x] background edge to edge, light + dark (all shots above)
- [x] badge reads as a place, not a station: ochre square with the columns glyph, name beside it in ochre semibold;
      station names stay ink regular (Anvers, Châtelet 052, place card 10×)
- [x] nothing crosses between a name and its badge; lines may pass under a badge only outside the gap (none seen)
- [x] iOS / web parity on the same state (Anvers, Abbesses)
- [x] a landmark at an edge fades as one unit (no full-strength badge beside a faded name)
- Dynamic Type / VoiceOver: deferred (docs/testing.md)

Observations (by the spec, not bugs):
1. On the real place card central landmarks appear only from the ≈ 10× step at 390 (web: none of Louvre / Notre-Dame /
   Panthéon at 344–678 %; iOS: Panthéon from 744 %). At ≈ 3.8× the only landmarks laid out are the outskirts' (Stade de
   France, Bois de Boulogne / Vincennes), all off the start view at 390. Decision 4 allows it.
2. Notre-Dame's name at 10× sits below its badge over the Seine (iOS + web); clean, nothing in the gap.

## Bugs
None open.

Closed: 1. **(Closed by the spec amendment 245c0f97: the square keeps this order by design.) AC 4 on 049's static square: markers under the dots, names outside the feather mask (iOS + web).**
   Steps: Châtelet's `["lines"]` card (web `map_lines_390_*`, iOS `testStationMap_study` → `study-linesmap-front`).
   Expected (AC 4, Design 3, decision 8): base → lines → dots → marks → names → landmarks (marker, then label) on top,
   all under the square's own feather mask. Actual: web `StationMap.svelte` draws the `LandmarkMarker`s inside the
   masked group *before* the station circles, and the `study.map.place` texts after the mask (outside it); iOS
   `StationMap.swift` does the same (`markers(layout.markers)` before `dots(…)` in the masked `ZStack`; place labels
   in `drawn(layout.labels, …)` after `.mask`). No visible effect today (badges keep 9–12.5 px from the nearest dot,
   names are ≥ 24 px in, inside the 40 px feather only at 24–40 px), so: either move the markers after the dots and
   the landmark names under the mask on both platforms, or amend AC 4 / Design 3 for the square (architect).

Tooling request: iOS draws landmarks in a Canvas, so QA measures badges from pixels (`qa/tools/landmark-check.py`);
inside the 40 pt fades a faded line can match faded ochre and pairing there is judged by eye. A debug-only hook that
exposes each drawn landmark's marker and label rects and opacity (as the web's test ids do) would make AC 9 / 14 exact
on iOS.
