# 057 — Soft maps everywhere: every map card in 056's revision 2 style

Status: ready
Owners: design-lead (check) → ios-engineer ∥ web-engineer → code-reviewer → design-critic (blind A/B) → qa-validator
Design reference: 056 revision 2 approved renders (design-critic round 8, 4/5), e.g.
`qa/screenshots/056-web-r2/web/chromium/web-study-geo-paris-place-front-390-light.png` (on `feat/056-web` until 056
merges); Apple Maps' muted style.
Depends on: **056 merged** (it brings `GeoShape` / `lib/geoShape.ts`, `.mapCardFrame()` / `geo-fade-*`, `mapSea`,
`mapCoast`, and 051's "Pending: Inhale" revision, scoped on 2026-12-17 to 056's free pin: a station dot tap reveals at
once, 051 decision 7). No API change.

Owner in-app feedback it answers (left open until shipped): `23d1ea7c` (2026-12-15, the place card's border: "no border,
blend into the background"); the rest of that item is 054 / row 159.

## Goal
Every map in the app looks like 056's location maps: no box, no hairline, edges that fade into the paper, and water
and park shapes rounded in the metro language. The station place card (051), today a hard rounded box with a
hairline and raw park and water fills, is the main one. Metro line colours stay.

## User decisions (owner, recorded here)
- 2026-12-19: "Yes, everything should have the soft new map style." This settles 056 revision 1's open point ("054's
  station place card follows `.mapCardFrame()` if it wins a blind A/B"): it follows. 054 (design branch, never
  merged) is superseded for the frame; its other rows (start view, map height) are not part of this spec.

## Maps in the app

| # | Map | Where | Frame today | Change |
|---|---|---|---|---|
| A | 051 place card (`["place"]`): the whole network, pan/zoom (`PlaceMap`) | iOS `StudyCardView` place card, web `TransitCard.svelte` place branch | hard rounded clip, `Radius.photo`, 1 pt `hairline`, no fade | **frame + base** (decisions 1, 2, 3) |
| B | 052 zoomable map card (`["map"]`, `ask` station): `PlaceMap` in 049's 340 square | iOS `StudyCardView.stationMap`, web `TransitCard.svelte` map branch | same hard clip + hairline | **frame + base** (decisions 1, 3) |
| C | 049 static map (`StationMap`): the `["lines"]` map card, and B's fallback until the network map loads | iOS `StationMap.swift`, web `StationMap.svelte` | already fades 20 pt on all sides | **base only** (decision 3) |
| D | 056 location card on the `paris` map (`GeoMap`, 051's base + tracks) | iOS `GeoMap.swift`, web `GeoMap.svelte` | already 056 rev 2 | **base only** (decision 3) |
| E | 056 location cards on `france` / `world` | same | already rev 2 | none |
| F | Line strips (`["neighbours", line]`) and roundel rows | `TransitViews` / `TransitCard.svelte` | no map, no frame | none: a diagram, not a map (no base layers, nothing to fade) |

The design-system gallery tiles of A–D follow by themselves.

## Decisions
1. **Two fade profiles, both already shipped; no hard frame anywhere.**
   - **Tall map (A; D already):** 056's `.mapCardFrame()` exactly: the screen's full width (iOS through the
     `Spacing.m` margins; web `-mx-6` of the stage), fading to the paper on all four sides, 80 pt top and bottom,
     `clamp(48, 10 % of width, 112)` left and right, two nested masks (vertical around horizontal). Web: on `md` and
     up the top fade is the long one (`geo-fade-top-long`, 128 px), as 056's Paris map: the dense tracks dissolve
     before the station name and roundels. The left 20 pt strip stays the back swipe (038), as on 056 (the same
     overlay). The place card's height is unchanged on iOS and on web below `md` (051: the height left down to the
     result line). On a short slot the top and bottom fades shrink with the slot (design notes N4). Web `md`+: the
     place card keeps the station cards' `md:h-study` stage *(amended N9: N4's `md:h-dvh` moved the column ~60 pt)*.
   - **Square map (B; C already):** *(fade depth, dots and roundels amended by N7: 40 pt feather)* 049's fade: 20 pt (`mapFade`) on all four sides of the 340 square, two nested
     masks, on the **map drawing only** (base, casings, tracks, dots). The target ring, offered names, edge roundels
     and landmark labels stay fully opaque (049's rule). Why not 056's depth: the square's whole layout is built on
     20 pt (049's server clip at ±1.14, edge roundels, 052's window inset "minus 20 pt"), a deeper fade would cut
     or shrink it, and 052 swaps C → B without animation, so the two must match.
   - Removed: `Theme.Station.placeFrameRadius`, `.placeMapFrame()`'s clip shape and hairline (the modifier becomes
     the square fade, used by B only), web `rounded-sheet border border-hairline` on both map slots. Loading and
     error: the spinner, or the error text + "Try again" (`study.place.retry`), centred in the slot with no border
     (054/056 rule).
   - Web: rename `geo-fade-y` / `geo-fade-x` / `geo-fade-top-long` to `map-fade-*` (they now frame non-geo maps);
     iOS names stay (`mapCardFrame`, `mapCardFadeX/Y`).
