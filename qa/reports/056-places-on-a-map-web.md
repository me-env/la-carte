# QA: 056 Places on a map (web, 056c) + 051 "Pending: Inhale" on web place cards

Verdict: **FAIL** (one bug: on WebKit desktop the held state slows input enough that a double-click on another station
confirms it; everything else passes)
Date: 2026-12-17 · Branch `feat/056-web` (f39b8d4 + QA tests) · Playwright Chromium + WebKit
Runs (local, git-ignored): `qa/screenshots/056-web/web/{chromium,webkit}/` (full suite),
`qa/screenshots/056-web-rerun/web/…` (the changed specs after the test updates)
Commands: `scripts/web-e2e.sh 056-web` (full suite: 705 passed, 18 failed. 10 were outdated tests, now updated, and
8 were in place.spec), `scripts/web-e2e.sh 056-web-rerun deck-filter.spec.ts place.spec.ts geo.spec.ts` (69 passed,
**2 failed**: `place_study_1280_{light,dark}` on WebKit, bug 1)

Tests: `web/e2e/geo.spec.ts` (new), `web/e2e/place.spec.ts` (tint → Inhale; new forest/Reduce Motion/back tests),
`web/e2e/deck-filter.spec.ts` (menu now lists Places), `web/e2e/helpers.ts` (`rootState`, `expectHeld`,
`expectLetGo`). Sizes: 390×844 touch and 1280×900 (geo) / 1280×800 (station), light and dark. Load, error, Reduce
Motion and cancel run at 390 light.

## Acceptance criteria (056, web side)
API ACs 1–10, 21, 22 and 28 are unit tests (pytest, vitest). They are not re-tested here. The real API serves every
flow below.

| # | Result | Evidence |
|---|---|---|
| 11 | PASS | Hidden place card: `study.geo.name` sits above the map and `study.reveal` below it. Start zoom = 100/half_width. The map's DOM has no `<text>`, marker or pin, and no name. The target sits 30–60 % of the half width from the centre (measured 0.29–0.61 tolerance). Loading spinner and error with Try again → map. `web-study-geo-place-front-*`, `web-study-geo-loading-390-light`, `web-study-geo-error-390-light` |
| 12 | PASS | `+`/`-` and the wheel zoom (value "Zoom n%"); drag pans (name card); zoom never moves the pin |
| 13 | PASS | A tap drops `study.geo.pin` at the tap (≤ 2 px, from `data-x/y`). Nothing is revealed and no non-GET request is sent. A tap elsewhere moves the pin. The screen inhales (below). `web-study-geo-place-pinned-*` |
| 14 | PASS | Double tap (touch) / dblclick (desktop) on a geo map: the pin moves there and the card stays hidden. The confirm tap on the pin ≥ 0.3 s later reveals |
| 15 | PASS | Strasbourg pin on its point → "Right", no pick, the screen let go. Frozen: wheel, `+`, drag and taps change nothing. `web-study-geo-place-right-*` |
| 16 | PASS | Lyon ~40 km: "Close · 40 km away". Bordeaux ~150 km: "151 km away". The shown distance matches the haversine of the unprojected pin within 0.5 km, and the text matches decision 9's format. Answer and pick sit inside the 44/64 px margins; zoom ≤ start. `web-study-geo-place-close-*`, `web-study-geo-place-far-*` |
| 17 | PASS | Space with a pin confirms it (Bordeaux). Show answer with no pin (Toulouse): answer centred and named, result empty. `web-study-geo-place-gaveup-*` |
| 18 | PASS | Brest name card: the marker is at the frame centre ±2 px, and "Brest" appears nowhere in `page.content()`. Pan and zoom work; a tap drops no pin and the screen is not held. `web-study-geo-name-front-*` |
| 19 | PASS | "Brest" appears in `study.back`. The marker becomes `study.geo.answer` (labelled Brest), with no `<text>` on the map. The map is frozen and the rating row shows. `web-study-geo-name-revealed-*` |
| 20 | PASS | Got it posts one `/review`. The next card starts at its own start zoom, with no pin and the screen not held |
| 23 | PASS | Eiffel Tower place card: Seine, parks, roads and ≥ 10 track colours, with no `study.place.dot`, no circle and no text before the pin. Arc de Triomphe name card: the name is only in the answer row. `web-study-geo-paris-place-front-*`, `-paris-place-right-*`, `-paris-name-front-*`, `-paris-name-revealed-*` |
| 24 | PASS | Tokyo on the world map: front, held, "Right". `web-study-geo-world-{front,pinned,right}-*` |
| 25 | PASS | Hidden card: a right-click opens the app-section menu (no card rows) and drops no pin (`geo_inhaleCancel_390`). Revealed-card menus, the long press and the edge swipe are covered by the station tests (`place_study` / `place_gaveUp`); no geo-specific test for them |
| 26 | PASS | `editor.location`: Lyon, "France", "45.7640° N, 4.8357° E", "Place it" and "Name it" cards, no inputs, no Save. Delete removes the note (404). The Add sheet offers basic and person only. `web-editor-location-{390,1280}-light` |
| 27 | PASS | The filter lists Places (`deck.filter.location`). Only the location notes are listed, with the map name as subtitle (France / Paris). `web-deck-filter-places-*`, `web-deck-filter-menu-places-*` |
| 29 | PASS (light/dark) | Coast, river and border tokens read correctly in light and dark (screens above). Forest is iOS-only per the spec's screen list |
| 30 | **FAIL (WebKit desktop)** | Station place cards: Chromium passes at every size; WebKit passes at 390 and fails at 1280 (bug 1). Strip, map and lines cards: station-map.spec passes |

