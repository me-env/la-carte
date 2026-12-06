# 048 — Station map: a small map of the area replaces the line strip

Status: ready
Owners: api-engineer (048a) ∥ ios-engineer (048b) ∥ web-engineer (048c), each against the contract below →
code-reviewer → qa-validator. Phase 2 (more networks) after phase 1 is used: see "Phasing".
Touches: `api/src/la_carte_api/{transit.py,deck.py,models.py,mcp_server.py,app.py}`, `api/tests/`,
`ios/LaCarteKit/Sources/{APIClient,DesignSystem,StudyFeature,NoteEditorFeature}`, `web/src/{lib,components}`,
`docs/architecture.md` (done in this change), `docs/design-system.md` (design notes below, design-lead adds the
"Station map" component entry with 048b).
Amends: spec 039 decision 1 (`neighbours`), deferred `map` angle (backlog 108).
Design reference: the 039 strip and lines cards (`docs/design/renders/039/`, `study-strip-front`,
`study-strip-revealed`): one thing on the paper card, line colours only on strokes, rings and roundels. Mockups for
this spec: `docs/design/renders/048/` (design-lead, one design-critic round).

## Goal
For a bundled network we have map data for, a station's "where is it" card is a small north-up map of the area: the
nearby stations as dots at their real positions, the lines in their colours with their roundels, the station itself
ringed at the centre, its direct neighbours named, and a "?" under the map. Tap reveals the name in place of the "?". The map shows everything the line strip showed
(the neighbours and the lines) plus the geography, so for those networks the strip is not offered at all. For the
agent nothing changes: same `station` note, same `add_network` call, same `neighbours` angle choice.

## User decisions (owner, 2026-12-06, recorded here)
- "A simplified map view of the area to guess the station names." Same note type; for the agent it's the same.
- Map data comes from us, bundled; never from the agent. A network without our map data keeps the strip.
- Where a network has map data, the strip (`neighbours`) is not shown at all: it is a lesser version of the map.
- The `lines` angle is unaffected.

## Decisions
1. **One `map` card per station**, `prompt` = `["map"]`, `answer` = `[]`. Not one per line: the map draws every line
   through the station, so a per-line card would show the same picture several times. Paris: 321 map cards instead of
   ≈ 400 strip cards for the whole network.
2. **`neighbours` stays the agent's word for "where the station sits".** The `angles` values are unchanged
   (`neighbours`, `lines`); the server picks the form: on a **mapped** network (decision 3) `neighbours` makes one
   `map` card per station, elsewhere one strip card per (station, line) as today. A network never has both forms.
   `angles: ["map"]` is refused with V12's message, extended: "Unknown angle 'map': use neighbours (drawn as a map
   on networks with map data), lines." No new parameter, no new note field.
3. **Mapped network** = its data is the current bundle (`transitnetwork.bundled_name` is set) **and** that bundle is
   in `transit.MAPPED` (a constant in `transit.py`, phase 1: `{"Paris metro"}`). Agent `data`, including data sent
   under a bundled name, is never mapped (`bundled_name` is null for it): its coordinates are not ours to vouch for.
   A network joins `MAPPED` only after design-lead/QA have looked at its renders (dense centre, termini, a fork).
4. **v1 geometry = the station coordinates the bundle already has**, lines drawn as straight chords between
   consecutive stations of each path. No new data file, no new source, no extra payload in the bundle: the 039
   builder already takes coordinates from the official datasets (mean of the platform points; `SOURCES.md`). Track
   shapes and rivers are v2 (backlog, see "Data"). Chords are what "simplified" means here, and they meet exactly in
   the station dots, so interchanges read right.