2. **Clear area (A).** The tall frame's *clear area* is the frame inset by its fades (fadeX each side, fadeY top and
   bottom; 128 px top on web `md`+). Everything 051 fits "in the frame" now fits in the clear area; drawing and hit
   testing still use the whole frame (a dot in the fade can be tapped).
   - Fitted view (1×): `s = min(clearWidth, clearHeight) / 2`, centred on the clear area's centre, so every
     station is in the clear area at 1×. The pan clamp keeps 051's formula on that fitted view.
   - Slot cap: at 1× the slot never shows past the base map's ±1.6 units (051 decision 5's clip): each side of the
     slot is at most `3.2 · s`, centred; past it is paper. (A wide desktop stage would otherwise show roads ending
     on a straight line.) Exact per-side rule, fades and clamp: Design notes N1.
   - Reveal framing: 051's 44 pt margins, measured from the clear area's edges (on a short slot, less: N4). Revealed names (051's side order)
     and landmarks (`placeLabelInset`) must be inside the clear area (landmarks: amended by N10).
   - iOS `PlaceMap.Viewport` and web `Viewport` (`lib/placeMap.ts`) gain `insets` (default zero). B passes zero:
     its 052 start framing and label rules are unchanged.
3. **Paris base in the metro language (A, B, C, D).** One helper per client shapes 051's/049's base for a scale,
   used by all four renderers: iOS `GeoShape.cityBase(_:unitsPerPt:)`, web `shapeCityBase(base, unitsPerPt)` in
   `lib/geoShape.ts`, returning `{water, parks}` paths. 056's pipeline and constants, no new ones:
   - *(Shore amended by N6: flat water, no shore; roads under water.)* **Water** (the Seine, canals, lakes, ponds) is drawn **exactly as 056's lakes**: `shapeLake` (Douglas–Peucker
     at `GEO_LAKE_TOLERANCE` 1.5 pt, rings under `GEO_MIN_LAKE` 12 pt across dropped, Chaikin × 3), filled
     `mapSea`, with a `GEO_SHORE` 1.5 pt `mapCoast` shore stroked on the same ring, round joins. So water keeps a
     fill and gains 056's shore; there is no sea in Paris. (Lake-light simplification, not the grid snap: the Seine
     runs next to stations and must not move by more than ~1.5 pt.)
   - **Parks** keep their `mapPark` fill, **no outline**, shaped like 056's land: rings under 12 pt across dropped,
     then `shapeLand` (6 pt grid snap, spikes and saw-teeth dropped, Chaikin × 3, thinned at 0.25 pt). They are
     bounded patches, not a tone spanning the frame (the reason 056 dropped land and sea fills), and they are the
     one cue of the west and east edges (the two Bois).
   - **Roads** unchanged (`mapRoadColor`, `placeRoad` curve, raw geometry): texture at ≈ 1.1:1, and simplifying
     them would pull them off the stations they meet.
   - **Tracks, casings, dots, landmarks** unchanged: geometry must meet the stations exactly; line colours are the
     data's, unaltered (039).
   - Draw order (unchanged otherwise): parks → water (fill, then shore) → roads → casings → tracks → dots → marks →
     names.
   - Scale: A, B and D rebuild the shapes per half octave of zoom (056's `zoomBucket`), never per frame; C builds them
     once per card at its fixed scale (`unitsPerPt = 1 / Layout.unit`). `unitsPerPt` = 1 / (fitted scale ×
     bucket).
   - `mapWater` is retired on both clients (no user left). Its 1.5:1 track rule is kept by the casings, as before.
4. **What stays.** Line colours; station dots (051 neutral beads, 049 rings and interchange sizes); the selected,
   pick and answer marks; 049's target, names and roundels; landmarks; the size curve; gestures; 052's start
   framing and zoom limits; the result and answer rows; **051's "Pending: Inhale"** (the pending state, its anchor
   and haptics) and its Reduce Motion fallback, `placeTint` on the whole card: the map paper is the card's, so it
   tints; water, shores and parks keep their tokens over it. Since 2026-12-17 (owner) Inhale is for **free pin
   placement only** (056's place-it card, D here on Paris); the station place card (A) never pends: one tap on a
   dot reveals (051 decision 7, amended).

## Tokens (all existing; values per theme)

| Token | Use here | Light | Dark | Forest |
|---|---|---|---|---|
| `background` (paper) | map paper, casings, halos | `#F9FAF5` | `#1A1A1A` | `#0E1913` |
| `placeTint` | paper while a 056 pin is pending under Reduce Motion | `#E8EBE1` | `#252525` | `#16241B` |
| `mapSea` | water fill (was `mapWater`) | `#C2D6E2` | `#263846` | `#18393A` |
| `mapCoast` | ~~water shore~~: not on the city base (N6); France/world coasts and lakes only, unchanged | `#6E93AC` | `#86ABC6` | `#6A9C97` |
| `mapPark` | park fill | `#E3EBD9` | `#202A20` | `#132A1C` |
| `mapRoadColor` | roads | `#ECECE6` | `#2A2A2A` | `#1A2A21` |
| `mapCardFadeY` / `mapCardFadeX(w)` | A's fades | 80 | clamp(48, 0.1·w, 112) | same |
| `mapFade` | B's and C's layout band (unit, ±1.14 clip, insets): unchanged | 20 | 20 | 20 |
| `mapFeather` (new, N7) | B's and C's visible fade, and their roundel inset | 40 | 40 | 40 |

Web: `--color-map-sea`, `--color-map-coast`, `--color-map-park`, `--color-map-road`; `--map-water` /
`--color-map-water` removed. Contrast (056): `mapSea` 1.43 / 1.44 / 1.44:1 on `background`, 1.24 / 1.27 / 1.29 on
`placeTint`; `mapCoast` 3.1 / 7.2 / 5.8 on `background`.

## User stories
- As the user, the station place card's map melts into the page like my location cards, instead of sitting in a box.
- As the user, every map I study (place, map, lines, Paris location cards) speaks one visual language.

## Acceptance criteria
| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | Hidden place card (Châtelet): `study.place` spans the screen's width (iOS 0…screen width ± 1 pt; web the stage width + 48 px; no cap, N8) with no border, hairline or rounded corner; each of its four edges fades to the paper (the pixels on the slot's outermost row and column equal the paper) | UI (both, screenshot) |
| 2 | Fitted view (1×), Paris fixture, frames 390×500, 1280×700 (web `md`: fades 126/80/112, N4) and 640×273 (web `md`: fades 49.14/49.14/64): every station dot centre lies in the clear area | unit (both) |
| 3 | *(amended 2026-12-23, N8)* The visible slot is the whole frame at every zoom (no cap). The base fade (N8): a base point at `max(|x|,|y|)` ≤ 1.2 units is uncovered, at ≥ 1.6 fully covered by paper, linear between, per axis. Fades and `s` (N4): 1600×700, 80 top (iOS / narrow web): fades 80/80/112, `s` = 270. 390×500: 80/80/48, `s` = 147. 390×440: 79.2/79.2/48, `s` = 140.8. 640×420 web `md` (top would be 128): 75.6/75.6/64, `s` = 134.4. 640×273 web `md`: 49.14/49.14/64, `s` = 87.36, reveal margin 43.68 | unit (both) |
| 4 | Revealed wrong pick (Châtelet answer, a far pick): the framing keeps answer and pick ≥ the reveal margin `m` (N4: 44 on 390×500; 43.68 on 640×273) inside the clear area, and the zoom is ≥ 1; both names lie inside the clear area. On 640×273 a near pick (0.02 units away) zooms in past 1× (answer and pick ≥ 20 px apart on screen) | unit (both) |
| 5 | On the hidden place card a drag starting in the screen's left 20 pt is the back swipe (038), not a pan | UI (iOS) |
| 6 | Hidden zoomable map card (052, Châtelet): the 340 square has no border, hairline or radius; *(amended N7)* the map drawing, dots included, fades linearly over its outer 40 pt (`mapFeather`; web 40/340 of the side); `study.map.target`, the offered names and edge roundels are fully opaque, each roundel centred where its stroke crosses 40 pt in; C (049) the same; 052 AC 5 (start framing) still passes | UI (both, screenshot) + existing unit |
| 7 | *(amended N6)* On A, B, C and D the water is flat `mapSea` with no shore, roads pass under it (no road across a river), parks are `mapPark` with no outline; no `mapWater` token or `--map-water` variable remains | UI (screenshot, all three themes) + grep in review |
| 8 | *(amended 2026-12-23, N5, manager)* `cityBase` / `shapeCityBase` on the shared Paris base fixture at buckets 1, 4 and 16: water rings under 12 pt across and park rings under 12 pt across are dropped; the rest go through the pipeline unchanged (no new step); iOS and web return the same ring and point counts per bucket (web, at 147 px/unit, polygons/rings/points: water 17/25/4080, 86/123/14852, 117/206/38808; parks 39/39/536, 242/246/5081, 269/293/15919). No turn-angle check: smoothness is judged on the renders by design-critic's blind A/B | unit (both, shared fixture) + critic |
| 9 | Shapes are rebuilt only when the zoom bucket changes: zooming within one half octave reuses them; crossing into the next rebuilds them once | unit (both) |
| 10 | Tracks, casings, dots, roads and landmarks are unchanged: line strokes use the payload's colours; the existing 049 / 051 / 052 layout unit tests pass untouched, except the roundel positions N7 moves (shared fixtures regenerated on both clients, still equal) | unit (both, existing) |
| 11 | *(amended 2026-12-17)* One tap on a station dot of the place card reveals at once (no Inhale, no `placeTint`, no `study.place.selected`). A pin dropped on the 056 Paris place-it card (Eiffel Tower) shows 051's Inhale (screenshot while held); under Reduce Motion the whole card, map paper included, takes `placeTint` and the water, shores and parks keep their colours | UI (both, screenshot) |
| 12 | Place card loading and error: the spinner (`study.place.loading`), or the error text + `study.place.retry`, centred in the slot, no border | UI (both) |
| 13 | Unchanged screens: a neighbours strip card and a 056 France location card render as before (no regression) | UI (screenshot) |

