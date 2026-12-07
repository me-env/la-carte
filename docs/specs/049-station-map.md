# 049 — Station map: a small map of the area replaces the line strip, and the lines card goes on the map

Status: ready
Owners: api-engineer (049a) ∥ ios-engineer (049b) ∥ web-engineer (049c), each against the contract below →
code-reviewer → design-critic (implemented screens) → qa-validator. Other cities later: see "Phasing".
Touches: `api/src/la_carte_api/{transit.py,deck.py,models.py,mcp_server.py,app.py}`, `api/scripts/build_basemap.py`
(new), `api/src/la_carte_api/networks/{paris-metro.basemap.json (new),SOURCES.md,LICENSE.md}`, `api/tests/`,
`ios/LaCarteKit/Sources/{APIClient,DesignSystem,StudyFeature,NoteEditorFeature}`, `web/src/{lib,components}`,
`docs/architecture.md` (done in this change), `docs/design-system.md` (design notes below, design-lead adds the
"Station map" component entry with 049b).
Amends: spec 039 decision 1 (`neighbours`) and the `lines` card's drawing on mapped networks; spec 046 (the Study menu
gains a map-data row on map cards); deferred `map` angle (backlog 108).
Design reference: the 039 strip and lines cards (`docs/design/renders/039/`, `study-strip-front`,
`study-strip-revealed`, `lines-chatelet-*`): paper card, line colours only on strokes, rings and roundels. Mockups
for this spec: `docs/design/renders/049/` (see "Design notes" for which are current).

## Goal
For a bundled network we have map data for (Paris first), both station questions are asked on a small north-up map
of the area: the Seine, parks, the big streets and a few landmarks you'd see of Paris zoomed out, the nearby
stations as dots at their real positions and the metro lines along their real tracks.
- **Where is it** (`neighbours`): the lines in colour with their roundels, the station ringed at the centre, its
  direct neighbours named, "?" under the map; tap reveals the name.
- **Which lines serve it** (`lines`, stations with 2+ lines): the same map with **no lines drawn** (dots only), the
  station's name under the map with one "?" roundel per line; tap draws its lines through it and fills the roundels.

For the agent nothing changes: same `station` note, same `add_network` call, same angle choice.

## User decisions (owner, recorded here)
- 2026-12-06: "A simplified map view of the area to guess the station names." Same note type; same for the agent.
- Map data comes from us, bundled; never from the agent. A network without our map data keeps the strip.
- Where a network has map data, the strip is not shown at all: it is a lesser version of the map.
- 2026-12-06: "The card asking which line goes to a station should also have a map mode: which shows the map and
  station dots without the lines." Same rule: on a mapped network the lines card is the map version only; elsewhere
  the text version stays.
- 2026-12-06: "Map should show the main things like known monuments / places / large streets. What you see of Paris
  when you zoom out mostly." → a base map (decision 15).
- 2026-12-06: credit: "Show credit when we stay touching (the menu already exists)" → the full data credit is in the
  Study long-press menu on a map card.
- 2026-12-07 (owner question 2): "no its not pls put it back where we have like when we stay pressed" → no corner
  credit on the card; the credit lives only in the long-press menu and the station view footer (decision 17).
- 2026-12-06: Paris only first, "to iterate faster"; other cities are backlog.

## Decisions
1. **One `map` card per station** for "where is it", `prompt` = `["map"]`, `answer` = `[]`. Not one per line: the
   map draws every line through the station, so a per-line card would show the same picture several times. Paris:
   321 map cards instead of ≈ 400 strip cards for the whole network.
2. **`neighbours` stays the agent's word for "where the station sits".** The `angles` values are unchanged
   (`neighbours`, `lines`); the server picks the form: on a **mapped** network (decision 3) `neighbours` makes one
   `map` card per station, elsewhere one strip card per (station, line) as today. A network never has both forms.
   `angles: ["map"]` is refused with V12's message, extended: "Unknown angle 'map': use neighbours (drawn as a map
   on networks with map data), lines." No new parameter, no new note field.
3. **Mapped network** = its data is the current bundle (`transitnetwork.bundled_name` is set) **and** that bundle is
   in `transit.MAPPED` (a constant in `transit.py`: `{"Paris metro"}`) **and** its base map file exists
   (`networks/<slug>.basemap.json`). Agent `data`, including data sent under a bundled name, is never mapped
   (`bundled_name` is null for it): its coordinates are not ours to vouch for.
4. **Geometry**: station positions from the bundle (039, official IDFM coordinates); line **track shapes** from the
   base map file (decision 15), one polyline per (line, consecutive station pair), falling back to the straight
   chord where the builder found no track. Tracks are in v1 now: with real streets and the Seine drawn, straight
   chords visibly cut through blocks and across the river where the line doesn't (mockups `base-*`).
5. **The window** (server, `transit.map_view`): a square centred on the station, half-width
   `r = clamp(1.1 × d8, 1.2 km, 2.5 km)` where `d8` = the distance to the station's 8th-nearest station of the
   network (fewer than 8 others: the farthest). Distances on an equirectangular projection around the station
   (`x = Δlon · 111.32 · cos(lat)`, `y = Δlat · 111.32`, km). The 1.2 km floor is the owner's "zoomed out": in
   central Paris a window then holds the river, two or three landmarks and ≈ 25 station dots (measured: Châtelet,
   République 25, Bir-Hakeim 17 at r 1.3); termini still grow to 2.5 km. No scale is shown; the neighbours' names,
   the Seine and the landmarks anchor each card.
