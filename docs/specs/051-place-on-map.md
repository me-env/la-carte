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
(base layers, line strokes, dots, target ring). Nothing new at rest beyond the map filling the card; sizes and
tokens in "Design notes".

## Goal
A third way to learn a metro: the card names a station (and shows its lines); the user finds it on a map of the
**whole network** they can pan and zoom, where the stations are unnamed dots. Tapping a dot answers: the card reveals at once (no
selection step, no confirm), the map shows the answer and the pick, then the user rates as usual.

For the agent: one new angle, `place`, chosen like `neighbours` and `lines` in `add_network`, only on networks with
our map data (`map: true`, Paris today).

## User decisions (owner, recorded here)
- 2026-12-14: "Create a new axis to learn subway. Using the current way we show a map, but on this one we can move
  around in it, zoom in and out, and we have to place a subway station on it. We click on one of the stations to
  assign it; once clicked, the background tint slightly changes so it's clear that clicking again validates the
  answer."
- 2026-12-17: for the pending state the owner picked "Inhale" (of four tension prototypes) over the background
  tint: the screen draws in toward the pick until the confirming tap lets it go. Design notes, "Pending: Inhale".
- 2026-12-17 (in-app feedback, supersedes the select/confirm step above for station dots): "The tension thingy
  should only be when we freely place a point on a map. When there are pre-existing dots and you just select one of
  them, it should directly skip to the answer without asking for validation. Validation is only when you can easily
  misclick because you are on a free map and you can place anywhere." So a station dot tap reveals at once; the
  pending state ("Pending: Inhale") and its confirm tap now apply only to 056's free pin on location cards.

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
   the payload (to name the pick and the answer after the reveal); clients never draw a station name before the
   reveal. Comparing the pick with `place.station` on the client is display, not scheduling: the rating stays the
   user's and the server's (decision 7).
