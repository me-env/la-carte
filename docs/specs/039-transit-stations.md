# 039 — Transit stations: learn a metro network as line strips

Status: ready
Owners: design-lead (strip design notes, first, short) ∥ api-engineer (039a) ∥ ios-engineer (039b) ∥ web-engineer
(039c), each coding against the contract below → code-reviewer → qa-validator.
Touches: `api/` (`models.py`, `deck.py`, `transit.py` new, `rest.py`, `mcp_server.py`, `networks/` new data,
`scripts/build_networks.py` new), `ios/LaCarteKit/Sources/{APIClient,DesignSystem,StudyFeature,DeckFeature,NoteEditorFeature}`,
`web/src/{lib,components}`, `docs/architecture.md` (done in this change), `docs/design-system.md` (design-lead).
Background: `docs/proposals/subway-cards.md` (research, angles, data licences). User decisions 2026-12-02 (below).
Design reference: the Study card face (`study-card-front`, `study-card-revealed`, Vyst `docs/design/reference/02-editor-light.jpg`,
`01-editor-dark.jpg`): one thing on screen, paper background. The strip itself has no Vyst equivalent; it borrows the
platform signs' vertical line diagram (stops as dots on one coloured stroke), drawn by us (never the RATP artwork).

## Goal
The user says to their agent "add the Paris metro to my deck". The agent asks what to learn (each station's place on
its lines, which lines serve each station, which lines), then adds it from official open data the server ships. In
Study, a station card is a clean line strip: the line's roundel and colour, the stations before and after, the
termini, and one station shown as "?". Tapping reveals the name in place. Five French metro networks are bundled; for
any other city the agent fetches the official open data itself and the server checks it before saving.

## User decisions (2026-12-02, recorded here)
- Goals: ride without looking, plan trips in your head, picture the network. Build cheapest first: line strip now,
  map later. The data model already holds what the map needs (station coordinates, all lines' station order).
- **Station-centric**: one `station` note per station; its cards are **angles** the user picks once per network.
  Angles replace "directions" for this note type; the siblings rule still spaces a station's cards.
- No plain-text first version: straight to the visual strip. **No question text** on the card: the prompt is the
  strip with one label replaced by "?", the answer is the same strip with the label filled in.
- France first: bundle official open data for French cities with a metro; other cities via the agent, from official
  open data only, validated by the server.
- Correction to the proposal: Metro Memory is a web game (Paris version "Paris de Tête"), not an iOS app (fixed in
  `docs/proposals/subway-cards.md`).

## Decisions
1. **Two angles in v1.**
   - `neighbours`: one card **per line serving the station**. The strip of that line around the station, the station's
     own label hidden ("?"), up to 2 stations shown on each side, both termini named at the strip's ends. This is the
     proposal's "gap in the middle": the cue is both neighbours, so one card practises both directions (Liu & Yang
     2025: retrieval is direction-specific unless the whole path is shown) and the card count stays at one per
     line-stop (Paris ≈ 400) instead of one per stop and direction (≈ 800). "What comes next" is answered by the
     neighbouring station's own card, which shows this one as context.
   - `lines`: one card per station **served by 2 or more lines of the network** (an interchange). The station name,
     large, over a row of empty roundels, one per line ("?" in each); the answer fills them (number + colour). Showing
     how many lines there are makes self-grading honest ("I had 4 of 5" is a Hard). Single-line stations get no
     `lines` card: their `neighbours` card already shows the line.
   - Deferred angles (backlog): `map` (locate on a map drawn from the stored coordinates), line ends as a separate
     card (the termini are on every strip already), routes.
2. **Angles and lines are chosen once per network**, stored on the network, and changed by importing again (decision
   6). No default: the agent asks the user (like `person` directions). Optional `lines` limits the import to the
   lines the user rides; the strip still shows the real neighbours from the whole network.
3. **The network is the source of the structure; notes hold the station.** A per-user `transitnetwork` row stores
   the network's lines (id, colours, ordered paths) and stations (name, coordinates). A `station` note's `fields`
   are `{name, network}` (plain strings, searchable, readable by old tools). A station's lines, neighbours per line
   and direction, and position are derived from its network and returned with the note (`NoteRead.station`). Why not
   store neighbours in each note: an adjacency is a pair, so storing it on both stations means two copies that can
   disagree; an ordered path per line makes symmetry true by construction and "each line is one chain" a list.
