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
     overlay). The place card's height is unchanged (051: the height left down to the result line).
   - **Square map (B; C already):** 049's fade: 20 pt (`mapFade`) on all four sides of the 340 square, two nested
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
   - Reveal framing: 051's 44 pt margins, measured from the clear area's edges. Revealed names (051's side order)
     and landmarks (`placeLabelInset`) must be inside the clear area.
   - iOS `PlaceMap.Viewport` and web `Viewport` (`lib/placeMap.ts`) gain `insets` (default zero). B passes zero:
     its 052 start framing and label rules are unchanged.
3. **Paris base in the metro language (A, B, C, D).** One helper per client shapes 051's/049's base for a scale,
   used by all four renderers: iOS `GeoShape.cityBase(_:unitsPerPt:)`, web `shapeCityBase(base, unitsPerPt)` in
   `lib/geoShape.ts`, returning `{water, parks}` paths. 056's pipeline and constants, no new ones:
   - **Water** (the Seine, canals, lakes, ponds) is drawn **exactly as 056's lakes**: `shapeLake` (Douglas–Peucker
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
| `mapCoast` | water shore, 1.5 pt | `#6E93AC` | `#86ABC6` | `#6A9C97` |
| `mapPark` | park fill | `#E3EBD9` | `#202A20` | `#132A1C` |
| `mapRoadColor` | roads | `#ECECE6` | `#2A2A2A` | `#1A2A21` |
| `mapCardFadeY` / `mapCardFadeX(w)` | A's fades | 80 | clamp(48, 0.1·w, 112) | same |
| `mapFade` | B's (and C's) fades | 20 | 20 | 20 |

Web: `--color-map-sea`, `--color-map-coast`, `--color-map-park`, `--color-map-road`; `--map-water` /
`--color-map-water` removed. Contrast (056): `mapSea` 1.43 / 1.44 / 1.44:1 on `background`, 1.24 / 1.27 / 1.29 on
`placeTint`; `mapCoast` 3.1 / 7.2 / 5.8 on `background`.

## User stories
- As the user, the station place card's map melts into the page like my location cards, instead of sitting in a box.
- As the user, every map I study (place, map, lines, Paris location cards) speaks one visual language.

## Acceptance criteria
| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | Hidden place card (Châtelet): `study.place` spans the screen's width (iOS 0…screen width ± 1 pt; web the stage width + 48 px, or the cap of AC 3) with no border, hairline or rounded corner; each of its four edges fades to the paper (the pixels on the slot's outermost row and column equal the paper) | UI (both, screenshot) |
| 2 | Fitted view (1×), Paris fixture, frames 390×500 and 1280×700 (web top fade 128): every station dot centre lies in the clear area | unit (both) |
| 3 | At 1× and at any zoom/pan the visible slot shows no point beyond ±1.6 units (Design notes N1). 1600×700 frame (fades 80/80, `fadeX` 112): `s` = 270, slot width capped to 864, height uncapped, all fades nominal. 390×500 (fades 80/80/48): `s` = 147, width uncapped, height capped to 470.4 (fades stay 80). 390×440: uncapped both ways. 640×420 with the 128 top fade: `s` = 106, slot 339.2 × 339.2, all four fades 63.6 (= 0.6·s) | unit (both) |
| 4 | Revealed wrong pick (Châtelet answer, a far pick): the framing keeps answer and pick ≥ 44 pt inside the clear area; both names lie inside the clear area | unit (both) |
| 5 | On the hidden place card a drag starting in the screen's left 20 pt is the back swipe (038), not a pan | UI (iOS) |
| 6 | Hidden zoomable map card (052, Châtelet): the 340 square has no border, hairline or radius; the map drawing fades over its outer 20 pt; `study.map.target`, the offered names and edge roundels are fully opaque; 052 AC 5 (start framing) still passes | UI (both, screenshot) + existing unit |
| 7 | On A, B, C and D the water is `mapSea` with a 1.5 pt `mapCoast` shore, parks are `mapPark` with no outline; no `mapWater` token or `--map-water` variable remains | UI (screenshot, all three themes) + grep in review |
| 8 | `cityBase` / `shapeCityBase` on the shared Paris base fixture at buckets 1, 4 and 16: water rings under 12 pt across and park rings under 12 pt across are dropped, the rest are smoothed (no turn sharper than 90° between consecutive points), and iOS and web return the same ring and point counts | unit (both, shared fixture) |
| 9 | Shapes are rebuilt only when the zoom bucket changes: zooming within one half octave reuses them; crossing into the next rebuilds them once | unit (both) |
| 10 | Tracks, casings, dots, roads and landmarks are unchanged: line strokes use the payload's colours; the existing 049 / 051 / 052 layout unit tests pass untouched | unit (both, existing) |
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