5. **Frame and coordinates.** Equirectangular projection at the centre of the stations' bounding box (049's
   formula). Unit = half the box's longer side × 1.05, centred on the box, so every station lies within −1…1 on
   both axes (5 % margin on the longer one); `x` east, `y` down, rounded to 4 decimals (Paris: 1 unit ≈ 12.7 km,
   so 0.0001 ≈ 1.3 m). Base layers clipped to ±1.6 on both axes (a fitted view shows −1…1 on the frame's shorter
   axis and up to 1.4 units on a 342×480 phone frame's longer one, 1.6 on a 1.6:1 desktop frame), simplified to
   0.0005 units (≈ 6 m), polygons smaller than 0.00002 square units and roads shorter than 0.002 units dropped
   (tuned for the max zoom, decision 6). Edge tracks are eased into their stations: a station's point is the whole
   complex's, its line's track can pass up to ~150 m away, so near each end the track points within 3× the
   station's distance from the track (at most half the chord) give way to where the track leaves that circle; the
   line runs into the dot instead of hanging on a spur. `km_per_unit` lets the client say how far a wrong pick is.
   The base map source (`build_basemap.py`) covers every station's 049 window and a cross of ±1.7 × ±1.1 units
   over the box centre; parts away from every window are simplified to 10 m, water under 2 ha, parks under 10 ha
   and roads under 300 m dropped there. Measured: source 440 KB of lat/lon at 5 decimals; response 343 KB raw,
   113 KB gzipped; AC 6 caps the response.
6. **Viewport (both clients, one pure model, shared fixtures).** Initial view = the fitted view: unit point
   `(x, y)` is drawn at `(midX + x·s, midY + y·s)` with `s = min(width, height) / 2` of the map's frame. Zoom
   `z` ∈ [1, `placeMaxZoom`] (default 16, design-lead tunes; Paris at 16 ≈ 250 pt per km); pan clamped like a scroll view so
   the map always covers the fitted frame (no pan at 1×; per axis the centre stays within `half·(1 − 1/z)` units of
   the fitted centre, `half` = the fitted view's half-width or half-height), with rubber-banding on iOS. Stroke widths, dot sizes and labels stay
   constant in points while zooming (map convention). The view resets to fitted when the card changes.
7. **Tap a dot = answer, reveal, rate** (owner 2026-12-17: no pending state or confirm on pre-existing dots; the
   misclick guard is for free placement only, 056).
   - **Tap = hit test**: the nearest station dot whose centre is within 22 pt (half a 44 pt target) of the tap, in
     screen points at the current zoom; none → nothing. Dense areas need zooming in first: that is the exercise.
   - A tap that hits a dot **reveals at once** with that dot as the pick (`placePick`). No selected mark, no pending
     state, no second tap. The second tap of a quick double tap lands on the frozen map and does nothing.
   - `study.reveal` ("Show answer", web Space/Enter) reveals with no pick (gave up). One reveal path, the existing
     `revealTapped`.
   - **Revealed**: the map animates (`Motion.standard`; Reduce Motion: no animation) to frame the answer and the
     pick: centred on their midpoint at the largest zoom that fits both with 44 pt margins, clamped to 1…16× (the
     answer alone when right or no pick, at the current zoom); then it is **frozen** (no pan, no zoom, no selection). The answer dot is
     the 049 target (ink ring) with its name; a wrong pick gets the pick mark with its name. Under the map a result
     line: "Right" / "You picked Les Halles · 0.4 km away" (straight-line distance, 1 decimal) / nothing (no pick).
     The framing starts at once (no release to wait for). Haptic on the tap that answers: one medium impact (as
     056's confirm).
   - **Rating: unchanged.** The rating row appears as on every card; nothing is pre-selected or automatic. Why: a
     near miss (one stop off) and a far miss deserve different ratings and the user already judges that on every
     other card; auto-rating would need a distance rule and a new flow for one card type.
8. **Gestures vs 050 / 019 / 038 / 046.** The map takes pan, pinch and tap only **on the hidden place card**; once
   revealed it is frozen, so the revealed place card behaves like any revealed station card. Table:

   | Where | Single tap | Double tap | Long press | Drag / pinch |
   |---|---|---|---|---|
   | Hidden place card, on the map | on a dot: answer and reveal (decision 7); off a dot: nothing | = two taps: the first reveals, the second lands on the frozen map (nothing; no quick report) | Study menu, app section (046, unchanged) | pan / zoom the map |
   | Hidden place card, off the map | nothing (`cardTapped` is a no-op on place cards) | nothing (050: off while hidden) | Study menu, app section | nothing |
   | Revealed place card (map frozen) | nothing | quick report (050) | full Study menu (046) | rating drag (019) |
   | Screen edges | edge swipes (038) win: the map keeps the card's side margins, so they never start on it | | | |

   On iOS a long press that turns into a pan (10 pt) is a pan; a pan or pinch never selects. The hidden card's
   reveal stays one tap away on `study.reveal`.
9. **Text versions** for agents and old clients: front `Place on the map: Châtelet (lines 1 · 4 · 7 · 11 · 14)`,
   back `Next to <direct neighbours, transit.neighbours order, ", ">` (e.g. `Next to Les Halles, Louvre–Rivoli, …`).
   Agents quizzing by text ask "where is Châtelet?" and grade against the neighbours.
   *(Superseded by 064: the front names one line and "and other lines"; the back adds the full list.)*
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
  pinch into the centre, tap the dot where 1 and 4 cross: the dot is ringed at once, "Châtelet" appears beside it,
  "Right" under the map; I tap Got it.
- I tap the dot next to it instead: the map shows Châtelet ringed and my dot marked "Les Halles",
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
| 13 | *(amended 2026-12-17)* A single tap on a station's dot reveals the card at once with that dot as the pick (#16 / #17): no `study.place.selected`, no pending state (no Inhale, no `placeTint`, the root unscaled), no second tap needed; no request is sent until the rating | UI (both) + unit |
| 14 | *(amended 2026-12-17)* Tapping empty map (no dot within 22 pt) changes nothing (card hidden, no pick); a pan or pinch never answers | UI + unit |
| 15 | *(amended 2026-12-17)* `doubleTap()` on a dot reveals once with that dot as the pick; the second tap changes nothing (no quick report sheet, pick unchanged) | UI + unit |
| 16 | Right pick revealed: `study.place.answer` at the station's dot with its name, `study.place.result` reads "Right", no `study.place.pick`, normal background, the rating row appears; pan, pinch and taps on the map change nothing anymore | UI (both) |
| 17 | Wrong pick revealed: `study.place.answer` at the station (named), `study.place.pick` at the pick (named), both inside the map frame (decision 7 framing), `study.place.result` reads "You picked <name> · <d> km away" (d from `km_per_unit`, 1 decimal) | UI (both) + unit (framing, distance text) |
| 18 | *(amended 2026-12-17)* `study.reveal` on a hidden place card reveals with no pick: answer framed and named, no result text | UI + unit |
| 19 | Rating is unchanged: Forgot / Got it and the rating drag send the user's rating (`POST /cards/{id}/review`), nothing is pre-selected; the next card starts with no pick in the fitted view | UI + unit |
| 20 | Gesture table (decision 8): on the hidden place card a tap off the map reveals nothing; a long press on the map opens the app-section Study menu and answers nothing; on the revealed card a double tap opens the quick report (050) and a long press the full menu (046); the left-edge swipe shows the past card (038) | UI (regression) |
| 21 | Network maps are fetched once per `version`: two consecutive place cards of the same network make one `networkMap` request (mock records the count) | unit |
| 22 | Viewport model is pure and shared: fitted transform, zoom at an anchor point, clamping, hit test (nearest within 22 pt), reveal framing and the distance text give identical results on iOS and web on the shared fixture (`api/tests/fixtures/place/paris-network-map.json` + a table of taps) | unit (both) |
| 23 | Light, dark, forest: line colours unaltered; dots, base layers, pick mark and labels in tokens | UI (screenshot) |
| 24 | The station view (editor, 039 AC 25) lists the place card as "Place" (next to "Map", "Lines") | UI (both) + unit |
| 25 | `DecodingTests` / `decoding.test.ts` decode a real place `Card` and a real `NetworkMap` (from an API response); a payload without `place` still decodes | unit |
| 26 | Map, lines and strip cards render as before (049 / 039 screenshots unchanged) | UI (regression) |

## Screens & states
iOS light + dark under `qa/screenshots/<run>/`, web 390 + 1280 light under `…/web/`.
- `study-place-front`: Châtelet, fitted view, nothing selected.
- `study-place-zoomed`: zoomed into the centre (≈ 6×), nothing selected.
- `study-place-right`, `study-place-wrong` (each straight after a single dot tap), `study-place-gaveup`: the three
  revealed states, rating row visible. `study-place-wrong` also in forest (iOS). (`study-place-selected` is gone,
  2026-12-17: station cards have no pending state.)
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
  station on a zoomable map of the whole network and tap it (one card per station on the chosen lines)."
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
  zoomed, right, wrong (the selected mark is 056's pin only since 2026-12-17).
- **StudyFeature State**: `placePick: String?` (the station the user tapped, set when it reveals),
  `networkMaps: [String: NetworkMap]` (by `version`), `networkMapFailed = false`. No `placePickedAt` and no pending
  state on station cards (2026-12-17; `isPlacePending` is 056's, pin only). Reset `placePick` when the current card
  changes. The viewport is view state (`@State`, reset per card id; set to the framing on reveal).
- **Actions**: `placeStationTapped(String)` (the view hit-tests and sends the name; guards: studying, place card,
  hidden, not editing, nothing in flight; sets `placePick` and takes the `revealTapped` path),
  `networkMapResponse(version: String, Result<NetworkMap, any Error>)`, `networkMapRetryTapped`.
  `revealTapped` unchanged (it reveals; `placePick` stays nil when it comes from `study.reveal`). `cardTapped`: no-op
  on a place card.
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
`networkMaps` by version, `pickPlace(name)` = set the pick and reveal); `lib/keys.ts`
(`zoomIn` = `+`/`=`, `zoomOut` = `-`, active on a hidden place card only; listed in the shortcuts sheet);
`lib/transit.ts` card label "Place"; no pending class on station cards (2026-12-17). Space/Enter = reveal with no
pick. On the web, a double-click on a dot is two clicks: the first reveals, the second lands on the frozen map and
the `dblclick` it ends with opens nothing (no quick report). Same test ids as iOS.

## Accessibility identifiers
iOS `accessibilityIdentifier` = web `data-testid`.
- `study.place`: the map. Value "Zoom <n>%". Label before reveal: "Map of Paris metro" (no names).
- `study.place.station`: the asked station's name above the map.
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

## Design notes (design-lead, decided 2026-12-14)
The same paper map as 049 at network scale, with Apple Maps' manners: sizes constant in points while zooming,
pinch at the fingers, momentum, rubber-banding. Same as 049: base layer colours (`mapWater`, `mapPark`,
`mapRoadColor`), line colours, the paper casing, the answer target, the label font and halo, the place style.
Different: stroke and dot sizes follow the zoom (below), every dot neutral and alike, no roundels on the map, and a
hard rounded clip instead of 049's fade (a fade hides what the user can pan to; a clean edge reads as "move me").
Decision 6's "constant in points" holds: sizes never scale with the geometry's transform; they step with the zoom
level along the curve below, as Maps thickens roads when you zoom in.

**Size curve.** Every zoom-dependent size is `lerp(min, max, t)` with `t = log2(z) / log2(placeMaxZoom)` (0 at 1×,
1 at 16×, so 4× is halfway). One helper: iOS `Theme.Station.placeSize(_ range: ClosedRange<CGFloat>, zoom:)`,
web `placeSize(range, zoom)` in `lib/placeMap.ts` (unit-tested with the viewport, AC 22: 1× → min, 4× → mid,
16× → max).

| Part | Decision | iOS token (`Theme.Station`) | Web |
|---|---|---|---|
| Layout | Name + filled roundels at the top (039 lines block), then the map filling the width between the card's side margins (edge swipes stay outside it) and the height down to the result line; the result line's row (one line, `Spacing.s` above it) is reserved on both faces, so nothing moves on reveal. Web: the map takes the stage's remaining height (`flex-1 min-h-0`), not 049's square `map-fit` | | `flex-1 min-h-0` |
| Frame | Hard clip, continuous rounded rect, `Radius.photo` (20), with a 1 pt `hairline` stroke on top: the pannable area is visible without a border competing with the lines. No fade. The map's paper is the card's paper (transparent), so the tint shows through it | `placeFrameRadius = Radius.photo` | `rounded-sheet` + `border border-hairline`, `overflow-hidden` |
| Zoom | 1× … 16× (Paris ≈ 14 pt/km at 1× on a 390 pt phone, ≈ 220 pt/km at 16×: the closest stations, ≈ 0.2 km, are then ≥ 44 pt apart, so every station becomes tappable on its own). iOS rubber-bands to 0.85× and 18× and settles back. Landmarks from 3× | `placeMaxZoom: CGFloat = 16`, `placeMinPlaceZoom: CGFloat = 3` | `PLACE_MAX_ZOOM = 16`, `PLACE_MIN_PLACE_ZOOM = 3` |
| Strokes | Line width 2 → 5 pt (`mapStroke` at 16×); a shared edge's lines sit one width apart, centre to centre (049 rule); paper casing 1 → 1.5 pt on each side; roads 0.75 → 3 pt in `mapRoadColor` (at 1× they are texture, not detail); water, parks as 049 | `placeStroke: ClosedRange<CGFloat> = 2...5`, `placeCasing = 1...1.5`, `placeRoad = 0.75...3` | same names in `placeMap.ts`, `vector-effect="non-scaling-stroke"` with the width set per zoom |
| Dots | Diameter 3 → 12 pt (`mapDot` at 16×; 3 pt at 1× so the centre reads as beads on coloured lines, not a grey mesh: critic 2026-12-14, 5 pt chained into mush). Fill = the paper (`background`), ring `secondaryInk` 0.75 → 2.5 pt (`mapNeutralRing`). All alike: no interchange size, no colour. Drawn above every stroke. Hit target always the 22 pt radius (decision 7), whatever the drawn size | `placeDot = 3...12`, `placeDotRing = 0.75...2.5` | `PLACE_DOT`, `PLACE_DOT_RING`; `fill="var(--color-place-paper)"` |
| Selected | **Since 2026-12-17 only 056's free pin** (station dots reveal on tap, no selected mark). A solid `ink` dot, 16 pt, with a 3 pt paper halo (so it lifts off the lines under it), fixed size at every zoom. Appears with a scale 0.6 → 1 + fade (`Motion.standard`; Reduce Motion: fade only). Moving the selection: the old mark fades out, the new one comes in the same way. Haptics: see "Pending: Inhale" (light impact on select and move, a firmer one on confirm) | `placeSelected: CGFloat = 16`, `placeSelectedHalo: CGFloat = 3` | `PLACE_SELECTED`, `PLACE_SELECTED_HALO` |
| Tint | **Reduce Motion only, and only for 056's free pin, since 2026-12-17** (otherwise "Pending: Inhale" below; station cards never pend). While a pin is pending (`isPlacePending`), the whole card background, map paper included, cross-fades to `placeTint` (`Motion.standard`; a fade is already Reduce Motion safe). One step deeper than the paper, never a hue (pink stays small-amounts-only): light `#E8EBE1` (1.15:1 on `#F9FAF5`, ΔL* 5.5, the same step as dark; `#EEF0E8` read as "slightly grey", not pending), dark `#252525` (= `surface`, 1.14:1 on `#1A1A1A`), forest `#16241B` (= forest `surface`, 1.12:1 on `#0E1913`). Light goes deeper rather than whiter because white is 1.02:1 on the paper. Casings, dot fills and halos use the same paper, so no stripes. Back to `background` on reveal. Not the only signal: the solid selected dot carries it under Increase Contrast | `placeTint = ThemeColor(light: 0xE8EBE1, dark: 0x252525, forest: 0x16241B)` | `--place-tint: light-dark(#E8EBE1, #252525)`, forest `#16241B`; `--color-place-tint`; the stage sets `--place-paper` to it while pending (`--color-place-paper: var(--place-paper, var(--background))`) |
| Answer | 049 target: 26 pt, 4 pt `ink` ring, paper fill; name in `mapLabelFont` (`.footnote`), `ink`, `mapHalo` 2 pt paper halo, beside the dot (right, else left, else above / below, inside the frame) | reuse `mapTarget`, `mapTargetRing`, `mapLabelFont`, `mapHalo` | `text-footnote`, same sizes |
| Pick (wrong) | The selected mark kept, receded: a solid `recededInk` dot, 16 pt, with a paper × (7 pt, 1.5 pt round caps) and the 3 pt halo; name `.footnote` in `secondaryInk`, same halo, placed on the side away from the answer's label. Never red: the rating is the user's judgement, not a verdict | `placePickCross: CGFloat = 7`, `placePickCrossWidth: CGFloat = 1.5` | same, `--color-ink-receded` |
| Result line | Centred under the map, `.subheadline`, `ink` for "Right", `secondaryInk` for "You picked Les Halles · 0.4 km away"; empty (row still reserved) when there was no pick | `placeResultFont = Font.subheadline` | `text-subheadline` |
| Landmarks | 049 place style (`mapPlaceFont`, uppercase, tracked, `secondaryInk`) from 3×, dropped on collision in server order, minus `hidden_places` | reuse `mapPlaceFont`, `mapPlaceTracking` | reuse `tracking-map-place` |
| Loading / error | Native `ProgressView` centred in the map's frame (the frame and hairline already drawn, so nothing jumps); error: `.footnote` `secondaryInk` "Couldn't load the map." + a bordered "Try again" button (`study.place.retry`) centred | | the app's spinner; `text-footnote` + the secondary button |
| Motion | Reveal framing: `Motion.standard` on the viewport; Reduce Motion: jump to the framing. Pan/zoom physics are the system's (`UIScrollView` deceleration) | | `prefers-reduced-motion`: no transition |
| Web | Same numbers in px. Cursor `grab` / `grabbing` on the map, `pointer` when a dot is within 22 px of the pointer; no hover styling on dots (nothing to give away) | | |

**Revealed names: diagonal sides (design-lead, second pass 2026-12-14, critic must-fix).** At a hub (Châtelet, 5
lines) none of right / left / above / below clears the tracks, and the fallback "right" lays the name and its
paper halo across line 1 (iOS) and lines 1 + 11 (web 1280), notching them. Change both clients' rule
(`PlaceMapViewport.swift`, `lib/placeMap.ts`), keeping every value token:
- Sides in order: right, left, above, below, then the four diagonals **upper-right, upper-left, lower-right,
  lower-left**. A diagonal box starts `placeLabelGap` (4) beyond the mark's outer edge horizontally (right of it for
  *-right, its trailing edge that far left for *-left), with the label's bottom edge (upper) or top edge (lower)
  `placeLabelGap` beyond the mark's outer edge vertically. The pick keeps "the side opposite the answer's first",
  diagonals included (upper-right ↔ lower-left).
- Take the first side that is inside the frame, clears the marks and names (`placeLabelClearance`) and clears every
  track; if none clears the tracks, take the side, among those inside the frame and clear of the marks and names,
  with the **least total track length under its box** (each segment clipped to the box grown by its half casing),
  first in order on ties. Only then the existing "first inside the frame", then "first side".
- Unit tests on both clients: the Paris fixture, Châtelet answered at 16× in the 390 phone frame and the 1280×800
  frame, gets a name box that touches no track (expected: upper-right); the least-overlap fallback picks the lower
  overlap on a synthetic case.
- Renders to re-check: the `wrong` and `gaveup` reveals on iOS and web 390 / 1280 / 1440.

`docs/design-system.md` gets a "Place map" entry from this table with 051b (design-lead), plus the gallery entries
(fitted, zoomed, right, wrong) in light, dark and forest.

### Pending: Inhale (design-lead 2026-12-17, owner's pick; replaces the background tint)

**Scope (owner, 2026-12-17): free pin placement only**, i.e. 056's place-it location cards, where a misclick is
easy because the user can tap anywhere. Station place cards (this spec) never pend: a dot tap reveals at once
(decision 7). The section stays here because 056 reuses it as is; "station dot" and "select" below read as "pin"
and "drop".

While a pick is pending (`isPlacePending`: a free pin on 056 location cards), the **whole
screen** draws in slightly toward the pick, like the screen behind a sheet, and breathes; the confirming tap lets
it go with a small overshoot, then the reveal reframes. Chosen over the tint because a 1.1:1 background step read
as "slightly grey", not "tap again"; the inhale says "held, waiting for you" and points at the pick. Blind critic:
Inhale 7.5 of four prototypes (round 1); tuned rounds 2–4 blind against it: the version below scored **7.5 vs 5**
(round 4), plus the critic's three must-fixes from that round (release overshoot, rim strength, inhale = breath
deepest). Prototype: design-lead scratch `final-make.py` (post-processed real renders); engineers build it natively,
not from video.

| Part | Decision | iOS (`DesignSystem`) | Web |
|---|---|---|---|
| What scales | The app's root content as one layer: toolbar, title, map, `study.reveal`, everything the user sees (the status bar stays system). Not the card alone: the whole-screen inset is what reads as "held" | a `PendingInhale` modifier on the study root (`.pendingInhale(anchor:isOn:)`, DesignSystem), applied by StudyFeature's root view | `.inhale` class on the app root `<div>` |
| Anchor | The pick's point on screen (station dot centre / pin centre), as a `UnitPoint` of the screen. The pick therefore never moves and the margin is narrowest on its side, which gives the shrink its direction; the confirming tap lands where the pin is (hit test unchanged). Moving the pick re-targets the anchor with `.spring(duration: 0.35, bounce: 0)`; after a pan / pinch while held, the anchor re-targets to the pick's new point (same spring) when the gesture ends, never during it | `UnitPoint(x: pick.x / screen.width, y: pick.y / screen.height)` | `transform-origin: <x>px <y>px` (viewport px) |
| Held scale | **0.968** at rest of the breath (0.963 deepest, 0.973 shallowest), uniform (an even scale, never a warp: critic round 2 rejected a pinch that squeezed the type) | `pendingInhaleScale: ClosedRange<CGFloat> = 0.963...0.973` | `--inhale-deep: 0.963`, `--inhale-shallow: 0.973` |
| Build | `.spring(duration: 0.35, bounce: 0)` from 1 **to 0.963, the breath's deepest point** (so the first inhale is never shallower than later breaths), settled by ≈ 0.4 s like a sheet presentation (no overshoot going in) | `.spring(duration: 0.35, bounce: 0)` | `transition: scale 350ms cubic-bezier(0.22, 1, 0.36, 1)` |
| Silhouette | The scaled screen is clipped to the display's own rounded shape; the radius ramps 0 → full over the first third of the build, the rim with it (no visible rounding at rest) | `ConcentricRectangle()` (iOS 26, follows the display corners; 55 pt on iPhone 17 Pro) | `border-radius: 55px` under 640 px wide, `16px` above (no device corners on desktop); `overflow: hidden` |
| Backdrop | Black behind the scaled screen in **every theme** (light, dark, forest): the same black the system shows behind a sheet's parent | `placeBackdrop = ThemeColor(light: 0x000000, dark: 0x000000, forest: 0x000000)` | `--place-backdrop: #000` on `<body>` while `.inhale` is on |
| Rim | Dark and forest: a 1 pt inside stroke on the silhouette in white 13 % (`placeRim`; ≥ 1.5:1 against the black, critic: white 8 % read 1.3:1 and the card disappeared), fading in with the build, so the inset reads against the black. Light: none (the light paper already separates). Increase Contrast: white 25 % | `.strokeBorder(Theme.placeRim, lineWidth: 1)` on the same shape; `placeRim` = white 13 % (dark, forest), clear (light); Increase Contrast white 25 % | `outline: 1px solid var(--place-rim); outline-offset: -1px` (an inside 1 px line that follows the corners) in dark/forest, `--place-rim` = `rgb(255 255 255 / .13)`; `prefers-contrast: more` → `.25` |
| Breath | While held, the scale breathes **0.963 ↔ 0.973** (0.968 ± 0.5 %, ≈ 3.5 pt at the top edge), ease-in-out sine, **period 3.6 s** (a resting breath), starting from the deep end when the build ends. Anchor unchanged | `PhaseAnimator` over `[0.963, 0.973]` with `.easeInOut(duration: 1.8)` | `@keyframes inhale-breath { from { scale: 0.963 } to { scale: 0.973 } }`, `1.8s ease-in-out infinite alternate`, `animation-delay: 350ms`; build transition ends on 0.963 |
| Tap affordance | While held, a ring around the pick says where to tap: 34 pt diameter, 1.5 pt stroke, `ink` at 40–55 % (≥ 3:1 on the paper at the low end, clearly above the coast: critic, 15 % was 1.04:1), breathing in phase with the screen: 55 % and 34 pt when the screen is deepest, 40 % and 36 pt (×1.06) when it is shallowest; fades in with the build, and on confirm it is replaced by the reveal's marks (fade out over 0.15 s). Reduce Motion: static at 55 %, 34 pt, together with the tint | `pendingRing: CGFloat = 34`, `pendingRingWidth: CGFloat = 1.5`, `ink.opacity(0.4...0.55)` | same in px, `--color-ink` at 40–55 %, `scale` 1 ↔ 1.06 on the same keyframes |
| Release (confirm) | On the confirming tap (or `study.reveal` with a pick): keyframes **current scale → 1.004 in 0.26 s ease-in-out, then `.spring(duration: 0.3, bounce: 0)` to 1.0** (overshoot ≈ 10 % of the travel, ≈ 1.5 pt at the top edge; settled ≈ 0.5 s after the tap). Ease-in-out so the first 100 ms don't collapse (a 70 ms snap read as abrupt; a 170 ms release with 21 % overshoot read springy); one overshoot, no wobble. Rim, radius and ring go to 0 over the first 0.26 s; the backdrop is covered as the screen passes 1.0 | `KeyframeAnimator`: `CubicKeyframe(1.004, duration: 0.26)` (ease-in-out tangents), `SpringKeyframe(1.0, duration: 0.3, spring: .init(duration: 0.3, bounce: 0))` | Web Animations: `[{scale: <current>}, {scale: 1.004, offset: .46, easing: "cubic-bezier(.45,0,.55,1)"}, {scale: 1, easing: "cubic-bezier(.22,1,.36,1)"}]`, 560 ms |
| Reframe | The reveal framing (decision 7, `Motion.standard`) starts **260 ms after the confirming tap**, at the overshoot's peak (180 ms in earlier notes, with a faster release), so the let-go reads before the map moves | `Task.sleep(for: .milliseconds(260))` in the view before animating the viewport (view state, not a reducer effect) | `setTimeout(…, 260)` |
| Cancel | Card change, skip, undo or leaving the screen while pending: back to 1 with `Motion.standard`, no overshoot, no haptic | | |
| Haptics | Select / move the pick: **light impact**. Confirm: **a firmer impact** at the release start. Nothing on cancel | `.sensoryFeedback(.impact(weight: .light), trigger: placePick)`; `.sensoryFeedback(.impact(weight: .medium, intensity: 1), trigger: confirmCount)` | `navigator.vibrate?.(10)` on drop, `(18)` on confirm (Android only; Safari ignores it) |
| Reduce Motion | No scale, breath, overshoot or backdrop. The pending signal is the background tint (`placeTint` cross-fade, the "Tint" row above, unchanged values) plus the static ring; reveal framing jumps (as before). Haptics unchanged | `@Environment(\.accessibilityReduceMotion)` | `@media (prefers-reduced-motion: reduce)`: no `.inhale` transform, the stage gets the tint class instead |
| VoiceOver | Unchanged (the inhale is visual only; accessibility labels and values as in "Accessibility identifiers") | | |

Gallery (`LA_CARTE_SCREEN=design-system`): "Pending inhale" held still (light, dark, forest) and the Reduce Motion
tint variant. QA screenshots of the held state are taken with animations settled (breath paused at 0.963 under
`-uiTesting`).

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