4. **Branches and loops are handled, as paths.** A line has 1–4 **paths**, each an ordered list of station names
   from the same first station (the shared terminus) to one other terminus. A fork is two paths sharing their start
   (Paris 7: La Courneuve → Villejuif–Louis Aragon and La Courneuve → Mairie d'Ivry; 13 the same from Châtillon–Montrouge).
   A one-way loop is two paths, one through each side of the loop (Paris 7bis, 10). A station's strip on a line uses
   the **first path** (data order) that contains it, so trunk stations always show the main branch; the strip names
   that path's termini. Not taught in v1: that a loop is one-way, and the other branch at the fork (Maison Blanche
   shows the Villejuif side). A circular line (a path visiting a station twice) is rejected: none in the French
   metros.
5. **Cards are keyed by angle, not by field.** For a station card, `prompt` = `["neighbours", "<line>"]` or
   `["lines"]` and `answer` = `[]` (for basic/person `prompt`/`answer` stay field names). So a re-import keeps every
   card whose angle still applies, with its schedule; no new column, no migration.
6. **Importing is idempotent: the deck is made to match the network.** `add_network` on a network already in the
   deck updates it: stations and lines no longer chosen lose their notes/cards (review history kept, as always),
   new ones get new cards, kept cards keep id and schedule. A station note or card the user deleted comes back on the
   next import (documented in the tool). Which data is used: `data` given → that data; else the network is bundled →
   the **current bundle** (so a bundle refresh reaches the deck by importing again); else the data stored on the
   user's network.
7. **Station notes are not edited by hand.** `add_notes` / `POST /notes` / `update_note` / `PATCH /notes/{id}` /
   `add_direction` refuse `station` (422 / `ToolError`, decision 10 messages). The app's editor shows a station
   read-only (name, network, lines, its cards, the data attribution) with no Save. Deleting a station note works
   everywhere (Deck swipe, `delete_note`). Wrong data is fixed through the network: a `wrong` report → the agent
   checks the official source and imports corrected `data` (and, for a bundled network, `send_feedback` so the file
   gets fixed). A renamed station is a new station (its old schedule is dropped): rare enough.
8. **Teaching order.** An import creates cards line by line (network line order, then each line's first path from
   its first station), with strictly increasing `created_at` (1 ms apart), so new cards arrive in path order: a
   station's strip shows the one just learned above it. A station's `neighbours` card for a line is created when that
   line is walked; its `lines` card right after its first card; the siblings rule then spaces them.
9. **The server builds what the card shows** (`CardRead.transit`); clients draw it and never walk the network. Every
   station card also gets plain-text `front` / `back` for agents (`quiz_me`, `due_cards`) and old clients:
   `neighbours` → front `Line 1: Louvre–Rivoli · ? · Hôtel de Ville`, back `Châtelet`; `lines` → front
   `Châtelet: which lines?`, back `1 · 4 · 7 · 11 · 14`.
10. **Validation** (server, in `transit.py`, on every import, bundled files included): see "Validation". Rules check
    consistency, not truth; a hop implausibly long for its line is a **warning** in the reply (the agent must show it
    to the user), not an error, because airport and suburban hops are real.
11. **Bundle v1 = metro only, six cities** (Paris, Lyon, Marseille, Lille, Toulouse, Rennes: see "Data"). RER, tram
    and Transilien wait: RER lines branch at both ends (our paths share one first station) and trams add volume
    without a new idea. They can come through the agent today if the user wants (one-ended forks only).
12. **Line colours are content, not UI.** The official colour (and its text colour) comes from the data, is drawn
    only as that line's stroke, stop rings and roundel, unaltered in every theme. Never the pink accent's role
    (design-lead adds the rule to `docs/design-system.md`). Our own drawing, system font: never the RATP map or the
    Parisine typeface.
13. **Old clients.** An app build from before 039 fails to decode a list holding a `station` card (strict `NoteType`).
    Only a user who imports a network is affected. Release rule: merge 039a/b/c together and ship the TestFlight
    build before telling users about it. From now on clients skip a card or note of an **unknown type** instead of
    failing the whole list (AC 27), so the next new type won't repeat this.

## User stories
- As the user, I ask my agent to add the Paris metro; it asks me what to learn and which lines, and tells me how many
  new cards wait.
- As the user, I study a station card: I see line 1's yellow strip, Louvre–Rivoli above and Hôtel de Ville below a
  "?", "La Défense" at the top and "Château de Vincennes" at the bottom; I say "Châtelet" in my head, tap, and the
  "?" becomes Châtelet.
- As the user, I see "République" over five empty roundels, recall 3, 5, 8, 9, 11, tap, and the roundels fill in their
  colours.
- As the user, I open a station from the Deck and see its lines and cards; I can delete it, not edit it.
- As the user in Lyon, Lille or another bundled city, the same works for my metro; elsewhere my agent fetches the
  official data and the server tells it what's inconsistent before anything is saved.
- As an agent, `list_networks` tells me what's bundled; `add_network` adds or updates; `remove_network` takes it all
  out.