## Screens & states
Screenshots QA captures: iOS light, dark and forest (iPhone 17 Pro); web 390×844 and 1280×900, light and dark.
- `place-hidden` (Châtelet, fitted), `place-zoomed` (≈ 4× on the Seine near Châtelet: shores, a park),
  `place-wrong` (revealed straight after one tap on a dot, pick + answer), `place-loading`
- `map-zoom-hidden` (052 Châtelet start), `map-zoom-out` (1×), `map-zoom-revealed`
- `map-lines-revealed` (049 `StationMap`, Paris)
- `location-paris-hidden` (056 Eiffel Tower front), `location-paris-pinned` (same card, a pin dropped, Inhale held;
  replaces `place-pending`, 2026-12-17)
- Regression: `strip-neighbours`, `location-france-hidden` (Lyon)

design-critic: blind A/B, current vs proposed, on `place-hidden`, `place-zoomed` and `map-zoom-hidden` (light and
dark, phone and desktop), plus the rev 2 checks: no visible box or hard edge on any side (desktop sidebar side
included), no saw-teeth or slivers on parks or the Seine at 1:1, water reads as water, parks don't read as
feathered patches in the fade band.

## TCA shape (iOS)
No state, action or dependency change. View layer only:
- `DesignSystem`: `GeoShape.cityBase(_:unitsPerPt:)`; `PlaceMap` draws the shaped base (cached per bucket) and takes
  `insets`; `PlaceMap.Viewport` honours `insets` (fit, clamp, reveal framing, label bounds) and the slot cap;
  `.placeMapFrame()` becomes the 20 pt square fade on the map drawing (no clip shape, no stroke); `StationMap`
  and `GeoMap` (Paris) draw the shaped base; `Theme.Station.placeFrameRadius` and `mapWater` removed.