**N1. Slot cap, precisely (A only).** Decision 2's cap applies per side, in this order:
1. From the frame and its nominal fades (top 80, or 128 on web `md`+; bottom 80; sides `fadeX(frame width)`),
   compute the clear area, `s = min(clearW, clearH) / 2` and the fitted centre `c` (the clear area's centre). These
   two never change afterwards.
2. Each of the four visible-slot edges is the nearer of the frame's edge and the base's edge, `c ± 1.6·s` on that
   axis. Past it: paper (nothing drawn, no hit testing needed: no station lies there).
3. A capped side's fade starts at the capped edge and is `min(nominal, 0.6·s)`; an uncapped side keeps its nominal
   fade. So the base's straight clip at ±1.6 always lies at opacity 0, and the clear area (visible slot minus its
   actual fades) still holds −1…1: AC 2 holds without recomputing `s`.
4. Pan clamp: at any zoom the visible slot shows nothing outside what it shows at 1× (051's rule, measured on the
   visible slot, not the frame).
5. Reveal framing (44 pt) and label bounds use that clear area.
Implementation: iOS `.mapCardFrame()` gains optional per-side fade lengths (default = 056's, so D is untouched) and
the place card frames `PlaceMap` at the visible slot; web sets the visible slot's size/offset and its fades through
CSS variables on the `map-fade-*` utilities (`--map-fade-top`, `--map-fade-bottom`, `--map-fade-x`, defaults as
today). Both clients compute N1 in the viewport helper (`PlaceMap.Viewport` / `lib/placeMap.ts`), one function,
unit-tested by AC 3.

**N2. No shore along the base's clip.** Water rings clipped at ±1.6 (051 decision 5) have a straight edge there; its
shore must never be stroked. Stroke the shore clipped to the ±1.6 box inset by `GEO_SHORE` (1.5 pt, in units at the
bucket); the fill is not clipped. Applies to A, B, D (C's square already ends at its own clip, but use the same
helper). AC 7's screenshots: no straight blue line at any slot edge.

**N3. Square fade on B, layering.** Use C's mechanism, not an outer modifier (a modifier would fade the labels too):
iOS the `StationMap.fade` pattern (two nested gradient masks on the drawing layers inside `PlaceMap`, only when it
runs as a map card), web two nested SVG `<mask>`s as in `StationMap.svelte` (CSS `mask-image` on SVG children is
not reliable in Chromium). Masked on B: parks, water + shores, roads, casings, tracks, dots. Unmasked: target ring,
offered names, edge roundels, landmark labels. C stays as it is today (its dots unmasked; they sit inside its
±1.14 clip). B and C both: no clip shape, no stroke, no radius.

**Inhale scope (confirmed).** A never pends: a dot tap answers and reveals at once (`placeStationTapped` →
reveal, medium impact, as on main). Inhale and its Reduce Motion `placeTint` fallback exist only on a free pin
(D on Paris; France/world unchanged). Nothing in this spec adds or removes a pending state.

**Not changed here:** label placement rules other than their bounds (051's side order, `placeLabelInset`), line
colours, dot sizes, the place card's height (still "the height left", not 054's 470), the gesture model.

## Out of scope
- 054's other rows (median start view, fixed 470 pt map height on the place card, roundels under the map).
- A deeper fade or full width for the square map cards (B, C); a pan-and-zoom lines card (backlog 144).
- Smoothing roads or tracks; dropping parks; new tokens; any change to France/world maps or line strips.
- Sharing the web gesture helper between `PlaceMap.svelte` and `GeoMap.svelte` (backlog 157).
- Marketing stills and App Store screenshots (they follow on the next refresh).