## Pending: Inhale (051 / 056 design notes), web
| Check | Result | Evidence |
|---|---|---|
| `#app.inhale` while held; scale 0.962–0.974; black backdrop; corners 55 px under 640 px and 16 px above; dark rim at 13 % white; ring around the pick | PASS (station and location, both browsers) | `expectHeld` in geo/place specs; `web-study-geo-place-pinned-1280-dark`, `web-study-geo-world-pinned-390-dark`, `web-study-place-selected-*` |
| Pick stays under the finger: the first pin lands at the tap and drifts ≤ 0.75 px over a 0.9 s breath. Taps while held (move, double tap, confirm) land where the finger is (unit point within 2 px) | PASS | `expectPinAt`, `expectStill` |
| Removed on confirm (and `.inhale-out` gone ≈ 0.6 s later, scale 1), on back to the past card, and when the next card comes up | PASS | `expectLetGo`; `place_inhaleBack_390`, `geo_inhaleCancel_390`, `web-study-geo-inhale-back-390-light` |
| Cards sheet (compact) while held: the sheet covers the screen, unscaled. On close the screen is still held, with the pin still pending | PASS (held ⇔ pending) | `web-study-geo-inhale-deck-390-light`, `…-after-deck-…`. The spec's "leaving the screen" cancel isn't triggered by the sheet; it is harmless because the held screen isn't visible behind it |
| Reduce Motion: no scale or backdrop; the paper takes `placeTint` (#E8EBE1) and goes back to the paper after the reveal; the ring is static at 55 % | PASS (station and location) | `geo_reduceMotion_390`, `place_reduceMotion_390`, `web-study-geo-place-pinned-reduced-390-light`, `web-study-place-selected-reduced-390-light` |
| Forest: held with the rim, then let go | PASS (Chromium) | `web-study-place-selected-390-forest` |

## Visual review
- [x] Rev 2 line map: no box or hard edge on any side (phone and desktop, sidebar side included); coast reads stronger
  than river, and river stronger than border; lakes read as water. Dark reads well.
- [x] No text, dot or mark on any hidden map. The Paris geo map has coloured lines and no dots.
- [x] Held screen: rounded inset on black with the ring at the pin, as the design notes describe (`…-pinned-…`).
- [ ] Minor, for design-critic (not blocking): small island rings (the Brittany islands on the France map, e.g.
  `web-study-geo-name-revealed-390-dark`, `web-study-geo-place-far-1280-light`) are drawn as small hollow circles,
  about 11 pt. On a name card they look like a second, smaller target ring. They are just over the "drop islands
  under 10 pt" rule.
- [ ] Minor: on Bordeaux's "far" reveal the "Bordeaux" label sits on a river line. The label rule only needs to avoid
  tracks, so this is within the spec.
- Deferred: accessibility (text sizes, VoiceOver), per the owner's rule.

## Bugs
1. **WebKit desktop: held screen delays input ~380 ms → a double-click on another station confirms it (051 AC 15).**
   Repro: `scripts/web-e2e.sh <run> place.spec.ts --project=webkit -g place_study_1280_light`. It fails every time
   (4 of 4 runs). Steps: La Défense place card at 1280×800. Select Pont de Neuilly (the screen inhales), then
   double-click Esplanade de La Défense.
   Expected: Esplanade is selected and the card stays hidden.
   Actual: the card reveals "You picked Esplanade de La Défense · 1.0 km away" and the dblclick opens the quick
   report.
   Measured with event timestamps in the page: before the screen is held, pointerdown → pointerup takes 2 ms. While
   held it takes 357–395 ms, so the two clicks of a dblclick arrive about 400 ms apart, past the 0.3 s guard. A
   drag is slowed too (500 ms).
   Setting `will-change: scale` on `#app` didn't help, so the cost is probably in the held state's per-event work
   (`Study.svelte` `holdOnPick`/`retargetAfter` → `lib/inhale.ts:57` `holdAt`, which calls `getBoundingClientRect`
   and `getComputedStyle` on a root that is animating), or in WebKit repainting the whole scaled `#app` every
   breath frame (`web/src/app.css:264-281` `@utility inhale`).
   Not seen at 390 (touch) or in Chromium. A small page with the same steps didn't reproduce it, so profile in real
   Safari desktop with the full flow before choosing a fix. Fix the slowdown; don't loosen the 0.3 s guard.

## Pending for iOS (056b, not run in this pass)
XCUITests still to write once 056b is ready: `testStudyGeo_*` for ACs 11–20 and 23–27, mock `LA_CARTE_API=mock-geo`,
light, dark and forest. Screens: `study-geo-place-{front,pinned,right,close,far,gaveup}`,
`study-geo-name-{front,revealed}`, `study-geo-paris-*`, `study-geo-world-*`, `study-geo-{loading,error}`,
`editor-location`, `deck-filter-places`. Also the iOS Inhale (`PendingInhale` modifier, the Reduce Motion tint) and a
`_liveAPI` flow through `scripts/e2e.sh` with location notes seeded.