## Acceptance criteria
| # | Criterion (observable) | Validated by |
|---|---|---|
| | **API (039a)** | |
| 1 | `GET /networks` and MCP `list_networks` return every bundled network (Paris, Lyon, Marseille, Lille, Toulouse, Rennes metro) with `bundled: true`, `in_deck: false`, its lines (`line`, `color`, `text_color`, `stations`), station count, `source`, `licence`, `attribution`; after an import the same network shows `in_deck: true`, its `id`, `angles`, `lines_chosen`, `cards` | unit (pytest) |
| 2 | `add_network(network="Paris metro", angles=["neighbours","lines"])` on an empty deck creates one `station` note per station, one `neighbours` card per (station, line) and one `lines` card per station with ≥ 2 lines; the reply's `notes_added` / `cards_added` / `new` equal what the bundle implies (computed in the test from the bundle file) | unit |
| 3 | With `lines=["1"]`: notes only for line 1's stations, `neighbours` cards only for line 1; an interchange on line 1 (Châtelet) still gets a `lines` card listing all its network lines | unit |
| 4 | Importing again with other angles/lines: kept cards keep `id`, `state`, `due`; added ones are `new`; dropped cards and notes of stations no longer chosen are deleted and their `ReviewLog` rows stay; a deleted station note comes back | unit |
| 5 | A `neighbours` card's `transit`: `line` = its line, `stops` = up to 2 stations before and after along the first path holding the station, top = the path's first station side, `hidden` = the station's index; `from` / `to` = the path's termini, `null` when that terminus is itself in `stops` (so a terminus station has `hidden` 0 or last and its own name is never in `from`/`to`). Cases tested: middle (Châtelet, line 1), terminus (La Défense: `hidden` 0, `from` null), second stop, a branch-only station (Mairie d'Ivry branch), a trunk station of line 7 (first path) | unit |
| 6 | A `lines` card's `transit.lines` lists the station's lines in network line order; `stops` = `[]`, `line` = `null`; `front` / `back` follow decision 9 for both angles | unit |
| 7 | `GET /notes/{id}` / `find_notes` of a station note: `fields` = `{name, network}`, `station` = `{network, attribution, lines, position: {lat, lon}, neighbours: [{line, toward, station}]}` (one entry per line and terminus direction); basic/person notes have `station: null` | unit |
| 8 | `POST /notes` / `add_notes` with `type: station`, `PATCH /notes/{id}` / `update_note` / `add_direction` on a station note → 422 / `ToolError` "Station notes come from a network: use add_network."; `DELETE /notes/{id}` deletes it | unit |
| 9 | Agent `data` breaking each validation rule V1–V12 is refused with that rule's message and nothing is saved (one test per rule) | unit |
| 10 | A hop longer than 3 km and more than 4× the line's median hop is saved and listed in the reply's `warnings` ("Line 7: Porte d'Italie → Saint-Lazare is 6.1 km, far longer than the line's other hops: check the order.") | unit |
| 11 | `add_network` with a name that is neither bundled nor in the deck and no `data` → "No bundled network named 'X'. Bundled: Paris metro, Lyon metro, …. For another network, pass data built from official open data." | unit |
| 12 | `DELETE /networks/{id}` / `remove_network(network)` deletes the network and all its station notes and cards; review history stays; unknown → 404 / `ToolError` | unit |
| 13 | Every bundled file passes the same validator, with no warning; Paris has exactly the 16 lines 1–14, 3bis, 7bis (no line 18 until it opens, see Data); Rouen is absent; `SOURCES.md` lists each file's source URL, licence, attribution and build date | unit |
| 14 | After a fresh Paris import, `due_cards` serves the new cards in teaching order (decision 8): first the card of line 1's first station (its first path), then the next station's, … | unit |
| 15 | Networks are per user: another user's network is "not found" on every route and tool (added to the cross-user matrix) | unit |
| 16 | MCP `INSTRUCTIONS` describe the `station` type and angles; prompt `learn_transit(network)` exists (see MCP); tool docstrings say official open data only, never memory | unit (text present) |
| | **iOS (039b) and web (039c)** | |
| 17 | A `neighbours` card's front: the line's roundel (label in `text_color` on `color`), `from` above and `to` below in quiet text (when non-null), one vertical stroke in the line colour through every stop's dot, each stop's name beside its dot, the hidden stop's name shown as "?" | UI (both) |
| 18 | Tapping the card (`study.reveal`, web: Space too) replaces the "?" with the station's name in ink; every other label, the stroke and the dots stay where they were; the rating row appears as for any card | UI (both) |
| 19 | When `from` (`to`) is null the stroke ends at the first (last) dot, with nothing beyond it; otherwise it continues past the end dot to the terminus label | UI (screenshot) + unit (layout model) |
| 20 | A `lines` card's front: the station name large and centred, below it one empty roundel per line, each showing "?"; revealed: the roundels filled with each line's colour and label, in order | UI (both) |
| 21 | Long names (e.g. `Asnières–Gennevilliers–Les Courtilles`, `Palais Royal–Musée du Louvre`) wrap onto at most 2 lines beside their dot, never truncated or overlapping the next stop; at the largest capped text size the strip scrolls like long card text | UI (screenshot) |
| 22 | Light, dark and forest: line colours unchanged, dots filled with `Theme.background`, labels in tokens only | UI (screenshot) |
| 23 | Inline edit (double-tap, spec 010) is not available on a station card; the report menu is | unit + UI |
| 24 | The Deck lists station notes: name, then the network as the secondary line; searching "châtelet" finds the station | UI (both) |
| 25 | Opening a station from the Deck shows it read-only: name, network, its lines as roundels, its cards ("Neighbours · 1", …, "Lines"), the attribution line; no Save, no type picker. The new-note type picker never offers Station | UI (both) + unit |
| 26 | `DecodingTests` / `decoding.test.ts` decode a real `Card` (both angles) and `Note` of type `station` from an API response, and a `Network` list | unit |
| 27 | A `/cards/due`, `/cards` or `/notes` response holding one element of an unknown `type` (e.g. `"future"`) decodes: that element is skipped, the others kept (iOS and web) | unit |

## Screens & states
All light + dark; Paris line 1 unless noted. iOS under `qa/screenshots/<run>/`, web under `…/web/`.
- `study-strip-front`: Châtelet on line 1, "?" in the middle.
- `study-strip-revealed`: the same, "Châtelet" shown, rating row.
- `study-strip-terminus`: La Défense on line 1 (stroke ends at the "?" dot, no `from` label).
- `study-strip-longnames`: a line-13 card near Asnières–Gennevilliers–Les Courtilles.
- `study-strip-bis`: a 3bis or 7bis card (a three-character roundel label).
- `study-strip-forest`: one strip in forest (iOS only).
- `study-lines-front`, `study-lines-revealed`: République (5 lines).
- `deck-stations`: the Deck with station notes (search "ch").
- `editor-station`: Châtelet read-only.

## Data
Checked live on 2026-12-02 (feeds downloaded and their metro routes read, not from memory). France has six true
metros; Rouen's "Métro" is a tram (its GTFS marks it `route_type=1`: the builder excludes it by name). Orlyval,
CDGVAL and funiculars are not metro.

| Network (bundle name) | Lines | Forks / loops | Order + coordinates from | Colours from | Licence |
|---|---|---|---|---|---|
| Paris metro (IDFM) | 16: 1–14, 3bis, 7bis | 7 and 13 fork; 7bis and 10 one-way loops | `traces-des-lignes-de-transport-en-commun-idfm` (shapes, ODbL) + `emplacement-des-gares-idf` (stations per line + coordinates, Licence Ouverte 2.0), order by projecting stations on the shapes | `referentiel-des-lignes` (ODbL) | ODbL + LO 2.0 |
| Lyon metro (TCL / SYTRAL) | A, B, C, D | none | data.gouv.fr layers `tcl_sytral.tcllignemf_2_0_0` (direction shapes) + `tcl_sytral.tclarret` (stops), projection | the same layer (`couleur_hex`) | LO 2.0 |
| Marseille metro (RTM) | M1, M2 | none | "GTFS RTM", transport.data.gouv.fr | `route_color` | LO 2.0 |
| Lille metro (Ilévia / MEL) | M1, M2 | none (M2 short turns) | Ilévia GTFS, data.gouv.fr | `route_color` | LO 2.0 |
| Toulouse metro (Tisséo) | A, B | none | Tisséo GTFS, data.toulouse-metropole.fr | `route_color` | ODbL |
| Rennes metro (STAR) | a, b | none | STAR GTFS "EN_COURS", transport.data.gouv.fr | `route_color` | ODbL |

- **Not the IDFM GTFS.** It is under IDFM's *Licence Mobilités*, whose derived-database clause doesn't name ODbL as
  compatible and adds a refresh duty; data derived from it couldn't sit in our ODbL file. The builder may *compare*
  its Paris output with the GTFS stop patterns (a check, nothing from it is written). Lyon's GTFS needs an account
  and is Licence Mobilités too: use the open layers.
- **Not yet**: Paris line 18 (listed "coming soon" by IDFM, absent from the GTFS, opening slipping to 2027; its 4
  stations already in the stations dataset carry a placeholder date: the builder drops lines not in service), line
  15, Toulouse line C (end 2028). Adding one later = rebuild + commit + users re-import (decision 6).
- **One licence for the bundle: ODbL 1.0** (Licence Ouverte 2.0 data may be merged into it). Next to the files:
  `networks/LICENSE.md` (ODbL notice: the bundle is a derived database, published in this public repo) and
  `networks/SOURCES.md` (per network: dataset names and URLs, licence, attribution text, the sources' update date,
  build date). Every network's `attribution` (shown in the app's station view and returned by `list_networks`):
  "Contains data from Île-de-France Mobilités (ODbL, Licence Ouverte 2.0)", "… SYTRAL Mobilités / data.grandlyon.com
  (Licence Ouverte 2.0)", "… Métropole Aix-Marseille-Provence / RTM (Licence Ouverte 2.0)", "… Métropole Européenne
  de Lille / Ilévia (Licence Ouverte 2.0)", "… Tisséo (ODbL)", "… STAR / Rennes Métropole (ODbL)".
