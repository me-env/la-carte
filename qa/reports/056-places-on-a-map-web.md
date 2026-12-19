# QA: 056 Places on a map (web, 056c) + amended 051 place cards (station dot tap reveals at once)

Verdict: **PASS**
Date: 2026-12-19 · Branch `feat/056-web` (app at 8a4e6ab, + QA tests) · Playwright Chromium + WebKit (each test at
390×844 touch and 1280 desktop), light and dark; forest and Reduce Motion at 390

## Round 3 (r3): the 2026-12-17 amendment (specs 505aaf8; app aad5809, 8a4e6ab)
Amended ACs: 051 13–15, 18–20, 23; 056 13 and 30. Inhale (hold, confirm) now applies only to 056's free pin. On a
station place card, one tap on a dot reveals at once.

Run: `scripts/web-e2e.sh 056-web-r3 geo.spec.ts place.spec.ts deck-filter.spec.ts` → **73 passed, 0 failed,
5 skipped** (3.1 min). The skips are by design: in WebKit, the two load-error route tests, `place_forest_390` and
two dark deck-filter renders.

### Test changes (web/e2e)
- `place.spec.ts`: the selected/held helpers are gone (`expectSelectedAt`, `expectStill`, `expectHeld`). New:
  - `watchPending` / `expectNoPending` record every animation frame and DOM mutation from just before the tap until
    the reveal settles. They fail if any of these ever shows: `study.place.selected`, `#app.inhale`, a scaled root,
    the held ring, or a paper colour other than the background at the stage edge (catches a one-frame `placeTint`).
  - `place_study`: a tap on empty map or off the map changes nothing; a 1× drag doesn't pan. One tap on La Défense
    → Right at once. After zoom and pan, one tap on Les Halles → wrong at once, framed, "0.4 km away". Neither tap
    shows a pending frame.
  - `place_gaveUp`: Space, and now Enter, with no pick give up. A double tap / double-click on a dot reveals once
    with that dot as the pick. The second tap opens neither the quick report nor the menu, the pick is unchanged and
    no pending frame shows (AC 15).
  - `place_forest_390`, `place_reduceMotion_390`: one tap reveals. Forest and light paper throughout, never the
    tint.
  - `place_inhaleBack_390` is removed; its Inhale cancel is covered on the pin by `geo_inhaleCancel_390`.
  - `place_heldInput_1280` → `place_hiddenInput_1280`: after the same setup that made WebKit slow (empty-spot
    click, name click, drag), clicks on the hidden station map stay < 150 ms, `+`/`-` zoom, text stays selectable,
    and a double-click on a dot reveals once, < 500 ms wall (see below).
- `geo.spec.ts` `geo_heldInput_1280` now holds the held-input regression from the old station test:
  - a double-click while the pin is held must take < 300 ms wall (819 ms in WebKit before 8afdd48);
  - it moves the pin, which stays under the pointer apart from the anchor re-target shift (≤ 5 px; theory 3.9 px);
  - it confirms nothing;
  - the text stays selectable while held.

### Measurements (wall time from Playwright, `clickLag`)
| | Chromium | WebKit |
|---|---|---|
| `geo_heldInput_1280`: 5 clicks moving the held pin | 7–13 ms | 7–31 ms |
| `geo_heldInput_1280`: double-click while held | 6–9 ms | 8–24 ms |
| `place_hiddenInput_1280`: 5 clicks on empty hidden station map | 8–35 ms | 9–78 ms |
| Double-click on a hidden station dot (reveal + 2nd click) | 31–37 ms | 105–231 ms over 7 runs; 329 ms once under full-suite load |

The WebKit station figure is the reveal render (framing, labels) on the main thread before the second click is
handled. The result is still right: one reveal and no sheet, in every run. It is not the old held lag. The guard is
set to 500 ms. See "Observations".

### Screens opened (r3)
`web-study-place-right-ladefense-{390,1280}-*`, `web-study-place-wrong-390-dark` (WebKit),
`web-study-place-right-390-forest`, `web-study-place-wrong-reduced-390-light`, `web-study-place-doubletap-*`,
`web-study-place-doubleclick-1280-light`, `web-study-geo-held-input-1280-light`.
- Station cards: answer ring, receded pick with ×, both named, distance line and rating row, normal paper, no
  inset or black margin.
- The geo pin while held: rounded inset on black with the ring around the pin, as in r2.

### Observations (not blocking)
- WebKit desktop: a click that reveals a station card costs ≈ 100–230 ms on the main thread (Chromium ≈ 30 ms). The
  spec sets no budget. It's visible only as a short delay before the second click of a double-click is handled.