- `StudyFeature/StudyCardView.swift`: the place card's slot uses `.mapCardFrame()` + the 038 left-edge overlay and
  passes the fade insets to `PlaceMap`.
- Unit tests: AC 2–4, 8, 9 beside the existing `PlaceMapViewport` / `GeoShape` tests.

## Web
`lib/geoShape.ts` `shapeCityBase`; `lib/placeMap.ts` `Viewport` `insets` + cap; `PlaceMap.svelte`, `StationMap.svelte`,
`GeoMap.svelte` draw the shaped base; `TransitCard.svelte` place slot: `-mx-6` + `map-fade-y` (`md:map-fade-top-long`)
around `map-fade-x`, map slot: the 20 px square fade on the drawing only; `LocationCard.svelte` class rename;
`app.css` drops `--map-water`. Vitest for AC 2–4, 8, 9 (same shared fixture as iOS).

## API / MCP changes
None.

## Accessibility identifiers
No new ones. Existing: `study.place`, `study.place.pick`, `study.place.answer`, `study.geo.pin`,
`study.place.loading`, `study.place.retry`, `study.map`, `study.map.target`.

## Design notes (design-lead check, 2026-12-23)
Checked against main (`GeoMap.swift` `.mapCardFrame()`, `Theme.swift`, `PlaceMap*.swift`, `StationMap.swift`,
`GeoShape.swift`; web `app.css`, `TransitCard.svelte`, `LocationCard.svelte`, `StationMap.svelte`). Every token
value in the table above matches both clients today; fade sizes, shaping constants (`GeoShape.lakeTolerance` 1.5,
`minLake` 12, `grid` 6, `landTolerance` 0.25, `smoothing` 3, `zoomBucket`) are the shipped ones. Three points were
ambiguous; these notes are binding.