6. **What the window holds.** Every edge (a pair of consecutive stations on a path, one entry per pair, listing all
   lines that run it, network order) with an end inside the square, or whose drawn shape (as sent, simplified) reaches
   more than one stroke (5 pt = 1/30 unit) inside it: an edge that only shows in the fade band is dropped (République's
   7bis cut the top-right corner 3 pt in), and a line left with no edge is not in `map.lines`; every station inside the square
   (a dot); every endpoint of a kept edge outside it (`inside: false`, no dot: the client clips the stroke at the
   window's edge). Labels: the asked station (`stations[0]`, never drawn on the map) and its **direct neighbours on
   any line that are inside the window**. When fewer than 3 of those are named, also the **next station beyond each
   direct neighbour on the same line** (the station two stops away), when inside the window: at most 3 of these,
   nearest first, never the asked station, never an interchange for being one. Every other station has
   `name: null`. **No offered name gives the answer away**: a neighbour or station beyond whose name shares a
   significant word with the asked station (decision 15's filter: accents folded, 4+ letters, not generic) is not
   named (`name: null`) and does not count toward the 3; La Défense never offers "Esplanade de La Défense". The
   clients build the accessibility label from these names, so this also keeps the answer out of VoiceOver. Neighbours first: they are the strip's cue (the map is a superset of the strip), all names would
   crowd a 340 pt square, none would make a card unanswerable before the map is known; the stations beyond keep a
   thin window (Grands Boulevards: two neighbours among dense unnamed dots) from showing no name at all.
7. **Coordinates are normalised** to the window: `x` east, `y` **down** (screen order), the square is −1…1 on both
   axes, rounded to 3 decimals; outside endpoints, track points and base-map shapes may lie beyond ±1 (base shapes
   are clipped at ±1.14, the fade band). The client scales by its map size / 2 and never sees kilometres or lat/lon.
   `stations[0]` is always the asked station (at 0, 0).
8. **The server builds the window; clients draw it** (039 decision 9). They never walk the network or receive it
   whole. One window with its base map is 6–9 KB of JSON (mockups: 5.9–8.4 KB; AC 14 caps it at 12 KB); a due
   batch of 20 map cards ≈ 170 KB, so 049a adds FastAPI's `GZipMiddleware` (`minimum_size=1000`): JSON of short
   numbers compresses ≈ 4×. A "whole network geometry" endpoint was rejected: it would move the window rule into two
   clients.
9. **Text versions** for agents and old clients (039 decision 9). Map card: front
   `Map, lines 1 · 4 · 7 · 11 · 14: ? next to Hôtel de Ville, Pont Neuf, Cité, Les Halles, Louvre–Rivoli, Pont Marie, Pyramides`
   (the station's lines, network order; the names the map offers (decision 6), in `stations` order, so the text
   never gives the answer away either: La Défense is `Map, lines 1: ? next to Pont de Neuilly`, not "Esplanade de
   La Défense"; was every direct neighbour until 2026-12-06); back `Châtelet`. Lines card: unchanged from 039 (`Châtelet: which lines?` / `1 · 4 · 7 · 11 · 14`)
   on every network: the map is only its drawing.
10. **Switching form keeps the schedule** (`neighbours` only). When an import (039 decision 6) wants a station's
    cards in the other form than it has (strip cards → `map`, or back), the station's existing card of the old form
    with the **lowest stability among reviewed ones** (none reviewed: the first in network line order) is kept: its
    `prompt` becomes the new one, `id`, `due`, FSRS state and review history stay. Its other old-form cards are
    deleted (history stays). Map → strip: the kept card becomes the strip card of the station's first chosen line;
    its other lines' strip cards are new. Why the weakest: the map is a new face on the same knowledge, so a fresh
    start would put ≈ 320 new cards on a Paris learner; the weakest schedule is the most conservative and comes due
    first, and one review re-calibrates FSRS. **Default, owner can override** (owner question 1).
11. **A network gains (or loses) map data → its users' decks follow at the next API start.** On startup, after
    `prune`, `deck.sync_station_maps(engine)`: for every `transitnetwork` row with `bundled_name` set whose stored
    `angles` contain `neighbours`, if its station cards are in the wrong form (a `["neighbours", …]` card on a mapped
    network, or a `["map"]` card on an unmapped one), re-import it with its stored choice
    (`add_network(name, angles, lines_chosen)`: current bundle, decision 10 conversion). Idempotent. A row whose
    import fails is logged (`network_sync_failed`, network id, message) and skipped; startup never fails because of
    it.
12. **Agent `data` behaves exactly as today**: strip cards, text lines cards, no map, `Network.map` false. Sending
    `data` for a mapped bundled name turns its map cards back into strip cards (decision 10), as it already replaces
    the bundle's data.
13. **`Network.map: bool`** (new response field, `list_networks` / `GET /networks` / `NetworkImported.network`): true
    when the network is mapped (decision 3). Agents use it to explain the angles and count cards (one map card per
    station instead of one per station and line).
14. **Old clients** skip a card whose `transit.angle` they don't know (039 AC 27, both clients), so an app build
    before 049b shows neither map cards nor Paris lines cards; nothing fails or is lost. Release rule: merge
    049a/b/c together and the manager pushes the version tag right after.
15. **Base map = bundled, simplified OpenStreetMap layers** (option (a) of the owner's brief), built offline by
    `api/scripts/build_basemap.py` (like the 039 builder) into `networks/paris-metro.basemap.json`:
    - `water`: the Seine and canals/lakes (`natural=water`, ≥ 0.5 ha); `parks`: `leisure=park`, `landuse=cemetery`,
      public gardens ≥ 3 ha (Bois de Boulogne / Vincennes, Tuileries, Luxembourg, Père-Lachaise…); `roads`:
      `highway=motorway|trunk|primary` centrelines (the boulevards and avenues), merged; all simplified to ≈ 5 m.
      **No names** for any of these (street, park and water names are never sent: "Rue de Rennes", "Parc Monceau"
      would give stations away).
    - `places`: a **curated** list of ≈ 30 landmarks (English names: Eiffel Tower, Louvre, Notre-Dame,
      Sacré-Cœur, Arc de Triomphe, Panthéon, Invalides, Pompidou Centre, Opéra Garnier, Musée d'Orsay, Luxembourg
      Gardens, Montparnasse Tower, Sainte-Chapelle, Place des Vosges, Canal Saint-Martin, Champ de Mars…) written in
      the builder, positions from OSM. **Per card**, a place is dropped when its name shares a significant word with
      the asked station's name (accents folded, words ≥ 4 letters, generic words `place gare porte pont musée jardin
      parc tour rue saint sainte palais grand canal` ignored): no "Louvre" on Palais Royal–Musée du Louvre or
      Louvre–Rivoli, no "Bastille" on Bastille, no "Notre-Dame" on Notre-Dame-de-Lorette. Same rule for both asks.
    - `tracks`: per (line, station pair) the polyline of the line's OSM `route=subway` ways between the two
      stations (shortest path on the line's ways from the way node nearest each station; rejected when a station is
      > 250 m from the line's ways or the path is > 2.2 × the chord + 300 m: chord instead). The builder prints the
      matched share; the bar is ≥ 95 % of Paris pairs, each unmatched pair listed.
    - Station and line names, roundels and transit labels **never** come from the base map: OSM transit features
      (`railway=*`, `public_transport=*`, stations, `route=*` names) are not extracted except the track geometry.
    - Size: the inner-Paris extract measured 23 KB water, 27 KB parks, 57 KB roads (lat/lon, 5 m); the whole metro
      area with tracks is estimated at ≤ 500 KB, API side only (the clients get per-card windows).
    - Licence: OSM is ODbL 1.0, the same licence as our bundle (`networks/LICENSE.md`); `SOURCES.md` gets the
      extract date and the Geofabrik extract it was built from (`ile-de-france-latest.osm.pbf`, by
      `api/scripts/build_basemap.py`).
    **Rejected: (b) MapKit + MapKit JS.** It needs the network (no offline Study), MapKit JS needs a signed JWT from
    the Apple developer account (a secret and an Apple-account change), the two renderers differ, and its labels give
    answers away: the point-of-interest filter can hide transit POIs but not street names or district labels
    ("Châtelet – Les Halles", "Opéra"), and the Apple Maps look doesn't fit the paper card. IGN BD TOPO (Licence
    Ouverte 2.0) is a fallback for water/parks if an OSM layer proves poor; it has no landmark set or metro tracks.
16. **Lines map** (`lines` angle on a mapped network). `prompt` stays `["lines"]`, so there is nothing to convert:
    the same card, same schedule; only its drawing follows the network (`transit.angle` `map`, `map.ask` `lines`).
    Window: decision 5 and 6 (same square, same dots, same labelled neighbours as the station's map card), but
    `edges` and `map.lines` hold **only the station's own lines** (each kept edge's `lines` filtered to them).
    Front: base map, every inside station as the same neutral dot (no line colour, no interchange size: both would
    give lines away), the station ringed at the centre, neighbour labels and places; no strokes, no roundels. Under
    the map the 039 lines block: the station name and one "?" roundel per line. Revealed: the station's lines'
    strokes and their map roundels fade in; the row roundels fill (039). Nothing else moves.
    Hint, accepted: dots aligned along a street-free curve, the neighbours' names and the number of "?" roundels
    (039 decision 1) all hint at the lines. That is the point of a map hint: recalling "Louvre–Rivoli is on line 1"
    is the knowledge being trained. The asked station's name is the prompt and is shown.
17. **Credit.** ODbL 4.3 needs a notice "reasonably calculated" to reach anyone who sees the map; the OSMF
    attribution guidelines (safe harbour) add: "The attribution format should not require individuals to interact
    with the map or produced work to see the attribution", placed "in the vicinity of the produced work", attributed
    to "OpenStreetMap"; static images are treated like interactive maps. A credit reachable only by holding the card
    (the 046 menu) therefore does **not** meet them on its own.
    **Owner decision (2026-12-07): no credit on the card.** The owner saw the 9 pt corner credit and asked for it to
    go back to the long-press menu only. Trade-off, accepted by the owner: this is below the OSMF safe harbour (a
    viewer of the card sees no credit without holding it); the credit stays reachable in two places:
    - In the Study menu (046) when the current card has `transit.map`: a row with `map.attribution` ("Map data ©
      OpenStreetMap contributors (ODbL). Stations and lines: Île-de-France Mobilités (ODbL, Licence Ouverte 2.0)"),
      which opens `https://www.openstreetmap.org/copyright` (the ODbL link the guidelines ask for), as the owner
      asked; and the station view footer (039) shows the same text. Accepted (manager, 2026-12-06): the footer may
      show the client constant "Map data © OpenStreetMap contributors (ODbL)" on a station with a map card, next to
      the station's `attribution`; no contract change.
    Nothing is drawn on the map square itself (no `study.map.credit`).

## User stories
- As the user learning Paris, I study a station card: I see the Seine, a park, a few grey boulevards, "Louvre" and
  "Pompidou Centre" in small grey capitals, coloured lines along their tracks, dots, "Louvre–Rivoli", "Hôtel de Ville", "Cité"…
  around a ringed dot in the centre, "?" under the map; I say "Châtelet", tap, and the "?" becomes Châtelet.
- As the same user, a lines card shows the same map with dots only and "Châtelet" with five "?" roundels under it;
  I say "1, 4, 7, 11, 14", tap, the five lines appear through the ringed dot and the roundels fill.
- As the user who already learned Paris with strips, the next time the API starts my strip cards are map cards, one
  per station, keeping the schedule of the line I knew least; my lines cards are the same cards, now on the map.
- As the user in a city without map data (or with a network my agent built), nothing changes.
- As an agent, `add_network("Paris metro", angles=["neighbours", "lines"])` works as before; `list_networks` tells me
  Paris has `map: true`, so I tell the user both kinds of card are drawn on a map, one map card per station.

## Acceptance criteria
| # | Criterion (observable) | Validated by |
|---|---|---|
| | **API (049a)** | |
| 1 | `list_networks` / `GET /networks`: Paris metro has `map: true`, the five other bundles `map: false`; after `add_network("X", data=…)` for any name, that network has `map: false` | unit (pytest) |
| 2 | `add_network("Paris metro", angles=["neighbours"])` on an empty deck creates one `["map"]` card per station and no `["neighbours", …]` card; `cards_added` = station count; with `lines=["1"]`, one map card per line-1 station | unit |
| 3 | `add_network("Lyon metro", angles=["neighbours", "lines"])` creates strip and lines cards exactly as before 049 (039 AC 2 unchanged), lines cards with `transit.angle` `lines` | unit |
| 4 | `angles=["map"]` → 422 / `ToolError` "Unknown angle 'map': use neighbours (drawn as a map on networks with map data), lines." and nothing saved | unit |
| 5 | Teaching order (039 decision 8): a station's map card is created when its first chosen line is walked; `due_cards` after a fresh Paris import serves line 1's first station first | unit |
| 6 | Map card `transit`: `angle` `map`, `map.ask` `station`, `map.credit` and `map.attribution` as in decision 17, `line` null, `stops` `[]`, `hidden` null, `from`/`to` null, `lines` `[]`, `map` as in "API changes"; `stations[0]` is the station at (0, 0) with its name; r follows decision 5 (tested on Châtelet = 1.2, La Défense = 2.5, a station with < 8 others in a 5-station test network) | unit |
| 7 | Window content (decision 6): every station within the square is a dot (`inside: true`); an edge with one end outside is kept with that end `inside: false`; an edge whose shape crosses the square with both ends outside is kept (synthetic network); an edge wholly outside is absent; an edge with both ends outside that reaches no more than 5 pt (1/30) inside the square is absent, and its line too when it has no other edge (République: no 7bis); a pair run by two lines (Paris 8 + 9, Richelieu–Drouot–Grands Boulevards) is one edge with `lines: ["8", "9"]` | unit |
| 8 | Labels: `name` is set only for `stations[0]`, its direct neighbours inside the window and, when fewer than 3 of those, at most 3 stations beyond a neighbour on the same line, inside the window, nearest first (Grands Boulevards: Bonne Nouvelle, Richelieu–Drouot, Strasbourg–Saint-Denis, Chaussée d'Antin–La Fayette, Opéra; Châtelet and République: neighbours only); the asked station is never among the added names; no offered name shares a significant word with the asked station (La Défense: no "Esplanade de La Défense"; tested over every Paris window); every other station has `name: null`; `map.lines` lists the lines of the kept edges in network order with colours | unit |
| 9 | Coordinates rounded to 3 decimals, `y` grows southward (a station south of the target has `y > 0`), inside dots within −1…1; an edge's `points` are its track between `a` and `b` (Châtelet → Pont Neuf on line 7 has ≥ 1 point), `[]` for a chord | unit |
| 10 | Text versions (decision 9): Châtelet's map card front and back exactly as in decision 9; its lines card exactly as 039 | unit |
| 11 | Conversion (decision 10): a Paris deck imported with strip cards (MAPPED patched empty), some reviewed, re-imported with Paris in MAPPED → each station has exactly one `["map"]` card; for Châtelet it has the `id`, `due`, `stability` of its reviewed strip card with the lowest stability; the other strip cards are gone, their `ReviewLog` rows stay; a station with no reviewed card keeps its first line's card id as a new card; every `["lines"]` card keeps its id and schedule | unit |
| 12 | Reverse conversion: Paris map cards, then `add_network("Paris metro", data=<bundle file content>)` → strip cards, each station's map card kept as its first line's strip card (same id and schedule), the rest new; lines cards unchanged with `transit.angle` `lines`; `map: false` | unit |
| 13 | `sync_station_maps`: on start with a deck in the wrong form, the cards are converted once; a second start changes nothing (`cards_added` 0, no deletions); an agent-data network is never touched; a row whose import raises is logged and skipped while the next row is converted | unit |
| 14 | Payload size: the largest Paris window (all 321 map cards and all lines cards computed) serialises to ≤ 12 KB; a `GET /cards/due` with `Accept-Encoding: gzip` is gzip-encoded | unit |
| 15 | MCP `INSTRUCTIONS`, `list_networks` / `add_network` docstrings and `learn_transit` contain the texts in "Agent texts" | unit (text present) |
| 16 | Base map (decision 15): Châtelet's `map.base` has ≥ 1 `water` polygon (the Seine) and ≥ 1 `roads` line; `places` holds "Pompidou Centre" and "Notre-Dame"; Louvre–Rivoli's and Palais Royal–Musée du Louvre's windows have no "Louvre" place; no base string equals or contains a station name of the network (test over all windows) | unit |
| 17 | Lines map (decision 16): Châtelet's `["lines"]` card on Paris has `transit.angle` `map`, `map.ask` `lines`, `transit.lines` = its 5 lines (039 order); every `map.edges[].lines` ⊆ those lines and `map.lines` = those lines present; `stations` and labelled names identical to its map card's | unit |
| 18 | `build_basemap.py` on the committed extract reproduces `paris-metro.basemap.json` byte for byte and reports ≥ 95 % of Paris station pairs matched to a track | unit (pytest on the builder) |
| | **iOS (049b) and web (049c)** | |
| 19 | A station map card's front (design notes): a square of 340 at most (iOS: 340 pt; on the web it shrinks, down to 200 px at least, so the answer under it always fits in the stage; same size on both faces) with the base map (water, parks, roads, place labels), line strokes along `points` in their colours to the square's edge, fading there, a dot per `inside` station, the asked station as the large ink-ringed dot at the centre, a roundel where each line crosses the edge, the neighbour labels, no credit; "?" under the map; no other station name anywhere | UI (both) |
| 20 | Tapping the station map card (`study.reveal`, web: Space too) replaces the "?" with the station name; the map does not move or change; the rating row appears | UI (both) |
| 21 | A lines map card's front: the same base map, dots, centre ring and neighbour labels (no credit), **no stroke, no map roundel and no line colour anywhere**, every non-centre dot the same neutral style; under it the station name and one "?" roundel per line (039) | UI (both) |
| 22 | Tapping the lines map card draws the station's lines (strokes and map roundels fade in) and fills the row roundels; dots, labels, places and the name don't move | UI (both) + unit (layout identical on both faces) |
| 23 | An edge with several lines is drawn as parallel strokes side by side (Paris 8 + 9), centred on its track | UI (screenshot) + unit (layout model) |
| 24 | Roundel, neighbour label then place label placement (design notes) are pure and deterministic, tested on shared fixtures (Châtelet map and lines, La Défense, Grands Boulevards, République map JSON from 049a) with the same result on iOS and web: no two labels or roundels overlap (4 pt), no label covers a dot other than its own or leaves the square, each neighbour label is nearest its own dot (the design notes' anchor and target-ring rule); a label that fits nowhere is skipped (a neighbour is still named in the accessibility label) | unit (both) |
| 25 | Light, dark, forest: line colours unaltered, base layers and dots in the map tokens, labels in tokens | UI (screenshot) |
| 26 | Inline edit / tap-to-edit is not offered on either map card; the Study menu (046) is, and on a map card it has the map-data row showing `map.attribution`; choosing it opens openstreetmap.org/copyright (iOS: `openURL`; web: new tab) | unit + UI |
| 27 | The station view (editor, 039 AC 25) lists a map card as "Map" (next to "Lines"); its footer shows the station's `attribution` and, for a mapped network, the OSM credit | UI (both) + unit |
| 28 | `DecodingTests` / `decoding.test.ts` decode a real map `Card` of each ask (Châtelet, from an API response) and a `Network` with `map`; an older-style payload without `map` still decodes (`map` nil / false) | unit |
| 29 | A strip card and a text lines card (Lyon) render exactly as before (039 screenshots unchanged) | UI (both) |

## Screens & states
All light + dark; iOS under `qa/screenshots/<run>/`, web under `…/web/`.
- `study-map-front`, `study-map-revealed`: Châtelet (dense hub, Seine, landmarks).
- `study-map-terminus`: La Défense (sparse, r = 2.5 km, one line leaving the edge).
- `study-map-shared`: Grands Boulevards (lines 8 + 9 side by side).
- `study-linesmap-front`, `study-linesmap-revealed`: Châtelet lines card on the map.
- `study-map-forest`, `study-linesmap-forest`: Châtelet in forest (iOS only).
- `study-map-menu`: the Study menu open on a map card, the map-data row visible.
- `editor-station-map`: Châtelet's station view listing "Map", "Lines", with the footer credit.

## Data
- **Stations and lines**: unchanged bundle (039; IDFM, ODbL 1.0 + Licence Ouverte 2.0, `networks/SOURCES.md`).
- **Base map and tracks**: OpenStreetMap (ODbL 1.0), one extract per mapped network, simplified, in
  `networks/<slug>.basemap.json` (decision 15): `{source, licence, attribution, credit, extracted, water: [[[lat,
  lon, …]]], parks: [...], roads: [[lat, lon, …]], places: [{name, lat, lon}], tracks: [{line, a, b, points: [lat,
  lon, …]}]}` (rings and lines as flat arrays, 5 decimals). Rebuilt by the builder; never edited by hand.
- **Notice**: decision 17. The machine-readable offer (ODbL 4.6) is the public repo's `networks/` folder, linked
  from `LICENSE.md`, which gains the OSM line.
- **Not used**: map tiles or tile services, MapKit / MapKit JS (decision 15), any OSM name other than the curated
  places' positions.

## API changes (049a)
`Transit.angle` gains `"map"`; `Transit` gains `map: TransitMap | null` (null for `neighbours` / `lines`).
`Network` gains `map: bool`. No endpoint, table or column changes; `Note.station` unchanged.
```json
"transit": {"angle": "map", "network": "Paris metro", "line": null, "stops": [], "hidden": null,
  "from": null, "to": null, "lines": [],
  "map": {
    "ask": "station",
    "stations": [
      {"name": "Châtelet", "x": 0.0, "y": 0.0, "inside": true},
      {"name": "Pont Neuf", "x": -0.297, "y": 0.007, "inside": true},
      {"name": null, "x": 0.52, "y": -0.77, "inside": true},
      {"name": null, "x": 1.84, "y": -0.2, "inside": false}
    ],
    "edges": [{"a": 0, "b": 1, "lines": ["7"], "points": [-0.1, 0.0, -0.2, 0.004]},
              {"a": 2, "b": 3, "lines": ["11"], "points": []}],
    "lines": [{"line": "7", "color": "#FA9ABA", "text_color": "#000000"}, {"line": "11", "color": "#704B1C", "text_color": "#FFFFFF"}],
    "base": {"water": [[[-1.14, 0.12, 0.3, 0.2, 1.14, 0.4, 1.14, 0.5, -1.14, 0.2]]],
             "parks": [], "roads": [[-1.14, -0.4, 1.14, -0.1]],
             "places": [{"name": "Pompidou Centre", "x": 0.21, "y": -0.13}]},
    "credit": "© OpenStreetMap · IDFM",
    "attribution": "Map data © OpenStreetMap contributors (ODbL). Stations and lines: Île-de-France Mobilités (ODbL, Licence Ouverte 2.0)"
  }}
```
- `ask`: `station` (the `["map"]` card: name the ringed station) or `lines` (a `["lines"]` card on a mapped
  network: which lines serve it; `transit.lines` then holds its lines as on the 039 lines card).
- `stations`: `[0]` the asked station; then inside stations by distance, then outside endpoints. `name` per
  decision 6.
- `edges`: `a`, `b` index `stations`; `lines` the line labels running that pair, network order (`ask` `lines`: only
  the station's lines); `points`: flat `x, y` pairs of the track between `a` and `b`, in `a` → `b` order, `[]` =
  straight chord.
- `lines`: every line in `edges`, network order, with colours (039 `TransitLine`).
- `base`: `water` and `parks` = polygons, each a list of rings (flat `x, y` arrays; first ring outer, the rest
  holes; fill even-odd); `roads` = flat polylines; `places` = landmark labels after the per-card filter
  (decision 15). All clipped to ±1.14.
- `credit`: a short credit ("© OpenStreetMap · IDFM"); stays in the payload but is **not drawn** on the card and
  no client uses it (decision 17); kept so the contract doesn't change. `attribution`: the full notice (Study menu
  row).
Models: `TransitMap {ask: "station" | "lines", stations: [MapStation], edges: [MapEdge], lines: [TransitLine],
base: MapBase, credit: str, attribution: str}`, `MapStation {name: str | None, x: float, y: float, inside: bool}`,
`MapEdge {a: int, b: int, lines: [str], points: [float]}`, `MapBase {water: [[[float]]], parks: [[[float]]],
roads: [[float]], places: [MapPlace]}`, `MapPlace {name: str, x: float, y: float}`. `NetworkImported` unchanged.

`transit.py`: `MAPPED = frozenset({"Paris metro"})`; `basemap(bundled_name)` (cached load of the `.basemap.json`);
`map_view(network, data, basemap, station, ask) -> TransitMap`; `plan()` takes `mapped: bool` and emits `["map"]`
instead of `["neighbours", line]`; `card_view` handles `["map"]` and, when mapped, `["lines"]`.
`deck.py`: `add_network` computes `mapped` (decision 3), converts (decision 10); `_card_read` builds the map from
the stored row data plus the bundle's base map; `sync_station_maps(engine)` called in `app.py` after `prune`.
`app.py`: `GZipMiddleware(minimum_size=1000)`.

## Agent texts (049a, exact changes in `mcp_server.py`)
`INSTRUCTIONS`, the `station` bullet, replace "Its cards are angles, … `prompt` ["lines"])." with:
> Its cards are angles, not directions. `neighbours` is where the station sits: on a bundled network with map data
> (`list_networks`: `map: true`) one card per station, a small map of the area with its name hidden (`prompt`
> ["map"]); on any other network one card per line serving it, the line strip around it with its name hidden
> (`prompt` ["neighbours", "<line>"]). A network has one form or the other, never both. `lines` (stations with 2+
> lines: which lines serve it; `prompt` ["lines"]): on a `map: true` network the app asks it on the same map,
> station dots without the lines.

`list_networks` docstring: after "`attribution`" add "`map` (true: both angles are drawn on a map of the area, and
`neighbours` is one map card per station; map data is ours and comes with the bundle)". Replace "`stations`: how
many stations, i.e. `neighbours` cards for that line" with "`stations`: how many stations, i.e. strip cards for that
line when `map` is false".

`add_network` docstring: replace the `"neighbours" = …` sentence with:
> "neighbours" = where each station sits: on a bundled network with `map: true`, one map card per station (a small
> map of the area, its name hidden; strip cards are then never made); otherwise one card per (station, line): the line
> strip around the station, its name hidden. Map data comes only with the bundle: `data` you pass always gives strips.

append to the `"lines" = …` sentence: "On a `map: true` network the app shows it on the map, without the lines."
and after "Re-importing a bundled name without `data` replaces data an agent sent earlier for it with the bundle."
add "On a map network this also turns strip cards into map cards (and `data` turns them back), keeping each station's
schedule."

`LEARN_TRANSIT` step 2, replace the `neighbours` bullet with:
> - neighbours: where each station sits. If the network has `map: true`: one card per station, a small map of the
>   area with that station hidden ("?") among its neighbours' names (about as many cards as stations on the chosen
>   lines). Otherwise: one card per line serving each station, the line strip with that station hidden ("?") between
>   its neighbours (as many cards as the lines' station counts added up).

and add to the `lines` bullet: "(On a `map: true` network it is asked on the map, station dots without the lines.)"
Step 3 (not bundled) gets: "(Networks you build from data get line strips, not maps.)" after "then call
`add_network` with `data`."

## TCA shape (iOS, 049b)
No new feature module or action; the map is presentational like the strip.
- `APIClient`: `Transit.Angle.map`; `Transit.map: TransitMap?` (`TransitMap` with `Ask` enum `station` / `lines`,
  `MapStation`, `MapEdge`, `MapBase`, `MapPlace`, `Codable`, `Equatable`, `Sendable`); `Network.map` (if `Network`
  is decoded). `TransitFixtures` / `InMemoryAPIClient`: a separate `mock-station-map` deck
  (`LA_CARTE_API=mock-station-map`, `stationMapFixtures`): Châtelet (map + lines map, as two separate notes),
  La Défense, Grands Boulevards, République and Sentier map cards, JSON copied from the real API (049a's pytest
  snapshots in `api/tests/fixtures/station-map/`); `mock-transit` (039) is unchanged.
- `DesignSystem` (`TransitViews.swift`): `StationMap(map:revealed:)` (Canvas: base layers, strokes, fade mask, dots;
  SwiftUI `Text` labels, places and `LineRoundel`s positioned from the layout; no credit on the map; for `ask == .lines` no
  strokes/roundels until revealed and neutral dots) and `StationMap.Layout` (pure: points, parallel-stroke offsets,
  roundel, label then place placement, computed once from the payload so both faces share it; unit-tested for AC
  22–24); `Theme.Station` map tokens (design notes). Gallery entries: Châtelet map and lines map front/revealed,
  La Défense, Grands Boulevards.
- `StudyFeature`: `StudyCardView.station` gets `case .map`: `StationMap` plus, by `map.ask`, the "?"/name slot or
  the existing lines block (name + `TransitLinesRow`); the edit gesture is not attached. The Study menu (046) shows
  the map-data row when `card.transit?.map != nil`; tapping it sends `.mapCreditTapped`, whose effect calls
  `@Dependency(\.openURL)` with the copyright URL (no new dependency).
- `NoteEditorFeature`: the card label for `["map"]` is "Map"; the footer adds `map` credit when `Network.map` /
  the station's attribution says so (server text, no client logic).
- Delegate actions: none.
- Shared fixtures: 049a commits the Châtelet (both asks), La Défense, Grands Boulevards map payloads as JSON test
  fixtures (pytest snapshot); iOS and web copy them for AC 24 and 28.

## Web (049c)
`types.ts` (`transitAngles` + `"map"`, `TransitMap`, `MapStation`, `MapEdge`, `MapBase`, `MapPlace`,
`Network.map`), `api.ts` (types only; `isKnown` accepts `map`), `decoding.test.ts`; `StationMap.svelte` (inline SVG:
base paths, strokes, dots, labels as SVG `<text>` with token classes; data colours only as presentation attributes,
no `style=`, CSP), a pure `lib/transitMap.ts` layout (same rule and numbers as iOS, vitest for AC 22–24),
`TransitCard.svelte` branch by `map.ask` (the lines branch reuses the existing lines row), `ReportMenu.svelte`
map-data row (link, `target="_blank" rel="noopener"`), `lib/transit.ts` card label "Map". Same test ids as iOS.

## Accessibility identifiers
iOS `accessibilityIdentifier` = web `data-testid`.
- `study.map`: the map square, one accessibility element on iOS. Label, `ask` station: "Map around the hidden
  station. Lines 1, 4, 7, 11, 14. Next to: Les Halles, Louvre–Rivoli, Hôtel de Ville, Cité, Pont Neuf. Near:
  Pompidou Centre, Notre-Dame" (every labelled neighbour and place in the payload, drawn or skipped); revealed: "Map
  around Châtelet. …". `ask` lines: "Map around Châtelet. Next to: …. Near: …" (no lines before reveal); revealed
  adds "Lines 1, 4, 7, 11, 14".
- `study.map.answer`: the slot under a station map ("?" then the name).
- `study.menu.mapCredit`: the map-data row in the Study menu.
- On a lines map the existing `study.lines`, `study.lines.station`, `study.lines.roundel` wrap the block under the map.
- Web only (SVG children stay queryable there): `study.map.label` on each drawn neighbour label,
  `study.map.place` on each drawn place, `study.map.roundel` on each map roundel, `study.map.stroke` on each stroke.
Existing `study.card`, `study.reveal`, `study.front` (wraps the map and what's under it), `study.back` (the revealed
name, or the roundel row on a lines map) stay.

## Design notes (design-lead)
Base (2026-12-06, design-lead + one design-critic round, chords, no base map): the dots, strokes, target,
roundels and neighbour-label rules below. Renders `docs/design/renders/049/{chatelet,saintpaul,italie,ladefense,
lille}-*.png` (v1 look, superseded for Paris by the base map) and `prototype.swift`; rejected:
`rejected-onmap-chatelet-*` ("?" on the map), `rejected-ladefense-r3.5km-front-light.png`.
Revision (architect, 2026-12-06, owner's base map and lines map): `base-{chatelet,birhakeim}-*.png`,
`linesmap-{chatelet,republique}-*.png`, from `prototype-basemap.swift` with payloads from `window-basemap.py`
(OSM extract via Overpass; the mockup matched only ≈ 45 % of pairs to tracks, the rest are chords: the production
builder's bar is 95 %). Superseded by the final below.
**Final (design-lead, 2026-12-06; blind A/B with design-critic: final 6.5/10, revision 4/10, then the critic's
blocking fixes applied)**: base tints, line casing, label styles and the placement and priority rules in this table.
Renders `final-{map,linesmap}-{chatelet,birhakeim,republique}-{front,revealed}-{light,dark,forest}.png` (Châtelet in
all three themes, Bir-Hakeim and République light), from `prototype-map-final.swift` (same payloads). Real
`StudyView`, 402 × 874 pt. The table is what 049b/049c build; where it differs from the revision, it wins.

| Part | Value |
|---|---|
| Block | 340 pt square (`Theme.Station.maxWidth`), centred, no frame, no fill (paper). In the card's `ScrollView`, vertically centred like the strip. iOS keeps the fixed 340: the card scrolls, so a short screen (iPhone SE, a lines card, large Dynamic Type) scrolls to the answer rather than cutting it; no shrink. Web: 340 at most, smaller in a short stage (see Web). Window −1…1 maps into the square inset by a 20 pt fade band (300 pt across, 150 pt per unit): the target is always at the centre |
| Layers (bottom up) | parks, water, roads, line casings, strokes, dots, roundels, neighbour labels, place labels (no credit, decision 17). One mask fades every layer except dots, labels and roundels to clear over the outer 20 pt |
| Base map | `mapWater` light `#D5E3EB`, dark `#22303A`, forest `#112828`; `mapPark` `#E3EBD9` / `#202A20` / `#132A1C`; `mapRoadColor` `#ECECE6` / `#2A2A2A` / `#1A2A21`, 3 pt (`mapRoad`), round caps and joins. Every base fill is 1.13–1.29:1 against `background`: the Seine leads, then parks, then streets, all far below every line colour. No outlines, no names |
| Line casing | Under all strokes, each edge drawn once in `background`, as wide as its strokes plus `mapCasing` 1.5 pt each side, round caps and joins; casings first, then every stroke. A line therefore always meets paper, never water or a park, so the 1.5:1 floor against `background` holds everywhere (uncased, Paris 9 on light water was 1.24:1 and 14 on dark water 1.20:1). Faded with the strokes; `ask` lines: hidden with the strokes on the front |
| Places | Map furniture, not names to read: `.caption2` semibold, **uppercased** (display only), tracking 0.6, `recededInk`, the 2 pt `background` halo, no marker, one line |
| Answer slot (`ask` station) | Under the map at `Theme.Spacing.l` (24): "?" `.cardFace` `ink`, centred. Revealed: the name `.cardFaceSmall` `ink`, centred, `.balancedLines()`, same slot; cross-fade `Motion.standard`, kept under Reduce Motion. Nothing moves on reveal |
| Lines block (`ask` lines) | Under the map at `Theme.Spacing.l`: the 039 lines block unchanged (name `.cardFace`, `linesGap`, `TransitLinesRow`; name recedes on reveal) |
| Credit | None on the map (decision 17): the menu row and the station view footer carry it |
| Strokes | 5 pt in the line `color`, along the edge's `points`, round joins; round caps on a single-line edge, butt caps on a shared one. A shared edge draws its lines side by side, 5 pt centre to centre, centred on its track, in `lines` order. An edge to an `inside: false` station continues past the square along its last segment. `ask` lines: hidden on the front, fade in on reveal (`Motion.standard`) |
| Dots | `inside` stations only. `ask` station: 12 pt, `Theme.background` fill, 3 pt ring in the line colour; interchange (2+ lines among its edges): 14 pt, 3 pt `ink` ring. `ask` lines: every non-target dot 12 pt, 2.5 pt `secondaryInk` ring, on both faces |
| Target | 26 pt, `background` fill, 4 pt `ink` ring: the screen's one focal point; no "?" inside (the "?" is under the map: the slot or the roundels) |
| Roundels | One per line, 20 pt (`LineRoundel`, label `.caption` semibold, capsule rule of 039), placed before labels, on the line's stroke where it crosses the window edge (start of the fade). Every crossing of the line at the edge (0, then −10 pt into the band; clockwise from north) is tried before any slide inward (+12, +24, +36 pt, again clockwise); 4 pt from any dot, 6 pt from another roundel; never further in. **Every offset is a distance walked along the stroke's polyline** (vertex to vertex from the crossing, stopping at its end), never along the crossing segment's straight line, so the roundel stays centred on the stroke where it bends (the straight slide put it 1–4 pt off the stroke on curves). `ask` lines: placed the same way (so the layout is shared), drawn only when revealed |
| Labels | The named stations of the payload (server rule, decision 6: direct neighbours inside the window, plus up to 3 stations beyond them when fewer than 3 are named). Names to read: `.footnote` regular, `ink`, sentence case as in the data, **one line, never wrapped, never truncated** (`.lineLimit(1)` + `.fixedSize()`, measured with the same font). A 2 pt `background` halo on every map label (iOS: the text drawn 16 times offset on a 2 pt circle under itself; web: `paint-order="stroke"`, 4 px stroke). Stations and places differ in case, weight, size and colour at once, so each kind is told apart without reading |
| Label priority | Placed in this order; a later item never moves an earlier one: (1) the target; (2) roundels; (3) station labels (every named station but the target, whether neighbour or beyond), nearest the target first; (4) places, nearest the target first, at most `mapPlaceLimit` 3. Anything that fits nowhere is **dropped**, never squeezed, wrapped or shrunk: a dropped neighbour stays in the accessibility label, a dropped place is simply not drawn |
| Neighbour slots | 8 slots `mapLabelGap` 4 pt off the dot's ring: E/W vertically centred on the dot (then raised, then lowered, by a third of the label's height), the diagonals with the label's corner at the gap, N/S centred, **then slid horizontally by a sixth, a third, a half of the label's width, alternating away from the target and toward it (+1/6, −1/6, +2/6, −2/6, +3/6, −3/6; "away" is east when the dot is east of the target or level with it, else west)**. A slide toward the target is still subject to the keep-out and the target ring test below. Order: slots within 90° of "away from the target" first; inside each half, beside (E/W) before diagonals before above/below; then by angle to "away" |
| Neighbour rejects | A slot is rejected if it leaves the square (2 pt inset), comes within `mapLabelClearance` 4 pt of any other dot, the target, a roundel or a placed label, is not clearly its own dot's, or enters the target's keep-out. **Own dot**, with `own` = the distance from its dot's centre to the label box and the **anchor** = the box's point nearest that centre: every other dot (i) has its centre farther than `own` + 4 pt **and** at least 2 × `own` from the anchor (a dot past the label's far end doesn't claim it; one beside its start does), (ii) has its ring more than 1 pt farther from the box than its own dot's ring, and (iii) when its centre is level with the label (inside the box's height), is more than 12 pt + its radius beyond either end of the box (a name never ends next to another dot on its row); the target's **ring** (centre − 13 pt) is ≥ 12 pt farther from the box than its own dot's ring. **Keep-out**: the target's row band (centre ± (13 + 4) pt, 75 pt either side) and column band (centre ± 17 pt, 40 pt above and below); a label may enter **the row band only when it lies beyond its own dot horizontally (box entirely past the dot's ring) and that dot's ring overlaps the label's height; the column band only when it lies beyond the dot vertically and the ring overlaps the label's width**. Its dot then really sits between it and the target (a label merely past its dot's x, with the dot above or below it, read as the target's own name). Tiers, first hit wins, "crossing" tested on the box grown by the 2 pt halo: (a) away half, crossing no stroke; (b) any slot, crossing no stroke; (c) away half, crossing only its own lines (the strokes leaving its dot), **none of them through its first or last letter: the glyph box's two ends, `mapLabelEnd` 0.4 × its height wide, without the top and bottom `mapLabelEndInset` 0.2 × its height (its own line may pass above or below a letter, not through it)**; (d) any slot, same; **(e) away half, other stations' lines crossing it through the middle: those strokes cover at most `mapLabelCrossing` 1.5 × the label's height inside the box (steep, cut by the halo; a line along a name is refused) and none enters its first or last letter: the glyph box's two ends, each `mapLabelEnd` 0.4 × the label's height wide (≈ one letter at `.footnote`), tested on the box itself, **not** grown by the halo (a line passing just past the end is cut by the halo and touches no letter), and its own lines kept out of the letters as in (c); (f) any slot, same**. Strokes count for `ask` lines too, so nothing moves on reveal |
| Place slots | Centred on the point, then 12 pt (`mapPlaceShift`) above, below, then beside (near edge 6 pt from the point) level, raised and lowered, **then the same at 24 pt (2 × `mapPlaceShift`): above, below, beside raised, beside lowered**. **Inside the square inset 4 pt** (the fade band allowed: labels don't fade); rejected within **6 pt** of a dot or 4 pt of a roundel or label, or when strokes cover more of it than its height (a line may cross a place label, never run along it). Among the rest: the first slot 3 pt clear of every stroke, else the first one left |
| Lines card, revealed | Dots on none of the drawn lines (no kept edge ends at them) recede to opacity 0.3 (`mapOffLineDot`) with the strokes' fade, so no dot floats off a line. Front: every dot alike. Nothing moves |
| Same on both faces | Roundels, labels and places come from one layout per payload; the faces differ only in what is drawn (strokes, roundels, receded dots, the answer), never in which labels exist or where |
| Colours | 039 decision 12: data colours unaltered in light, dark, forest; dots, labels, casing and base layers in tokens. Lowest stroke contrast on paper: light 9 1.54:1, 1 1.59:1; dark 14 1.55:1; forest 14 1.60:1, all above the 1.5:1 floor; the casing keeps every stroke on paper, so the base layers never lower it |
| Dynamic Type | Geometry fixed; map labels and places scale up to `.xxxLarge` (bigger = more skipped); the answer slot and lines block follow the card's `.accessibility2` cap |
| Tokens (iOS) | `Theme.Station`: `mapStroke 5`, `mapCasing 1.5`, `mapDot 12`, `mapInterchange 14`, `mapTarget 26`, `mapRoundel 20`, `mapFade 20`, `mapLabelGap 4`, `mapLabelClearance 4`, `mapLabelCrossing 1.5` (× label height), `mapLabelEnd 0.4`, `mapLabelEndInset 0.2` (both × label height), `mapHalo 2`, `mapPlaceShift 12`, `mapPlaceLimit 3`, `mapPlaceTracking 0.6`, `mapOffLineDot 0.3`, `mapRoad 3`; fonts `mapLabelFont` (`.footnote`), `mapPlaceFont` (`.caption2` semibold); colours `mapWater`, `mapPark`, `mapRoadColor` (values in "Base map"). No `mapLabelMaxWidth`: labels never wrap |
| Web | Same numbers in CSS px. One inline `<svg viewBox="0 0 340 340">`; base paths with `fill-rule="evenodd"` and token classes; labels and places are SVG `<text>` with `x`/`y`; data colours only as `stroke=`/`fill=`; fade = `<mask>` with two `<linearGradient>`s; halo = `paint-order="stroke"`, 4 px stroke in the background class; casing = the edge path stroked in the background class first; place text uppercased in the string (not CSS) with `letter-spacing: 0.6px`, so `getBBox()` measures what is drawn. Measure with `getBBox()`, then the same placement function and the same fixtures (AC 24). Base colours as `--color-map-water`, `--color-map-park`, `--color-map-road` per theme, same values as iOS. Answer slot / lines block in HTML. **Size (fix 2026-12-07)**: the square is 340 px at most and shrinks, down to 200 px at least, so the answer under it always fits in the stage, like `photo-fit` for photos: `map-fit` (station card, keeps `--map-answer` = 24 px gap + two lines of card-3) and `map-fit-lines` (lines card, keeps `--map-lines` = gap + name + `linesGap` + 44 px roundels) in `app.css`, from the stage's height only, so nothing moves on reveal. Under 200 px the stage scrolls. Measured: 340 at 390 px wide, 294 (station) / 244 (lines) at 1440 × 900 (Study's ≈ 390 px stage, card scale 1.25; a fixed 340 cut the answer in half). The SVG scales as a whole from its 340 viewBox, so placement is unchanged |

`docs/design-system.md` has the rules engineers follow ("Content colours" and "Station map" under Components).
**Label revision (design-lead, 2026-12-06, on 049a's real tracks)**: the final rules, tuned on mockups, left busy
stations nearly or entirely unnamed on real data (Grands Boulevards: no name and no place; Châtelet: Hôtel de Ville
and Les Halles dropped; République: 3 of 8 neighbours, and "Temple" level with the target, read as the answer). Revised
in this table: N/S slots slide away from the target; ownership from the label's anchor plus the ring, row and 2×
tests; the target keep-out; a sixth tier letting another line cross a label's middle under its halo; places allowed in
the fade band, on a second 24 pt row, 6 pt clear of dots; roundel offsets walked along the stroke (049c's fix,
confirmed). Two blind design-critic rounds against the final rules on the same data (real web renders, 049c
harness): round 1 proposal 5 / final 4; round 2 proposal 6.5 / final 5.5 ("B is better, mostly because it gives more
context"); round 2's blocking items were then addressed for Les Halles (row rule) and Hôtel de Ville (keep-out), the
others are listed below. Renders `real-map-{chatelet,grandsboulevards,republique,ladefense}-front-light.png`,
`real-linesmap-chatelet-revealed-light.png`; the same three under the final rules: `real-before-map-*`.
**Round 3 (design-lead, 2026-12-06)**, measured on the real fixtures with the node parity tool (iOS text sizes, the
same as WebKit at 1x): v3 as built (74c8925) drew Châtelet 6 of 7, République 5 of 8, Grands Boulevards 0 of 5,
Sentier 1 of 4, La Défense 2 of 2. The 6 pt end clearance, grown by the halo, was what cost the most names: it
refused lines that pass *past* a label's end. Revised in this table: the end test is the first and last letter of the
glyph box (`mapLabelEnd`), and now covers a label's own lines too (`mapLabelEndInset`); the keep-out exception needs
the label's own dot really between it and the target; N/S slides alternate away from and toward the target.
Measured (node tool, iOS sizes; WebKit at 2x gives the same counts): **Châtelet 7 of 7** + Sainte-Chapelle (lines
card 7 of 7); **République 6 of 8** (Jacques Bonsergent in, Oberkampf out: its own lines 5/9 ran through the "O")
+ Pompidou Centre; **Grands Boulevards 2 of 5** (Bonne Nouvelle, Opéra) + Louvre; **Sentier 2 of 4** (Bourse, now
above its dot off the target's row, Arts et Métiers) + Louvre; **La Défense 2 of 2**. Blind design-critic rounds on
real web renders (402 × 874, 1x text widths): round 1 v3 4.6 / end rule only 5.6 / end rule + fallback names 5.9;
round 2 end rule + fallback 5.2 / this table + fallback 6.2 (B in every set but La Défense, tied).
Still below 3 names: Grands Boulevards and Sentier. Their other offered names (Richelieu–Drouot, Strasbourg–Saint-Denis,
Chaussée d'Antin–La Fayette, Réaumur–Sébastopol, Quatre-Septembre) are 105–178 pt long and every slot runs out of
the square, covers the target's top or bottom, or sits on another dot; no rule change short of those reaches 3.
Proposed (architect, contract): **fallback names**, every other inside station named with a flag (`extra`), drawn
after the offered names, nearest first, only while fewer than 3 names are drawn, and listed as "Near:" not "Next
to:" in the accessibility label. Measured with it: Grands Boulevards 3 (+ Bourse), Sentier 3 (+ Bonne Nouvelle);
nothing else changes. Remaining critic items (round 2, in both versions): Temple on République's row 24 pt from the
ring with Arts et Métiers' dot 5 pt under it; Esplanade de La Défense under the target (24 pt); Bonne Nouvelle on
Grands Boulevards' row and 5.8 pt over Strasbourg–Saint-Denis; Arts et Métiers (Sentier) level with Étienne Marcel;
Pyramides 6.5 pt from an unnamed dot. The critic's fix, 10 pt from every other dot, costs République 2 names (4 of 8):
an owner trade-off, not taken here. Renders (this table, 1x text widths): `real-map-{chatelet,republique,grandsboulevards,sentier,ladefense}-front-light.png`;
with fallback names: `real-fallback-{grandsboulevards,sentier}-front-light.png`.

Decided (was a known gap, 2026-12-06): **thin windows name the stations beyond.** Grands Boulevards named only its
two neighbours, both on the shared 8/9 track between dense unnamed dots, and the label rules dropped both. When
fewer than 3 neighbours are named, the server also names up to 3 stations beyond a neighbour on the same line, inside
the window, nearest first (decision 6, AC 8); Grands Boulevards now offers Bonne Nouvelle, Richelieu–Drouot,
Strasbourg–Saint-Denis, Chaussée d'Antin–La Fayette and Opéra. Interchanges are not named for being interchanges. No
contract change: clients place every named station with rule (4), nearest first.
Decided (manager, 2026-12-06, critic + review fixes): **no offered name gives the answer away** and **edges only in
the fade band are dropped** (decision 6, AC 7, AC 8). La Défense no longer offers "Esplanade de La Défense" (it offers
Pont de Neuilly, from the stations beyond); République loses 7bis (3 edges). Châtelet keeps every edge: its pink
smear along the bottom is not a band-only edge but line 7's Sully–Morland → Jussieu edge (Sully–Morland is inside),
whose last track segment runs almost parallel to the bottom edge (≈ (−0.11, −0.01)); the clients' "continues past the
square along its last segment" extends it back across the bottom band. That is a client fix (extend only when the
outside end lies inside the 340 pt square), not a payload one.
Remaining critic items (round 2): "Temple" sits between its dot and Arts et Métiers' dot; "Filles du Calvaire" sits
below its dot between two line 8 dots; line 11 cuts "Arts et Métiers" between words; the "O" of "Oberkampf" meets its
own line 5/9. The critic also suggests a larger map (the square uses ≈ 40 % of the screen height): a separate layout
decision. Where all of a line's edge crossings are blocked by dots, its
roundel slides up to 36 pt inward along its stroke (Bir-Hakeim 8, République 8 and 9). Place d'Italie's line 7 may
still get no roundel (v1).

## Phasing
1. **Phase 1 (this spec): Paris.** 049a ∥ 049b ∥ 049c → code-reviewer → design-critic (implemented screens) →
   qa-validator (iOS `mock-station-map`, web e2e seeded through `POST /networks` Paris with
   `lines: ["1", "4", "8", "9"]`) → merge together → version tag (decision 14).
2. **Later: Lyon, Marseille, Lille, Toulouse, Rennes** (backlog), each with its own base map extract and landmark
   list, after design-lead reviews a dense and a sparse station per city.

## Open owner questions
1. Converting existing strip cards to map cards keeps each station's **weakest** schedule (decision 10). Default;
   the owner can override (e.g. keep the strongest, or start fresh).
2. ~~**Credit on the card.**~~ Answered 2026-12-07: no corner credit; the credit lives only in the long-press menu
   and the station view footer (decision 17). The `base-*`, `linesmap-*` mockups still show the old corner credit.

## Out of scope
- Street, park or water names; buildings; any tile or raster base map; pinch/zoom, panning, tap-to-locate.
- Map cards for agent-built networks (owner decision: map data is ours).
- Termini/direction on the map (the strip's ↑/↓ labels); line roundels beyond the design notes.
- Cities other than Paris (backlog); importing a network from the app (backlog 109); RER/tram bundles (backlog 110).
- VoiceOver/text-size tests (until release).
