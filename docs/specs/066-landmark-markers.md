# 066 — Landmarks get a marker

Status: ready
Owners: ios-engineer ∥ web-engineer → code-reviewer → design-critic (blind A/B on real renders) → qa-validator
Depends on: 049, 051, 052, 057, 061, 065 (all merged). No API or contract change.
Design reference: `docs/design/renders/066/anvers-current-{light,dark}.png` (today),
`docs/design/renders/066/anvers-proposed-{light,dark}.png` (approved look; drawn before 065, its marker clears every
dot, as decision 4 now requires).
Feedback: 6d284863 (owner): "In the Map it says sacre coeur but there is no like mini logo to show where it is. It
looks like its naming a subway station."
Touches: iOS `DesignSystem/PlaceMapViewport.swift` (`PlaceLabel`, `visiblePlaces`, `drawnLabels`, the rule comment),
`DesignSystem/PlaceMap.swift` (`drawPlaces`, layer order), `DesignSystem/StationMapLayout.swift` (`Measure.place`,
049's static square: `placePlaces`), `DesignSystem/StationMap.swift` (draws `isPlace` labels), `DesignSystem/Theme.swift`;
web `lib/placeMap.ts` (`visiblePlaces`, `placeLabels`, `mapCardLabels`, the rule comment), `lib/transitMap.ts` (static
square), `components/PlaceMap.svelte`, `components/StationMap.svelte`, `app.css` (one colour token, drop
`--tracking-map-place`).

## Goal
A landmark reads as a place, not as one more station name: a small ochre badge sits on its point and its name sits
beside it. Badge and name are one unit: every badge on the map is named, and no name floats without its badge.

## User decisions (owner, recorded here)
- 2027-01-01: approved the look (round 2 renders) with **one monument glyph for all landmarks**
  (`building.columns.fill`). No `kind` per place, so no API change. A per-kind glyph (park, stadium, water) stays a
  possible follow-up (backlog 183 notes).

## Why
Landmarks (30 on the Paris map: `api/src/la_carte_api/networks/paris-metro.basemap.json` `places`, name + lat/lon,
served as `base.places` on `NetworkMap` and `TransitMap`) are drawn as a grey, uppercased label **centred on their
point**, with nothing at the point. On a station map card the stations around the hidden one are named beside their
dots, so "SACRÉ-CŒUR" floating between two lines reads as one more station, often with a line through its first
letter, and nothing says where the place is (`docs/design/renders/066/anvers-current-{light,dark}.png`, real API
cards, real `StudyView`).

065 QA (`qa/reports/065-fixed-map-labels.md`, observation 2) found a second problem: a landmark is kept only if its
whole centred name clears every station dot, and most central landmarks sit next to their namesake station. On the
hidden place card at ≈ 3.8× (laid out at 3.36×) only Stade de France and the two Bois show; Notre-Dame and the Louvre
are dropped. Measured on `api/tests/fixtures/place/paris-network-map.json` (130 pt per unit at 1×, the 390 × 340 card):
a 16 pt marker that must clear every dot keeps 9 of 30 landmarks at 3.36× and still drops the Louvre up to 9.5×
(Palais Royal's dot is 7 pt from it), Notre-Dame up to 6.7×, the Catacombs at every zoom (Denfert-Rochereau's dot is
on it); an early estimate, before 065's layout zoom: decision 4 has the measurement under the final rule. Decision 4
settles it: a landmark is drawn whole (marker and name, both clear of every dot) or not at all, so
central landmarks appear a zoom step later, when there is room for the whole unit, and never as a bare badge.

## Design (design-lead, blind A/B round 2)
Apple Maps' convention: a point of interest is a coloured glyph badge **at** the point with its name **beside** it,
in the badge's colour; bare grey caps mean an area. Stations are grey rings, the asked station a black ring, a wrong
pick a ×, a location answer a pin, line badges coloured discs with a number. The landmark marker is none of those.

1. **Marker**: a 16 pt continuous rounded square (corner 4.5), filled with a new token `Theme.Station.mapLandmark`
   (muted ochre: light `#8A6A2E`, dark and forest `#CFAE6E`; web `--color-map-landmark`), holding the SF Symbol
   `building.columns.fill` at 9 pt bold in `paper` (web: the same glyph as one inline SVG path, defined once per map
   and reused), on a 1.5 pt paper halo (3 pt `paper` stroke under the fill). Centred on the landmark's point, the same
   size at every zoom (like the selected mark). The same glyph for every landmark (owner). Ochre is not a Paris line
   colour nor an ink, so it can't read as a line badge or a station.
2. **Label**: the name as is, sentence case (no more uppercasing, no tracking: `mapPlaceTracking` and
   `--tracking-map-place` go), `.footnote` semibold (`Measure.place` measures footnote semibold, kern 0), in
   `mapLandmark`, with the usual paper halo (`mapHalo`). Station names stay footnote regular in `ink`: same size,
   different weight and colour.
3. **Layer order** (every map that draws landmarks): base (water, parks, roads) → lines → **markers** → station dots
   → marks (ring, selected, pick, answer) → names (landmark labels, offered and revealed names). A marker clears
   every dot (decision 4), so none overlaps; drawing markers under the dots only keeps a dot whole should a box ever
   graze one.

## Decisions
1. **Placement, in this order, per layout** (065 decision 1: once per zoom bucket on the zoomable maps, once per card
   on the 049 static square; all in points at the layout view):
   1. *Offered station names* (052 card) as today, first: a landmark never moves a station name.
   2. *Landmarks*, one unit each (marker + label), from `placeMinPlaceZoom` (layout zoom ≥ 3, 065 decision 2)
      minus the card's hidden ones, in server order (the basemap lists the best-known first, so it is the rank). For
      each landmark:
      - its **marker** (the 16 pt box, always exactly on its point: never nudged) must clear every station dot's box
        grown by `placeDotClearance` (the label's test, decision 4), and, grown by `placeLabelClearance`, every drawn
        mark (the asked ring grown by 16 pt more: round 2 found a landmark 15 pt above the ring read as the answer's
        caption), every offered name, and the marker **and label** of every landmark kept before it. It is not tested
        against tracks (a line may pass under a badge). A marker that fails is not drawn, nor its label;
      - its **label** goes beside it: `placeLabelGap` (4 pt) from the marker's edge,
        `labelRect(LabelMark(center: point, diameter: 16, size:), side)`. Sides in order: right, left, below, above,
        lower right, upper right, lower left, upper left; on a card with an asked station, the sides facing away from
        it (`LabelSide.faces`, within 90° of the direction from the ring to the marker, as the pick's name uses `away`)
        come first, in that order. A side is valid when the label's box clears every station dot's box grown by
        `placeDotClearance`, and, grown by `placeLabelClearance`, every mark (the ring's + 16), offered name, and the
        marker and label of every landmark kept before it. Take the first valid side whose label keeps 2 pt off every
        track (each segment grown by its half casing + 2 pt); else the valid side with the least track under the label
        (`leastTrack`);
      - **no valid side: the landmark is not drawn at all**, neither marker nor label (decision 4), and it doesn't
        block the landmarks after it.
   3. *Revealed names* (answer, then pick) as today (065 decision 3), treating markers and landmark labels as today's
      landmarks (preferred clear of them).
   4. A landmark whose marker or label, grown by `placeLabelClearance`, overlaps a revealed name is dropped whole
      (marker and label). Nothing else is re-laid out (065).
2. **Fixed while panning (065).** On the zoomable maps (051 place card, 052 station map card) a landmark is one fixed
   label in 065's sense: anchored at its unit point, the marker at offset 0, the label at a fixed point offset (its
   side). Laid out once per zoom bucket, at 065's layout zoom (the bucket's lower edge; the start / reveal bucket at
   its framed zoom); a pan moves marker and label exactly with the map, never re-lays them out, never drops or adds
   one, never switches a side. No frame test (`landmarkBounds` is gone there since 065): a marker or label over the
   edge is cut by the frame and muted by the 40 pt fade. The design-critic asked for a frame or fade test on landmarks
   (round 3); declined: the owner asked for names that stay put, even across the edge (065), and a test against the
   frame would drop or re-place a landmark while panning.
3. **Static square keeps its 24 rule.** On 049's square (`StationMapLayout`, web `transitMap.ts`) the marker's box
   and the label's box must also lie inside `landmarkBounds` (the square inset by 24); a marker outside is dropped, a
   label outside makes that side invalid (065 decision 5).
4. **A landmark is drawn whole, clear of every dot, or not at all** (design-lead 2027-01-02, amended by the manager
   after the design-critic's round 3, 2027-01-02; settles 065 QA observation 2). Both its marker and its label clear
   every station dot's box grown by `placeDotClearance`; when either can't, the landmark is not drawn and waits for a
   deeper zoom step. A marker always sits exactly on its point.
   - *Why whole*: the first implementation kept a marker whose name had no room: on the hidden Châtelet card at
     ≈ 3.8× that drew about 25 identical ochre squares over central Paris, 19 with no name. An unnamed badge doesn't
     say which place it is and competes with the dots the card asks about. Apple Maps does the same: a point of
     interest shows with its name or is culled at that zoom.
   - *Why the marker clears dots too*: the next rule let a marker sit under the dots; a dot drawn over the badge wiped
     out its glyph, so the Catacombs badge under Denfert-Rochereau read as "a station in a brown box" (critic, blind
     A/B round 3).
   - *Measured* (web `placeMap.ts` rule with the marker's dot test added, the Paris place fixture, the shared text
     measure `web/tests/textBox.ts`, centred on Châtelet, frame 342 × 480): at ≈ 3.8× (layout 3.36) Place Vendôme,
     La Villette Park and Montsouris Park (Notre-Dame goes: a dot on its badge); at ≈ 6× (layout 4.76) only the
     Panthéon (the Louvre, the Luxor Obelisk and the Catacombs go); from ≈ 6.8× (layout 6.73) the Louvre, Notre-Dame,
     the Panthéon, the Musée d'Orsay and Sainte-Chapelle. The exact set depends on the frame (in 390 × 460 the Louvre
     already shows at ≈ 6×); at layout 6.73 the Louvre, the Panthéon, the Musée d'Orsay and Sainte-Chapelle show in
     every frame measured (390 × 340, 342 × 480, 390 × 460). The Catacombs never show on this fixture: Denfert-
     Rochereau's dot is on their point.
   - *Why not the alternatives*: a marker allowed under the dots loses its glyph (above); nudging a marker off the
     dots moves it up to 18 pt (≈ 500 m at 3.36×) from where the place is, on a map the user learns positions from; a
     cap of N unnamed markers by rank still draws badges that say nothing; a name allowed over dots breaks the approved
     look (names never over dots).
5. **Same rule on every map that draws landmarks**: place cards and zoomable map cards (`PlaceMap`), 049's static
   square (`StationMapLayout`), and the web's `PlaceMap.svelte` and `StationMap.svelte` (`placeMap.ts`,
   `transitMap.ts`). iOS and web keep the same markers and put each label on the same side for the same card and
   zoom bucket (065 decision 7).
6. **Accessibility**: unchanged (the map is one element; landmarks are decoration, hidden from VoiceOver). Increase
   Contrast: ochre on `background` is 4.7:1 (light) and 8.1:1 (dark, forest); no change needed. No motion.

Prototype (iOS `PlaceMap` path only, reference, not for merge; written before 065 and decision 4):
`docs/design/renders/066/prototype.patch`.

## Acceptance criteria
| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | On the Anvers station map card (front, light and dark) "Sacré-Cœur" is drawn in ochre sentence case beside an ochre columns badge centred on its point; no landmark name is uppercased or centred on its point on any map | UI (iOS + web screenshots) |
| 2 | The marker is 16 pt (web 16 px) at 1× (static square), 3.36×, 6× and 16×, on a paper halo, with the same glyph for every landmark | unit (marker box size per zoom, iOS + web); UI |
| 3 | Every landmark drawn has both its marker and its label; none has one without the other, on every map, zoom and card (hidden, front, revealed). A marker over a dot is not drawn: a synthetic landmark whose marker box overlaps a station dot's box grown by `placeDotClearance`, with a clear side for its label, draws neither marker nor label; moved so its marker clears the dot, it draws both, the marker centred exactly on its point. A track under a marker drops nothing | unit (iOS `PlaceMapViewportTests`, `StationMapLayoutTests`; web `placeMap.test.ts`, `transitMap` test) |
| 4 | Draw order on every map that draws landmarks: markers before the station dots, landmark labels after the dots and marks (Design 3) | UI (web: every marker element precedes the dots group, every landmark label follows it, in the SVG); iOS: code review of the layer order in `PlaceMap` and `StationMap` |
| 5 | A landmark's marker and label never overlap a station dot (grown by `placeDotClearance`), a mark, another landmark's marker or label, an offered name or a revealed name (grown by `placeLabelClearance`); the marker keeps 16 pt more from the asked ring | unit (iOS `PlaceMapViewportTests`, `StationMapLayoutTests`; web `placeMap.test.ts`) |
| 6 | Landmarks are placed whole in server order: given two landmarks where the first's right side would cover the second's marker, the first takes its right side and the second is dropped (marker and label); given a first landmark with no valid side, it is dropped and the second is placed as if the first weren't there | unit (iOS + web, synthetic fixture) |
| 7 | Given a valid side clear of tracks, the label takes it, even when an earlier side in the order is valid but crossed (synthetic track through the right side) | unit (iOS + web) |
| 8 | When no side is valid, neither the marker nor the label is drawn; a revealed name over a landmark's label or marker drops both | unit (iOS + web) |
| 9 | On the hidden 051 place card (Châtelet) at ≈ 3.8×, ≈ 6× and ≈ 6.8×, every marker on screen is named and no marker or label overlaps a station dot. Measured example (unit, the 342 × 480 frame of decision 4, shared text measure): ≈ 3.8× shows exactly Place Vendôme, La Villette Park and Montsouris Park; ≈ 6× only the Panthéon; ≈ 6.8× includes the Louvre. On the real card (UI) only the invariant is checked, and the Louvre shows with its name by ≈ 6.8× | unit (iOS + web); UI (iOS + web) |
| 10 | (065 AC 9) On a zoomable map, a pan of 120 pt in any direction moves every marker and its label by exactly the pan (± 0.5), keeps every side and removes none, including a marker or label crossing the frame edge; a pinch within one zoom bucket neither; the layout runs once per bucket | unit (iOS `FixedMapLabelsTests`, web `placeMap.test.ts`); UI (web: marker + label rects before/after a drag) |
| 11 | On 049's static square (the `["lines"]` card), markers and labels stay 24 inside the square; a marker whose box would leave it is dropped | unit (`StationMapLayoutTests`, web `transitMap` test); UI (existing `lines` shots) |
| 12 | iOS and web keep the same markers and put each label on the same side for the same fixture and zoom bucket, checked on an identical frame (same width, height and zoom anchor) with the shared text measure (web `tests/textBox.ts` and its iOS twin): the Anvers map card (added to `api/tests/fixtures/station-map/` and both clients' fixtures) and the Paris place fixture at 3.36×. Renders with different frames or real fonts may keep different landmarks; that is not a parity failure | unit (iOS + web) |
| 13 | Web test ids: the label keeps `study.place.landmark` (place map) / `study.map.place` (static square and 052 map); the marker gets `study.place.landmarkMarker` / `study.map.placeMarker`; neither is a tap target (a tap on a marker still picks the nearest station) | UI (web) |

## Screens & states
QA screenshots, light + dark, iOS and web (web at 390; the place card also at 1280), real API Paris deck:
- `stationmap-landmark`: 052 Anvers card, front: Sacré-Cœur badge + name beside it (AC 1).
- `stationmap-landmark-abbesses`: 052 Abbesses card, front (Sacré-Cœur is about 30 pt from the ring: dropped by the
  ring's + 16, or drawn away from it; either is correct).
- `place-landmarks-central`: hidden 051 place card on Châtelet at ≈ 3.8×, ≈ 6× and ≈ 6.8×: only named landmarks, no
  badge under a dot, the Louvre by ≈ 6.8× (AC 9).
- `place-landmark-pan-edge`: a marker and its label crossing the frame edge after a pan, cut and faded (AC 10).
- `place-landmarks-6x`: a place card at 6× in central Paris (the design-critic's A/B render too).
- `lines-static`: the `["lines"]` square with its markers (AC 11).

Design reference for decision 4 (before: marker alone allowed; after: named or nothing), web, 390, light and dark:
`docs/design/renders/066/unit-{before,after}-{3.8x,6x}-{light,dark}.png`; the web rule as a patch on
the first implementation (reference, engineers own the code): `docs/design/renders/066/unit-rule.patch`. Both predate
the marker's dot test: the "after" renders still show the Catacombs and Canal Saint-Martin badges under a dot, which the
rule now drops.

Before merge: design-critic blind A/B (current vs proposed) on the engineers' real renders: Anvers, Abbesses, the
place card at ≈ 3.8× and at 6× (central Paris, where landmarks sit next to stations), light and dark.

## TCA shape (iOS)
None: DesignSystem-only (`PlaceMap`, `PlaceMapViewport`, `StationMap`, `StationMapLayout`, `Theme`). No feature
state, action or dependency changes. Suggested data shape (engineers decide): `PlaceLabel` keeps `anchor`, the marker
is drawn at it with its label box (both or neither, both clear of dots, decision 4); web `MapLabel` likewise, one entry per landmark
drawn.

## API / MCP changes
None. No `kind` on basemap places (owner: one glyph).

## Accessibility identifiers
- iOS: none new (the map is one element; landmarks are hidden from VoiceOver).
- Web (`data-testid`): `study.place.landmark`, `study.map.place` (labels, kept); new `study.place.landmarkMarker`,
  `study.map.placeMarker` (markers). QA reads their rects for AC 9, 10, 13.

## Docs to update (in the implementation change)
- The rule comments in `PlaceMapViewport.swift` ("The label rule") and `placeMap.ts` ("The rule, the same on iOS"):
  steps as in decision 1.
- `docs/design-system.md`: the map colour list gains `mapLandmark` and the layer order (Design 3), if it lists map
  tokens. (design-lead reviews the wording.)

## Out of scope
- A glyph per kind of place (park, stadium, water): needs a `kind` on `base.places`, an API contract change; only if
  the owner asks after living with one glyph.
- Station names crossing lines (backlog 179) and any change to offered or revealed name placement beyond treating
  markers as landmarks.
- The 056 location map (`GeoMap`, no landmarks), roundels (057 N11), the start zoom, the reveal framing, the fades.
- New landmarks or other cities' landmark lists (backlog 134).

## Blind A/B history (design-critic, real full-screen renders, Anvers and Abbesses, light and dark)
- Round 1 (grey 8 pt diamond after an uppercased label): current 3, proposed 5: not a clear win, iterated.
- Round 2 (ochre columns badge, sentence-case label beside it): current 3, proposed 7: proposed wins clearly.
  Its fixes are folded in above (16 pt from the ring, sides away from the ring first, 2 pt off tracks, glyph question
  settled by the owner: one glyph).
- Round 3 (the unit rule, markers allowed under dots): a dot over a badge wiped its glyph (Catacombs under
  Denfert-Rochereau); the manager made the marker clear dots too (decision 4). The critic's frame / fade test for
  landmarks was declined (decision 2).
- Critic note outside this spec (both versions): offered station names can cross a line ("Lamarck–Caulaincourt" over
  line 12 on the Abbesses card): backlog 179.