**N1. Slot cap, precisely (A only).** *(Steps 2–4 superseded by N8: no cap; step 1 and 5 stand.)* Decision 2's cap applies per side, in this order:
1. From the frame and its nominal fades (top 80, or 128 on web `md`+; bottom 80; sides `fadeX(frame width)`; top
   and bottom first shrunk to the frame's height, N4),
   compute the clear area, `s = min(clearW, clearH) / 2` and the fitted centre `c` (the clear area's centre). These
   two never change afterwards.
2. Each of the four visible-slot edges is the nearer of the frame's edge and the base's edge, `c ± 1.6·s` on that
   axis. Past it: paper (nothing drawn, no hit testing needed: no station lies there).
3. A capped side's fade starts at the capped edge and is `min(nominal, 0.6·s)`; an uncapped side keeps its nominal
   fade. So the base's straight clip at ±1.6 always lies at opacity 0, and the clear area (visible slot minus its
   actual fades) still holds −1…1: AC 2 holds without recomputing `s`.
4. Pan clamp: at any zoom the visible slot shows nothing outside what it shows at 1× (051's rule, measured on the
   visible slot, not the frame).
5. Reveal framing (44 pt, or N4's `m`) and label bounds use that clear area.
Implementation: iOS `.mapCardFrame()` gains optional per-side fade lengths (default = 056's, so D is untouched) and
the place card frames `PlaceMap` at the visible slot; web sets the visible slot's size/offset and its fades through
CSS variables on the `map-fade-*` utilities (`--map-fade-top`, `--map-fade-bottom`, `--map-fade-x`, defaults as
today). Both clients compute N1 in the viewport helper (`PlaceMap.Viewport` / `lib/placeMap.ts`), one function,
unit-tested by AC 3.

**N2. No shore along the base's clip.** *(Moot since N6: the city base has no shore.)* Water rings clipped at ±1.6 (051 decision 5) have a straight edge there; its
shore must never be stroked. Stroke the shore clipped to the ±1.6 box inset by `GEO_SHORE` (1.5 pt, in units at the
bucket); the fill is not clipped. Applies to A, B, D (C's square already ends at its own clip, but use the same
helper). AC 7's screenshots: no straight blue line at any slot edge.

**N3. Square fade on B, layering.** Use C's mechanism, not an outer modifier (a modifier would fade the labels too):
iOS the `StationMap.fade` pattern (two nested gradient masks on the drawing layers inside `PlaceMap`, only when it
runs as a map card), web two nested SVG `<mask>`s as in `StationMap.svelte` (CSS `mask-image` on SVG children is
not reliable in Chromium). Masked on B: parks, water + shores, roads, casings, tracks, dots. Unmasked: target ring,
offered names, edge roundels, landmark labels. *(Dots: amended by N7, masked on B and C.)* C stays as it is today (its dots unmasked; they sit inside its
±1.14 clip). B and C both: no clip shape, no stroke, no radius.

**N4. Short slots (amended 2026-12-23, after the web build).** The nominal fades assume a tall slot: at 1280 × 800
the web place slot was 640 × 273, 128 + 80 of fade left a 65 px clear height (`s` ≈ 32, the network ~65 px across),
and the 44 px reveal margins left negative room, so a wrong pick stayed at 1× with answer and pick ~1 px apart.
Rule, both clients, in the viewport helper (`mapSlot` / `PlaceMap.Viewport`), before N1 step 1:
- **Top and bottom fades shrink with the frame height `H`:** `fade = min(nominal, max(24, 0.18·H))`, for the top
  (nominal 80, or 128 on web `md`+) and the bottom (80) alike. Side fades unchanged (`fadeX(width)`). So the clear
  height is never under 64 % of `H` (above `H` = 133), a fade never under 24 (shorter reads as a hard edge; 049's
  square uses 20), and every slot ≥ 445 tall keeps 80/80 exactly as specified (the iPhone, 390-wide web).
  Constants: `placeFadeFraction` 0.18, `placeFadeMin` 24 (iOS `Theme.Station`, web `lib/placeMap.ts`).
- **Reveal margin:** `m = min(44, min(clearW, clearH) / 4)`, so the room around the centre is never negative and a
  wrong pick always frames at zoom ≥ 1 with the pair inside the clear area. 44 everywhere the clear area is ≥ 176.
- **Web `md`+ stage:** the place card uses `md:h-dvh` (decision 1), the same stage height as 056's location cards.
Worked numbers (frame = the slot the map gets; `s` = px/pt per unit at 1×; the network spans `2·s`):
| Frame | Fades top/bottom/sides | Clear W × H | `s` | Visible slot | `m` |
|---|---|---|---|---|---|
| Web 1280 × 800, as built (`md:h-study`): 640 × 273 | 49.14 / 49.14 / 64 (was 128/80) | 512 × 174.72 | 87.36 (was ≈32) | 279.55 × 273, sides cut, side fades 52.42 | 43.68 |
| Web 1280 × 800 with `md:h-dvh`: 640 × ≈393 (+120; QA confirms) | 70.74 / 70.74 / 64 | 512 × 251.52 | 125.76 | 402.43 × 393, sides cut, side fades 64 | 44 |
| Web 390 × 844: 390 × ≈540 (≥ 445) | 80 / 80 / 48 (unchanged) | 294 × ≈380 | 147 | 390 × 470.4, height cut | 44 |
| iPhone 17 Pro place card: 402 × ≈463 (051 baseline, measured) | 80 / 80 / 48 (0.18·463 = 83 → 80, unchanged) | 306 × 303 | 151.5 | 402 × 463, uncut (3.2·s = 484.8) | 44 |
A short iOS slot (iPhone SE, 375 × ≈300) gets 54/54/48: clear 279 × 192, `s` = 96 (was 70).
Web 1280 × 900 (QA's size): `md:h-dvh` gives the slot +180 over `h-study` (720 → 900).

**N5. Folds in thin water and parks (AC 8, amended 2026-12-23).** *(The canal-as-a-line reading is superseded by N6: with no shore a collapsed ring draws nothing; the shaping and AC 8 counts are unchanged.)* At low zoom a canal or a narrow Seine arm is
thinner than the 1.5 pt Douglas–Peucker step, and a thin park strip snaps both sides onto one grid line: the ring
collapses into a zero-width out-and-back, a 180° reversal Chaikin cannot round. No new pipeline step: what this draws
is right. A collapsed water ring has no fill and its 1.5 pt shore (round joins, round caps) draws it as a 1.5 pt line
with round ends, which is how a canal should read at that scale (Canal Saint-Martin, de l'Ourcq, Saint-Denis); it
widens into a filled river with shores as the zoom grows. A collapsed park strip has no area and no outline, so it
draws nothing. Folding spikes away would erase the canals at 1×, and dropping rings under ~3 pt wide (backlog 165's
land rule) would drop parts of the Seine at bucket 1: neither ships. AC 8 now checks that every sharp turn is such
a fold (previous and next points within `GEO_SHORE` of each other), which still fails an unsmoothed real corner
(after Chaikin × 3 a real corner turns far under 90°, and its neighbours are not within 1.5 pt of each other). Backlog 165: its thin-ring drop stays for land and islands only, not
the city base's water.

*Manager, 2026-12-23:* the fold rule above does not hold on the fixture (web measured park folds 6–24 pt wide from the grid snap, real 91–117° park corners from the final DP pass, and 144–173° water spikes with 2–7 pt gaps). A turn-angle proxy is dropped from AC 8: the drawing is right as specified, parity between clients is the count check, and smoothness is judged on the renders (blind A/B). Any visible kink the critic finds goes to backlog 165.

**After the blind A/B (2026-12-23, design-critic: blend 3/4/3/2/4 vs boxed 3/2/4/4/3, failed the ship bar).**
N6–N10 are binding and replace whatever above contradicts them. Nothing here adds an SVG mask, a per-frame mask
update or a shaping step (the web reviewer's WebKit cost note): two existing masks change stop values, one CSS
variable set goes away, and the base fade is four gradient rects.

**N6. City water is flat; roads go under it (A, B, C, D; critic items 4–8 and the water-style question).** One style
in every theme: water is `mapSea` fill only, **no shore** on the city base (France/world, E, unchanged: they keep
`mapCoast` coasts and lake shores). Draw order becomes parks → roads → water → (N8 base fade) → casings → tracks →
dots → marks → names. Why: the shore was the source of the stub/dash "debris" (a collapsed ring stroked), the
outlined squiggle lakes, the dark-mode clash with the sky-blue lines (3bis, 13), and the lines crossing labels; without it
a collapsed ring draws nothing and a small lake is a filled blob. Roads under the water remove the white bridge ticks
and keep the rivers continuous. Shaping (`cityBase` / `shapeCityBase`) is unchanged, so AC 8's counts stand; the
renderers just skip the shore stroke (iOS: drop the `mapCoast` stroke in the city-base drawing; web: drop the shore
`<path>`s). N2's shore clip helper can go.

**N7. Square maps (B and C): a 40 pt feather, dots inside it, roundels at its inner edge (critic items 1–2).**
- New constant `mapFeather` = 40 (iOS `Theme.Station.mapFeather`; web `MAP_FEATHER` = 40, scaled as
  `40 · side / 340` where the square shrinks). The visible fade is linear, 0 at the square's edge → 1 at 40 in, on
  all four sides, two nested masks as today (iOS `StationMap.squareFade` band = `mapFeather / side`; web the two
  `<mask>` gradients' stops at `mapFeather / side`). `mapFade` (20) stays the **layout** band: `unit` (150),
  `inner`, the ±1.14 server clip, 052's window inset: no scale change.
- Masked, B and C alike, every state (front, revealed, panned, zoomed): parks, water, roads, casings, tracks **and
  dots** (C's dots move into the masked group so the C → B swap matches). Unmasked: target ring, offered names,
  neighbour and place labels, edge roundels.
- Roundels: the one layout change. "Where its stroke crosses into the fade band" now means the square inset by
  `mapFeather` (40), not `mapFade` (20); same per-crossing order and 10 pt inward steps, same collision rules. So
  every roundel sits on a fully opaque stroke and the line fades out beyond it. Regenerate the 049/052 roundel
  fixtures on both clients (AC 10, AC 24 of 049 still require equal results).

**N8. The place map's base fades itself; no slot cap (A and B; critic item 9, replaces N1 steps 2–4).** The visible
slot is always the whole frame, at every zoom, with N4's fades (shrunk top/bottom, nominal `fadeX` sides); web drops
`--map-cut-*`, iOS frames `PlaceMap` at the whole frame again. The base's straight ±1.6 clip is hidden in the map's
own space instead: right after the water, draw four paper-coloured rects (the card's `background`; A never tints, N
"Inhale scope") in **unit coordinates**, one per side, each a linear gradient from clear at 1.2 units to paper at 1.6
(e.g. left: x −1.6…−1.2, y −1.6…1.6, paper at −1.6). They sit under casings, tracks and dots, transform with the map
(no per-frame work) and cost four fills. Every station is within ±1 at 1× (decision 2), so tracks never meet them;
the clear area at 1× is unaffected on the iPhone (the base is still ≥ 67 % at the frame's edge, inside its fade).
Pan clamp: 051's formula on the fitted view (decision 2), measured on the frame.

**N9. Web `md`+ place card: landscape and steady (critic item 9).** Revert N4's `md:h-dvh` to `md:h-study` (no
column jump between cards). With N8 the slot is the full 640 × 273 (at 1280 × 800) again: fades 49.14/49.14/64,
`s` = 87.36, `m` = 43.68 (N4's first row, now uncut). The wrong-state reveal zooms in and fills the landscape slot.
At 1× the network is a ~175 px island in the strip; accepted, it is the whole network on a short stage.

**N10. Landmark labels on A (critic item 3).** Landmark labels' bounds are the visible slot inset by
`placeFadeMin` (24) on every side, not the clear area: a landmark in a fade keeps its label (opaque, with its halo)
as long as its box is ≥ 24 from the frame's edge. Revealed station names stay in the clear area (decision 2).
Check: NOTRE-DAME is labelled on the iOS place wrong state (Châtelet, pick Les Halles), all three themes.

**Inhale scope (confirmed).** A never pends: a dot tap answers and reveals at once (`placeStationTapped` →
reveal, medium impact, as on main). Inhale and its Reduce Motion `placeTint` fallback exist only on a free pin
(D on Paris; France/world unchanged). Nothing in this spec adds or removes a pending state.

**Not changed here:** label placement rules other than their bounds (051's side order, `placeLabelInset`), line
colours, dot sizes, the place card's height on iOS and narrow web (still "the height left", not 054's 470; web
`md`+ takes the location-card stage height, N4), the gesture model.

## Out of scope
- 054's other rows (median start view, fixed 470 pt map height on the place card, roundels under the map).
- A deeper fade or full width for the square map cards (B, C); a pan-and-zoom lines card (backlog 144).
- Smoothing roads or tracks; dropping parks; new tokens; any change to France/world maps or line strips.
- Sharing the web gesture helper between `PlaceMap.svelte` and `GeoMap.svelte` (backlog 157).
- Marketing stills and App Store screenshots (they follow on the next refresh).