5. **The window** (server, `transit.map_view`): a square centred on the station, half-width
   `r = clamp(1.1 × d8, 0.6 km, 2.5 km)` where `d8` = the distance to the station's 8th-nearest station of the
   network (fewer than 8 others: the farthest). Distances on an equirectangular projection around the station
   (`x = Δlon · 111.32 · cos(lat)`, `y = Δlat · 111.32`, km). Measured on the bundle (prototype of this rule): Paris
   10–13 dots per card (p10–p90 7–17), r 0.7 km at Châtelet to 2.5 km at La Défense; Lyon, Marseille, Lille,
   Toulouse, Rennes about 10 dots, r 1.2–2.5 km. A fixed scale was rejected: 1 km shows 11 dots in central Paris
   but 3 in Lille and 1–2 at Paris termini. Adaptive density keeps every card readable; the cost (no constant scale
   between cards) is acceptable because no scale is shown and the neighbours' names anchor each card.
6. **What the window holds.** Every edge (a pair of consecutive stations on a path, one entry per pair, listing all
   lines that run it, network order) that intersects the closed square; every station inside the square (a dot);
   every endpoint of a kept edge outside it (`inside: false`, no dot: the client clips the stroke at the window's
   edge). Labels: the asked station (hidden until reveal) and its **direct neighbours on any line that are inside the
   window**; every other station has `name: null` (not sent). Why neighbours only: they are the strip's cue, so the map
   is a superset of the strip; all names would crowd a 340 pt square (up to 8 labels already at Châtelet) and hide
   the geography; no names at all would make a card unanswerable before the map is known.
7. **Coordinates are normalised** to the window: `x` east, `y` **down** (screen order), the square is −1…1 on both
   axes, rounded to 3 decimals; outside endpoints may lie beyond ±1. The client scales by its map size / 2 and never
   sees kilometres or lat/lon. `stations[0]` is always the asked station (at 0, 0).
8. **The server builds the window; clients draw it** (039 decision 9). They never walk the network or receive it
   whole: one window is ≈ 1.5–3 KB of JSON (Paris max ≈ 3 KB, ≈ 46 edges at Châtelet-like hubs), so a due batch of
   20 map cards adds ≤ 60 KB. A separate "whole network geometry" endpoint was rejected: it would move the window
   rule into two clients.
