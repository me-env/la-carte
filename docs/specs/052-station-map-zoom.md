# 052 — Station map zoom: zoom out and move around on the 049 map card

Status: ready
Owners: design-lead (design check, first) ∥ api-engineer (052a) → ios-engineer (052b) ∥ web-engineer (052c), against
the contract below → code-reviewer → design-critic (blind A/B, see "Design check") → qa-validator (052d).
Touches: `api/src/la_carte_api/{models.py,transit.py,deck.py}`, `api/tests/` (+ refreshed
`api/tests/fixtures/station-map/`), `ios/LaCarteKit/Sources/{APIClient,DesignSystem,StudyFeature}`,
`web/src/{lib,state,components}`, `docs/architecture.md` (done in this change), `docs/design-system.md` (design-lead,
with 052b).
Depends on: 049 (station map card), 050 (study gestures), 051 (`NetworkMap`, `GET /networks/{id}/map`, the place map
viewport and renderer), all merged.
Design reference: the 051 place map (`study-place-zoomed`, `docs/design/renders/049/final-map-chatelet-front-light.png`
for the 049 card it replaces at rest). Nothing new is designed: the 051 map's look, with 049's target ring,
neighbour names and, at the start framing only, its edge roundels (see "Design notes").

## Goal
On a `["map"]` card (049, "where is it", `map.ask` `station`) the user can pinch out to see where the area sits in the
whole network, pan around, and pinch back in, before revealing, exactly as on a 051 `place` card.

## User decisions (owner, recorded here)
- 2026-12-15 (in-app feedback, on a `["map"]` card): "please make it possible to zoom out and move around in the map".

## Decisions
1. **Reuse 051's map, not 049's.** Today the 049 card is drawn by `StationMap` (iOS `StationMap.swift` +
   `StationMapLayout.swift`, web `StationMap.svelte` + `lib/transitMap.ts`): a fixed 340 square of a per-card window
   whose data stops at ±1.14 window units (≈ r + 14 %). It shares no code with 051's map, and its data cannot be
   zoomed out: there is nothing beyond the window. 051's `NetworkMap` (the whole network, every station, track, base
   layer, landmark) is already shipped and cached by `version`, and 051's viewport (iOS `PlaceMap.Viewport` in
   `PlaceMapViewport.swift`, web `lib/placeMap.ts`) and renderer (iOS `PlaceMap.swift`, web `PlaceMap.svelte`)
   already pan, pinch, wheel-zoom and clamp. So a station map card whose payload has `map.zoom` (decision 2) is
   drawn by `PlaceMap` over the network's `NetworkMap`, started on the card's 049 window. No new viewport, renderer or
   gesture code; `PlaceMap` gains three small inputs (decision 5).
2. **API: one additive field, `TransitMap.zoom`.** The card must say which network map to fetch and how wide its
   window is (049's `r` is not in the payload; positions are window-normalised). `transit.place` is **not** reused:
   both clients read `transit.place != nil` as "this is a place card" (iOS `StudyCardView.cardContent`, `RatingPan`,
   `StudyFeature` `placeStationTapped` guard; web `TransitCard`, `study.svelte.ts`). See "API changes".
3. **Only `ask: station`.** The `["lines"]` card on the map (049 decision 16) keeps `StationMap` unchanged: it draws
   only the station's own lines after the reveal, which `PlaceMap` doesn't do (backlog 144). Strip cards (unmapped
   networks) are unchanged.
4. **Start framing = the 049 window.** Centre = the asked station's network position; zoom such that the window's
   half-width `zoom.half_width` (network units) spans half the frame's shorter side minus 20 pt (049's fade band, so
   the same area shows as today): `z0 = (s − 20) / (half_width · s)`, `s = min(width, height) / 2`, then **051's
   clamp** (zoom 1…`placeMaxZoom` 16; centre within `half·(1 − 1/z)` of the fitted centre). Measured: Châtelet
   (r 1.2 km, 12.61 km/unit) → z0 ≈ 9.3 on the 340 square; La Défense (r 2.5 km) → z0 ≈ 4.5, and the clamp moves
   its centre inward, so a terminus at the network's edge starts slightly off-centre (no empty paper beyond the
   network; accepted). Every window has `r` in 1.2…2.5 km, so z0 stays inside 1…16. One pure function on each
   client: iOS `PlaceMap.Viewport.window(center:halfWidth:size:)`, web `windowViewport(center, halfWidth, frame)`,
   shared fixture rows (AC 11).