- Pre-existing since r2, 051 not 056: at 1280 the station map's base layer (roads, parks, water) ends in hard
  vertical edges inside the wider frame, at about x 1015 and 1840 of 2560 in
  `web-study-place-right-ladefense-1280-light`. The lines and dots are fine. For design-lead / backlog.

## Round 2 (r2): re-verification after the fixes
Fixes under test: map style rev 2 (fac1fc0, f39b8d4), Pending: Inhale (61cf666, f39b8d4), the desktop light sidebar
turning black while held (f39b8d4), the WebKit desktop input lag while a pick is held (8afdd48).

Run: `scripts/web-e2e.sh 056-web-r2 geo.spec.ts place.spec.ts deck-filter.spec.ts` → **75 passed, 0 failed,
5 skipped** (2.4 min). The skips are by design and run in Chromium: WebKit skips the load-error route tests
(`geo_loadError_390`, `place_loadError_390`), `place_forest_390` and two dark deck-filter renders.

### WebKit input lag (bug 1), measured again
The old lag test was not valid. It measured pointerdown → pointerup with the page's own event timestamps, and that
reads 0 ms even when the page is slow. Run against the pre-fix commit (acc96bd) with the same tests, it passed.
Replaced by wall time, measured from Playwright: `clickLag` (`web/e2e/helpers.ts`) times one mouse click
(down + up). Playwright waits until the page has handled each event. `place_study` now times its double-click on
another dot while held and asserts < 300 ms.

