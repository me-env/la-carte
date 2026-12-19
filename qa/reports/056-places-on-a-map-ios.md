# QA: 056 Places on a map (iOS, 056b) + 051 "Pending: Inhale" on iOS

Verdict: **FAIL** (2 bugs, both small; everything else passes)
Date: 2026-12-19 · Branch `feat/056-ios` at 254ab9f ("a station dot tap answers at once; Inhale only for the free
pin"), plus QA tests · local `scripts/ios-ui-test.sh` (iPhone 17 Pro, iOS 27 simulator pool, 3 shards). The local
simulator worked again, so no CI run was needed.
Spec text judged: `docs/specs/056-places-on-a-map.md` and `051-place-on-map.md` as on `feat/056-web` (map style
revision 2, "Pending: Inhale"). The copies on this branch predate those sections. Owner decision 2026-12-19 (via the
manager): Inhale applies to the free pin on location cards only. A station dot tap reveals at once.

## Runs
| Run | Command | Result |
|---|---|---|
| Final, affected classes | `scripts/ios-ui-test.sh --split 056-ios-r2 -only-testing:` GeoMap, PlaceMap, StationMap, Transit, DeckFilter | **28 passed, 1 failed, 4 skipped** (12.1 min). The failure is bug 1. The skips are the 4 `_liveAPI` tests (they run in e2e) |
| Live | `scripts/e2e.sh 056-ios-e2e2 -only-testing:` `GeoMapUITests/testGeo_placeLyon_liveAPI`, `PlaceMapUITests/testPlace_importedPlace_liveAPI` | **2 passed, 0 failed** (24 s): Lyon placed on the live API (review posted), the imported station place card revealed by one tap |
| Earlier rounds | `056-ios-mock`, `-mock2`, `-tour`, `-r1`, `-r1b`, `056-ios-e2e` | These shook out the tests on 007af32 and a8ea2b0. The test fixes are listed under "Test notes" |

Screenshots (local, git-ignored): `qa/screenshots/056-ios-r2/` (final), `qa/screenshots/056-ios-e2e2/` (live). Logs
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
| 19 | **FAIL** (bug 1) | "Brest" shows under the map (text 694–720, map bottom 670: the 24 pt gap), not on the map. The marker becomes `study.geo.answer` labelled "Brest". The map is frozen and the rating row is shown. But there is **no `study.back` element** on a revealed name card. Same for the Arc de Triomphe. `study-geo-name-revealed-*`, `study-geo-paris-name-revealed-*` |
| 20 | PASS | After Forgot on Lyon (close), Brest starts at its own start (299 %, marker centred), with no pin and not held. The review post is a unit test; live: Got it posts Lyon's review (`last_review` set) |
| 23 | PASS | Eiffel Tower ("Map of Paris", 424 %): Seine, parks, roads, coloured tracks, no station dots, no labels. Pinned on its point → "Right". Arc de Triomphe name card: marker centred, the name only in the answer row. `study-geo-paris-place-{front,pinned,right}-*`, `study-geo-paris-name-{front,revealed}-*` |
| 24 | PASS | Tokyo ("World map", 1001 %): coasts and borders. Pin on Tokyo's point → held → "Right", answer centred. `study-geo-world-{front,pinned,right}-*` |
| 25 | PASS | Hidden: a long press on the map opens the app-section menu (no report rows) and drops no pin (`study-geo-hidden-menu-*`). Revealed: a long press opens the full menu and a double tap the quick report. The left-edge swipe shows the past card |
| 26 | PASS | `editor.location`: Lyon "France", "45.7640° N, 4.8357° E", card "Place it". Brest "48.3904° N, 4.4861° W", "Name it". Tokyo "World". No Save, no text fields. The Add sheet's types are exactly Basic and Person. Delete is the row's swipe action, as for every note on iOS, and it removes Lyon. `editor-location-*`, `editor-location-name-*`, `editor-add-types-*` |
| 27 | PASS (layout: bug 2) | The scope bar offers Places, last. Places lists exactly the 5 location notes, each "name / map" (France, Paris, World). Questions lists none. On `mock-notes`, Places lists nothing. But with five scopes, "Questions" is truncated to "Questio…" (bug 2). `deck-filter-places-*`, `deck-filter-menu-places-*`, `deck-filter-places-empty-*` |
| 29 | PASS | Light, dark and forest: coast > river > border at a glance, lakes in `mapSea` with a shore, metro colours unaltered. Forest: front, pinned (rim visible), close, name revealed. `*-forest-light.png` |
| 30 | PASS | `StationMapUITests` and `TransitUITests` green. Station place cards now reveal on one tap (below) |

## Pending: Inhale (051 / 056), iOS, under `-uiTesting`
| Check | Result | Evidence |
|---|---|---|
| Hold: the whole display draws in on black, display corners, the pick fixed | PASS | Measured: the map goes 402 → 387.126 wide = **0.963**, scaled around the pin. All four screen corners are #000 in light, dark and forest. Thin black margins (≈ 21 pt top, 11 pt bottom); the status bar sits inside the silhouette. Dark and forest show the 1 pt rim. `study-geo-place-pinned-{light,dark}`, `…-pinned-forest-light`, `study-geo-world-pinned-dark` |
| Ring around the pin | PASS | 8 of 8 probe points at a 16–17.5 pt radius are off the paper (ink ring 34 pt) |
| Move while held | PASS, see the note | The tap is hit-tested through the scale: the new pin sits at old + (tap − old) / 0.963, ±2 pt. Then the anchor re-targets to the new pin, which shifts the screen by 3.7 % of the move. **The pin ends 4–7 pt from the finger** (measured: tap (178.7, 488.5) → pin (174.0, 484.7); a 180 pt move → 7 pt). This is how the spec's "re-target with a spring" works, but it contradicts "the pick never moves". Not filed as a bug; for design-lead to judge with the real spring |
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
- [ ] Bug 2: "Questio…" in the Cards scope bar.
- Deferred: accessibility (text sizes, VoiceOver), per the owner's rule.

## Bugs
1. **`study.back` missing on revealed location cards (AC 19).** `ios/LaCarteKit/Sources/StudyFeature/StudyCardView.swift:681-708`
   (`geoAnswer`). The ZStack's only accessible child sits next to a zero-size `Color.clear` that is
   `accessibilityHidden(true)`, so the hidden sibling doesn't count as a child. The container then collapses: on a
   revealed name card the "Brest" text is in the tree with no identifier and no `study.back` ancestor. The comment
   at :685 says the empty sibling keeps it a container, but a hidden element can't do that. The answer row is
   attached as an `.overlay` after `.accessibilityIdentifier("study.front")` (:630-635), which may also fold it.
   Repro: `scripts/ios-ui-test.sh <run> -only-testing:LaCarteUITests/GeoMapUITests/testGeo_tour`, Brest revealed:
   `el(app, "study.back").exists == false`.
   Expected: `study.back` wraps the name (name card) and the result line (place card), as on every other card.
2. **Cards scope bar truncates "Questions" to "Questio…" now that Places is the fifth scope (AC 27).**
   `ios/LaCarteKit/Sources/DeckFeature/DeckView.swift:57-60` (`searchScopes` over `NoteType.allCases`;
   `DeckFeature.swift:322-327` `filterName`). Seen on iPhone 17 Pro (402 pt), light and dark:
   `deck-filter-places-light`, `deck-filter-menu-places-dark`. Needs a design call (design-lead): shorter labels
   (e.g. "Cards" / "Q&A"), or fewer scopes.

## Test notes (QA's own fixes during the rounds, not app bugs)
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
