# QA: 056 Places on a map (iOS, 056b) + 051 "Pending: Inhale" on iOS

Verdict: **PASS** (round 3; round 2 at c4ce713 was FAIL)
Date: 2026-12-19 · Branch `feat/056-ios` at 00ce9d1 ("study.back on revealed location cards; the answer row is a
sibling of the map"), plus QA tests · local `scripts/ios-ui-test.sh` (iPhone 17 Pro, iOS 27 simulator pool, 3 shards). The local
simulator worked again, so no CI run was needed.
Spec text judged: `docs/specs/056-places-on-a-map.md` and `051-place-on-map.md` as on `feat/056-web` (map style
revision 2, "Pending: Inhale"). The copies on this branch predate those sections. Owner decision 2026-12-19 (via the
manager): Inhale applies to the free pin on location cards only. A station dot tap reveals at once.

## Runs
| Run | Command | Result |
|---|---|---|
| **Round 3**, affected classes | `scripts/ios-ui-test.sh --split 056-ios-r3 -only-testing:` GeoMap, PlaceMap, StationMap, Transit, DeckFilter | 26 passed, 3 failed, 4 skipped (6.8 min). The 3 failures were a QA assertion I added (`study.back` around the place card's result line), which the spec doesn't ask for (AC 19 names the name card). Relaxed to a logged note; see AC 19 |
| Round 3, the 3 place tests again | `--split 056-ios-r4` `testGeo_placeClose`, `_placeRight`, `_placeFar`, with the e2e run below in parallel (load) | **3 passed** |
| Round 3, live | `scripts/e2e.sh 056-ios-e2e3` `testGeo_placeLyon_liveAPI`, `testPlace_importedPlace_liveAPI` | **2 passed** (27 s) |
| Round 3, repeats under load | `--split 2 056-ios-r5` (`placeClose`, `editor`) and `--split 2 056-ios-r6` (`placeClose`, `tour`), run concurrently | **4 passed** |
| Round 2 (254ab9f), affected classes | `scripts/ios-ui-test.sh --split 056-ios-r2 -only-testing:` GeoMap, PlaceMap, StationMap, Transit, DeckFilter | **28 passed, 1 failed, 4 skipped** (12.1 min). The failure is bug 1. The skips are the 4 `_liveAPI` tests (they run in e2e) |
| Round 2, live | `scripts/e2e.sh 056-ios-e2e2 -only-testing:` `GeoMapUITests/testGeo_placeLyon_liveAPI`, `PlaceMapUITests/testPlace_importedPlace_liveAPI` | **2 passed, 0 failed** (24 s): Lyon placed on the live API (review posted), the imported station place card revealed by one tap |
| Earlier rounds | `056-ios-mock`, `-mock2`, `-tour`, `-r1`, `-r1b`, `056-ios-e2e` | These shook out the tests on 007af32 and a8ea2b0. The test fixes are listed under "Test notes" |

Screenshots (local, git-ignored): `qa/screenshots/056-ios-r3/` (round 3, full set), `056-ios-r4`, `-r5`, `-r6`
(repeats), `qa/screenshots/056-ios-e2e3/` (live). Logs
with every measurement are in `…/logs/GeoMapUITests_*.txt`.

Tests: `ios/LaCarteUITests/GeoMapUITests.swift` (new, 10 tests), `PlaceMapUITests.swift` (station flows changed to the
one-tap reveal; new `assertRevealedAtOnce`), `Support.swift` (`APIMode.mockGeo`, `assertHeld`, `assertNotHeld`,
`ringHits`). CI: `GeoMapUITests` is in the `transit-maps` shard (`ci.yml`, `docs/ci-cd.md` shard table).

## Acceptance criteria (056, iOS side)
API ACs 1–10 are pytest. ACs 21, 22 and 28 are unit tests (`StudyGeoTests`, `GeoMathTests`, `DecodingTests`; present,
not re-run here). Mock deck `LA_CARTE_API=mock-geo`, light and dark (forest where listed). Points come from the fixture
with the spec's screen formula.

| # | Result | Evidence |
|---|---|---|
| 11 | PASS | Lyon: `study.geo.name` above the map, `study.reveal` below. The map is full width (402) and 470 tall, value "Zoom 299%" (= 100 / 0.334444), label "Map of France". No static text, marker or pin intersects the map. "Lyon" appears only as the title in the accessibility tree. The target sits 0.29–0.61 of the half width from the centre. Loading: spinner, then the map. Error: "Couldn't load the map." + Try again → map at 299 %. `study-geo-place-front-*`, `study-geo-loading-light`, `study-geo-error-light` |
| 12 | PASS | Pinch on Brest: 299 % → 698 %. A pan moves the marker by (+60, +41) for a (+70, +50) drag. The centre clamp is a unit test (`geoClamp`) |
| 13 | PASS | A tap drops `study.geo.pin` ("Your pin") at the tap, ≤ 2 pt. Nothing is revealed. "No request" is the unit test `aTapDropsThePinAndAnotherMovesIt`. A tap elsewhere moves the pin (see the re-anchor note under Inhale). A pan while held carries the pin with the map (−50, −40 ± 12). `study-geo-place-pinned-*`, `study-geo-place-moved-*` |
| 14 | PASS | `doubleTap()` on another point moves the pin there and leaves the card hidden and held. The confirm tap on the pin ≥ 0.5 s later reveals |
| 15 | PASS | Pin on Lyon's point, confirmed → `study.geo.result` "Right", answer "Lyon" centred ±2 pt at 299 %, no pick, no pin, screen let go. Frozen: pinch, tap and pan change neither the zoom nor the answer. `study-geo-place-right-*` |
| 16 | PASS | 40 km north: "Close · 40 km away" (haversine of the pin 39.96 km). 150 km: "150 km away" (150.07 km). Answer and pick are inside the 44/64 pt margins. Zoom 299 % ≤ start. The marks' screen distance converts back to 149.9 km. `study-geo-place-close-*`, `study-geo-place-far-*` |
| 17 | PASS | Show answer with a pin confirms it (result + pick). With no pin: "Lyon" centred at 299 %, no result line. `study-geo-place-gaveup-*` |
| 18 | PASS | Brest: marker ("Marked place") at the frame centre ±2 pt, 299 %, no title. "Brest" appears nowhere in the accessibility tree. A tap drops no pin and the screen isn't held. Pan and pinch work. `study-geo-name-front-*` |
| 19 | PASS (round 3) | "Brest" shows under the map (text 694–720, map bottom 670: the 24 pt gap), not on the map. `study.back` now exists and is exactly the text's frame (176, 694, 50 × 26); Arc de Triomphe likewise (123, 694, 156 × 26), light and dark. The marker is `study.geo.answer` labelled "Brest". Map frozen, rating row shown. The map doesn't move on reveal (front and revealed both at y 200). `study-geo-name-revealed-{light,dark,forest-light}`, `study-geo-paris-name-revealed-*`. Note: on a revealed *place* card the result line is `study.geo.result` with no `study.back` around it (logged, 8 runs). The spec doesn't require it there; not a bug, but other cards have `study.back` |
| 20 | PASS | After Forgot on Lyon (close), Brest starts at its own start (299 %, marker centred), with no pin and not held. The review post is a unit test; live: Got it posts Lyon's review (`last_review` set) |
| 23 | PASS | Eiffel Tower ("Map of Paris", 424 %): Seine, parks, roads, coloured tracks, no station dots, no labels. Pinned on its point → "Right". Arc de Triomphe name card: marker centred, the name only in the answer row. `study-geo-paris-place-{front,pinned,right}-*`, `study-geo-paris-name-{front,revealed}-*` |
| 24 | PASS | Tokyo ("World map", 1001 %): coasts and borders. Pin on Tokyo's point → held → "Right", answer centred. `study-geo-world-{front,pinned,right}-*` |
| 25 | PASS | Hidden: a long press on the map opens the app-section menu (no report rows) and drops no pin (`study-geo-hidden-menu-*`). Revealed: a long press opens the full menu and a double tap the quick report. The left-edge swipe shows the past card |
| 26 | PASS | Row ids checked exactly: `editor.location.cards.place` "Place it", `editor.location.cards.name` "Name it". `editor.location`: Lyon "France", "45.7640° N, 4.8357° E", card "Place it". Brest "48.3904° N, 4.4861° W", "Name it". Tokyo "World". No Save, no text fields. The Add sheet's types are exactly Basic and Person. Delete is the row's swipe action, as for every note on iOS, and it removes Lyon. `editor-location-*`, `editor-location-name-*`, `editor-add-types-*` |
| 27 | PASS | The scope bar offers Places, last. Places lists exactly the 5 location notes, each "name / map" (France, Paris, World). Questions lists none. On `mock-notes`, Places lists nothing. With five scopes, "Questions" is truncated to "Questio…": not failed here, covered by spec 058 AC 13 (feat/058-ios renames it "Q&A", merges after 056). `deck-filter-places-*`, `deck-filter-menu-places-*`, `deck-filter-places-empty-*` |
| 29 | PASS | Light, dark and forest: coast > river > border at a glance, lakes in `mapSea` with a shore, metro colours unaltered. Forest: front, pinned (rim visible), close, name revealed. `*-forest-light.png` |
| 30 | PASS | `StationMapUITests` and `TransitUITests` green. Station place cards now reveal on one tap (below) |

## Pending: Inhale (051 / 056), iOS, under `-uiTesting`
| Check | Result | Evidence |
|---|---|---|
| Hold: the whole display draws in on black, display corners, the pick fixed | PASS | Measured: the map goes 402 → 387.126 wide = **0.963**, scaled around the pin. All four screen corners are #000 in light, dark and forest. Thin black margins (≈ 21 pt top, 11 pt bottom); the status bar sits inside the silhouette. Dark and forest show the 1 pt rim. `study-geo-place-pinned-{light,dark}`, `…-pinned-forest-light`, `study-geo-world-pinned-dark` |
| Ring around the pin | PASS | 8 of 8 probe points at a 16–17.5 pt radius are off the paper (ink ring 34 pt) |
| Move while held | PASS, see the note | Round 3: `testGeo_placeClose` passed in 4 runs × light + dark (r4 under a parallel e2e run, r5 + r6 concurrently), and the r3 run measured the same before its later QA assertion. The pin's end point is **identical to 0.01 pt in all 8 passes**: no load-dependent or random drift. Tap (298.68, 578.49) → pin (300.33, 585.33) for a (40, 180) pt move; tap (178.68, 488.49) → pin (174.00, 484.67) for a (−122, −97) pt move. That is exactly old + (tap − old) / 0.963 (±0.01 pt): the tap is hit-tested through the held scale, then the anchor re-targets to the new pin, so the pin settles 3.8 % of the move away from the finger (≈ 7 pt for a 180 pt move). This is the geometry of the spec's re-target, not a drift bug. If design wants the pin to stay exactly under the finger, the spec needs a compensating offset. Design-lead's call, not blocking. The spring itself isn't timed (`-uiTesting` makes it instant) |
| Confirm: let go | PASS | After the confirm tap the corners are back to the paper and the reveal reframes. The release timing (1.004 overshoot, 260 ms reframe) was not timed: `-uiTesting` makes it still. Left for design-critic on a device or recording |
| Cancel | PASS | Left-edge swipe to the past card while held: not held, no pin shown (`study-geo-inhale-back-*`). Back on the live card the pin is still there and the screen holds again (held ⇔ pending, as the web) |
| Reduce Motion | PASS | No inhale: the corners and margins are `placeTint` #E8EBE1 (232, 235, 225). Static ring 8/8. On reveal they go back to the paper. `study-geo-place-pinned-reduced-light`, `study-geo-place-close-reduced-light` |
| Name cards: no pending state | PASS | A tap on Brest never holds the screen |
| Station dot (051, owner decision 2026-12-19) | PASS | One tap on La Défense → "Right" at once, on Les Halles → "You picked Les Halles · 0.4 km away" at once. No `study.place.selected`, corners keep the paper, rating row shown (`assertRevealedAtOnce`, light, dark, forest, live). `study-place-right-ladefense-*`, `study-place-wrong-*` |

## Visual review (final screens opened)
- [x] No text, dot or mark on any hidden map. The Paris geo map has coloured lines, parks and the Seine, no dots.
- [x] Line map rev 2: fades on all four sides (no box). Coast is the strongest line, rivers lighter, borders grey and
  quiet. Lakes read as water (Léman). Japan, Korea and the China coast read as soft curves.
- [x] Held screen: rounded display silhouette on black, toolbar inside it, the ring at the pin.
- [x] Revealed: answer ring + name label (place), pick ⊗ with no name; Brest's answer only under the map.
- [ ] Minor, for design-critic (not blocking, also seen on web): small Brittany islands (≈ 13–19 pt, above the 10 pt
  cut) read as small hollow rings next to Brest's target ring (`study-geo-name-revealed-dark`).
- [ ] "Questio…" in the Cards scope bar: tracked by 058 AC 13, not 056.
- Deferred: accessibility (text sizes, VoiceOver), per the owner's rule.

## Bugs
None open.

Fixed since round 2 (c4ce713):
1. `study.back` missing on revealed location cards (AC 19): fixed in 00ce9d1 (`StudyCardView.swift` `geoAnswer`, the
   identifier on the name text; the answer row is now a sibling of the map). Verified on Brest and the Arc de Triomphe.
2. "Questio…" in the Cards scope bar: moved to spec 058 (AC 13, "Q&A"), not counted against 056.

## Test notes (QA's own fixes during the rounds, not app bugs)
- Round 3: `waitForAnswerRow` asserts `study.back` around the name; the place tests log where the result line sits
  (`assertResultInBack`, under the map asserted, `study.back` logged); `testGeo_editor` checks the exact row ids
  `editor.location.cards.place` / `.name`.
- The UI-test accessibility frames include the inhale's scale. Taps while held are predicted with the 0.963
  re-anchor formula.
- Locally a freshly launched app sometimes stayed light after the device switched to dark (status bar dark, paper
  light; first run of `testGeo_placeFar`). Geo tests force `-theme dark` for the dark pass (docs/testing.md). The
  "system" theme path is covered by other suites on CI.
- `PlaceMapUITests`: the confirm/selection flows were removed (owner decision). `testPlace_reduceMotion` was dropped
  (no pending state on stations any more). The live test launches with `-uiTesting`.

Tooling request: none new. Getting the held scale with `-uiTesting` was easy. Timing the release overshoot needs a
recording without `-uiTesting` and a per-frame scale read; `image-ops.py track` gives luma, not scale. A
`screen-sample.py` mode that measures a frame's inset or scale against a reference screenshot would make that a
measurement instead of a judgement by eye.