5. **Zoom limits: 051's.** Minimum 1× = the whole network fitted in the frame (Paris ≈ 25 km across the 340 square);
   maximum `placeMaxZoom` 16 (iOS rubber-bands to 0.85× / 18× as 051). So the user can zoom out from z0 down to the
   whole network, and in past z0 up to 16×. `PlaceMap` gains, on both clients:
   - `target: String?`: the asked station, drawn with 049's target (26 pt, 4 pt `ink` ring, paper fill), constant in
     points, **no name** while hidden.
   - `names: [String]`: station names drawn beside their dots, constant in points, re-placed at every view: the 049
     offered names (`transit.map.stations[1...]` with a `name`, payload order = nearest first). Each takes the first
     side of 051's revealed-name rule (right, left, above, below, the four diagonals; inside the frame, clear of the
     marks and of names placed before, clear of the tracks and landmarks; else the least track under it), and a name
     with no side inside the frame and clear of the marks and earlier names is **not drawn** (049: dropped, never
     squeezed). Landmarks that overlap a name drop (051 step 3). Only track segments inside the frame are tested, so
     re-placing while pinching stays cheap.
   - `frozen: Bool` and a whole-map tap callback (decision 6); the map element's identifier (`study.map` here,
     `study.place` on place cards).
   The rest is 051 as is: strokes and dots on 051's size curve (≈ 4.4 pt lines, 10 pt dots at z0 ≈ 9), neutral dots,
   landmarks from 3× minus `zoom.hidden_places`, the rounded frame with the hairline instead of 049's fade. One 049
   cue is kept on top: the edge roundels, at the start framing only, faded out on the first pan or zoom (a
   `roundels` input). "Design notes" (design-lead) set the values and tune the names rule above; they win where
   they differ.
