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
| `mapFeather` (new, N7) | B's and C's roundel inset (N11); *(visible fade moved to `mapFeatherFade`, N14)* | 40 | 40 | 40 |
| `mapFeatherFade` (new, N14) | B's and C's visible fade: 0 → 0.25 at half → 1 | 48 | 48 | 48 |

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
| 14 | *(N11, N12)* Roundels on the 049 fixtures and on the 052 start framing (340, 300) equal N12's lists on both clients; every served line has one and comes first; no roundel box is within 33 pt of the target's centre; no non-served roundel overlaps a label | unit (both) |
| 15 | *(N11, N13; manager 2026-12-23)* Revealed place card, web 1280 × 900, Pont de Neuilly answer, La Défense pick: `study.place.roundel` "1" on its stroke, served lines first and clear of labels and ring; a line that only clips a corner of the clear area (line 3's west end at 1280) gets no badge under N11's crossing rule, and that is accepted; the front shows none; they go on the first move where the card can move | UI (web) + unit (both) |
| 16 | *(N14)* B and C fade: 50 % opacity at 30–34 pt from each edge, the four edges within 2 pt of each other | UI (both, `screen-sample`) |
| 17 | *(N15; zoom figures now 061 AC16, the side-fade reach still binding)* Place card front at 1280 × 800 / 900 starts at `Zoom 229%` and the base reaches both side fades; iPhone and 390-wide web start as before (`Zoom 100%`, 115 % on 390 × 540) | UI (web) + unit (both) |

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
*Zoomable maps: superseded by 065 (no frame test; layout per zoom bucket).* On the 051 place card and the 052 zoom,
landmarks and revealed answer/pick names have no bounds or clear-area test: a label over the edge is cut by the frame
and muted by the fade. The 24 inset stays on the 049 static square only.

**After blind A/B round 2 (2026-12-23, design-critic: feathered 4/4.5/3/3.5/4 vs boxed 3/2/4/3/3; still fails on
the items below).** N11–N15 are binding and replace whatever above contradicts them (N7's roundel paragraph, 052's
"Roundels" projection, N9's last sentence). Checked on a prototype of the rule on web's code and fixtures (scratch,
not committed): every list in N12 is its output.

**N11. Edge roundels: one rule, one function, placed on what is drawn (B, C, and A revealed; critic item 1).**
Today C lays its roundels out before any label, and B projects C's roundels onto the network map and drops any that
lands more than 4 pt off its own stroke: that is how Châtelet loses 14 on every 052 card (C has it at (74, 91); the
network's 14 is more than 4 pt away there), and why a non-serving roundel can push Opéra out. Replace both with one
pure function per client, iOS `StationMap.edgeRoundels(_ scene:, lines:, isServed:, taken:)` (in
`StationMapLayout.swift`), web `edgeRoundels(scene, lines, served, taken)` in `lib/transitMap.ts`, called in the
space the map is drawn in:
- **Scene.** `frame` (the drawn rect: C the 340 square; B the card's square, 340 or 300; A the place card's frame),
  `inner` (where lines "leave the frame": C and B the square inset by `mapFeather · side / 340`; A the clear area,
  frame minus its N4 fades), the drawn strokes as polylines in that space (one per line per edge, with 049's shared
  offsets at the drawn stroke width: C `mapStroke`; A and B `placeSize(placeStroke, zoom)`), each with its edge's two
  station ids, the drawn dots' boxes (C 049's dots; A and B every network station at `placeSize(placeDot, zoom)`, plus
  the target's `mapTarget` box), the target's centre, and `isInside(station)` (C the payload's `inside`; A and B the
  station's point inside `frame`).
- **Candidates, per line** (unchanged from 049/N7 except where marked): every segment of the line's strokes that
  crosses `inner`'s edge gives a crossing; per crossing, keyed (rank, clock angle of the crossing around `inner`'s
  centre from north, step): at the crossing (rank 0, step 0), 10 pt out along the stroke (rank 0, step 1), then 12,
  24, 36 pt inward (ranks 2, 3, 4). **New: the inward walk of every line continues along the same line through its
  inside stations onto its next edge** (049's `onward`, today only for served lines), so a stroke that ends at a dot
  near the edge (line 7 on Grands Boulevards) slides past it. Served lines only, after the 36 pt step: **every 4 pt**
  (was 12) along the onward path to its end, keyed (100 + distance, clock, 0). Sort by key, lexicographically.
- **Valid candidate** (roundel box: `mapRoundel` 20 high, 20 wide, 26 for a "bis" capsule, centred on the point):
  inside `frame` inset 2; clear of every dot's box grown by 4; clear of every box in `taken` grown by 6;
  **new: at least one badge width from the target ring:** distance from the target's centre to the box
  ≥ `mapTarget / 2 + mapRoundel` (13 + 20 = 33 pt). The first valid candidate wins; it joins `taken`.
- **A served line is never dropped:** if no candidate is valid, take the first one that passes with the dot
  padding at 0 (touching a dot's box allowed, never overlapping it), then the first ignoring dots other than the
  target. Only a line with no crossing at all gets no roundel (none on the fixtures).
- **Which lines:** the card payload's `lines` (map order) that have at least one crossing. Served = the lines of the
  edges at the target station (C: `linesAt[0]`; B: the network's edges at the target; A: the answer's), in payload
  order. Lines of the network that are not in the payload get none (B: they can't reach `inner` at the start framing).
- **Priority, placement order** (a later item never moves an earlier one):
  1. the target ring;
  2. the served lines' roundels, payload order;
  3. names: C its neighbour labels then its places (049's rules unchanged; the only roundels they avoid are the
     served ones); B its offered names (`offeredNames` / `mapNames`, `avoid` = the served roundels
     only), then its landmarks (`visiblePlaces`, marks = target + names + served roundels);
  4. every other line's roundel, payload order, `taken` = served roundels + every label of step 3.
  So an offered name or landmark always beats a roundel of a line that doesn't serve the station; a served roundel
  beats a name.
- **B (052):** its roundels are computed once at the start framing by this function on the network map (no
  projection: drop `startRoundels`, `MAP_ROUNDEL_SNAP`, the 4 pt snap). They still go for good on the first move
  (052 "Roundels"); the names are then recomputed without them, as today. `mapRoundels(map)` (C's roundels without
  labels) has no user left on B.
- **A (051 place card), revealed only:** the same function on the revealed view, once the reveal framing has
  settled: served = the answer's lines. The one exception to the priority above: *A's labels are unchanged* and
  placed first (answer, pick, landmarks; the answer's lines are already in the header row), then the served
  roundels, then the others, all with `taken` = those labels. The front never shows roundels. At 1×
  no line crosses the clear area's edge, so the overview reveal has none; a zoomed reveal labels the lines that run
  out of it (critic item 3, N13). Gone on the first move, as B's. Identifier `study.place.roundel`, opaque, above
  the fades, like B's `study.map.roundel`.

**N12. Expected roundels (both clients, unit tests; placement order).** C: `layoutMap` / `Layout` on the 049
fixtures with the 049 test measure (web `textBox`, iOS `Measure.system(.large)`, equal boxes by 049 AC 24). B: the
052 start framing on the shared Paris network fixture (web `tests/fixtures/place/paris-network-map.json`, iOS its
copy), frames 340 and 300. "Today" = the shipped feat branches (4aecd20 / dcb1d5f).
| Fixture | Today (C) | N11 (C) | Labels (C), N11 |
|---|---|---|---|
| chatelet | 1, 4, 7, 11, 14, 10 | 1, 4, 7, 11, 14, 10 | unchanged |
| chateletLines | 1, 4, 7, 11, 14 | 1, 4, 7, 11, 14 | unchanged |
| laDefense | 1 | 1 | unchanged |
| grandsBoulevards | 8, 9, 1, 4, 5, 11, 12, 14 | 8, 9, 1, 4, 5, **7**, 11, 12, 14 | unchanged (Bonne Nouvelle, Opéra, LOUVRE) |
| republique | 3, 5, 8, 9, 11, 2, 4, 7 | 3, 5, 8, 9, 11, 2, 4, 7 (2 moves to (255, 59)) | unchanged |
| sentier | 3, 1, 5, 7, 8, 9, 11, 14 | 3, 1, **4**, 5, 7, 8, 9, 11, 14 | Arts et Métiers, LOUVRE (was Bourse, LOUVRE) |
Sentier's 3 was at (197, 179), touching the target ring (the web73 defect); with the 33 pt clearance it slides to
(98, 148), where Bourse's label used to be: a served roundel beats a name, by the rule. Accepted.
| 052 start framing (B) | Today | N11, 340 | N11, 300 |
|---|---|---|---|
| Châtelet | 1, 4, 7, 11, 10 (both sizes) | 1, 4, 7, 11, **14**, 3, 10 | 1, 4, 7, 11, **14**, 9, 10 (4 by the dot-padding-0 fallback, at (203, 35)) |
| Grands Boulevards | 8, 9, 1, 4, 5, 11, 12, 14 (no 7; Opéra lost to a roundel on iOS) | 8, 9, 1, 4, 5, **7**, 11, 12, 14; names: Opéra; landmark: Louvre | same |
| La Défense | 1 | 1 | 1 |
| République | 3, 5, 8, 9, 11, 2, 4, 7 | 3, 5, 8, 9, 11, 2, 4, 7 | 3, 5, 8, 9, 11, 2, 4, 7 |
| Sentier | 3, 1, 5, 7, 8, 9, 11, 14 (3 against the ring) | 3, 1, 4, 5, 7, 8, 9, 11, 14 | 3, 1, 4, 5, 7, 8, 9, 14 |
Space permitting means: lines that cross `inner` and still get none here are Grands Boulevards 3, Châtelet-300 3,
Sentier 12 (and 11 at 300). Tests: the six C lists and the B lists for Châtelet at 340 and 300 exactly; for every
fixture and both sizes, every served line present and first, no roundel box within 33 pt of the target's centre,
none overlapping a label. If a client differs from a list only through a label width, report it with both boxes;
don't tune constants to match.

**N13. The olive fragment on web 1280 La Défense / Pont de Neuilly (critic item 3) is real: line 3's west end**
(Pont de Levallois–Bécon, Anatole France, Louise Michel), 0.18 units north-east of the framing's centre, in view
because the slot is now the whole 640 px (N8), cut by the top fade. Not a clip or fade artefact: nothing is removed.
What made it read as an orphan is that A never labels a line; N11's revealed-A roundels give it its 3 where it
leaves the clear area (and 1 its own). QA: that render shows a `study.place.roundel` "3" on the olive stroke.

**N14. Longer, even feather on B and C (should-fix).** Measured on the iOS 052/049 renders: the linear 40 pt fade
reaches 50 % at ~60–80 px @3x from the top and left edges (theory: 60 px), which reads as a short edge next to 056's
80 pt fades. New `mapFeatherFade` = 48 pt (web `48 · side / 340`) for the **visible** fade only, three stops on both
nested masks, every edge alike: opacity 0 at the edge, 0.25 at 24 pt, 1 at 48 pt (iOS `squareFade` gradient stops
`[0: clear, f/2: 25 %, f: opaque, 1−f: opaque, 1−f/2: 25 %, 1: clear]` with `f = mapFeatherFade / side`; web the
same stops in both `<mask>` gradients). 50 % now falls at 32 pt (96 px @3x), 90 % at 45 pt (134 px). `mapFeather`
(40) stays the roundel inset (N11): a 48 pt inset loses roundels (Châtelet 10, Sentier 9 and 14, République's
POMPIDOU CENTRE in the prototype). A roundel at 40 pt now sits on a ~75 % stroke; it is opaque itself, so it reads
the same. N7's "fully opaque stroke" no longer holds and is dropped. AC 6: the fade measured on a straight stroke
reaches 50 % between 30 and 34 pt from each of the four edges (± 2 pt between edges).

**N15. Web `md`+ place overview fills its slot (critic item 2; replaces N9's last sentence).** Cause: N4/N8's fit,
`s = min(clearW, clearH) / 2`, on a 640 × 273 slot gives `s` = 87.36, so the base (±1.6 units, its own fade from
1.2, N8) is a 280 px island in a 640 px band; zoomed states fill because the base then overflows the frame. The
base can't grow sideways: the bundled basemap itself ends at ±1.7 units (lon 2.06–2.65, lat 48.64–49.03), and
filling 640 px at `s` = 87 would need ±3.7 (±47 km). So the start view zooms instead:
- **Start zoom** (A's front and every fresh place card): `z0 = max(1, max(W, H) / (3.2 · s))`, centred on the
  fitted centre (0, 0), with `W × H` the frame: the base's ±1.6 square reaches the frame's longer side, its own
  fade (1.2 → 1.6) overlapping the side fades. 1280 × 800 web: `z0` = 640 / 279.55 = **2.289** (the base fills the
  width; the visible half-height is 0.68 units, the clear one 0.44). iPhone 17 Pro 402 × 463: 463 / 484.8 < 1 →
  `z0` = 1 (unchanged). Web 390 × 540: 540 / 470.4 = 1.148 (every station still in the clear area:
  x ±0.73·168.8 = 123 < 147, y ±0.95·168.8 = 161 < 190).
- 1× stays the fitted island and stays reachable (pinch, wheel, `-`): the minimum zoom, the pan clamp (051's formula
  on the fitted view), `Zoom n%` (relative to 1×, so the 1280 front reads "Zoom 229%") and the reveal framing are
  unchanged; "right" keeps the current zoom, so it stays at `z0`.
- Trade-off, accepted for the landscape slot: at 1280 × 800 stations beyond ±0.44 units vertically (the outer
  northern and southern stretches) start in the top/bottom fades or past the frame; they are a scroll away. Decision
  2's "every station in the clear area at 1×" holds at 1×, no longer at the start on `md`+.
- *Later (061 N13, 2027-01-01):* the place start zoom is max(061's central-box fit, this width fill), centred on the
  stations' central box. The width fill stays a floor, so AC 17's "base reaches both side fades" still holds for
  place cards; its zoom figures become 061 AC16's (phones 193–194 %, 1280 × 800 ≈ 229 %, 1280 × 900 195 %).
- AC 2 gains: 640 × 273 starts at `z0` 2.289 ± 0.001 and the base covers the frame's full width (a base road or
  water pixel within 70 px of both side edges at mid-height); 402 × 463 starts at 1.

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


**Manager decisions, 2026-12-23 (round 3).** (a) AC 15: no badge for a line that only clips a corner of the clear area; N11's crossing rule stands (counting corner clips adds a 5 to Châtelet's C list and breaks N12). (b) 052's Châtelet start framing at 300²: N11 lets a served badge beat a name, so 4 of its 7 names is accepted there (the "≥ 5 of 7" fixture bar holds at 340 and above). (c) N15's start zoom changes every "Zoom 100%" start expectation on web (105–115 % at 390, 229 % at 1280); QA updates those tests.(d) The 049 static Grands Boulevards map: iOS shows only "Bonne Nouvelle" (no "Opéra"), a label-width difference only (iOS "Opéra" is 38 pt at `.system(.large)`, web 28 pt; with web's measure iOS places it at web's box, pinned by `grandsBoulevardsGetsTheWebsLabelsWithTheWebsMeasure`). Accepted, like Sentier's labels.
(e) AC 17's zoom figures are N15's formula on the slot as built, not literals: at 1280 × 800 the slot is 640 × ≈274 → "Zoom 228%"; at 1280 × 900 (N9's `md:h-study`) ≈ 199 %. Tests compute z0 from the measured slot (or assert those values ±1 %). N13's "QA sees a 3" is superseded by (a).
(f) Shipped after round 3 of the blind A/B (proposed won ~95 % of differing pairs, both platforms QA PASS); the critic's remaining must-fix items move to backlog 168 (057b).