- **Names**: the operator's full station names. The builder holds one small, reviewed table per city for the
  sources' abbreviations and capitals (Lyon "St-Genis-Laval Hôp. Sud", Toulouse "Minimes - Cl. Nougaro", Lille
  "Chu - Eurasanté"); Rennes keeps its official lowercase "a" / "b".
- **Patterns**: per line, the most frequent full-length pattern per direction (short turns dropped); forks and loops
  as extra paths starting at the shared terminus.
- **Secrets**: the Marseille download URL carries an API key published on the national portal: the builder resolves it
  from the portal's dataset API at run time; no key or signed URL is committed.
- **Size**: ≈ 450 stations, 28 lines in all; ≈ 60 KB of JSON for the six files. Committed; never fetched at runtime or
  in CI.
- Card counts (estimate; AC 2 computes the exact ones): Paris ≈ 400 `neighbours` + ≈ 65 `lines`; Lyon ≈ 46 + 4;
  the others ≈ 30–60 each.

## Validation (`transit.py`, server; every message names the network/line/station, never invents a fix)
Shape of agent `data` (also the bundle file format):
```json
{
  "city": "Paris",
  "source": "https://…",          // the official dataset's URL (http/https), required
  "licence": "ODbL 1.0",          // required
  "attribution": "Île-de-France Mobilités",   // required, shown in the app
  "lines": [
    {"line": "1", "color": "#FFBE00", "text_color": "#000000",   // text_color optional: black or white by contrast
     "paths": [["La Défense", "Esplanade de La Défense", "…", "Château de Vincennes"]]}
  ],
  "stations": [{"name": "Châtelet", "lat": 48.8586, "lon": 2.3470}]
}
```
| # | Rule | Message |
|---|---|---|
| V1 | `network` 1–60 chars; `city`, `licence`, `attribution` non-blank; `source` an http(s) URL | "<field> is required" / "source must be the dataset's http(s) URL" |
| V2 | 1–60 lines; `line` 1–12 chars, unique (casefolded) | "Line '<x>' appears twice." |
| V3 | `color`, `text_color` are `#RRGGBB` | "Line <x>: color must be #RRGGBB." |
| V4 | 1–4 paths per line; each path ≥ 2 stations, ≤ 200 | "Line <x>: a path needs at least 2 stations." |
| V5 | No station twice in one path | "Line <x>: a path visits '<s>' twice; circular lines aren't supported." |
| V6 | All paths of a line start at the same station | "Line <x>: every path must start at the same terminus ('<s>')." |
| V7 | Two paths of a line differ (not equal, not one reversed) | "Line <x>: two paths are the same." |
| V8 | Every station named in a path is in `stations` | "Line <x>: '<s>' isn't in stations." |
| V9 | Every station in `stations` is on some path; names unique (casefolded, trimmed), 1–80 chars | "'<s>' is on no line." / "Two stations named '<s>'." |
| V10 | `lat` in −90…90, `lon` in −180…180 | "'<s>': lat/lon out of range." |
| V11 | ≤ 1500 stations | "A network has at most 1500 stations." |
| V12 | `angles` non-empty subset of `neighbours`, `lines`; `lines` (if given) non-empty, each a line of the network | "Unknown angle '<a>': use neighbours, lines." / "Line '<x>' isn't in <network>." |
| W1 (warning) | A hop > 3 km and > 4× the line's median hop | as AC 10 |
Symmetry and "one continuous chain per line" hold by construction (V4–V8): every adjacency comes from one ordered
path; a station's neighbours are read from the paths.