6. **Gestures** (050 table, 046, 019, 038, following 051 decision 8; the only change is on the hidden card's map):

   | Where | Single tap | Double tap | Long press | One-finger drag / pinch |
   |---|---|---|---|---|
   | Hidden map card, on the map | **reveals** (049 AC 20, unchanged; anywhere on the map, near a dot or not) | reveals only: the 2nd tap lands on the now-frozen map, inside 050's 0.5 s guard | Study menu, app section (046); a press that moves 10 pt first is a pan | **pan / zoom the map** (new) |
   | Hidden map card, off the map | reveals (unchanged) | reveals only (050) | Study menu, app section | nothing (no rating drag while hidden) |
   | Revealed map card (map frozen) | nothing | quick report (050) | full Study menu (046) | **rating drag (019)** |
   | Screen edges | edge swipes (038) win: the map keeps 049's square and the card's side margins, so it never starts on them | | | |

   **One-finger drag: pans while hidden, rates once revealed.** While hidden there is no conflict: the rating drag
   (`RatingPan`) is off until `canRate` (revealed), so a drag on the hidden map can only mean "move the map", as on
   every map app. Once revealed the map freezes and the card's whole surface is the rating drag again, as on every
   card and on the revealed place card (051 decision 8): one drag, one meaning per face, no direction or two-finger
   rule to learn, nothing in `RatingPan` changes. What the reveal adds is the name under the map, so nothing on the map
   needs exploring after it (exploring the revealed map: backlog 145). A pan or pinch never reveals: only a tap does
   (iOS: the scroll view's tap recogniser; web: 051's "moves < 5 px = tap" press rule, and the card's own click must
   not fire after a pan or pinch on the map). iOS on a short screen: the card's `ScrollView` still scrolls from
   outside the map; a drag on the map pans the map.
7. **Front and back.** Hidden: interactive. Reveal (tap, `study.reveal`, Space/Enter): the map **stays where the user
   left it** and freezes (049: the map doesn't move on reveal; no 051 re-framing), the target keeps no name on the
   map, the "?" under it becomes the name (049, unchanged). **Next card: reset** to its own start framing (the viewport
   is view state, keyed by card id). Past card (038): the revealed card at its start framing, frozen.
8. **Fallback: 049's `StationMap` until the network map is there.** The card renders at once with today's
   `StationMap` (static) while `NetworkMap` for `zoom.version` loads, after a failed load, and for a payload without
   `zoom` (older API); it swaps to `PlaceMap` without animation when the map arrives. 051's fetch effect already
   prefetches the current and the next card's map by `version`, and it now also reads `transit.map.zoom.version`, so
   in practice only the first map card of a session can swap; one Paris map serves place and map cards alike (one
   request per version). No spinner, no retry button on this card.
9. **Accessibility label unchanged** (049's `StationMap.accessibilityLabel` text on `study.map`), plus 051's value
   "Zoom <n>%" (100 % = whole network; Châtelet starts ≈ 930 %).

## User stories
- As the user learning Paris, a map card shows the area around a ringed dot with "Les Halles", "Cité"… named; I
  can't place it, so I pinch out until I see the Seine bend and the whole network, pinch back in, drag a bit east,
  and say "Châtelet"; I tap and the "?" becomes Châtelet; the map stays where I left it; I drag right to rate.
- The next map card starts on its own area again.

## Acceptance criteria
Mock deck = `LA_CARTE_API=mock-station-map` (iOS, gains `zoom` on its map cards and serves the 051 network map for
them); web = `scripts/web-e2e.sh` (Paris seeded as 049).

| # | Criterion (observable) | Validated by |
|---|---|---|
| | **API (052a)** | |
| 1 | A `["map"]` card on the user's Paris network has `transit.map.zoom` = `{network_id: <the deck's network id>, version: <GET /networks/{id}/map version>, half_width, hidden_places}`; `half_width` × `km_per_unit` is within 1 % of 049's window `r` (Châtelet 1.2 km, La Défense 2.5 km) | unit (pytest) |
| 2 | `hidden_places` follows 051 decision 10 (Louvre–Rivoli's contains "Louvre", Châtelet's doesn't) | unit |
| 3 | A `["lines"]` card's `transit.map.zoom` is null; place, strip and text cards unchanged (their payloads equal before/after, except `zoom: null` inside a lines card's `map`); `GET /networks/{id}/map` returns 200 for a Paris deck with map cards and no place card | unit |
| 4 | The refreshed `api/tests/fixtures/station-map/` Châtelet and La Défense map payloads carry `zoom` (real responses) | unit (fixture test) |
| | **iOS (052b) and web (052c)** | |
| 5 | Hidden map card with its network map loaded: `study.map` is the 051 map in 049's square (iOS 340 pt; web `map-fit`), framed per decision 4: `study.map.target` centred in `study.map` within 2 pt for Châtelet; La Défense's target inside the frame; the 049 offered names drawn beside their dots (web `study.map.label`), no station name for the target; 049's roundels at the frame's edge (web `study.map.roundel`); "?" under the map; `study.map` value "Zoom <z0·100>%" | UI (both) + unit (start framing) |
| 6 | Pinch out (iOS; web: wheel, trackpad pinch, `-` key) lowers the value down to "Zoom 100%" and no lower; at 100 % the whole network is in the frame; pinch in (web `+`/`=`) raises it up to 1600 % | UI (both) + unit (clamp) |
| 7 | A one-finger drag on the hidden map moves `study.map.target` with the finger (clamped as 051), reveals nothing and sends nothing; a pinch never reveals. After the first pan or zoom the roundels are gone (web: no `study.map.roundel`) and stay gone on that card, even back at the start framing; below 3× no names are drawn | UI (both) |
| 8 | A tap on the hidden map (on a dot or not) reveals: the "?" becomes the name, the rating row appears, the map does not move (`study.map.target` and the value unchanged) | UI (both) |
| 9 | Revealed: pinch / wheel / drag on the map leave the value and target unchanged; a drag starting on the map and released on Got it rates (019, mock records the review); a double tap opens the quick report (050); a long press the full menu (046) | UI (both; web: wheel, double-click, right-click) |
| 10 | The next map card starts at its own start framing (after zooming out on the previous one); the past card (038, left-edge swipe) shows the revealed card at its start framing | UI (iOS) + UI (web, next card) |
| 11 | `window` start framing, names placement (no two names or name and mark overlap, inside the frame, each beside its own dot) give identical results on iOS and web on the shared fixture (051's Paris network map + 052a's Châtelet and La Défense map cards; frames 340², 300²) | unit (both) |
| 12 | While the network map is not loaded, or failed, and for a payload without `zoom`, the card shows 049's `StationMap` (static) and reveals as before; once loaded it shows the zoomable map. Two consecutive map cards and a place card of the same network make one `networkMap` request | unit (both) |
| 13 | `DecodingTests` / `decoding.test.ts` decode the refreshed map card with `zoom`; the 049 payload without it still decodes (`zoom` nil / null) | unit (both) |
| 14 | Regressions: the lines map card (049 #21–22), place cards (051 #11–20), strip cards render and behave as before; the left-edge swipe (038) works from a map card | UI (both, regression) |
| 15 | Light, dark, forest: line colours unaltered; target, names, dots, frame in tokens | UI (screenshot) |

## Screens & states
iOS light + dark under `qa/screenshots/<run>/`, web 390 + 1280 light under `…/web/`.
- `study-map-front`: Châtelet at its start framing (replaces 049's capture; the look changes).
- `study-map-zoomedout`: Châtelet pinched out to 100 %.
- `study-map-panned`: zoomed out ≈ 3× and panned off the station.
- `study-map-revealed`: revealed after zooming out (map left where it was, name under it).
- `study-map-terminus`: La Défense at its start framing.
- `study-map-forest`: Châtelet front in forest (iOS only).

## API changes (052a)
`TransitMap` gains `zoom: TransitMapZoom | None` (`ask` station on a mapped network: set; `ask` lines: null).
```json
"map": {"ask": "station", "stations": ["…"], "edges": ["…"], "lines": ["…"], "base": {"…": "…"},
  "credit": "© OpenStreetMap · IDFM", "attribution": "…",
  "zoom": {"network_id": "8f0c…", "version": "3f9a1c2e7b10", "half_width": 0.0952, "hidden_places": []}}
```
- `TransitMapZoom {network_id: UUID, version: str, half_width: float, hidden_places: [str]}`: `network_id` the
  deck's network (as `TransitPlace`), `version` = `network_map(bundle).version`, `half_width` = the window's `r` (km)
  / `km_per_unit`, 4 decimals; `hidden_places` = 051's `_words` filter over the network map's places.
- `transit.py`: `card_view` passes `network_id` to the `["map"]` branch; a helper shared with `_place_view` for
  version + hidden places; `map_view` returns or exposes `r`. `deck.py` already passes `network_id`. No endpoint,
  table, column, text version or MCP change (agents never see the viewport). Window payload unchanged (fallback,
  accessibility label, old clients).

## TCA shape (iOS, 052b)
No new module, state or action.
- **APIClient**: `TransitMap.zoom: TransitMapZoom?` (`networkId`, `version`, `halfWidth`, `hiddenPlaces`); mock
  `mock-station-map` map cards get `zoom` pointing at the 051 network map fixture; `InMemoryAPIClient.networkMap`
  accepts a network id referenced by a map card's `zoom` too.
- **DesignSystem**: `PlaceMap` gains `target`, `names`, `roundels` (049's layout of the payload, shown at rest only;
  "Design notes"), `frozen`, an `onMapTap` (any tap), the identifier, and a
  start `window: (center, halfWidth)?` applied on the first size (decision 4); `Viewport.window(...)` and the names
  placement (pure, beside the existing label rule in `PlaceMapViewport.swift`); `study.map.target` element framed on
  the target. Gallery: Châtelet start, zoomed out.
- **StudyFeature**: the fetch effect (`StudyFeature.swift`, `state.cards.prefix(2)`) collects `transit.map.zoom`
  versions as well as `transit.place` ones (same `networkMaps`, same cancellation). `cardTapped` unchanged (reveals a
  map card). `StudyCardView.station(_:)` `case .map` with `ask == .station`, `map.zoom` and a loaded map: `PlaceMap(map:
  networkMap, target: station, names: offered, hiddenPlaces:, window:, frozen: isRevealed, onMapTap: { cardTapped })`
  in 049's 340 square with `.placeMapFrame()`, `.id(card.id)`; otherwise `StationMap` as today. `RatingPan`
  unchanged (off while hidden; the frozen map passes touches through).
- **Dependencies**: `apiClient` (existing). **Delegate actions**: none.

## Web (052c)
`types.ts` (`TransitMapZoom`, `TransitMap.zoom?`), `api.ts` (types), `decoding.test.ts`; `lib/placeMap.ts`
(`windowViewport`, names placement, vitest AC 11); `PlaceMap.svelte` props `target`, `names`, `roundels`, `frozen`, `onmaptap`,
`testid`; `TransitCard.svelte` `map` branch (`ask` station, `zoom`, map loaded → `PlaceMap` inside the existing
`map-fit` box, keyed by card id; else `StationMap`); `state/study.svelte.ts` fetch by `transit.map.zoom.version` too;
`lib/keys.ts` `+`/`=`/`-` also on a hidden map card with a loaded map (shortcuts sheet text: "Zoom the map"). The
card's click must not reveal after a pan/pinch that started on the map. Same test ids as iOS.

## Accessibility identifiers
iOS `accessibilityIdentifier` = web `data-testid`.
- `study.map`: the map (now the zoomable element), label as 049, value "Zoom <n>%" (new value).
- `study.map.target` (new): an element framed on the target ring.
- `study.map.label` (web only, as 049): each drawn name.
- `study.map.roundel` (web only, as 049): each roundel drawn at rest.
- Reused: `study.map.answer`, `study.card`, `study.front`, `study.back`, `study.reveal`, `study.rate.*`,
  `study.pastCard`, `study.report.*`, `study.menu.*`. Web: 051's `study.place.dot` on each dot stays as is.
UI tests pinch with `pinch(withScale:velocity:)` / Playwright wheel and read the value; no VoiceOver or text-size
tests (owner rule).

## Design check (design-lead, before or alongside 052b/c)
The card's resting look changes from 049's (fade, line-coloured dot rings, interchange size, edge roundels, 049
label slots) to 051's (frame + hairline, neutral dots on the size curve, no roundels) with 049's target and names.
Design-lead confirms decision 5's look or tunes it within existing tokens (e.g. the target and name sizes at z0),
and writes the result into `docs/design-system.md` ("Station map": zoomable form). Then design-critic rates the
current 049 front vs the 052 front **blind** (Châtelet, Grands Boulevards, La Défense; real renders, full screens).
If the critic prefers 049 at rest by a clear margin, the manager asks the owner before 052 ships.
Done: see "Design notes" below.

## Design notes (design-lead, decided 2026-12-15)
This is 049's card at rest, rebuilt on 051's map so it can move. The map is 051's: paper, base layers, casing, size
curve, neutral dots, landmarks and frame. On top of it go three 049 cues that carry the question: the target, the
neighbour names, and the roundels while the map is still where it started.

What goes, and why:
- **The fade.** It hid what the user can pan to. 051's hard rounded frame with its hairline reads as "move me". At
  the start framing the window's edge sits 20 pt inside the frame (decision 4), so the band that used to fade now
  shows 20 pt more map.
- **Line-coloured dot rings and the 14 pt interchange dot.** At z0 (≈ 9×) every line is a 4.4 pt stroke in its
  colour through the dot, so the ring only repeated it. Zoomed out, coloured rings on 3–6 pt dots turn into
  confetti. An interchange still reads as lines meeting at a dot. One dot style at every zoom, as on place cards.
- **Roundels once the map moves.** They mark where a line leaves *this window*. Once the map is panned or zoomed
  there is no window, and roundels pinned to the frame would slide along it with every move (no Apple map does
  that). Zoomed out, the lines' shapes identify them.

What stays, and why:
- The **target** is the question. It is 049's focal point, and at 1× it is the "you are here" on the whole network.
- The **names** are the clue.
- The **roundels** are the only place where the card names the lines by number. Paris learners use numbers more
  than colours (3 vs 9, 4 vs 8, 1 vs 10). Kept at rest only, they make the start view read as 049's.

| Part | Decision | iOS token (`Theme.Station`) | Web |
|---|---|---|---|
| Frame | 051's frame: the 340 pt square (049's `maxWidth`; web `map-fit`, unchanged) with `.placeMapFrame()` (`Radius.photo` 20 continuous, 1 pt `hairline`, hard clip). Paper = the card's paper. No `placeTint`: nothing is selected on this card | `placeFrameRadius` | `rounded-sheet border border-hairline overflow-hidden` |
| Base, strokes, casings, dots, landmarks | 051 as is, on `placeSize`. Châtelet z0 ≈ 9.3: stroke 4.4, casing 1.4, dot 10.2 with a 2.2 ring. La Défense z0 ≈ 4.5: 3.6 / 1.27 / 7.6 / 1.6. Every dot is neutral: 051's `placeDot` / `placeDotRing`, `background` fill, `secondaryInk` ring. Landmarks from `placeMinPlaceZoom` (3×), minus `zoom.hidden_places`, dropped on collision; 049's limit of 3 does not apply | existing `place*` | existing `PLACE_*` |
| Target | 049's target, unchanged and the same at every zoom: 26 pt, `background` fill, 4 pt `ink` ring, centred on the asked station's network point. Drawn above dots and landmarks, below names and roundels (which never overlap it, see below). No name on either face, no "?" inside | `mapTarget`, `mapTargetRing` | same px |
| Names: which, when | The offered names (decision 5), placed nearest first. Order: the target, then the roundels while they show, then the names, then landmarks (a landmark that overlaps a name drops). A name is drawn only when (1) zoom ≥ `placeMinPlaceZoom` (3×, the landmarks' threshold: below it the neighbours sit under the 26 pt target and the names would pile up on it), (2) its dot's box is ≥ `placeLabelClearance` (4) from the target's 26 pt box, and (3) its dot is inside the frame. Re-placed at every view (decision 5). *Superseded by 065:* no frame test (3); names are laid out once per zoom bucket in map coordinates (the start's bucket at the start zoom, others at the bucket's lower edge; the 3× threshold checked at that layout zoom) and a pan never moves, adds or drops one | `placeMinPlaceZoom` | `PLACE_MIN_PLACE_ZOOM` |
| Names: style | 049's style: `mapLabelFont` (`.footnote` regular), `ink`, sentence case. One line, never wrapped, truncated or shrunk. 2 pt `background` halo (`mapHalo`). Dynamic Type up to `.xxxLarge` (bigger means more names dropped) | `mapLabelFont`, `mapHalo` | `text-footnote`, `paint-order="stroke"` 4 px |
| Names: sides | **Candidates.** 051's eight boxes, `placeLabelGap` (4) off the dot's outer edge: right, left, above, below, then the four diagonals. **Order: away from the target first** (049). The "away" direction runs from the target to the dot. A dot level with the target counts as east or west; a dot in its column counts as north or south. Sides within 90° of "away" come first; each half keeps 051's order. **Valid side.** A side is valid when it meets all of these: (a) it is inside the frame, inset `placeLabelInset` (8) *(dropped by 065: no frame test; every dot counts, not only those near the frame)*; (b) it is ≥ `placeLabelClearance` (4) from the target box, every other drawn dot, the roundels shown and the names placed before it; (c) every other dot's ring is at least 1 pt farther from the box than its own dot's ring; (d) the target's ring is at least `mapNameTargetMargin` (12) pt farther from the box than its own dot's ring. Rules (c) and (d) are 049's, so that a name reads as its own dot's and never as the answer. **Choice.** Take the first valid side that is clear of every track inside the frame (the box grown by `mapHalo`). Otherwise take the valid side with the least track length under it (051's measure; first in order on ties). If no side is valid, the name is **not drawn**. **Unit fixture (AC 11):** Châtelet at z0 in 340² draws at least 5 of its 7 offered names. 049 drew 7 of 7 with its fuller rules; fewer than 5 means the rule needs another design-lead pass before 052 ships | new `mapNameTargetMargin: CGFloat = 12`; reuse `placeLabelGap`, `placeLabelInset`, `placeLabelClearance` | `MAP_NAME_TARGET_MARGIN = 12` in `placeMap.ts` |
| Names: motion | A name that appears or disappears (zoom threshold or placement) fades with `Motion.standard`. A name that changes side jumps; it does not slide. Reduce Motion: no fade, the name just appears or goes. iOS may place names on the settled zoom (`scrollViewDidEndZooming`) while pinching, and on each pan frame; web places them on every frame. *Superseded by 065:* names are re-placed only when the zoom changes bucket, never on a pan | `Motion.standard` | `transition: opacity 0.25s`, none under `prefers-reduced-motion` |
| Roundels | 049's `LineRoundel`s: 20 pt (`mapRoundel`), `.caption` semibold, the 039 capsule rule. Shown **only while the viewport equals the start framing**. **Position.** Start from 049's layout of the card's own payload (`StationMapLayout` roundels / web `transitMap.ts`, run on the 340 square as today). Convert the roundel's centre `p` to window units, `w = (p − 170) / 150`, and draw it at `viewport.point(center + w · half_width)`. This is exact at 340 pt unclamped, and it follows the clamp offset at a terminus and a smaller web square. Then snap it to the nearest point of its own line's drawn stroke (049's rule: roundels ride the stroke). Drop it if that point is more than 4 pt away, or if the roundel isn't fully inside the frame inset by 2 pt. Drawn above names. **Fade.** On the first pan or zoom (centre moved > 2 pt, or zoom off by > 2 %) they fade out with `Motion.standard` (Reduce Motion: they just go). They do not come back on this card, even at the start framing, so they never flicker around the threshold. Revealing does not change them. The past card (038) is at its start framing, so it shows them | `mapRoundel`, `mapRoundelFont` | 049's roundel `<g>` (`study.map.roundel`) |
| Answer slot | 049's, unchanged: "?" in `.cardFace` `ink` under the map at `Spacing.l` (24); it cross-fades to the name (`.cardFaceSmall`, `.balancedLines()`) | | |
| Swap from `StationMap` to the map | No animation (decision 8). The frame and hairline appear with the swap; nothing outside the 340 square moves | | |
| Colours | Data colours unaltered in light, dark and forest (039 decision 12). Target, names, dots, halo, casing and frame in tokens. No new colour | | |
| Gallery | The `PlaceMap` #Preview gains four states: Châtelet at start (roundels, names), Châtelet zoomed out to 1×, Châtelet panned at ≈ 3× (no roundels), La Défense at start. Each in light, dark and forest | | web harness `study-map-*` |

Blind A/B (Design check): once 052b builds, design-lead renders the 049 front and this front for Châtelet, Grands
Boulevards and La Défense, as real `StudyView` renders (402 × 874, full screens, neutral file names). The scores go in
the QA report and here.

## Test plan
- `scripts/api-test.sh` (AC 1–4).
- `scripts/ios-test.sh`: viewport `window` + clamp, names placement, fetch effect with map cards (one request per
  version), decoding (AC 5–6 unit parts, 11–13).
- `scripts/web-test.sh`: the same on `placeMap.ts`, the store fetch, decoding.
- QA (052d): iOS affected classes only (`StationMapUITests` or its successor, `PlaceMapUITests` regression, the 038
  past-card class) via `scripts/ios-ui-test.sh --split`; web `scripts/web-e2e.sh` station-map + place specs; live
  `scripts/e2e.sh` one map card: pinch out, tap, rate.

## Out of scope
- Zoom on the `["lines"]` map card (backlog 144) and on strip cards (no map data).
- Exploring the map after the reveal, e.g. two-finger pan/pinch while one finger rates (backlog 145).
- Re-framing on reveal, a name on the map for the answer, tapping a station to name it, selection or tint.
- Zoom buttons on iOS, double-tap-to-zoom, rotation, location.
- Any MCP or text-version change; VoiceOver and text-size tests (until release).