9. **Text version** for agents and old clients (039 decision 9): front
   `Map, lines 1 · 4 · 7 · 11 · 14: ? next to Louvre–Rivoli, Hôtel de Ville, Les Halles, Cité, Pont Neuf, Pont Marie, Rambuteau, Pyramides, Gare de Lyon`
   (the station's lines, network order; all its direct neighbours, network line order then path order, deduplicated);
   back `Châtelet`.
10. **Switching form keeps the schedule.** When an import (decision 6 of 039) wants a station's cards in the other form
    than it has (strip cards → `map`, or back), the station's existing card of the old form with the **lowest
    stability among reviewed ones** (none reviewed: the first in network line order) is kept: its `prompt` becomes the
    new one, `id`, `due`, FSRS state and review history stay. Its other old-form cards are deleted (history stays).
    Map → strip: the kept card becomes the strip card of the station's first chosen line; its other lines' strip cards
    are new. Why the weakest: the map is a new face on the same knowledge (the neighbours are on it), so a fresh start
    would put ≈ 320 new cards on a Paris learner; the weakest schedule is the most conservative and comes due first,
    and one review re-calibrates FSRS. (Owner question 1.)
11. **A network gains (or loses) map data → its users' decks follow at the next API start.** On startup, after
    `prune`, `deck.sync_station_maps(engine)`: for every `transitnetwork` row with `bundled_name` set whose stored
    `angles` contain `neighbours`, if its station cards are in the wrong form for `transit.MAPPED` (a
    `["neighbours", …]` card on a mapped network, or a `["map"]` card on an unmapped one), re-import it with its stored
    choice (`add_network(name, angles, lines_chosen)`: current bundle, decision 10 conversion). Idempotent: after one
    pass no row is in the wrong form. A row whose import fails is logged (`network_sync_failed`, network id, message)
    and skipped; startup never fails because of it.
12. **Agent `data` behaves exactly as today**: strip cards, no map, `Network.map` false. Sending `data` for a mapped
    bundled name turns its map cards back into strip cards (decision 10), as it already replaces the bundle's data.
13. **`Network.map: bool`** (new response field, `list_networks` / `GET /networks` / `NetworkImported.network`): true
    when `neighbours` would be drawn as a map for this network (bundled, in `MAPPED`, and its deck data is not agent
    data). Agents use it to explain the angle and count cards (one per station instead of one per station and line).
14. **Old clients** skip a card whose `transit.angle` they don't know (039 AC 27, both clients), so an app build
    before 048b simply doesn't show map cards; nothing fails or is lost. Release rule: merge 048a/b/c together and the
    manager pushes the version tag right after, so the TestFlight build follows the API deploy within hours.

## User stories
- As the user learning Paris, I study a station card: I see a small map, a few coloured lines crossing, dots for the
  stations nearby, "Louvre–Rivoli", "Hôtel de Ville", "Cité" … around a ringed dot in the centre, and "?" under the
  map; I say "Châtelet", tap, and the "?" becomes Châtelet.
- As the user who already learned Paris with strips, the next time the API starts my strip cards are map cards, one
  per station, keeping the schedule of the line I knew least.
- As the user in a city without map data (or with a network my agent built), nothing changes.
- As an agent, `add_network("Paris metro", angles=["neighbours", "lines"])` works as before; `list_networks` tells me
  Paris has `map: true`, so I tell the user they'll get one map card per station.

## Acceptance criteria
| # | Criterion (observable) | Validated by |
|---|---|---|
| | **API (048a)** | |
| 1 | `list_networks` / `GET /networks`: Paris metro has `map: true`, the five other bundles `map: false`; after `add_network("X", data=…)` for any name, that network has `map: false` | unit (pytest) |
| 2 | `add_network("Paris metro", angles=["neighbours"])` on an empty deck creates one `["map"]` card per station and no `["neighbours", …]` card; `cards_added` = station count; with `lines=["1"]`, one map card per line-1 station | unit |
| 3 | `add_network("Lyon metro", angles=["neighbours"])` creates strip cards exactly as before 048 (039 AC 2 unchanged) | unit |
| 4 | `angles=["map"]` → 422 / `ToolError` "Unknown angle 'map': use neighbours (drawn as a map on networks with map data), lines." and nothing saved | unit |
| 5 | Teaching order (039 decision 8): a station's map card is created when its first chosen line is walked; `due_cards` after a fresh Paris import serves line 1's first station first | unit |
| 6 | Map card `transit`: `angle` `map`, `map.attribution` = the network's attribution, `line` null, `stops` `[]`, `hidden` null, `from`/`to` null, `lines` `[]`, `map` as in "API changes"; `stations[0]` is the station at (0, 0) with its name; r follows decision 5 (tested on Châtelet, La Défense, a station with < 8 others in a 5-station test network) | unit |
| 7 | Window content (decision 6): every station within the square is a dot (`inside: true`); an edge with one end outside is kept with that end `inside: false`; an edge crossing the square with both ends outside is kept (segment–square intersection, tested with a synthetic network); an edge wholly outside is absent; a pair run by two lines (Paris 8 + 9, Richelieu–Drouot–Grands Boulevards) is one edge with `lines: ["8", "9"]` | unit |
| 8 | Labels: `name` is set only for `stations[0]` and its direct neighbours inside the window; every other station has `name: null`; `map.lines` lists the lines of the kept edges in network order with colours | unit |
| 9 | Coordinates rounded to 3 decimals, `y` grows southward (a station south of the target has `y > 0`), inside dots within −1…1 | unit |
| 10 | Text version (decision 9) for Châtelet's map card: front and back exactly as in decision 9 | unit |
| 11 | Conversion (decision 10): a Paris deck imported with strip cards (MAPPED patched empty), some reviewed, re-imported with Paris in MAPPED → each station has exactly one `["map"]` card; for Châtelet it has the `id`, `due`, `stability` of its reviewed strip card with the lowest stability; the other strip cards are gone, their `ReviewLog` rows stay; a station with no reviewed card keeps its first line's card id as a new card | unit |
| 12 | Reverse conversion: Paris map cards, then `add_network("Paris metro", data=<bundle file content>)` → strip cards, each station's map card kept as its first line's strip card (same id and schedule), the rest new; `map: false` | unit |
| 13 | `sync_station_maps`: on start with a deck in the wrong form, the cards are converted once; a second start changes nothing (`cards_added` 0, no deletions); an agent-data network is never touched; a row whose import raises is logged and skipped while the next row is converted | unit |
| 14 | Payload size: the largest Paris map window serialises to ≤ 4 KB (test computes all 321) | unit |
| 15 | MCP `INSTRUCTIONS`, `list_networks` / `add_network` docstrings and `learn_transit` contain the texts in "Agent texts" | unit (text present) |
| | **iOS (048b) and web (048c)** | |
| 16 | A map card's front (design notes): a 340 pt square, line strokes in their colours running to the square's edge and fading there (no stroke ends inside the square except at a terminus dot), a dot per `inside` station, the asked station as the large ink-ringed dot at the centre, a roundel where each line crosses the edge, the neighbour labels beside their dots, "?" under the map, `map.attribution` as a caption below; no other station name anywhere | UI (both) |
| 17 | Tapping the card (`study.reveal`, web: Space too) replaces the "?" under the map with the station name; the map does not move or change; the rating row appears | UI (both) |
| 18 | An edge with several lines is drawn as parallel strokes side by side (Paris 8 + 9), centred on the chord | UI (screenshot) + unit (layout model) |
| 19 | Roundel then label placement (design notes rules) are pure and deterministic, tested on shared fixtures (Châtelet, La Défense, Gare Lille Flandres JSON from 048a) with the same expected result on iOS and web: no two labels or roundels overlap (4 pt), no label covers a dot other than its own or leaves the square, each label is nearest its own dot; a label that fits nowhere is skipped and still named in the accessibility label | unit (both) |
| 20 | Light, dark, forest: line colours unaltered, dots `Theme.background`, labels in tokens | UI (screenshot) |
| 21 | Inline edit / tap-to-edit is not offered on a map card; the report menu is (as for strips) | unit + UI |
| 22 | The station view (editor, 039 AC 25) lists a map card as "Map" (next to "Lines"); the attribution footer is unchanged | UI (both) + unit |
| 23 | `DecodingTests` / `decoding.test.ts` decode a real map `Card` (Châtelet, from an API response) and a `Network` with `map`; an older-style payload without `map` still decodes (`map` nil / false) | unit |
| 24 | A strip card and a lines card render exactly as before (039 screenshots unchanged) | UI (both) |

## Screens & states
All light + dark; iOS under `qa/screenshots/<run>/`, web under `…/web/`.
- `study-map-front`: Châtelet (dense hub, 8 neighbours, lines 8 + 9 not in view; shared-edge case in the next one).
- `study-map-revealed`: Châtelet revealed, rating row.
- `study-map-terminus`: La Défense (sparse, r = 2.5 km, few dots, one line leaving the edge).
- `study-map-shared`: Grands Boulevards (lines 8 + 9 side by side).
- `study-map-forest`: Châtelet in forest (iOS only).
- `editor-station-map`: Châtelet's station view listing "Map", "Lines".

## Data
- **v1 uses no new data.** Station coordinates are already in the bundle from the official sources listed in
  `api/src/la_carte_api/networks/SOURCES.md` (Paris: IDFM `emplacement-des-gares-idf`, Licence Ouverte 2.0; the
  bundle as a whole is ODbL 1.0, `networks/LICENSE.md`). No new source, no new licence.
- **Notice.** A drawn map is an ODbL *Produced Work*; publicly used, it needs a notice associated with it saying the
  data comes from the database and that the database is ODbL (ODbL 4.3; OSMF attribution guidelines: next to the
  map, or one obvious tap away); Licence Ouverte 2.0 asks for the provider's name. So the map card carries the
  network's existing `attribution` ("Contains data from Île-de-France Mobilités (ODbL, Licence Ouverte 2.0)") as a
  quiet caption under the map (`map.attribution`, design notes), as well as the station view's footer (039). The
  machine-readable offer (ODbL 4.6) is the public repo's `networks/` folder, linked from `LICENSE.md`.
- **v2 sources (backlog, checked 2026-12-06)**: track shapes from the same official datasets for five cities (IDFM
  `traces-des-lignes…` ODbL, Lyon `tcllignemf` LO 2.0, GTFS `shapes.txt` of RTM LO 2.0, Tisséo ODbL, STAR ODbL);
  Lille has no official metro shapes (OSM ways, ODbL, "© OpenStreetMap contributors", or keep chords). Rivers: IGN
  BD CARTO / BD TOPO hydrography (Licence Ouverte 2.0 since 2021, credit "Source: IGN – BD TOPO, <date>"), OSM as
  fallback; both fit our ODbL bundle.
- **Payload**: per card, not per network (decision 8). Paris windows measured with the prototype rule: median
  ≈ 1.6 KB, max ≈ 3 KB; other cities ≤ 1.7 KB. The bundle files don't change.
- **Not used**: OpenStreetMap or any map tile service in v1 (no SDK, no network call, no tile licence); MapKit
  (a real street map would teach streets, not the network, and adds a framework and an Apple-maps look that the
  card's paper design doesn't have).

## API changes (048a)
`Transit.angle` gains `"map"`; `Transit` gains `map: TransitMap | null` (null for the other angles).
`Network` gains `map: bool`. Nothing else changes (no endpoint, no table, no column; `Note.station` unchanged).
```json
"transit": {"angle": "map", "network": "Paris metro", "line": null, "stops": [], "hidden": null,
  "from": null, "to": null, "lines": [],
  "map": {
    "stations": [
      {"name": "Châtelet", "x": 0.0, "y": 0.0, "inside": true},
      {"name": "Les Halles", "x": -0.06, "y": -0.31, "inside": true},
      {"name": null, "x": 0.52, "y": -0.77, "inside": true},
      {"name": null, "x": 1.84, "y": -0.2, "inside": false}
    ],
    "edges": [{"a": 0, "b": 1, "lines": ["4"]}, {"a": 2, "b": 3, "lines": ["11"]}],
    "lines": [{"line": "1", "color": "#FFBE00", "text_color": "#000000"}, {"line": "4", "color": "#BB4D98", "text_color": "#FFFFFF"}],
    "attribution": "Contains data from Île-de-France Mobilités (ODbL, Licence Ouverte 2.0)"
  }}
```
- `stations`: `[0]` the asked station; then inside stations by distance, then outside endpoints. `name` set only per
  decision 6.
- `edges`: `a`, `b` index `stations`; `lines` the line labels running that pair, network order.
- `map.lines`: every line in `edges`, network order, with colours (039 `TransitLine`).
- `map.attribution`: the network data's `attribution` (the ODbL notice shown under the map).
Models: `TransitMap {stations: [MapStation], edges: [MapEdge], lines: [TransitLine], attribution: str}`, `MapStation {name: str | None,
x: float, y: float, inside: bool}`, `MapEdge {a: int, b: int, lines: [str]}`. `NetworkImported` unchanged.

`transit.py`: `MAPPED = frozenset({"Paris metro"})`; `map_view(network, data, station) -> TransitMap`;
`plan()` takes `mapped: bool` and emits `["map"]` instead of `["neighbours", line]`; `card_view` handles `["map"]`.
`deck.py`: `add_network` computes `mapped` (decision 3), converts (decision 10); `_card_read` builds the map from the
stored row data (only mapped rows have map cards); `sync_station_maps(engine)` called in `app.py` after `prune`.

## Agent texts (048a, exact changes in `mcp_server.py`)
`INSTRUCTIONS`, the `station` bullet, replace "Its cards are angles, … `prompt` ["lines"])." with:
> Its cards are angles, not directions. `neighbours` is where the station sits: on a bundled network with map data
> (`list_networks`: `map: true`) one card per station, a small map of the area with its name hidden (`prompt`
> ["map"]); on any other network one card per line serving it, the line strip around it with its name hidden
> (`prompt` ["neighbours", "<line>"]). A network has one form or the other, never both: there are no strip cards
> on a map network. `lines` (stations with 2+ lines: which lines serve it; `prompt` ["lines"]).

`list_networks` docstring: after "`attribution`" add "`map` (true: `neighbours` is drawn as one map card per
station, map data is ours and comes with the bundle)". Replace "`stations`: how many stations, i.e. `neighbours`
cards for that line" with "`stations`: how many stations, i.e. strip cards for that line when `map` is false".