## TCA shape (iOS, 039b)
No new feature module; the strip is presentational.
- `APIClient` models: `NoteType.station` (`fields` `["name", "network"]`); `Card.transit: Transit?` =
  `{angle, network, line: TransitLine?, stops: [String], hidden: Int?, from: String?, to: String?, lines: [TransitLine]}`;
  `TransitLine` = `{line, color, textColor}`; `Note.station: Station?` = `{network, attribution, lines: [TransitLine]}` (the
  rest of the API object is not decoded); `Network` + `listNetworks()` only if needed by a test helper (else none: the
  app doesn't import networks in v1). Lossy list decoding for unknown types (AC 27) in `APIClient`.
  `InMemoryAPIClient` gets a `mock-transit` deck (`LA_CARTE_API=mock-transit`): Paris line 1 Châtelet + La Défense,
  République (`lines`), a line-13 long-name station, a 3bis station, matching the API's JSON exactly.
- `DesignSystem`: `LineRoundel(line:)` (circle, capsule for labels > 2 chars; `.headline` semibold in `textColor`),
  `TransitStrip(transit:revealed:)` (the strip; layout model `TransitStrip.Layout` unit-tested for AC 19),
  `TransitLinesRow(lines:revealed:)`, `Color(hex:)` for data colours (content colours, not tokens). Gallery entries
  for each.
- `StudyFeature`: `StudyCardView` branches on `card.type == .station` → strip or lines view by `transit.angle`;
  same reveal, rating, report, back-swipe paths. The inline-edit double-tap is not attached for station cards and the
  reducer ignores an edit action on one (AC 23). No new state or actions.
- `DeckFeature`: row text for station (name, network). No new state.
- `NoteEditorFeature`: `State.isReadOnly` (computed: `note?.type == .station`); the view shows the read-only station
  section and hides Save and the type picker; `typeChanged` / `save` are no-ops when read-only. Deleting stays in Deck.
- Dependencies: none new. Delegate actions: none new.

## Web (039c)
`types.ts` (`NoteType` + `station`, `Transit`, `TransitLine`, `Station`, `Network`), `api.ts` (lossy decode of
unknown types; `listNetworks` only if QA's e2e helpers want it), `decoding.test.ts`; `TransitCard.svelte`
(strip + lines views, plain HTML/CSS or inline SVG, same layout numbers as iOS), `CardFace.svelte` branch,
`NoteRow.svelte` station row, `NoteEditor.svelte` read-only station view. Same test ids as the iOS identifiers.

## API / MCP changes (039a)
Storage: new table `transitnetwork` `{id, user_id, name, bundled_name (null for agent data), data (JSON, the shape
above), angles (JSON), lines_chosen (JSON, null = all), created_at, updated_at}`, unique `(user_id, name casefolded)`,
created by `create_all` (new table: no `_migrate` step). `NoteType.station`. Bundle: `api/src/la_carte_api/networks/`
`<slug>.json` + `SOURCES.md`, loaded once at startup (validated in tests, not at startup).

REST:
| Method | Path | Body | Returns |
|---|---|---|---|
| GET | `/networks` | — | `[Network]`: bundled ones and the deck's, bundled first in bundle order, then by name |
| POST | `/networks` | `NetworkImport` | `NetworkImported` (201 when created, 200 when updated) |
| DELETE | `/networks/{id}` | — | 204 |

`NetworkImport` = `{network, angles: ["neighbours" | "lines"], lines?: [string] | null, data?: NetworkData | null}`.
`NetworkImported` = `{network: Network, notes_added, notes_removed, cards_added, cards_removed, new, warnings: [string]}`
(`new` = never-reviewed cards in the deck after the import, like `add_notes`).
`Network` = `{id: uuid | null, name, city, bundled, in_deck, source, licence, attribution, stations, lines:
[{line, color, text_color, stations}], angles: [..] | null, lines_chosen: [..] | null, cards: int}`.
`Card` gains `transit: Transit | null`; `Note` gains `station: Station | null` (null for basic/person):
```json
"transit": {"angle": "neighbours", "network": "Paris metro",
  "line": {"line": "1", "color": "#FFBE00", "text_color": "#000000"},
  "stops": ["Palais Royal–Musée du Louvre", "Louvre–Rivoli", "Châtelet", "Hôtel de Ville", "Saint-Paul"],
  "hidden": 2, "from": "La Défense", "to": "Château de Vincennes", "lines": []}
"station": {"network": "Paris metro", "attribution": "Contains data from Île-de-France Mobilités (ODbL, Licence Ouverte 2.0)", "lines": [{"line": "1", …}, …], "position": {"lat": 48.8586, "lon": 2.347},
  "neighbours": [{"line": "1", "toward": "La Défense", "station": "Louvre–Rivoli"}, …]}
```
MCP tools (thin wrappers, same schemas): `list_networks()`, `add_network(network, angles, lines=None, data=None)`,
`remove_network(network)` (by name). Docstrings: bundled first; for anything else build `data` from the city's
official open data (the transit authority's GTFS or open-data portal, e.g. transport.data.gouv.fr), cite `source` and
`licence`, never station order from memory; `angles` and `lines` come from the user (ask); deleted station cards come
back on re-import; show `warnings` to the user; after adding, tell the user how many new cards wait (`new`).
Prompt `learn_transit(network)`: `list_networks`; if bundled, ask the user which angles (explain both in one line
each, with the card counts from `Network.lines[].stations`) and which lines (default all), then `add_network`; if
not bundled, find the official dataset, build `data` (metro/subway only unless the user asks; one-ended forks as
paths), show the user the source and licence, then `add_network`; fix and retry on a validation error; report
`warnings` and `new`.
`INSTRUCTIONS` gain a `station` paragraph (station notes come from `add_network`; cards are angles; fix wrong data
by re-importing corrected `data`, plus `send_feedback` for a bundled network).
Data builder: `api/scripts/build_networks.py` (uv inline-deps script, api-engineer owns): downloads each source,
keeps metro routes, derives ordered paths from the GTFS trip patterns (distinct stop sequences per route, longest
first, oriented to share a first station), parent stations' names and coordinates, `route_color` /
`route_text_color`; writes `networks/<slug>.json` and `SOURCES.md`; validates. Run by hand when a network changes;
the output is committed (never fetched at runtime or in CI).

## Accessibility identifiers
iOS `accessibilityIdentifier` = web `data-testid`.
- `study.strip`: the strip container (neighbours card); its accessibility label reads "Line 1, toward Château de
  Vincennes: Palais Royal–Musée du Louvre, Louvre–Rivoli, unknown station, Hôtel de Ville, Saint-Paul" (revealed:
  the name instead of "unknown station").
- `study.strip.roundel`: the line roundel (label = line).
- `study.strip.from`, `study.strip.to`: the terminus labels (absent when null).
- `study.strip.stop`: each visible stop name other than the hidden one (in order).
- `study.strip.hidden`: the hidden stop's label ("?" then the name).
- `study.lines`: the lines card container; `study.lines.station`: the station name; `study.lines.roundel`: each
  roundel (label "?" before reveal, the line after).
- `deck.row` (existing rows) unchanged; station rows are found by text.
- `editor.station`: the read-only station section; `editor.station.lines`: its roundels; `editor.station.cards`: its
  cards list; `editor.station.attribution`: the data attribution line.
Existing ids (`study.card`, `study.reveal`, `study.front`, `study.back`) stay on the card as for other types:
`study.front` wraps the strip/lines prompt, `study.back` the revealed name/roundels.

## Design notes (design-lead, final 2026-12-02; renders `docs/design/renders/039/`, one design-critic round)
Measured on real `StudyView` renders (402 × 874 pt) with a prototype of the strip in the card's place
(`docs/design/renders/039/prototype.swift`, reference only, not compiled). Termini as ↑/↓ labels at the stroke's ends
won over end caps with a break in the stroke (`rejected-termini-caps-…png`: read as a buffer stop or a broken line).

**Strip (`neighbours`), top to bottom**
| Part | Value |
|---|---|
| Block | One column, max width 340 pt, centred in the card area; its width never depends on the labels, so the stroke sits at the same x on every card and nothing moves on reveal. Lives in the card's `ScrollView` (scrolls like long card text), vertically centred, capped at `.accessibility2` like other cards |
| Dot column | As wide as the roundel (36 pt); labels start `Theme.Spacing.m` (16) after it, leading-aligned |
| Roundel | Heads the stroke, centred on its axis. `from` non-null: the stroke starts at the roundel's bottom edge (no gap). `from` null: `Theme.Spacing.s` (8) gap, then the first dot, where the stroke starts (AC 19) |
| `from` row | `"↑ " + from`, `.subheadline` regular `recededInk`; min height 44 pt, vertical padding 4; the stroke runs through the whole row |
| Stop row | min height 56 pt, vertical padding 8; label vertically centred on its dot; **no line limit** (a Paris name wraps to ≤ 2 lines at default size; a wrapped label grows its row, at accessibility sizes the strip scrolls; never truncated) |
| Stop label | `.title3` **regular** `recededInk` (not medium: the "?" is the screen's one strong weight) |
| Stroke | 6 pt, butt caps, the line's `color`; from the first anchor (roundel bottom or first dot) to the last (last dot, or the `to` label's centre line) |
| Stop dot | 14 pt circle filled `Theme.background`, 3.5 pt ring (inside the circle) in the line colour |
| Hidden stop | dot 22 pt, same ring. Label: "?" `.cardFace` (34 medium) `ink`, and the station name `.cardFaceSmall` (22 medium) `ink`, both laid out in one leading-aligned stack (row size = the larger of the two), opacity cross-fade `Theme.Motion.standard`, kept under Reduce Motion |
| `to` row | `"↓ " + to`, as `from`; the stroke enters from the top and ends at the label's centre line |

**Roundel (`LineRoundel`)**: 36 pt circle in `color`, label `.title3` semibold in `text_color`, one line; a label
longer than 2 characters ("3bis", "7bis") is a capsule 36 pt high, horizontal padding 11 pt, min width 36, centred on
the stroke axis (it may extend past the dot column). Never truncated or scaled down.

**Lines card**: the station name `.cardFace` `ink`, centred, `.balancedLines()`; below it at
`Theme.Spacing.l + Theme.Spacing.xs` (28) one roundel per line, 44 pt, label `.title2` semibold, `Theme.Spacing.s`
apart, in a centred wrapping row (a `Layout`, not an `HStack`: 5 roundels fit 402 pt, more wrap). Front: each roundel
empty, a 1.5 pt `recededInk` ring with "?" `.title2` semibold `recededInk`. Revealed: filled roundels (cross-fade,
`Motion.standard`) and the name recedes to `recededInk`, the same weight transfer as every card (spec 017 #17; the
critic preferred keeping it `ink`, kept for consistency). Showing how many lines there are is intended (decision 1).

**Dynamic Type**: every label is a text style. The roundel diameters, the dot column and the row heights scale with
`@ScaledMetric` (roundels and column relative to `.headline`, stop rows to `.title3`, termini rows to
`.subheadline`; 36 / 44 / 56 / 44 pt at the default size); the stroke, dots and rings keep their sizes.

**Line colours (decision 12, `docs/design-system.md` "Content colours")**: unaltered in light, dark and forest, only
on the stroke, rings and roundel fills; labels are tokens. Measured against `background` (light / dark / forest):
lowest light line 1 `#FFBE00` 1.59:1 (3bis/13 1.87, 6/7bis 1.90), lowest dark line 14 `#62259D` 1.88 / 1.95
(4 and 11 2.25), all above the 1.5:1 floor; the line number in the roundel carries the identity anyway (text on
roundel ≥ 7.5:1 for every Paris line). So **no outline in v1**: no bundled colour needs one. If agent data ever
brings a colour below 1.5:1, that's a backlog item (a 1 pt `recededInk` edge on stroke, ring and roundel), never a
recolour.

**Station view (editor, AC 25)**: a `Form` section, read-only: name `.body`, network as the secondary line, the
lines as 28 pt roundels (label `.subheadline` semibold) in a wrapping row, the cards as plain rows ("Neighbours · 1",
"Lines"), and the attribution as the section's **footer** (system footer style, `.footnote` `secondaryInk`), e.g.
"Contains data from Île-de-France Mobilités (ODbL, Licence Ouverte 2.0)". No Save button, no type picker.

**Web (039c)**: the same numbers in CSS px; type: "?" `text-card-1`, revealed name `text-card-3`, stop labels
`text-title3`, termini `text-subheadline`, roundel labels `text-title3` / `text-title2`. Data colours reach the page
only as inline-SVG presentation attributes (`stroke=`, `fill=` on the stroke, rings, roundel shape and roundel
`<text>`): no `style=` (CSP `style-src 'self'`, `lint:design`), no arbitrary Tailwind values. Station labels stay HTML
in tokens.

Not in v1 (backlog suggestion): a short stub off a fork station's dot toward the other branch (critic: a fork shows
one path only; decision 4 already defers teaching the other side).

## Work split
1. **Now, in parallel**: api-engineer 039a (contract above; the data builder last in 039a), ios-engineer 039b and
   web-engineer 039c against the contract with their mock/fixture data, design-lead's notes pass (a few renders,
   design-critic once). iOS/web adopt design-lead's numbers when they land.
2. code-reviewer on all three. 3. Merge together (decision 13). 4. qa-validator: iOS mock (`mock-transit`), web e2e
   seeded through `POST /networks` (Paris, `lines: ["1","3bis","13"]`), screenshots above.

## Out of scope (backlog 108–112)
- The `map` angle and any map drawing; route questions; "know the city".
- Importing a network from the app (picker of bundled networks): agent only in v1.
- RER, tram, Transilien bundles; lines branching at both ends.
- The full line, small, on the answer side (Liu & Yang); other lines' roundels next to stops (interchange hints).
- Holding a station's neighbours for a while after it is reviewed (the strip shows their names).
- Teaching that a loop is one-way, or the other side of a fork, on the strip.
- Editing a station by hand; renames that keep the schedule.
- VoiceOver/text-size tests (until release).
