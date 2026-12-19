# 056 — Places on a map: place a city or landmark on a map, or name the one marked

Status: ready
Owners: design-lead (design notes, short, first) ∥ api-engineer (056a) → ios-engineer (056b) ∥ web-engineer (056c),
against the contract below → code-reviewer → design-critic (implemented screens) → qa-validator (056d).
Touches: `api/src/la_carte_api/{geo.py (new),deck.py,models.py,rest.py,mcp_server.py}`, `api/src/la_carte_api/maps/`
(new, built data), `api/scripts/build_areamaps.py` (new), `api/tests/`, `ios/LaCarteKit/Sources/{APIClient,
DesignSystem,StudyFeature,NoteEditorFeature,DeckFeature}`, `web/src/{lib,state,components}`, `docs/architecture.md`
(done in this change), `docs/design-system.md` (design-lead, with 056b).
Depends on: 051 (place card: viewport, selected mark, "Pending: Inhale" and its Reduce Motion tint, Paris `NetworkMap`), 054 (place card layout: name + 470 pt
borderless map, answer row under the map). Merge 054 and 052 first: 056b/056c touch the same `PlaceMap*` files.
Design reference: 051's place card as polished by 054 (`docs/specs/054-place-card-polish.md`, its design notes and
renders), 049's paper map look (`docs/design/renders/049/final-map-chatelet-{front,revealed}-{light,dark,forest}.png`).

## Goal
The user learns where places are: cities of France (then of the world) and the landmarks of Paris. One new note type,
`location`, with two cards: **place it** (the name is shown, the user taps the spot on an unlabelled map) and **name
it** (a marker is shown on the map, the user says the name, then reveals and rates). Agents add them through
`add_notes` like any note.

## User decisions (owner, recorded here)
- 2026-12-16: "Learn French cities and even in the world. […] placed relatively randomly, but kind of near where it
  is, but without giving too much hint on the actual location on the map and having to place a city. Or the opposite,
  have to name it when you show where it is and I have to name it."
- 2026-12-16: "Besides a subway station, I might need to be able to place main areas, main things within Paris, like
  the Tour Eiffel, Arc de Triomphe, Parc des Princes, the main things that exist. Can you make it possible to add such
  cards?"
- 2026-12-17 (in-app feedback): "The tension thingy should only be when we freely place a point on a map. When
  there are pre-existing dots and you just select one of them, it should directly skip to the answer without asking
  for validation. Validation is only when you can easily misclick because you are on a free map and you can place
  anywhere." So the pending state ("Pending: Inhale") and the confirm tap belong to this spec's free pin only;
  051's station dots now reveal on the first tap (051 decision 7, amended).
- Earlier, on 051/054 (still binding): the map never prints names before the reveal; no hint beyond the map itself
  ("too much help"); not zoomed out too far; the block centred vertically.

## Decisions
1. **One note type `location`, ordinary directions.** Fields, in order: `name` (required, key), `position` (required,
   `"lat, lon"` in decimal degrees, stored normalised to 4 decimals, e.g. `"45.7640, 4.8357"`), `map` (required: one
   of `paris`, `france`, `world`). Two directions, the only allowed prompts: `name -> position + map` (the **place**
   card) and `position -> name + map` (the **name** card). No `directions` = both (as `basic`): the user asked for
   both; an agent passes one when the user wants only one. `map` as a prompt is refused. Unlike `station` this is a
   normal note: `add_notes`, `update_note`, `add_direction`, `remove_direction`, `delete_note` all work.
   Named `location`, not `place`, because `place` is already a station angle (051) and `MapPlace` a landmark label.