| Measurement (WebKit, 1280, held) | Pre-fix (acc96bd, control) | Fix (8afdd48) |
|---|---|---|
| `place_study_1280` double-click on another dot (4 events) | **819, 830 ms** (also 790, 799 in the probe runs); the test fails 4/4 ("double tap: no selection" → it confirmed) | **54, 59 ms** in the main run; 21–71 ms over 4 more runs (8/8 pass), so **≈ 14–18 ms per event** |
| `place_heldInput_1280`: 5 clicks that move the pick, after a drag | 32–170 ms per click (it didn't reliably reproduce the bug: 1 of 3 runs failed) | 12–30 ms per click (5/5 runs) |
| `geo_heldInput_1280`: 5 clicks that move the pin | 5–24 ms | 5–26 ms |
| Chromium, for reference | – | dblclick 30–31 ms; clicks 4–26 ms |

The engineer's ~20 ms figure holds: about 15 ms per event in WebKit, against about 200 ms per event before the
fix. The 0.3 s double-tap guard is unchanged. `place_study`'s assertion is the regression guard that tells the two
builds apart. The `heldInput` tests guard the side effects:
- `+`/`-` still zoom after mouse presses on the map;
- text off the map is still selectable;
- a double-click on another dot only selects it;
- the ring is centred on the pick (≤ 2 px).

### Desktop light sidebar while held
In `web-study-geo-place-pinned-1280-light` and `web-study-place-held-input-1280-light`, both browsers, the sidebar
measures `#F2F3EE` at (100,600). That is the same colour as when nothing is held (`web-study-geo-place-front-1280-light`).
The stage is `#F9FAF5` and only the margin around the inset is black (`#000000` at (5,450)). PASS.

### Pending: Inhale and Reduce Motion
`expectHeld`/`expectLetGo` pass on every place and geo test in both browsers. They check:
- the scale stays within 0.962–0.974;
- the backdrop is black;
- the corners are 55 px under 640 px wide and 16 px above;
- the dark rim is at 13 %;
- the ring is around the pick, and is gone after the release, the cancel and the back gesture.

Reduce Motion: `web-study-geo-place-pinned-reduced-390-light` measures `placeTint` `#E8EBE1` at (30,780) and
(200,150), with no inset and a static ring.

### Map style rev 2 (screens opened)
Screens checked: Lyon front, pinned and close; Tokyo pinned and right; Eiffel Tower front, at 390 and 1280, light
and dark.
- The map fades to the paper on all four sides, with no box or hard edge, including the sidebar side on desktop.
- There are no fills.
- The coast is the strongest line: blue, 2.75. Rivers come next, thinner and lighter. Borders are the quietest:
  grey.
- Lakes read as water: a `mapSea` fill with a shore.
- Japan, Korea and the China coast are soft curves at the world zoom.
- Paris keeps its coloured tracks and parks, with no dots or labels.

Runs (local, git-ignored): r3 `qa/screenshots/056-web-r3/web/{chromium,webkit}/`, `056-web-r3-lag/` (WebKit repeat ×5); r2 `qa/screenshots/056-web-r2/web/{chromium,webkit}/` (151 + 133 PNGs),
`qa/screenshots/056-web-r2-lag/` (the WebKit lag repeat, `--repeat-each=4`, 16/16 passed). The pre-fix control ran
in a scratch worktree of acc96bd that has since been removed; its numbers are above.

## Round 1 (2026-12-17, kept for history)
Full suite `scripts/web-e2e.sh 056-web`: 705 passed, 18 failed. 10 of those were outdated tests, since updated, and
8 were in place.spec. Bug 1 (below) was found then.

Tests: `web/e2e/geo.spec.ts` (new), `web/e2e/place.spec.ts` (tint → Inhale; new forest/Reduce Motion/back tests),
`web/e2e/deck-filter.spec.ts` (menu now lists Places), `web/e2e/helpers.ts` (`rootState`, `expectHeld`,
`expectLetGo`, `expectRingOn`, `clickLag`). Sizes: 390×844 touch and 1280×900 (geo) / 1280×800 (station), light
and dark. Load, error, Reduce Motion and cancel run at 390 light.

## Acceptance criteria (056, web side)
API ACs 1–10, 21, 22 and 28 are unit tests (pytest, vitest). They are not re-tested here. The real API serves every
flow below.

| # | Result | Evidence |
|---|---|---|
| 11 | PASS | Hidden place card: `study.geo.name` sits above the map and `study.reveal` below it. Start zoom = 100/half_width. The map's DOM has no `<text>`, marker or pin, and no name. The target sits 30–60 % of the half width from the centre (measured 0.29–0.61 tolerance). Loading spinner and error with Try again → map. `web-study-geo-place-front-*`, `web-study-geo-loading-390-light`, `web-study-geo-error-390-light` |
| 12 | PASS | `+`/`-` and the wheel zoom (value "Zoom n%"); drag pans (name card); zoom never moves the pin |
| 13 | PASS (r3) | A tap drops `study.geo.pin` at the tap (≤ 2 px, from `data-x/y`). Nothing is revealed and no non-GET request is sent. A tap elsewhere moves the pin. The screen inhales (below). `web-study-geo-place-pinned-*` |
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
| 30 | PASS (r3) | Amended flow: one tap on a station dot reveals at once (Right / wrong), with no `study.place.selected`, no Inhale and no `placeTint` in any frame (`expectNoPending`), in both browsers, at every size, in light, dark, forest and Reduce Motion. A double tap reveals once. `web-study-place-wrong-*`, `-right-ladefense-*`, `-doubletap-*`. Strip, map and lines cards: station-map.spec passed in r2; unaffected by this change |

## Pending: Inhale (051 / 056 design notes), web
| Check | Result | Evidence |
|---|---|---|
| `#app.inhale` while held; scale 0.962–0.974; black backdrop; corners 55 px under 640 px and 16 px above; dark rim at 13 % white; ring around the pick | PASS (location pin only since r3; station cards never hold) | `expectHeld` in geo.spec; `web-study-geo-place-pinned-1280-dark`, `web-study-geo-world-pinned-390-dark` |
| Pick stays under the finger: the first pin lands at the tap and drifts ≤ 0.75 px over a 0.9 s breath. Taps while held (move, double tap, confirm) land where the finger is (unit point within 2 px) | PASS (r2; geo pin only now) | `expectPinAt` |
| Removed on confirm (and `.inhale-out` gone ≈ 0.6 s later, scale 1), on back to the past card, and when the next card comes up | PASS | `expectLetGo`; `geo_inhaleCancel_390`, `web-study-geo-inhale-back-390-light` |
| Cards sheet (compact) while held: the sheet covers the screen, unscaled. On close the screen is still held, with the pin still pending | PASS (held ⇔ pending) | `web-study-geo-inhale-deck-390-light`, `…-after-deck-…`. The spec's "leaving the screen" cancel isn't triggered by the sheet; it is harmless because the held screen isn't visible behind it |
| Reduce Motion: no scale or backdrop; the paper takes `placeTint` (#E8EBE1) and goes back to the paper after the reveal; the ring is static at 55 % | PASS (location; station cards never tint, r3) | `geo_reduceMotion_390`, `web-study-geo-place-pinned-reduced-390-light`; `place_reduceMotion_390` asserts no tint frame |
| Forest station card: one tap reveals Right, forest paper throughout (r3; the held forest rim is iOS-only per 056) | PASS (Chromium) | `web-study-place-right-390-forest` |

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
None open.

1. **FIXED in 8afdd48, verified in r2 (above).** WebKit desktop: while the screen is held, input is delayed about
   380 ms, so a double-click on another station confirms it (051 AC 15).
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
