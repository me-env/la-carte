# 051 — Place a station on the map: a new station angle, answered by tapping the station on a zoomable map

Status: ready
Owners: design-lead (design notes below, first or alongside 051a) ∥ api-engineer (051a) → ios-engineer (051b) ∥
web-engineer (051c), against the contract below → code-reviewer → design-critic (implemented screens) →
qa-validator (051d).
Touches: `api/src/la_carte_api/{transit.py,deck.py,models.py,rest.py,mcp_server.py}`, `api/tests/`,
`ios/LaCarteKit/Sources/{APIClient,DesignSystem,StudyFeature,NoteEditorFeature}`, `web/src/{lib,state,components}`,
`docs/architecture.md` (done in this change), `docs/design-system.md` (design-lead adds the "Place map" entry with 051b).
Depends on: 039, 049 (the Paris base map, tracks, `transit.MAPPED`), 050 (study gestures), all merged.
Design reference: the 049 map look, `docs/design/renders/049/final-map-chatelet-{front,revealed}-{light,dark,forest}.png`
(base layers, line strokes, dots, target ring). Nothing new at rest beyond the map filling the card and the selection tint.

## Goal
A third way to learn a metro: the card names a station (and shows its lines); the user finds it on a map of the
**whole network** they can pan and zoom, where the stations are unnamed dots. First tap on a dot selects it (the dot
is highlighted and the card's background tint shifts slightly); tapping the same dot again confirms; tapping another
dot moves the selection. Confirming reveals the answer on the map, then the user rates as usual.

For the agent: one new angle, `place`, chosen like `neighbours` and `lines` in `add_network`, only on networks with
our map data (`map: true`, Paris today).

## User decisions (owner, recorded here)
- 2026-12-14: "Create a new axis to learn subway. Using the current way we show a map, but on this one we can move
  around in it, zoom in and out, and we have to place a subway station on it. We click on one of the stations to
  assign it; once clicked, the background tint slightly changes so it's clear that clicking again validates the
  answer."

## Decisions
1. **New angle `place`**, one card per station on the chosen lines, `prompt` = `["place"]`, `answer` = `[]`,
   `Transit.angle` = `"place"`. It sits next to `neighbours` and `lines` in `transit.ANGLES`; nothing else about
   station notes changes. Its siblings (the station's map and lines cards) hold it back as for any note.
2. **Only on mapped networks** (049 decision 3: current Paris bundle with its base map). The map is ours (049's
   rule: agent coordinates are not ours to vouch for, and we have no base map elsewhere). `add_network` with
   `place` on a network that is not mapped, or with `data`, is refused (422 / `ToolError`, texts in "API changes")
   and nothing is saved. Every bundled station has `lat`/`lon` (`StationData` requires them; checked: Paris 321 of
   321), so no station is missing a position; other cities get `place` when they get a base map (backlog 134).
   A `["place"]` card whose network is no longer mapped has no view (`card_view` → None) and is skipped like 049's
   `["map"]` card; no sync logic is added for it.
3. **No default, no migration.** `angles` stays "ask the user, no default": existing decks get no `place` cards on
   their own. To add them, `add_network("Paris metro", angles=<current> + ["place"], lines=<current>)` (agent or
   manager through MCP); every existing card keeps its id and schedule (039 decision 6), the place cards are new,
   served `milestone` at a time like any new cards. Default; see "Open owner question".
4. **One map for the whole network, the same for every card.** A place card must not be centred on (or framed
   around) its answer, so the map is the network's, fetched once: `GET /networks/{id}/map` returns `NetworkMap`
   (stations with names and positions, edges with track points, line colours, the 049 base map layers and places
   for the whole frame). The card carries only `transit.place = {network_id, version, station, hidden_places}`;
   clients cache maps in memory by `version` (a content hash), so 20 due place cards cost one download. Names are in
   the payload (to name the pick and the answer after confirming); clients never draw a station name before the
   reveal. Comparing the pick with `place.station` on the client is display, not scheduling: the rating stays the
   user's and the server's (decision 7).
5. **Frame and coordinates.** Equirectangular projection at the centre of the stations' bounding box (049's
   formula). Unit = half the box's longer side × 1.05, centred on the box, so every station lies within −1…1 on
   both axes (5 % margin on the longer one); `x` east, `y` down, rounded to 4 decimals (Paris: 1 unit ≈ 12.7 km,
   so 0.0001 ≈ 1.3 m). Base layers clipped to ±1.1, simplified to 0.0005 units (≈ 6 m), polygons smaller than
   0.00002 square units and roads shorter than 0.002 units dropped (tuned for the max zoom, decision 6).
   `km_per_unit` lets the client say how far a wrong pick is. Measured on the current files: the base map source
   is 280 KB of lat/lon at 5 decimals and covers the network's box with margin; AC 6 caps the response.
6. **Viewport (both clients, one pure model, shared fixtures).** Initial view = the fitted view: unit point
   `(x, y)` is drawn at `(midX + x·s, midY + y·s)` with `s = min(width, height) / 2` of the map's frame. Zoom
   `z` ∈ [1, `placeMaxZoom`] (default 16, design-lead tunes; Paris at 16 ≈ 250 pt per km); pan clamped so the
   unit square's centre can't leave the frame, with rubber-banding on iOS. Stroke widths, dot sizes and labels stay
   constant in points while zooming (map convention). The view resets to fitted when the card changes.
7. **Select, confirm, reveal, rate.**
   - **Tap = hit test**: the nearest station dot whose centre is within 22 pt (half a 44 pt target) of the tap, in
     screen points at the current zoom; none → nothing (the selection stays). Dense areas need zooming in first:
     that is the exercise.
   - First tap on a dot selects it (`placePick`, the time noted); the card background takes `placeTint`.
   - Tapping another dot moves the selection (same tint, timer restarted).
   - Tapping the selected dot again **confirms**, unless it lands less than 0.3 s after that dot was selected
     (then it does nothing): a quick double tap must not confirm before the tint was visible.
   - `study.reveal` ("Show answer", web Space/Enter) also reveals: with a selection it confirms it, without one it
     reveals with no pick (gave up). One reveal path, the existing `revealTapped`.
   - **Revealed**: the map animates (`Motion.standard`; Reduce Motion: no animation) to frame the answer and the
     pick: centred on their midpoint (the answer alone when right or no pick) at `min(current zoom, the largest zoom
     that fits both with 44 pt margins)`; then it is **frozen** (no pan, no zoom, no selection). The answer dot is
     the 049 target (ink ring) with its name; a wrong pick gets the pick mark with its name. Under the map a result
     line: "Right" / "You picked Les Halles · 0.4 km away" (straight-line distance, 1 decimal) / nothing (no pick).
     The tint goes back to normal.
   - **Rating: unchanged.** The rating row appears as on every card; nothing is pre-selected or automatic. Why: a
     near miss (one stop off) and a far miss deserve different ratings and the user already judges that on every
     other card; auto-rating would need a distance rule and a new flow for one card type.
8. **Gestures vs 050 / 019 / 038 / 046.** The map takes pan, pinch and tap only **on the hidden place card**; once
   revealed it is frozen, so the revealed place card behaves like any revealed station card. Table:

   | Where | Single tap | Double tap | Long press | Drag / pinch |
   |---|---|---|---|---|
   | Hidden place card, on the map | select / confirm (decision 7) | = two taps: select, then nothing (< 0.3 s) | Study menu, app section (046, unchanged) | pan / zoom the map |
   | Hidden place card, off the map | nothing (`cardTapped` is a no-op on place cards) | nothing (050: off while hidden) | Study menu, app section | nothing |
   | Revealed place card (map frozen) | nothing | quick report (050) | full Study menu (046) | rating drag (019) |
   | Screen edges | edge swipes (038) win: the map keeps the card's side margins, so they never start on it | | | |

   On iOS a long press that turns into a pan (10 pt) is a pan; a pan or pinch never selects. The hidden card's
   reveal stays one tap away on `study.reveal`.
9. **Text versions** for agents and old clients: front `Place on the map: Châtelet (lines 1 · 4 · 7 · 11 · 14)`,
   back `Next to <direct neighbours, transit.neighbours order, ", ">` (e.g. `Next to Les Halles, Louvre–Rivoli, …`).
   Agents quizzing by text ask "where is Châtelet?" and grade against the neighbours.
10. **Places (landmarks)** come with the network map; per card, `place.hidden_places` lists those whose name shares
    a significant word with the asked station (049 decision 15's `_words` filter): no "Louvre" on Louvre–Rivoli.
    Clients don't draw them on that card. Places show only from `placeMinPlaceZoom` (design note), so the fitted
    view isn't crowded.
11. **Lines on the map, in colour.** The prompt already gives the station's lines; following them is the skill.
    Every line of the network is drawn along its tracks (049's `edges` + `points`), no roundels, no names, dots all
    alike (no interchange size, no colour), so the map never singles out a station before the reveal.
12. **Old clients** skip an unknown `transit.angle` (039 AC 27): builds before 051b/051c show no place card. Release
    rule as 049: merge 051a/b/c together, then the version tag.

## User stories
- As the user learning Paris, a card says "Châtelet" with roundels 1 4 7 11 14 above a map of the whole metro; I
  pinch into the centre, tap the dot where 1 and 4 cross, the card tint shifts, I tap it again: the dot is ringed,
  "Châtelet" appears beside it, "Right" under the map; I tap Got it.
- I tap the dot next to it instead and confirm: the map shows Châtelet ringed and my dot marked "Les Halles",
  "You picked Les Halles · 0.4 km away"; I rate Forgot or Hard myself.
- I have no idea: I tap Show answer; the map frames Châtelet.
- As an agent, `list_networks` shows Paris `map: true`; I ask the user which angles they want and call
  `add_network("Paris metro", angles=["neighbours", "lines", "place"])`; with Lyon, `place` is refused with a clear
  message.

## Acceptance criteria
| # | Criterion (observable) | Validated by |
|---|---|---|
| | **API (051a)** | |
| 1 | `add_network("Paris metro", angles=["place"])` on an empty deck creates one `station` note and one `["place"]` card per station (321, `cards_added` 321); with `lines=["1"]`, one per line-1 station; with `["neighbours", "lines", "place"]` the place card of a station comes right after its other cards in teaching order (039 decision 8) | unit (pytest) |
| 2 | Re-importing a Paris deck that has map and lines cards (some reviewed) with `place` added keeps every existing card's id, due and stability and adds only place cards; re-importing without `place` deletes them (their `ReviewLog` rows stay) | unit |
| 3 | `angles` with `place` on "Lyon metro" → 422 / `ToolError` with exactly the unmapped text in "API changes"; on "Paris metro" with `data` → the data text; nothing saved in either case. `angles=["map"]` and unknown angles get the updated V12 text | unit |
| 4 | A place card's `transit`: `angle` `place`, `network` "Paris metro", `lines` = the station's lines (039 order, colours), `line` null, `stops` `[]`, `hidden`/`from`/`to` null, `map` null, `place` = `{network_id: <the deck's network id>, version: <the map's>, station: "Châtelet", hidden_places: […]}`; Louvre–Rivoli's `hidden_places` contains "Louvre", Châtelet's doesn't | unit |
| 5 | Text (decision 9): Châtelet's place card front is `Place on the map: Châtelet (lines 1 · 4 · 7 · 11 · 14)`, back `Next to ` + its direct neighbours in `transit.neighbours` order joined by ", " | unit |
| 6 | `GET /networks/{id}/map` for the user's Paris network → 200 `NetworkMap`: 321 stations with names, every station within −1…1 on both axes (y down: a station south of another has a larger `y`), coordinates at most 4 decimals; `edges` as 049 (Richelieu–Drouot–Grands Boulevards one edge with `["8", "9"]`; Châtelet → Pont Neuf on 7 has ≥ 1 point); `lines` the 16 lines in network order; `base` has ≥ 1 water polygon (the Seine), roads and the curated places; `attribution` = 049's; `version` equals the cards' `place.version` and is stable across calls and restarts; body ≤ 500 KB raw and ≤ 160 KB gzipped | unit |
| 7 | `GET /networks/{id}/map` → 404 for another user's network, an unknown id, and a network that is not mapped (Lyon, Paris imported with `data`) | unit |
| 8 | `km_per_unit` × the unit distance between Châtelet and Les Halles is within 5 % of their haversine distance (`transit._km`) | unit |
| 9 | A `["place"]` card on a network that is no longer mapped (MAPPED patched empty) is skipped by `GET /cards/due` / `due_cards` / `GET /cards` like any card without a view, and nothing fails | unit |
| 10 | MCP `INSTRUCTIONS`, `list_networks` / `add_network` docstrings, `NetworkImport.angles` description and `learn_transit` contain the texts in "Agent texts" | unit (text present) |
| | **iOS (051b) and web (051c)** | |
| 11 | A hidden place card shows, top to bottom: the station name (`study.place.station`), its filled line roundels (`study.lines.roundel`), and the map (`study.place`) in the fitted view (decision 6): base layers, every line along its tracks in colour, one neutral dot per station, **no station name anywhere**, no roundel on the map, `study.reveal` under it; while the network map loads, the map slot shows a spinner (`study.place.loading`); on failure an error line with `study.place.retry`, which refetches | UI (both) + unit (load/retry) |
| 12 | Pinch (iOS; web: pinch, trackpad pinch and mouse wheel, anchored at the pointer; `+`/`=` and `-` keys) zooms between 1× and `placeMaxZoom`; one-finger / mouse drag pans, clamped (decision 6); the zoom is exposed as `study.place`'s value ("Zoom 100%") | UI (both) + unit (viewport model) |
| 13 | Tapping at a station's dot selects it: `study.place.selected` appears at that dot (frame centre within 2 pt), the card background changes to `placeTint`; nothing is revealed and no request is sent | UI (both, screenshot light + dark) + unit |
| 14 | Tapping another dot moves `study.place.selected` there; tapping empty map (no dot within 22 pt) changes nothing; a pan or pinch never changes the selection | UI + unit |
| 15 | Tapping the selected dot again ≥ 0.3 s after selecting it reveals the card; within 0.3 s it does nothing (unit with a controlled clock; UI: `doubleTap()` on a dot leaves it selected and hidden) | unit + UI |
| 16 | Right pick revealed: `study.place.answer` at the station's dot with its name, `study.place.result` reads "Right", no `study.place.pick`, normal background, the rating row appears; pan, pinch and taps on the map change nothing anymore | UI (both) |
| 17 | Wrong pick revealed: `study.place.answer` at the station (named), `study.place.pick` at the pick (named), both inside the map frame (decision 7 framing), `study.place.result` reads "You picked <name> · <d> km away" (d from `km_per_unit`, 1 decimal) | UI (both) + unit (framing, distance text) |
| 18 | `study.reveal` with a selection confirms it (as #16/#17); without one it reveals with no pick: answer framed and named, no result text | UI + unit |
| 19 | Rating is unchanged: Forgot / Got it and the rating drag send the user's rating (`POST /cards/{id}/review`), nothing is pre-selected; the next card starts unselected in the fitted view | UI + unit |
| 20 | Gesture table (decision 8): on the hidden place card a tap off the map reveals nothing; a long press on the map opens the app-section Study menu and selects nothing; on the revealed card a double tap opens the quick report (050) and a long press the full menu (046); the left-edge swipe shows the past card (038) | UI (regression) |
| 21 | Network maps are fetched once per `version`: two consecutive place cards of the same network make one `networkMap` request (mock records the count) | unit |
| 22 | Viewport model is pure and shared: fitted transform, zoom at an anchor point, clamping, hit test (nearest within 22 pt), reveal framing and the distance text give identical results on iOS and web on the shared fixture (`api/tests/fixtures/place/paris-network-map.json` + a table of taps) | unit (both) |
| 23 | Light, dark, forest: line colours unaltered; dots, base layers, selection, pick mark, labels and `placeTint` in tokens | UI (screenshot) |
| 24 | The station view (editor, 039 AC 25) lists the place card as "Place" (next to "Map", "Lines") | UI (both) + unit |
| 25 | `DecodingTests` / `decoding.test.ts` decode a real place `Card` and a real `NetworkMap` (from an API response); a payload without `place` still decodes | unit |
| 26 | Map, lines and strip cards render as before (049 / 039 screenshots unchanged) | UI (regression) |

## Screens & states
iOS light + dark under `qa/screenshots/<run>/`, web 390 + 1280 light under `…/web/`.
- `study-place-front`: Châtelet, fitted view, nothing selected.
- `study-place-zoomed`: zoomed into the centre (≈ 6×), nothing selected.
- `study-place-selected`: a dot selected, the tint on (also forest, iOS).
- `study-place-right`, `study-place-wrong`, `study-place-gaveup`: the three revealed states, rating row visible.
- `study-place-loading`, `study-place-error`: iOS light only.
- `editor-station-place`: Châtelet's station view listing "Place".

## API changes (051a)
**Card.** `Transit.angle` gains `"place"`; `Transit` gains `place: TransitPlace | null` (null on other angles).
```json
"transit": {"angle": "place", "network": "Paris metro", "line": null, "stops": [], "hidden": null,
  "from": null, "to": null,
  "lines": [{"line": "1", "color": "#FFCD00", "text_color": "#000000"}, "…"],
  "map": null,
  "place": {"network_id": "8f0c…", "version": "3f9a1c2e7b10", "station": "Châtelet", "hidden_places": []}}
```
**New endpoint** `GET /networks/{network_id}/map` (auth as `/networks`; 404 rules in AC 7) → `NetworkMap`:
```json
{"version": "3f9a1c2e7b10", "network": "Paris metro", "km_per_unit": 12.61,
 "stations": [{"name": "Abbesses", "x": -0.0473, "y": -0.2311}, "…"],
 "edges": [{"a": 0, "b": 1, "lines": ["12"], "points": [-0.0461, -0.2276]}, "…"],
 "lines": [{"line": "1", "color": "#FFCD00", "text_color": "#000000"}, "…"],
 "base": {"water": [[["…"]]], "parks": [], "roads": [["…"]], "places": [{"name": "Eiffel Tower", "x": -0.21, "y": 0.04}]},
 "attribution": "Map data © OpenStreetMap contributors (ODbL). Stations and lines: Île-de-France Mobilités (ODbL, Licence Ouverte 2.0)"}
```
- `stations`: every station of the network, data order. `edges`: `a`/`b` index `stations`; `lines` and `points`
  exactly as 049's `MapEdge` (reused model), in this frame. `base`: 049's `MapBase` (reused), this frame.
- `version`: first 12 hex characters of the SHA-256 of the response's JSON without `version`; built once per bundle
  and cached (`functools.cache`, like `basemap`).
- Models: `TransitPlace {network_id: UUID, version: str, station: str, hidden_places: [str]}`,
  `NetworkMap {version, network, km_per_unit: float, stations: [NetworkMapStation], edges: [MapEdge],
  lines: [TransitLine], base: MapBase, attribution: str}`, `NetworkMapStation {name: str, x: float, y: float}`.
  `Network`, `NetworkImported`, `Note.station` unchanged.
- `transit.py`: `PLACE = "place"`, `ANGLES = (NEIGHBOURS, LINES, PLACE)`; `check_choice` takes `mapped: bool` and
  raises the texts below; `plan()` appends `(name, ["place"])` after the station's other cards when `PLACE` is
  chosen; `card_view(..., network_id)` handles `["place"]` (None when not mapped); `network_map(bundled) ->
  NetworkMap` (cached), reusing 049's `_track`, `_simplify`, `_cut_*`, `_flat` with this frame (`_flat` gains a
  `digits` argument). `deck.py`: `add_network` passes `mapped` to `check_choice`; `_card_read` passes the row id;
  `_switch_form` and `sync_station_maps` unchanged. `rest.py`: the endpoint. No table or column change, no
  migration.
- Error texts (V12, exact):
  - unknown angle: "Unknown angle '<a>': use neighbours (drawn as a map on networks with map data), lines, place
    (networks with map data only)."
  - unmapped: "'place' needs our map data: <network> has none (list_networks shows map: true where it does)."
  - with `data`: "'place' needs our map data, and data you send never has it: import without data, or drop place."
- Fixtures: 051a commits `api/tests/fixtures/place/` (the Paris `NetworkMap`, Châtelet's and La Défense's place
  `Card`s, from real responses) for iOS and web (AC 22, 25) and the iOS mock.

## Agent texts (051a, `mcp_server.py` / `models.py`)
- `INSTRUCTIONS`, `station` bullet, append after the `lines` sentence: "`place` (only on networks with `map: true`):
  one card per station; the app shows its name and lines and the user taps it on a zoomable map of the whole
  network (`prompt` ["place"])."
- `list_networks` docstring, the `map` entry: append "; the `place` angle needs it".
- `add_network` docstring, after the `"lines" = …` sentence: "\"place\" = one card per station on the chosen lines:
  find it on a zoomable map of the whole network and tap it. Only on `map: true` networks, never with `data`
  (refused otherwise)."
- `LEARN_TRANSIT` step 2, a new bullet after `lines`: "- place (only if the network has `map: true`): find each
  station on a zoomable map of the whole network, tap it, tap again to confirm (one card per station on the chosen
  lines)."
- `NetworkImport.angles` description: "Any of neighbours, lines, place (ask the user; place only where map is true)."

## TCA shape (iOS, 051b)
No new feature module; the map is a `DesignSystem` view, the state lives in `StudyFeature`.
- **APIClient**: `Transit.Angle.place`; `Transit.place: TransitPlace?`; `NetworkMap`, `NetworkMapStation` (reuse
  `MapEdge`, `MapBase`, `MapPlace`, `TransitLine`); `networkMap: @Sendable (_ id: UUID) async throws -> NetworkMap`
  (`GET /networks/{id}/map`). `InMemoryAPIClient`: the `mock-station-map` deck gains two place cards first in the
  queue, La Défense then Châtelet (isolated, then dense), and serves the 051a fixture, counting requests (AC 21).
- **DesignSystem**: `PlaceMap(map:viewport:selected:pick:answer:hiddenPlaces:)` (Canvas for base, strokes, dots;
  SwiftUI `Text` for the two names and places) and `PlaceMap.Viewport` (pure: fitted, zoom at anchor, pan, clamp,
  hit test, framing; AC 22). Gestures: pinch anchored at the fingers, pan with momentum and rubber-banding at the
  limits, like Maps/Photos. Suggested: a `UIScrollView` (via `UIViewRepresentable`) used only for its gesture
  physics, its zoom/offset driving the Canvas transform, so strokes stay crisp and constant-width; engineer's
  choice if SwiftUI gestures give the same feel. Tokens in `Theme.Station` (design notes). Gallery: fitted,
  zoomed, selected, right, wrong.
- **StudyFeature State**: `placePick: String?` (selected, then confirmed station), `placePickedAt: Date?`,
  `networkMaps: [String: NetworkMap]` (by `version`), `networkMapFailed = false`. Derived `isPlacePending`
  (`placePick != nil && !isRevealed`, drives the tint). Reset `placePick`/`placePickedAt` when the current card
  changes. The viewport is view state (`@State`, reset per card id; set to the framing on reveal).
- **Actions**: `placeStationTapped(String)` (the view hit-tests and sends the name; guards: studying, place card,
  hidden, not editing, nothing in flight; same name and ≥ 0.3 s → the `revealTapped` path, < 0.3 s → nothing; else
  select), `networkMapResponse(version: String, Result<NetworkMap, any Error>)`, `networkMapRetryTapped`.
  `revealTapped` unchanged (it reveals; `placePick` stays as the confirmed pick). `cardTapped`: no-op on a place card.
  The fetch effect runs when the current or next queued card has a `place.version` not in `networkMaps`
  (cancellable by version; no duplicate in flight).
- **Dependencies**: `apiClient`, `date` (both existing).
- **Delegate actions**: none.
- **StudyCardView**: `station(_:)` gets `case .place`: name + `TransitLinesRow(revealed: true)` (the 039 lines
  block, roundels filled), then `PlaceMap` filling the remaining height (no card scroll on this card), then the
  result line; the edit gesture is not attached. `RatingPan` and the card's double tap already follow `canRate` /
  `canReport` (off while hidden), so the map's gestures need no extra guard while hidden; the map ignores input once
  revealed.
- **NoteEditorFeature**: card label "Place" for `["place"]`.
- Past card (038): shows the revealed card framed on the answer, no pick (the pick isn't kept in `history`).

## Web (051c)
`types.ts` (`transitAngles` + `"place"`, `TransitPlace`, `NetworkMap`, `NetworkMapStation`), `api.ts`
(`networkMap(id)`, `isKnown` accepts `place`), `decoding.test.ts`; `lib/placeMap.ts` (pure viewport, same rules and
fixture as iOS, vitest for AC 22); `components/PlaceMap.svelte` (one inline SVG, the network in a `<g transform>`,
strokes with `vector-effect="non-scaling-stroke"`, dots and labels positioned in screen space from the viewport;
`touch-action: none` on the map only; pointer events with capture: a press that moves < 5 px is a tap, more is a
pan; two pointers pinch; `wheel` listener non-passive, zooming at the pointer; data colours only as presentation
attributes, no `style=`, CSP); `TransitCard.svelte` branch `place`; `state/study.svelte.ts` (`placePick`,
`placePickedAt`, `networkMaps` by version, `selectPlace(name)`, `reveal()` keeps the pick); `lib/keys.ts`
(`zoomIn` = `+`/`=`, `zoomOut` = `-`, active on a hidden place card only; listed in the shortcuts sheet);
`lib/transit.ts` card label "Place"; the tint as a class on the study stage. Space/Enter = reveal (confirms the
selection if any). On the web, a double-click on the map is two clicks (select, then nothing within 0.3 s);
050's dblclick rules apply unchanged once revealed. Same test ids as iOS.

## Accessibility identifiers
iOS `accessibilityIdentifier` = web `data-testid`.
- `study.place`: the map. Value "Zoom <n>%". Label before reveal: "Map of Paris metro" (no names).
- `study.place.station`: the asked station's name above the map.
- `study.place.selected`: an element framed on the selected dot (hidden card only), label "Selected station".
- `study.place.answer`: on the answer dot after reveal, label = its name. `study.place.pick`: on a wrong pick,
  label "Your pick: <name>". `study.place.result`: the result line.
- `study.place.loading`, `study.place.retry`: the map's loading and error states.
- Web only: `study.place.dot` on each dot circle (with `data-index`, the `stations` index, so Playwright can tap a
  known station; no names in the DOM before the reveal).
- Reused: `study.card`, `study.front` (wraps name, roundels and map), `study.back` (the result line and labels after
  reveal), `study.reveal`, `study.rate.*`, `study.lines.roundel`.
UI tests tap a station at 1× from the fixture with decision 6's formula on `study.place`'s frame (La Défense and
Pont de Sèvres are clear of other dots at 1×); zoom with `pinch(withScale:velocity:)` / Playwright wheel and read
the value. No VoiceOver or text-size tests (owner rule until release).

## Design notes (design-lead, placeholders to fill before 051b/051c finish)
Start from 049's tokens and look; the place map is the same paper map at network scale.
| Part | Proposal (design-lead decides) |
|---|---|
| Layout | Name + filled roundels at the top (039 lines block), the map filling the width between the card's side margins (edge swipes stay outside it) and the height down to the reveal / rating row; same frame on both faces, nothing moves on reveal. Web: like 049's `map-fit`, from the stage |
| Frame | No border; a subtle edge so the user sees the pannable area? (decide) Fade at the edges as 049 or a hard clip (decide: a hard clip reads as "move me") |
| Dots | Constant size in pt at every zoom: `placeDot` ≈ 6 pt at 1×, growing to 12 pt (049 `mapDot`) by `placeMaxZoom`? (decide; must stay legible in the dense centre). One neutral style: `background` fill, `secondaryInk` ring. Hit target is always the 22 pt radius (decision 7), whatever the drawn size |
| Strokes | 049 colours and casing; width ≈ 2 pt at 1×, 5 pt at high zoom (decide the curve) |
| Selected | `placeSelected`: the dot enlarged with an `ink` ring (≈ 20 pt), plus `placeTint` on the card background: a slight shift of `background` (light, dark, forest values), visible but not alarming; selection haptic (`.selection`) on select, none on confirm? |
| Revealed | Answer: 049 target (26 pt, 4 pt `ink` ring) + name (`.footnote`, halo). Pick (wrong): a distinct mark (e.g. `secondaryInk` ring with a cross, not red) + name. Result line `.cardFaceSmall` / `.callout` under the map |
| Zoom | `placeMaxZoom` 16 (≈ 250 pt/km in Paris; Châtelet/Les Halles ≈ 100 pt apart); `placeMinPlaceZoom` ≈ 3 for landmark labels (049 place style), dropped on collision in server order |
| Motion | Reveal framing `Motion.standard`; Reduce Motion: jump |
| Web | Same numbers in px; cursor `grab` / `grabbing` on the map, `pointer` over a dot within reach |

## Out of scope
- `place` on networks without our base map, or on agent `data` (backlog 134 for other cities).
- Automatic `place` cards for existing decks (decision 3, unless the owner says otherwise).
- Auto-rating or a suggested rating from the pick; scoring by distance.
- Zoom buttons on iOS, double-tap-to-zoom, rotation, a location dot, search, station names while hidden, map roundels.
- Keyboard-only station selection on the web; VoiceOver for the map (until release).
- Importing a network from the app (backlog 109).

## Open owner question
1. Existing Paris decks get **no** place cards until someone re-imports with `place` (decision 3). Alternative:
   add them automatically at the next API start to every Paris deck (321 new cards each, served 15 at a time).
   Default: opt-in; the manager adds `place` to the owner's deck through MCP once 051 ships.