2. **No `kind` field.** Cities, landmarks and areas behave the same (a point, the map's radii), so a kind would change
   nothing on screen or in grading. Areas (a neighbourhood) are a point at their centre in v1; polygons are backlog.
3. **Duplicate key = `name` + `map`** (casefolded, trimmed): "Paris" on `france` and on `world` are two notes; a
   second "Lyon" on `france` is skipped. `NoteKind.key` becomes a tuple of field names (`("front",)`, `("name",)`,
   `("name", "map")`, station `("name",)`).
4. **Three fixed maps, server-defined, no per-user data** (`geo.MAPS`). "World" is a map, not separate code.

   | `map` | Extent a position must be in | Base layers | `start_km` | `right_km` / `close_km` | `max_zoom` |
   |---|---|---|---|---|---|
   | `paris` | the Paris metro frame, −1…1 (051 decision 5): Paris and its inner suburbs | 049/051 Paris base (water, parks, roads) + metro tracks in line colours; **no station dots, no landmark labels** | 3 | 0.3 / 0.9 | 16 |
   | `france` | mainland France and Corsica: lat 41.3…51.1, lon −5.2…9.6 | land (France and neighbours), sea, lakes, major rivers, country borders | 200 | 20 / 60 | 24 |
   | `world` | lat −60…85, any lon | land (countries), sea, large lakes, country borders | 2000 | 200 / 600 | 128 |

   `start_km` = half-width of the start view on the frame's shorter axis; `right_km` = 10 % of it, `close_km` = 30 %
   (one rule for every map, so a new map needs one number). No map draws any text before the reveal.
5. **Paris base = the metro map the user already studies, without stations.** Unlabelled, it is the reference the
   user knows; the 051 tracks orient them without naming anything. Station dots are left out (they would read as
   candidate answers) and so are the curated landmark labels (they *are* the answers: Eiffel Tower, Arc de Triomphe).
   Built from `transit.network_map("Paris metro")`, same frame, so a station's projected position equals its
   `NetworkMap` position.
6. **Projection** (all maps, both clients, server): equirectangular, `x = (lon − lon0)·cos(lat0) / deg_per_unit`,
   `y = (lat0 − lat) / deg_per_unit` (east, down), as 049. `paris`: the 051 frame's centre and scale. `france`: centre
   of the extent box, unit = half its longer side × 1.05 (051 rule). `world`: `lat0 = lon0 = 0`, `deg_per_unit = 180`.
   Base layers clipped to ±1.6 on both axes (051), so panning to the frame edge never runs out of map.
7. **Start view of a place card: near, never on.** The server picks the start centre per card and review:
   seed = SHA-256 of `"<card id>:<last_review ISO or empty>"`; `u1`, `u2` = its first two 32-bit words / 2³²;
   `hw = start_km / km_per_unit` (`km_per_unit = deg_per_unit · 111.195`); `θ = 2π·u1`, `f = 0.3 + 0.3·u2`. For
   `k` = 0…3: `c = target − f·hw·(cos(θ + kπ/2), sin(θ + kπ/2))`, clamped to −1…1 per axis; take the first `c` whose
   distance to the target stays within `[0.3, 0.6]·hw` (one always does: targets lie within ±0.96). The target is
   therefore always in the first view, 30–60 % of the way from the centre to the edge, in a direction that changes
   after each review (so the user can't learn "the answer is up-left"). The **name** card starts centred on the
   target, same `hw`. Geo viewports clamp the centre to −1…1 per axis (not 051's "map covers the view" rule: the
   base layers reach ±1.6). Zoom 1…`max_zoom`; start zoom `1 / hw` (fitted view = 1×, 051 decision 6).
8. **Place card flow: drop a free pin, then confirm it.** The only card with a pending state (owner 2026-12-17: a
   free map is where a misclick is easy; station dots reveal on one tap, 051). First tap anywhere on the map drops a pin
   (051's selected mark) and the screen goes pending (051 "Pending: Inhale", anchored at the pin); a tap elsewhere moves it; a tap within 22 pt of the pin ≥ 0.3 s
   after it was dropped or moved confirms (< 0.3 s: nothing); `study.reveal` confirms the pin or, without one, gives
   up. Pan and pinch never move the pin.
9. **Reveal and grading.** On reveal the map animates to frame the answer and the pin, then freezes. **Framing rule**
   (shared, both clients, AC 22): centre = 051 decision 7's (the box around answer + pin; the answer alone when right
   or no pin), then the geo centre clamp; `fitZoom` = the largest zoom that keeps that box 44 pt inside the left and
   right edges and 64 pt inside the top and bottom (clear of the 48 pt fade), clamped to 1…`max_zoom`;
   **`zoom = min(fitZoom, startZoom)`** with `startZoom = 1 / start.half_width`. The reveal may zoom out to fit the
   pin, never in past the start view: zooming in on the answer threw away the context the user had just oriented by
   (design-critic, 056 r1). The zoom the user reached while hidden does not count. The answer gets 049's
   target ring with the name; a pin that isn't "Right" stays as 051's pick mark (no name). The distance is the
   great-circle (haversine, R = 6371.0088 km) between the unprojected pin and the note's position. Result line under
   the map: `≤ right_km` "Right"; `≤ close_km` "Close · 34 km away"; farther "340 km away"; no pin: nothing.
   Distances: rounded to one decimal first; then < 10 km keeps the decimal ("0.4 km"), else whole
   km with a thousands separator ("1,250 km"), so 9.96 km is "10 km".
   **The rating stays the user's** (051 decision 7): the verdict is shown, nothing is pre-selected. Why: every card in
   the app is self-rated, a near miss deserves the user's judgement, and auto-rating would need a new flow. See open
   question 1.
10. **Name card.** The map, centred on the target at the start zoom, shows a marker there (049's target ring, no
    label); pan and pinch work while hidden (zoom out to orient), taps do nothing. No free text: the user says the
    name to themselves, taps `study.reveal`, the name appears in the answer row under the map (054's slot) and
    nowhere on the map (the marker already points at it; one answer, said once), then rates. Same as every other card in the app.
11. **Area maps are fetched once per `version`**: `GET /maps/{map}` returns `AreaMap`; the card carries only
    `geo = {angle, map, version, lat, lon, start}`. Clients cache maps in memory by `version` (051 pattern). The
    position is in the card (`fields.position` already exposes it); clients never draw it before the reveal on a
    place card.
12. **No bundled starter set.** Agents add places on request (`add_notes`; a new prompt `add_places`), checking
    coordinates they are sure of (a city's centre, a landmark's own point). A bundled set would need set machinery
    like `add_network` for content any agent writes in one call. QA uses the fixtures below. See open question 3.
13. **In the app**: a location note is read-only in the editor (like a station: name, map, position shown as
    "45.7640° N, 4.8357° E" (the stored 4 decimals, absolute values, `N`/`S`, `E`/`W`, `°` U+00B0), its cards
    "Place it" / "Name it", Delete); the Add sheet does not offer the type (no map picker in v1). The Cards filter
    (045) gains "Places".
14. **Text versions** (`Card.front` / `back`, for agents and `quiz_me`): place `Place on the map (France): Lyon` /
    `45.7640, 4.8357`; name `Name the place at 45.7640, 4.8357 (France)` / `Lyon`. Map display names: Paris, France,
    World.
15. **Old clients** skip an unknown note `type` (039 AC 27): builds before 056b/056c show no location card. Release
    rule as 051: merge 056a/b/c together, then the version tag.

## User stories
- A card reads "Lyon" above a map of south-eastern France (no names); I pinch out a little, tap near the Rhône below
  Burgundy, the screen draws in around my pin, I tap the pin again: Lyon is ringed and named, my pin sits beside it, "Close · 34 km
  away"; I tap Got it.
- A card shows Paris (Seine, parks, metro lines, no names) with a ring on the left bank by the river; I say "Eiffel
  Tower", tap Show answer, "Eiffel Tower" appears beside the ring and under the map; I rate.
- I tell my agent "add the 30 biggest French cities, both ways" and "add the main Paris landmarks"; it calls
  `add_notes` with `location` notes on `france` and `paris`, and tells me how many new cards wait.

## Acceptance criteria
| # | Criterion (observable) | Validated by |
|---|---|---|
| | **API (056a)** | |
| 1 | `add_notes([{type: "location", fields: {name: "Lyon", position: "45.764,4.8357", map: "france"}}])` makes one note with `position` "45.7640, 4.8357" and 2 cards: `["name"]` → `["position", "map"]` and `["position"]` → `["name", "map"]`; with `directions: [{prompt: ["position"]}]` only the name card | unit (pytest) |
| 2 | Refused with exactly the texts in "Validation texts", nothing saved (all or nothing): position not two numbers; lat/lon outside ±90/±180; outside the map's extent (Lyon on `paris`; Fort-de-France on `france`); unknown map; a missing required field; prompt `map`; REST 422, MCP `ToolError` | unit |
| 3 | Duplicates: adding Lyon/`france` again is skipped (returned in `skipped`); Lyon/`world` is added; `update_note` changing `position` or `map` re-validates | unit |
| 4 | A location card's `geo` (contract below): `angle` place/name by prompt, `map`, `version` = that map's, `lat`/`lon` from the note; `transit` null; every other type's `geo` null | unit |
| 5 | Start view (decision 7): for the fixture notes and 200 synthetic card ids on each map, the place card's `start` lies within −1…1 and its distance to the projected target is within [0.3, 0.6]·`half_width`; two reads give the same `start`; after a review it changes; the name card's `start` = the projected target | unit |
| 6 | `GET /maps/france` → 200 `AreaMap`: `land` ≥ 1 polygon containing projected Paris, `rivers` ≥ 4 polylines, `borders` ≥ 1, `tracks` / `parks` / `roads` empty, `max_zoom` 24, `start_km` 200, `right_km` 20, `close_km` 60; coordinates ≤ 4 decimals within ±1.6; ≤ 350 KB raw, ≤ 120 KB gzipped; `version` stable across calls and restarts and equal to the cards' | unit |
| 7 | `GET /maps/paris`: `tracks` cover the 16 lines with their colours, `water` ≥ 1 polygon, no field holds a station or landmark name (the JSON contains neither "Châtelet" nor "Eiffel"); projecting Châtelet's bundle lat/lon gives its `NetworkMap` x/y within 0.0002; ≤ 500 KB raw, ≤ 160 KB gzipped | unit |
| 8 | `GET /maps/world`: ≥ 150 land polygons, `max_zoom` 128; ≤ 600 KB raw, ≤ 200 KB gzipped. `GET /maps/mars` → 404; no token → 401 | unit |
| 9 | Text versions (decision 14) for Lyon's two cards and the Eiffel Tower's place card ("Place on the map (Paris): Eiffel Tower") | unit |
| 10 | `GET /notes?type=location` and `find_notes(type="location")` return only location notes; MCP `INSTRUCTIONS`, `add_notes` / `NoteCreate` descriptions and the `add_places` prompt contain the texts in "Agent texts" | unit |
| | **iOS (056b) and web (056c)** | |
| 11 | Hidden place card: the name (`study.geo.name`) above the map (`study.geo`) in 054's layout; the map at the card's `start` (centre and zoom `1 / half_width`) with the map's base layers and **no text anywhere on it**, no marker; `study.reveal` below; while the area map loads `study.geo.loading`, on failure `study.geo.retry` (refetches) | UI (both) + unit (load/retry) |
| 12 | Pinch / drag (web: also wheel at the pointer, `+` / `-`) zoom 1…`max_zoom` and pan, centre clamped to −1…1; `study.geo` value "Zoom <n>%" (start = 100 × start zoom) | UI (both) + unit (viewport) |
| 13 | A tap on the map drops `study.geo.pin` at the tap (centre within 2 pt) and the screen goes pending: 051's Inhale, anchored at the pin, with the 34 pt ring around it (Reduce Motion: `placeTint`, no scale); no request is sent; a tap elsewhere moves it; pan / pinch never move it | UI (both, light + dark) + unit |
| 14 | A tap within 22 pt of the pin ≥ 0.3 s after it was placed reveals; < 0.3 s does nothing (unit with a controlled clock; UI: `doubleTap()` leaves the card hidden with the pin) | unit + UI |
| 15 | Pin on Lyon's projected point, confirmed: `study.geo.answer` at the target labelled "Lyon", `study.geo.result` "Right", no `study.geo.pick`, pending state off, map frozen (pan / pinch / tap change nothing) | UI (both) |
| 16 | Pin ≈ 40 km from Lyon: "Close · <d> km away"; ≈ 150 km: "<d> km away"; both show `study.geo.pick` and `study.geo.answer` inside the frame (decision 9 framing), at a zoom ≤ the start zoom; `d` matches the shared fixture's haversine ± 0.5 km | UI (both) + unit (framing, text) |
| 17 | `study.reveal` with a pin confirms it (as #15/#16); without one: the answer framed and named, `study.geo.result` empty | UI + unit |
| 18 | Hidden name card (Brest): `study.geo.marker` at the frame centre (± 2 pt) at the start zoom; the name appears nowhere (screen, accessibility tree, web DOM); pan / pinch work; a tap on the map changes nothing | UI (both) |
| 19 | Name card revealed: "Brest" in the answer row (`study.back`) and no text on the map; the marker is `study.geo.answer` (label "Brest"); map frozen; rating row shown | UI (both) |
| 20 | Rating unchanged on both angles: the user's rating is sent (`POST /cards/{id}/review`), nothing pre-selected; the next card starts at its own `start` with no pin | UI + unit |
| 21 | Area maps are fetched once per `version`: two consecutive `france` cards make one `areaMap` request | unit |
| 22 | Pure geo model, identical on iOS and web on the shared fixtures (`api/tests/fixtures/geo/`): project / unproject, haversine, verdict and distance text, start viewport from `start`, pin hit test, reveal framing (decision 9: zoom never above the start zoom) | unit (both) |
| 23 | Paris map cards (Eiffel Tower place, Arc de Triomphe name): Seine, parks, roads and coloured metro tracks; no station dots, no labels | UI (both, screenshot) |
| 24 | World place card (Tokyo): land, sea and borders; pin and reveal work at the world scale ("Right" on Tokyo's point) | UI (both) |
| 25 | Gestures as 051 decision 8 on both angles: hidden, a long press on the map opens the app-section Study menu and drops no pin; revealed, a double tap opens the quick report, a long press the full menu; the left-edge swipe shows the past card | UI (regression) |
| 26 | Editor: a location note opens read-only (`editor.location`): name, map ("France"), position "45.7640° N, 4.8357° E" (decision 13), cards "Place it" / "Name it"; Delete removes it; the Add sheet's type choice is unchanged (no location) | UI (both) + unit |
| 27 | The Cards filter (045) offers "Places" and shows only location notes; a row shows the name and the map's display name | UI (both) |
| 28 | `DecodingTests` / `decoding.test.ts` decode real location `Card`s (both angles), a `Note`, and the `france` and `paris` `AreaMap`s; a card without `geo` still decodes | unit |
| 29 | Light, dark, forest: land, sea, borders, rivers, pin, marks and labels in tokens; metro line colours unaltered | UI (screenshot) |
| 30 | Station cards (strip, map, lines, place) render and behave as before, with 051's amended place flow (2026-12-17): one tap on a station dot reveals at once, no pending state (no Inhale, no `placeTint`), no `study.place.selected` | UI (regression) |

## Screens & states
iOS light + dark under `qa/screenshots/<run>/`, web 390 + 1280 light under `…/web/`.
- `study-geo-place-front` (Lyon), `study-geo-place-pinned` (Inhale held around the pin, settled; also forest, iOS), `study-geo-place-right`,
  `study-geo-place-close`, `study-geo-place-far`, `study-geo-place-gaveup`.
- `study-geo-name-front`, `study-geo-name-revealed` (Brest).
- `study-geo-paris-place-front` (Eiffel Tower), `study-geo-paris-name-revealed` (Arc de Triomphe).
- `study-geo-world-front`, `study-geo-world-right` (Tokyo).
- `study-geo-loading`, `study-geo-error` (iOS light only).
- `editor-location`, `deck-filter-places`.
- Regression (AC 30): `study-place-wrong` (Châtelet card, straight after one tap on a neighbouring dot: revealed, no
  pending frame in between).

## API changes (056a)
**Note type** `location` (`NoteType`, `deck.NOTE_TYPES`): fields `("name", "position", "map")`, required all three,
key `("name", "map")`, default directions both, allowed prompts `name`, `position` (`NoteKind.prompts`, new; `None`
= any field, as today). `deck` validates through `geo.parse_position` / `geo.check_on_map` and stores the normalised
position. No table or column change, no migration.

**Card.** `CardRead` gains `geo: Geo | null` (location cards only).
```json
"geo": {"angle": "place", "map": "france", "version": "5d1e0c9a7b42",
        "lat": 45.764, "lon": 4.8357,
        "start": {"x": 0.284311, "y": 0.009871, "half_width": 0.33433}}
```
`Geo {angle: "place" | "name", map: str, version: str, lat: float, lon: float, start: GeoStart}`,
`GeoStart {x: float, y: float, half_width: float}` (units of the map's frame, 6 decimals; decision 7).

**New endpoint** `GET /maps/{map_id}` (auth as `/notes`; unknown id 404) → `AreaMap`:
```json
{"id": "france", "version": "5d1e0c9a7b42", "name": "France",
 "lat0": 46.2, "lon0": 2.2, "deg_per_unit": 5.38,
 "max_zoom": 24, "start_km": 200, "right_km": 20, "close_km": 60,
 "land": [[["…"]]], "water": [[["…"]]], "rivers": [["…"]], "borders": [["…"]],
 "parks": [], "roads": [],
 "tracks": [], "lines": [],
 "attribution": "Made with Natural Earth."}
```
- Polygons: rings of flat x, y (first outer, even-odd, as 049's `MapBase`); polylines: flat x, y. `land` = one
  polygon per land mass (countries dissolved); borders come only from `borders` (land borders, not coasts).
  `tracks`: `[{lines: ["1", "4"], points: [x, y, …]}]` (Paris: each 051 edge with its endpoints, shared edges' lines
  side by side as 051); `lines`: `TransitLine`s in network order (Paris), else empty.
- `version`: first 12 hex characters of the SHA-256 of the JSON without `version`; cached (`functools.cache`).
- Data: `france` and `world` are built by `api/scripts/build_areamaps.py` from Natural Earth (public domain; 10m
  countries, lakes and rivers with scalerank ≤ 6 plus the Saône, Doubs and Dordogne, joined and smoothed, for `france`; 50m countries and lakes for `world`), simplified to
  the caps in AC 6/8, written to `api/src/la_carte_api/maps/{france,world}.json` (committed) with
  `maps/SOURCES.md`. `paris` is built at runtime from the Paris bundle and base map (attribution = 049's).
- `geo.py` (new): `MAPS`, `project`, `unproject`, `parse_position`, `check_on_map`, `start_view(card, note)`,
  `card_geo(card, note)`, `area_map(map_id)` (cached). `rest.py`: the endpoint. `deck._card_read` fills `geo` and the
  text versions.

**Validation texts** (`InvalidNote`, exact; they name fields, never values):
- format: `Field 'position' must be "lat, lon" in decimal degrees, e.g. "45.7640, 4.8357".`
- range: `Field 'position' is not a point on Earth: lat -90 to 90, lon -180 to 180.`
- extent: `Field 'position' is outside the <map> map (<extent>).` with `<extent>` = "Paris and its inner suburbs" /
  "mainland France and Corsica" / "latitudes 60°S to 85°N".
- map: `Field 'map' must be one of: paris, france, world.`
- prompt: `Direction <shown>: a location's prompt is name (place it on the map) or position (name it).`

## Agent texts (056a, `mcp_server.py` / `models.py`)
- `INSTRUCTIONS`, a new bullet after `person`: "- location: a place to find on a map: name (required), position
  (required, \"lat, lon\" in decimal degrees, e.g. \"45.7640, 4.8357\"), map (required: paris, france or world).
  Directions: name -> position (the app shows the name, the user taps the spot on an unlabelled map) and position ->
  name (the app marks the spot, the user names it). No directions = both. Use coordinates you are sure of (a city's
  centre, a landmark's own point); the position must lie on its map (paris: Paris and its inner suburbs; france:
  mainland France and Corsica; world: 60°S to 85°N). Duplicate key: name + map."
- `INSTRUCTIONS` prompts list: add `add_places`.
- `NoteCreate.type`: "basic, person or location."; `fields`: append "location: name, position (\"lat, lon\"), map
  (paris, france or world), all required."
- New prompt `add_places(text, map, directions=None)`: "Add location notes on the <map> map for: <text>. Check
  `find_notes(type=\"location\")` first. Give each place its public name in English as commonly written (e.g. \"Eiffel
  Tower\", \"Lyon\") and coordinates you are sure of, to 4 decimals; skip any you are unsure of and say so. Directions:
  <given, or 'ask the user: place it, name it, or both'>. Add them in one `add_notes` call and tell the user how many
  new cards wait (`new`)."

## TCA shape (iOS, 056b)
No new feature module; the map is a `DesignSystem` view, the state lives in `StudyFeature` (051 pattern).
- **APIClient**: `NoteType.location` (fields `["name", "position", "map"]`); `Card.geo: Geo?`; `Geo`, `GeoStart`,
  `AreaMap`, `AreaTrack`; `areaMap: @Sendable (_ id: String) async throws -> AreaMap` (`GET /maps/{id}`).
  `InMemoryAPIClient`: launch env `LA_CARTE_API=mock-geo` serves `[Note].geoFixtures` (below) in that order and the
  056a map fixtures, counting `areaMap` requests (AC 21).
- **DesignSystem**: `GeoMap(map:viewport:pin:answer:answerName:marker:)` drawing land, water, rivers, borders, parks,
  roads and tracks in one `Canvas` (051's base and track drawing reused), names as SwiftUI `Text` after reveal only.
  `PlaceMap.Viewport` gains `maxZoom` (default `placeMaxZoom`) and a clamp mode (geo: centre within −1…1).
  `GeoMath` (pure, AC 22): `project`, `unproject`, `haversineKm`, `verdict(map:target:pick:) -> String?`,
  `startViewport(start:size:)`. Gestures as 051/054; frame `.mapCardFrame()` (Design notes, revision 1). Gallery: France front, pinned,
  close; Paris name; world front.
- **StudyFeature State**: `geoPin: GeoPoint?` (unit x, y), `geoPinnedAt: Date?`, `areaMaps: [String: AreaMap]` (by
  `version`), `areaMapFailed = false`. `isPlacePending` = `geoPin != nil && !isRevealed` (the only pending state: station cards never pend since
  2026-12-17).
  Reset pin fields when the current card changes. The viewport is view state (`@State`, reset per card id, set to
  the framing on reveal), as 051.
- **Actions**: `geoMapTapped(GeoPoint)` (drop or move the pin; guards as 051's `placeStationTapped`: studying, a
  hidden place-angle location card, not editing, nothing in flight), `geoPinTapped` (≥ 0.3 s since `geoPinnedAt` →
  the `revealTapped` path, else nothing), `areaMapResponse(version: String, Result<AreaMap, any Error>)`,
  `areaMapRetryTapped`. The view hit-tests (22 pt) and sends one or the other. `revealTapped` unchanged (the pin
  stays as the confirmed pick); `cardTapped` no-op on location cards. The fetch effect runs when the current or next
  queued card has a `geo.version` not in `areaMaps` (cancellable by version, no duplicate in flight).
- **Dependencies**: `apiClient`, `date` (both existing). **Delegate actions**: none.
- **StudyCardView**: `case .location` → 054's place-card layout: place angle = name + `GeoMap`, answer row = result
  line; name angle = `GeoMap` with the marker (no title above the map; the pair centred as 054), answer row = the
  name in the card's answer style.
- **NoteEditorFeature**: read-only location view (as `stationSections`): name, map display name, position, cards
  "Place it" (`["name"]`) / "Name it" (`["position"]`), Delete. `defaultDirections` / `requiredFields` cover
  `.location`; the Add sheet keeps basic / person only.
- **DeckFeature**: `filterName` "Places"; row subtitle = the map's display name.
- Past card (038): the revealed card framed on the answer, no pin.

## Web (056c)
`types.ts` (`noteFields.location`, `Geo`, `GeoStart`, `AreaMap`, `AreaTrack`; `Card.geo`), `api.ts`
(`areaMap(id)`), `decoding.test.ts`; `lib/geoMap.ts` (pure: same functions and fixtures as iOS `GeoMath`, vitest
for AC 22; reuses `lib/placeMap.ts` viewport with `maxZoom` and the geo clamp); `components/GeoMap.svelte` (one
inline SVG as `PlaceMap.svelte`: layers in a `<g transform>`, `vector-effect="non-scaling-stroke"`, pin and marks in
screen space, no text in the DOM before the reveal); `components/LocationCard.svelte` (054 layout, both angles);
`state/study.svelte.ts` (`geoPin`, `geoPinnedAt`, `areaMaps` by version, `pinAt(point)`, `reveal()` keeps the pin);
`lib/keys.ts` (`+` / `-` also on a hidden location card); `NoteEditor.svelte` read-only location view; the Cards
filter "Places". Same test ids as iOS; web adds `data-x` / `data-y` (unit coords) on `study.geo.pin`.

## Fixtures (056a commits them from real responses; content = public facts)
`api/tests/fixtures/geo/`: `france.json`, `paris.json`, `world.json` (`AreaMap`s), `cards.json` (location `Card`s,
in this order, each its own note and one direction): Lyon place (`france`, 45.7640, 4.8357), Brest name (`france`,
48.3904, −4.4861), Eiffel Tower place (`paris`, 48.8584, 2.2945), Arc de Triomphe name (`paris`, 48.8738, 2.2950),
Tokyo place (`world`, 35.6762, 139.6503); `taps.json`: a table of (map, frame, viewport, tap point) → unit point,
distance and verdict text for AC 22.

## Accessibility identifiers
iOS `accessibilityIdentifier` = web `data-testid`.
- `study.geo`: the map. Value "Zoom <n>%". Label before reveal: "Map of France" / "Map of Paris" / "World map"
  (never the answer).
- `study.geo.name`: the place's name above the map (place angle).
- `study.geo.pin`: the user's pin while hidden, label "Your pin".
- `study.geo.marker`: the marked spot on a hidden name card, label "Marked place".
- `study.geo.answer`: the true position after reveal, label = the name. `study.geo.pick`: the pin after reveal when
  not "Right", label "Your pin". `study.geo.result`: the result line.
- `study.geo.loading`, `study.geo.retry`: loading and error states.
- `editor.location`, `editor.location.position`, `editor.location.map`, `editor.location.cards` (rows).
- Reused: `study.card`, `study.front`, `study.back`, `study.reveal`, `study.rate.*`, the 045 filter ids.
UI tests compute a target's screen point from the fixture: `p = project(lat, lon)`, `z = 1 / start.half_width`,
`s = min(w, h) / 2` of `study.geo`'s frame, point = `(midX + (p.x − start.x)·z·s, midY + (p.y − start.y)·z·s)`;
offsets in km via `km_per_unit`. No VoiceOver or text-size tests (owner rule until release).

## Design notes (design-lead, 2026-12-16)
Base: 051's place card as polished by 054 revision 3 (owner-approved): the 470 pt borderless map, the name + map
pair centred in the stage and lifted 8 pt, the answer row hanging 24 pt under the map, no hint on the question side.
Everything below adds to that. **One change to the frame (revision 1, after design-critic's 3/5 on the first web
renders):** a geo map runs the **full width of the screen / window** (no 24 pt column inset), 470 pt tall as 054, and
fades to the paper over **48 pt at the top and bottom only**, no fade at the sides. Why: on sea views the sea fill
inside a 24 pt feather on all four sides read as a blue box, i.e. the border the owner rejected in 054; leaving
through the screen edges the sea reads as "more map", as in Apple Maps. Everything 054 approved stays: the block
centred vertically (not pushed up), no border, no hairline, no radius. The left 20 pt strip stays the past-card edge
swipe (038, AC 25): a drag starting there is the swipe, not a pan. iOS: one modifier `.mapCardFrame()` (full width,
`mask` of a vertical `LinearGradient` clear → opaque over `Theme.Station.mapCardFade` = 48 at both ends); web one
class, the same mask in px. Fade under Reduce Motion / Increase Contrast: unchanged (it is static).
**054's station place card follows** (same modifier), so both map cards look the same; it is a change to an approved
screen, so design-lead runs the blind A/B (current 054 vs full width) on the 056b renders first, and if it does not
clearly win the station card keeps 054's frame and only geo maps use `.mapCardFrame()`. **No text, dot or mark on
any base map before the reveal**: the map's own shapes (coasts, borders, rivers, the Seine, the metro lines) are the
only orientation. design-lead adds a "Geo map" section to `docs/design-system.md` (next to "Place map") with 056b.

**Size curve.** 051's `placeSize`, with the map's own top: `t = log2(z) / log2(max_zoom)` (Paris 16, France 24, World
128), so a stroke has the same weight at the same relative depth on every map. Start zooms (`1 / half_width`): Paris
≈ 4.6× (t ≈ 0.55), France ≈ 3.0× (t ≈ 0.35), World ≈ 10× (t ≈ 0.47). iOS: `Theme.Station.placeSize(_:zoom:maxZoom:)`
(default `placeMaxZoom`, so 051/052 callers are unchanged); web: `placeSize(range, zoom, maxZoom = PLACE_MAX_ZOOM)`.

| Part | Decision | iOS (`Theme.Station`) | Web |
|---|---|---|---|
| Land (france, world) | The card's paper: `background`, `placeTint` while a pin is pending (051 rule: land, halos and the pin's halo share the one paper, no stripes). Land polygons are filled, not stroked: a country's edge is drawn only where `borders` says so, so coasts have no line (the land/sea step is the coast, as Apple Maps) | paper = current card paper | `fill="var(--color-place-paper)"` |
| Sea and lakes (france, world) | New token `mapSea`, one step deeper than 049's `mapWater`: light `#C2D6E2`, dark `#263846`, forest `#18393A`. Why not `mapWater`: against the pending tint it falls to 1.09:1 light, 1.13 dark, 1.04 forest, so the coast vanishes the moment the user drops a pin. `mapSea` keeps 1.43 / 1.44 / 1.44:1 on `background` and 1.24 / 1.27 / 1.29:1 on `placeTint`, with the blue hue on top of that. Drawn as one fill of the whole canvas (the sea is "not land"), then land, then lakes (`water`) in `mapSea` on top. It leaves through the screen's sides and fades into the paper over the 48 pt top and bottom fade (frame above), so it never reads as a box. No wrap at the antimeridian in v1: past x = ±1 the world map is sea | `mapSea = ThemeColor(light: 0xC2D6E2, dark: 0x263846, forest: 0x18393A)` | `--map-sea: light-dark(#C2D6E2, #263846)`, forest `#18393A`; `--color-map-sea` |
| Rivers (france) | Own token `mapRiver` (revision 1: in `mapSea` a 1.5 pt line was 1.43:1 light and 1.44:1 forest, near invisible in dark/forest; a line needs more contrast than a fill). Light `#8AAEC4`, dark `#4A6C88` (3.1:1 on `background`, 2.8:1 on `placeTint`; was `#3E5A70`, 2.4 / 2.1:1), forest `#2F6461`: same blue family as the sea, ≥ 2.2:1 on `background` and ≥ 1.9:1 on `placeTint` in every theme, still quieter than borders (2.6 / 5.0 / 5.6). Round caps and joins, 1 → 2.5 pt on the curve (≈ 1.5 pt at France's start): visible enough to orient by ("near the Rhône"). Under the borders. Lakes stay `mapSea` fills; Paris's Seine stays `mapWater` (a fill) | `mapRiver = ThemeColor(light: 0x8AAEC4, dark: 0x4A6C88, forest: 0x2F6461)`; `placeRiver: ClosedRange<CGFloat> = 1...2.5` | `--map-river: light-dark(#8AAEC4, #4A6C88)`, forest `#2F6461`; `--color-map-river`; `PLACE_RIVER` |
| Borders (france, world) | Land borders only, `secondaryInk` (2.6:1 light, 5.0 dark, 5.6 forest on paper), solid, round joins, 0.5 → 1.5 pt (≈ 0.85 pt at France's start, ≈ 1 pt at World's). Solid, not dashed: at these widths a dash reads as noise. Above rivers and lakes. Increase Contrast: `ink` | `placeBorder: ClosedRange<CGFloat> = 0.5...1.5` | `PLACE_BORDER`; `--color-ink-secondary` (`prefers-contrast: more`: ink) |
| Paris base | 051's base exactly, on the paper (no land, no sea fill: `land` is empty): the Seine and lakes in `mapWater`, parks `mapPark`, roads `mapRoadColor` on `placeRoad` (0.75 → 3), so the user sees the map they already study on station cards | reuse | reuse |
| Paris tracks | 051's lines, unaltered colours, `placeStroke` 2 → 5 with the paper casing `placeCasing`, shared edges side by side (049 rule), round caps at the termini. **No station dots, no roundels, no line numbers, no landmark labels**: a dot would read as a candidate answer, a label *is* one. A junction of lines is still visible (it is geography, not a name) | reuse; the drawing skips the dot pass | reuse; no dot `<g>` |
| Draw order | sea → land → lakes/water → parks → roads → rivers → borders → tracks (casing, then lines) → pin / marker / marks → (revealed) names. One `Canvas` (iOS) / one SVG `<g transform>` (web); marks and names in screen space, sizes fixed | | |
| Pin (place, hidden) | 051's selected mark at the tap point: solid `ink` dot 16 pt, 3 pt halo in the current paper, fixed size; appears with scale 0.6 → 1 + fade (`Motion.standard`; Reduce Motion: fade only); moving it fades the old one out and the new one in; haptics per 051 "Pending: Inhale" (light impact on drop and move, a firmer one on confirm). A dot, not a teardrop pin: the tapped point is its centre, no tip to guess. Confirm target 22 pt radius (decision 8) | reuse `placeSelected`, `placeSelectedHalo` | reuse |
| Pending | 051's "Pending: Inhale" (2026-12-17, replaces the tint; see "Pending on a location card" below) while `geoPin != nil` and hidden. Reduce Motion: 051's `placeTint` on the whole card, back to `background` on reveal | reuse | reuse |
| Marker (name, hidden) | 049's target ring at the target: 26 pt, 4 pt `ink` ring, paper fill, fixed size, **no label**, at the frame centre at start and moving with the map while the user pans or pinches. It *is* the answer mark: on reveal only the name fades in beside it (nothing moves, nothing swaps). Not `accent`: pink is for small amounts and would read as a status | reuse `mapTarget`, `mapTargetRing` | reuse |
| Answer (revealed) | Place card: the same target ring + its name (it tells the ring from the pick). Name card: the ring only, **no label** (revision 1: the name was shown twice; the answer row under the map is the card's answer, as on every card, and the marker already points). Place card label: `mapLabelFont` (`.footnote`) `ink`, `mapHalo` 2 pt paper halo, placed by 051's side order (right, left, above, below, then the four diagonals), clear of the pick and, on Paris, of the tracks. Ring: scale 0.6 → 1 + fade on a place card (`Motion.standard`, Reduce Motion: fade), already there on a name card (nothing on the map changes on its reveal); label: fade | reuse | reuse |
| Pick (revealed, not "Right") | 051's pick mark: `recededInk` dot 16 pt, paper × (7 pt, 1.5 pt round caps), 3 pt halo, **no name** (the pin has none). On "Right" the pin fades out as the ring comes in (AC 15: no pick). Never red | reuse `placePickCross`, `placePickCrossWidth` | reuse |
| Reveal framing | Decision 9's rule: margins 44 pt left/right, 64 pt top/bottom (48 pt fade + 16), `zoom = min(fitZoom, startZoom)`, so a near pick pans without zooming in and a far one zooms out to fit. `Motion.standard`; Reduce Motion: jump. The answer alone when right or no pin (then: centred on it at the start zoom) | `GeoMath.revealViewport` | `lib/geoMap.ts` `revealViewport` |
| Result line (place) | 054's answer row with no roundels: one line, centred, `placeAnswerGap` (24) under the map, `.subheadline`. "Right" in `ink`; "Close · 34 km away": "Close" in `ink`, " · 34 km away" in `secondaryInk`; "340 km away" all `secondaryInk`; no pin: empty. The verdict word carries the result, the number is its detail; no colour, no icon, no score (the rating stays the user's). Fades in on reveal (`Motion.standard`). Text exactly as decision 9 (`1,250 km`, `0.4 km`) | `placeResultFont` | `text-subheadline`; `--color-ink-secondary` |
| Answer row (name) | The name in `.cardAnswer` (`.title2`, 22) `ink`, centred, up to two lines, in the same slot (24 pt under the map), fading in on reveal. The pair on this angle is the map alone (no title above it, no "Name this place" either: the marker asks the question), centred and lifted 8 pt as 054, so the map sits about 27 pt higher than on a place card (half the name + gap) | `CardFont.cardAnswer` (as a basic card's answer) | `text-title2` |
| Loading / error | 051/054: spinner alone centred in the map's slot; error text + "Try again" (`study.geo.retry`). No sea fill until the map is loaded (a blue box with no land would read as "the answer is at sea") | | |
| Web | Same numbers in px; cursor `grab` / `grabbing`, `crosshair` while hovering the map of a hidden place card (any point is a valid pin), `pointer` within 22 px of the pin | | |

Contrast check (WCAG ratio, computed): `mapSea` vs `background` 1.43 / 1.44 / 1.44, vs `placeTint` 1.24 / 1.27 /
1.29 (light / dark / forest); `mapRiver` vs `background` 2.24 / 2.40 / 2.67, vs `placeTint` 1.95 / 2.12 / 2.39, vs
`mapSea` at a mouth 1.57 / 1.67 / 1.85; borders `secondaryInk` vs `mapSea` are never adjacent (land borders only). Line colours
keep 039's 1.5:1 floor rule on the paper.

**Gallery** (`LA_CARTE_SCREEN=design-system`, 056b): France front (Lyon start), France pinned (tinted), France close
(revealed, pick + answer), Paris name (Arc de Triomphe marker, hidden and revealed), World front (Tokyo), each in
light, dark and forest.

**Review.** design-critic judges the implemented screens (AC list "Screens & states") against 054's approved place
card and Apple Maps' muted style; brand-new card type, so no blind A/B. First checks: coast readable while tinted
(all three themes), rivers visible at France's start, no text or dot anywhere on a hidden card. Revision 1 checks: no
blue box on the Tokyo front (sea leaves at the sides, fades top and bottom), reveal never zooms in past the start,
rivers readable in dark and forest, one "Brest" on the name card.

### Revision 2 (design-lead, 2026-12-17): a line map in the metro language
Owner feedback on revision 1: no crisp line around the map, it should fade in; and "the lines are too precise, same
aesthetic as the Metro lines". **This replaces revision 1's frame and the Sea, Rivers and Borders rows above for
france and world.** Paris (051's base, tracks) is unchanged apart from the frame. Blind A/B vs the previous line-map
proposal (thin grey coasts, even fade): proposed **4/5** vs **2/5** (design-critic, round 8; earlier rounds at
3–3.5 drove the fixes below).

| Part | Decision | iOS (`Theme.Station`) | Web |
|---|---|---|---|
| Frame | Full width, 470 tall as before, fading to the paper **on all four sides**: 80 pt top and bottom, `clamp(48, 10 % of width, 112)` left and right. Two nested masks (vertical, then horizontal), not one composited mask (WebKit ignored `mask-composite` in our renders: the sides stayed hard on desktop). No border, radius or fill | `.mapCardFrame()`: a vertical `LinearGradient` mask (`mapCardFadeY` = 80) around a horizontal one (`mapCardFadeX` = min(max(48, 0.1·w), 112)) | `geo-fade` as two nested wrappers: `linear-gradient(to bottom, transparent, #000 80px, #000 calc(100% - 80px), transparent)` and `linear-gradient(to right, transparent, #000 clamp(48px, 10%, 112px), #000 calc(100% - clamp(48px, 10%, 112px)), transparent)` |
| Sea and land | **No fills.** Land and sea are both the paper: any tone spanning the frame read as a feathered box under the fade (tried 3–7 % land tints and a 40 % sea tint). The coast line alone says where the water is | no `mapSea` canvas fill on geo maps | no sea `<rect>` |
| Coast | The one strong line, like a metro line. New token `mapCoast` light `#6E93AC`, dark `#86ABC6`, forest `#6A9C97` (3.1 / 7.2 / 5.8:1 on `background`, 2.7 / 6.3 / 5.2 on `placeTint`), **2.75 pt visible, fixed** (not on the size curve: the critic read curve-scaled weights as two styles), round joins. Only the outer edge of land, never a shared country edge. Drawing rule (no new data needed): stroke every land ring at 2 × 2.75 = 5.5 pt, then fill every land ring with the paper on top, so only the sea-side half shows. Land is one polygon per land mass (countries dissolved, feat/056 6674816), so there are no shared edges and every land ring edge is a coast | `mapCoast = ThemeColor(light: 0x6E93AC, dark: 0x86ABC6, forest: 0x6A9C97)`; `geoCoast: CGFloat = 2.75` | `--map-coast: light-dark(#6E93AC, #86ABC6)`, forest `#6A9C97`; `GEO_COAST = 2.75` |
| Rivers | `mapRiver` (unchanged token), **1.5 pt fixed**, round caps and joins: clearly second to the coast (lighter, ~55 % of its width). Drop river pieces shorter than 40 pt on screen at the current zoom (a stub mid-map reads as a leftover) | `geoRiver: CGFloat = 1.5` | `GEO_RIVER = 1.5` (replaces `PLACE_RIVER` on geo maps) |
| Borders | The quietest line. New token `mapBorder` light `#BDBDB7`, dark `#555553`, forest `#3D5044` (1.8 / 2.3 / 2.1:1 on `background`), **1.25 pt fixed**, solid, round caps and joins, above rivers and under lakes. Border fragments are **joined end to end into long lines before smoothing** (France has 506 pieces: smoothed one by one they zigzag). Increase Contrast: `secondaryInk` | `mapBorder = ThemeColor(light: 0xBDBDB7, dark: 0x555553, forest: 0x3D5044)`; `geoBorder: CGFloat = 1.25` | `--map-border: light-dark(#BDBDB7, #555553)`, forest `#3D5044`; `GEO_BORDER = 1.25` (replaces `PLACE_BORDER`) |
| Lakes | `mapSea` fill with a 1.5 pt `mapCoast` shore from the same smoothed ring, drawn last of the base layers (borders and rivers pass under the water). Drop lakes under 12 pt across | reuse `mapSea` | reuse |
| Geometry | "Smooth, rounded, confident": simplified and smoothed **in screen pt for the current zoom** (recomputed per half-octave of zoom, not per frame): tolerance ≈ 5–6 pt, then Chaikin corner cutting (3 passes), round joins everywhere; drop islands under 10 pt across. Land is dissolved per land mass, so no shared edges need to stay identical; each ring and each joined border line is simplified on its own (the prototype snaps to a 6 pt grid, drops A-B-A spikes and sub-cell saw-teeth, then runs Chaikin). Where it runs is the engineers' call; the visual contract: no notch or saw-tooth under ~6 pt on screen, no blue sliver where two countries meet, Japan, Korea and the China coast read as long soft curves at the world start zoom on phone and desktop | | |
| Draw order | land coast stroke → land paper fill → borders → rivers → lakes (fill + shore) → (Paris: water, parks, roads, tracks as 051) → marks → names | | |

Unchanged: pin, marker, answer ring, pick, labels, pending state, reveal framing, result line, gestures. Reduce Motion: n/a
(static). The approved renders came from a client-side prototype (`GeoMap.svelte` plus a small helper module); it is
not committed, design-lead hands it to the web engineer as a starting point, who owns the final code and its tests.
iOS mirrors the tokens, fixed widths, frame masks and draw order in `Theme.Station` and the geo `Canvas`, with the
same geometry rule (shared with web if the API does the simplification).

**Review (rev 2).** QA renders Tokyo (world), Lyon front and answered (France), Eiffel Tower (Paris) on phone 390×844
and desktop 1280×900, light and dark (plus forest on iOS). design-critic checks: no visible box or hard edge on any
side (including the desktop sidebar side), coast > river > border at a glance, no saw-teeth or slivers at 1:1, lakes
read as water.

## Out of scope
- Free-text answers or automatic grading (decision 9; open question 1).
- Areas as polygons, a `kind` field, regions/departments borders, overseas France on the `france` map.
- Bundled place sets and an "add places" flow in the app (decision 12).
- More maps (a city other than Paris, a continent): one row in `geo.MAPS` plus a data build each; backlog.
- Station dots or landmark labels on the Paris geo map; satellite or MapKit tiles (they print names).
- VoiceOver for the map, keyboard-only pin placement on the web (until release).

## Open owner questions
1. **Grading**: the app shows "Right / Close · 34 km away / 340 km away" and the user still rates (as every card
   today). Alternative: the distance rates automatically (Right = Got it, Close = Hard, farther = Forgot). Default:
   the user rates.
2. **Paris base map**: the metro lines (coloured, no stations, no names) over the Seine, parks and roads. Alternative:
   streets and river only. Default: with the metro lines.
3. **Starter content**: none bundled; the agent adds what the user asks (e.g. "the 30 biggest French cities", "the
   main Paris landmarks"). Alternative: ship ready-made sets (about 40 French cities, 25 Paris landmarks) that a tool
   adds in one call. Default: agent-added, no bundled set.

### Pending on a location card (design-lead 2026-12-17, owner's pick "Inhale"; replaces the tint)

Exactly 051's "Pending: Inhale" (same numbers, tokens, modifier and web class); location-card specifics only.
Since 2026-12-17 (owner) this is the **only** use of Inhale: free pin placement on the place-it card. Station dots
(051) and name cards never pend.

| Part | Decision |
|---|---|
| Anchor | The pin's centre (the tapped point), in screen points. A tap elsewhere moves the pin and re-targets the anchor (`.spring(duration: 0.35, bounce: 0)`). Pan / pinch while held carry the pin with the map; the anchor stays put during the gesture and re-targets to the pin's new point (same spring) when it ends, so the screen never jitters under the finger |
| Numbers (from 051) | Even scale (no warp), build `.spring(duration: 0.35, bounce: 0)` to 0.963; silhouette = display corners (`ConcentricRectangle`, 55 pt on iPhone 17 Pro; web 55 px < 640 px wide, 16 px above); backdrop `placeBackdrop` black in light, dark and forest; rim 1 pt white 13 % (`placeRim`) in dark and forest, none in light, white 25 % under Increase Contrast; breath 0.963 ↔ 0.973, period 3.6 s; 34 pt ring around the pin (1.5 pt, `ink` 40–55 %, ×1.06, breathing in phase) around the pin while held; release → 1.004 (0.26 s ease-in-out) → `.spring(duration: 0.3, bounce: 0)` → 1.0 |
| Reframe | Decision 9's reveal framing starts 260 ms after the confirming tap (the overshoot peak) |
| Haptics | Light impact on drop and move; firmer (medium, intensity 1) on confirm; none on cancel |
| Reduce Motion | No inhale: `placeTint` on the whole card while pending (land is the paper, so it tints too; coast, borders and rivers keep their tokens, contrast on `placeTint` listed above); reveal framing jumps |
| Web | `.inhale` on the app root, `transform-origin` at the pin's viewport point (updated on pan / zoom), same keyframes; `prefers-reduced-motion: reduce` → the tint class instead; the map keeps taking pointer events while held |
| Name cards | No pin, so no pending state |