`add_network` docstring: replace the `"neighbours" = …` sentence with:
> "neighbours" = where each station sits: on a bundled network with `map: true`, one map card per station (a small
> map of the area, its name hidden; strip cards are then never made); otherwise one card per (station, line): the line
> strip around the station, its name hidden. Map data comes only with the bundle: `data` you pass always gives strips.

and after "Re-importing a bundled name without `data` replaces data an agent sent earlier for it with the bundle."
add "On a map network this also turns strip cards into map cards (and `data` turns them back), keeping each station's
schedule."

`LEARN_TRANSIT` step 2, replace the `neighbours` bullet with:
> - neighbours: where each station sits. If the network has `map: true`: one card per station, a small map of the
>   area with that station hidden ("?") among its neighbours' names (about as many cards as stations on the chosen
>   lines). Otherwise: one card per line serving each station, the line strip with that station hidden ("?") between
>   its neighbours (as many cards as the lines' station counts added up).

Step 3 (not bundled) gets: "(Networks you build from data get line strips, not maps.)" after "then call
`add_network` with `data`."

## TCA shape (iOS, 048b)
No new feature module, state or action; the map is presentational like the strip.
- `APIClient`: `Transit.Angle.map`; `Transit.map: TransitMap?` (`TransitMap`, `MapStation`, `MapEdge`, `Codable`,
  `Equatable`, `Sendable`); `Network.map` (if `Network` is decoded). `TransitFixtures` / `InMemoryAPIClient`
  `mock-transit` deck: add Châtelet, La Défense and Grands Boulevards map cards, JSON copied from the real API
  (048a provides them as a pytest snapshot), and Châtelet's note listing its `["map"]` and `["lines"]` cards.
- `DesignSystem` (`TransitViews.swift`): `StationMap(map:revealed:)` (Canvas strokes, fade mask and dots; SwiftUI
  `Text` labels and `LineRoundel`s positioned from the layout; the answer slot and caption) and `StationMap.Layout`
  (pure: points, parallel-stroke offsets, roundel then label placement; unit-tested for AC 18, 19 on the shared
  fixtures); `Theme.Station` map tokens (design notes). Gallery entries: Châtelet front/revealed, La Défense, Grands Boulevards.
- `StudyFeature`: `StudyCardView.station` gets `case .map`; the edit gesture is not attached (as for `.neighbours`).
- `NoteEditorFeature`: the card label for `["map"]` is "Map".
- Dependencies: none new. Delegate actions: none.
- Shared fixtures: 048a commits the Châtelet, La Défense, Grands Boulevards and Gare Lille Flandres map payloads as
  JSON test fixtures (pytest snapshot, Lille built with MAPPED patched); iOS and web copy them for AC 19 and 23.

## Web (048c)
`types.ts` (`transitAngles` + `"map"`, `TransitMap`, `MapStation`, `MapEdge`, `Network.map`), `api.ts` (nothing
beyond types; `isKnown` accepts `map` via `transitAngles`), `decoding.test.ts`; `StationMap.svelte` (inline SVG: strokes,
dots, labels as SVG `<text>` with token classes; colours only as presentation attributes, no `style=`, CSP), a pure
`lib/transitMap.ts` layout (same rule and numbers as iOS, vitest for AC 18, 19), `TransitCard.svelte` branch,
`lib/transit.ts` card label "Map". Same test ids as iOS.

## Accessibility identifiers
iOS `accessibilityIdentifier` = web `data-testid`.
- `study.map`: the map square, one accessibility element on iOS. Label: "Map around the hidden station. Lines 1, 4,
  7, 11, 14. Next to: Les Halles, Louvre–Rivoli, Hôtel de Ville, Cité, Pont Neuf" (every labelled neighbour in the
  payload, drawn or skipped); revealed: "Map around Châtelet. …".
- `study.map.answer`: the slot under the map ("?" then the name).
- `study.map.attribution`: the caption.
- Web only (SVG children stay queryable there): `study.map.label` on each drawn neighbour label, `study.map.roundel`
  on each roundel.
Existing `study.card`, `study.reveal`, `study.front` (wraps the map and the slot), `study.back` (the revealed name)
stay.

## Design notes (design-lead)
Final 2026-12-06 after one design-critic round and one revision. Renders (real `StudyView`, 402 × 874 pt, light /
dark / forest, front / revealed): `docs/design/renders/048/{chatelet,saintpaul,italie,ladefense,lille}-*.png`;
rejected: `rejected-onmap-chatelet-*` ("?" on the map beside the target: competes with labels, the name lands on
strokes, moves per card), `rejected-ladefense-r3.5km-front-light.png` (a 3.5 km max shows disconnected stubs; the
empty side of a terminus is itself a clue). Prototype (reference only, not compiled): `docs/design/renders/048/prototype.swift`.

| Part | Value |
|---|---|
| Block | 340 pt square (`Theme.Station.maxWidth`), centred, no frame, no fill (paper). In the card's `ScrollView`, vertically centred like the strip. Window −1…1 maps into the square inset by a 20 pt fade band (300 pt across, 150 pt per unit): the target is always at the centre |
| Answer slot | Under the map at `Theme.Spacing.l` (24): "?" `.cardFace` `ink`, centred. Revealed: the name `.cardFaceSmall` `ink`, centred, `.balancedLines()`, same slot; cross-fade `Motion.standard`, kept under Reduce Motion. Nothing moves on reveal |
| Caption | `map.attribution` under the slot at `Theme.Spacing.m`, `.caption2` `recededInk`, centred, wraps; same on front and revealed (ODbL notice, "Data") |
| Strokes | 5 pt in the line `color`; round caps on a single-line chord, butt caps on a shared one. A shared edge draws its lines side by side, 5 pt centre to centre, centred on the chord, in `lines` order. A chord to an `inside: false` station continues past the square; a mask fades every stroke to clear over the outer 20 pt on all four sides (dots, labels, roundels unmasked). Near-collinear different chords are not offset in v1 |
| Dots | `inside` stations only. 12 pt, `Theme.background` fill, 3 pt ring in the line colour; interchange (2+ lines among its edges): 14 pt, 3 pt `ink` ring |
| Target | 26 pt, `background` fill, 4 pt `ink` ring: the screen's one focal point |
| Roundels | One per line, 20 pt (`LineRoundel`, label `.caption` semibold, capsule rule of 039), placed before labels, on the line's stroke where it crosses the window edge (start of the fade), crossings taken clockwise from north. Spot taken: try −10 pt (into the band), then +12, +24, +36 pt inward along the stroke, then the line's next crossing; 4 pt clearance from any dot or roundel; never mid-map. A line that never crosses the edge, or finds no spot, has none |
| Labels | Direct neighbours inside the window only (server rule). `.subheadline` regular `recededInk`, at most 2 lines and 120 pt wide, wrap only at a space or after a dash (no line starts with "–"), never truncated |
| Label placement | Pure function. Labels nearest the target first. 8 candidates 6 pt off the dot's ring (sides vertically centred, top/bottom horizontally centred, diagonals at the corner), ordered by angular distance from "away from the target". Rejected if it leaves the square, touches a dot other than its own, a roundel or a placed label (4 pt), or is not clearly nearest its own dot (every other dot > 4 pt farther, the target > 12 pt). Tiers, first hit wins: (1) away (within 90°), 1 line, crossing no stroke; (2) same, 2 lines; (3) any direction, 1 line, clear; (4) any, 2 lines, clear; (5) away, 1 line, crossing strokes, with a 2 pt `background` halo (smooth outline); (6) anything that fits, with halo. Nothing fits: skipped (still in the accessibility label) |
| Colours | 039 decision 12: data colours unaltered in light, dark, forest; dots and labels in tokens. Lowest stroke contrast measured: light line 1 1.59:1, dark/forest line 14 1.88/1.95: above the 1.5:1 floor, no outline |
| Dynamic Type | Geometry fixed (dots, strokes, roundels don't scale); map labels scale up to `.xxxLarge` (bigger = more skipped); the answer slot follows the card's `.accessibility2` cap |
| Tokens (iOS) | `Theme.Station`: `mapStroke 5`, `mapDot 12`, `mapInterchange 14`, `mapTarget 26`, `mapRoundel 20`, `mapFade 20`, `mapLabelGap 6`, `mapLabelMaxWidth 120` |
| Web | Same numbers in CSS px. One inline `<svg viewBox="0 0 340 340">` with strokes, dots, roundels and labels; labels are SVG `<text>` with `x`/`y` attributes (HTML positioning would need `style=`); data colours only as `stroke=`/`fill=`, tokens through classes; fade = `<mask>` with two `<linearGradient>`s; halo = `paint-order="stroke"`, 4 px stroke in the background class. Measure labels with `getBBox()`, then the same placement function. Answer slot and caption in HTML ("?" `text-card-1`, name `text-card-3`) |

`docs/design-system.md` ("Content colours", design-lead with 048b): "Station map (048): strokes, dot rings and
roundels in data colours, unaltered; labels and the target in tokens; same 1.5:1 floor."
Critic round 1: ITERATE (concept 4/5; construction issues). Fixed in the revision: false stroke ends, roundel rule,
caption and radius locked. Partly: dense hubs (Louvre–Rivoli, Hôtel de Ville, Bastille) still need the halo tier.
Known gaps: Place d'Italie's line 7 gets no roundel (crowded crossing); Lille's "Madeleine Caulier" is skipped. A
design-critic re-check of the implemented screens is part of QA (blind A/B not needed: new face).

## Phasing
1. **Phase 1 (this spec): Paris.** 048a ∥ 048b ∥ 048c → code-reviewer → design-critic (implemented screens) → qa-validator (iOS `mock-transit`, web e2e
   seeded through `POST /networks` Paris with `lines: ["1", "4", "8", "9"]`) → merge together → version tag (decision 14).
2. **Phase 2: Lyon, Marseille, Lille, Toulouse, Rennes**, one line each in `MAPPED` after design-lead reviews renders of
   a dense and a sparse station per city (backlog row). No code change expected.

## Out of scope
- Track shapes (curved lines), rivers, parks, streets, any base map or tile (backlog).
- Tap-to-locate (name → tap the dot), pinch/zoom, panning.
- Map cards for agent-built networks (owner decision: map data is ours).
- Termini/direction on the map (the strip's ↑/↓ labels); line roundels beyond the design notes.
- Importing a network from the app (backlog 109); RER/tram bundles (backlog 110).
- VoiceOver/text-size tests (until release).
