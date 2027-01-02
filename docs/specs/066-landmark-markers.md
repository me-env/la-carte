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
049's static square: `placePlaces`), `DesignSystem/StationMap.swift` (draws `isPlace` labels), `DesignSystem/Theme.swift`
(new `placeLandmarkDotMargin` = 3);
web `lib/mapLabels.ts` (`placeLandmarks`, new `LANDMARK_DOT_ROOM` = 3, the rule comment), `lib/placeMap.ts`
(`visiblePlaces`, `placeLabels`, `mapCardLabels`, the rule comment), `lib/transitMap.ts` (static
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
3. **Layer order** (maps with edge fades: the 051 place card and the 052 station card; manager 2027-01-02): base
   (water, parks, roads) → lines → station dots → marks (ring, selected, pick, answer) → names (offered and revealed
   names) → **landmarks** (marker, then its label) on top. The landmarks are drawn outside the edge mask at their
   unit opacity (decision 8); every other layer stays under the mask. Drawing them last changes nothing visible: the
   layout keeps every badge 3 pt off the dots and clear of marks, offered and revealed names and roundels
   (decision 4, AC 5), so nothing lies under a landmark.
   049's static square keeps its pre-066 structure (manager, after QA 2027-01-02): markers inside its feather mask,
   drawn before the dots; landmark names after the mask. Reason: nothing differs on screen, since badges sit 9 to
   12.5 px from the dots (the 3 pt rule) and names stay 24 px inside the edges, so the mask never reaches them.

## Decisions
1. **Placement, in this order, per layout** (065 decision 1: once per zoom bucket on the zoomable maps, once per card
   on the 049 static square; all in points at the layout view):
   1. *Offered station names* (052 card) as today, first: a landmark never moves a station name.
   2. *Landmarks*, one unit each (marker + label), from `placeMinPlaceZoom` (layout zoom ≥ 3, 065 decision 2)
      minus the card's hidden ones, in server order (the basemap lists the best-known first, so it is the rank). For
      each landmark:
      - its **marker** (the 16 pt box, always exactly on its point: never nudged) is tested as its **badge**, the box
        grown by its 1.5 pt halo (19 pt). The badge keeps **3 pt from every station dot** (its box grown by
        `placeLandmarkDotMargin` / `LANDMARK_DOT_ROOM` = 3 clears every dot's outer box, ring included; decision 4).
        It is not tested against tracks: a line may pass under a badge, whose paper halo, drawn over the line, cuts it
        cleanly (decision 4 says why there is no line margin). The marker's box, grown by
        `placeLabelClearance`, also clears every drawn mark (the asked ring grown by 16 pt more: round 2 found a
        landmark 15 pt above the ring read as the answer's caption), every offered name, and the marker **and label**
        of every landmark kept before it. A marker that fails any of these is not drawn, nor its label;
      - its **label** goes beside it: `placeLabelGap` (4 pt) from the marker's edge,
        `labelRect(LabelMark(center: point, diameter: 16, size:), side)`. Sides in order: right, left, below, above,
        lower right, upper right, lower left, upper left; on a card with an asked station, the sides facing away from
        it (`LabelSide.faces`, within 90° of the direction from the ring to the marker, as the pick's name uses `away`)
        come first, in that order. A side is valid when the label's box clears every station dot's box grown by
        `placeDotClearance`, and, grown by `placeLabelClearance`, every mark (the ring's + 16), offered name, and the
        marker and label of every landmark kept before it, **and its gap is empty** (decision 6): no track and no dot
        between the name and its badge. Take the first valid side whose label keeps 2 pt off every track (each segment
        grown by its half casing + 2 pt); else the valid side with the least track under the label (`leastTrack`);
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
   one, never switches a side. No frame test (`landmarkBounds` is gone there since 065): a landmark reaching the
   edge fades as one unit (decision 8). The design-critic asked for a frame or fade test on landmarks
   (round 3); declined: the owner asked for names that stay put, even across the edge (065), and a test against the
   frame would drop or re-place a landmark while panning.
3. **Static square keeps its 24 rule.** On 049's square (`StationMapLayout`, web `transitMap.ts`) the marker's box
   and the label's box must also lie inside `landmarkBounds` (the square inset by 24); a marker outside is dropped, a
   label outside makes that side invalid (065 decision 5).
4. **A landmark is drawn whole, clear of every dot, or not at all** (design-lead 2027-01-02, amended by the manager
   after the design-critic's round 3, 2027-01-02; settles 065 QA observation 2). Its badge (halo included) keeps 3 pt
   from every station dot; its label clears every station dot's box grown by
   `placeDotClearance` and has an empty gap (decision 6); when either can't, the landmark is not drawn and waits for a
   deeper zoom step. A marker always sits exactly on its point.
   - *Why 3 pt from dots, and no line margin* (critic round 3; margins set by the manager, 2027-01-02): the first dot
     test grew the dot by `placeDotClearance` (1 pt) against the 16 pt box, so the halo could sit 1.5 pt from a ring:
     at ≈ 6.8× the web Sainte-Chapelle badge read as touching its dot (its halo is 1.0 pt from a dot ring there). The
     critic asked for 4 pt from dots and 2 pt from lines; measured, those cost the Louvre at ≈ 6.8×, the screen the
     critic rated best, until ≈ 11.3×. At layout 6.73 (342 × 480 and 390 × 340, no fades) the Louvre's halo is 3.2–3.3 pt from
     its nearest dot ring, so 3 pt is the largest of {1.5, 2, 2.5, 3} that keeps it (4 drops it), and Sainte-Chapelle
     drops (allowed by the manager). A line's casing runs 1.4 pt under the Louvre's halo (0.1 pt from its coloured
     square), so **any** line margin measured from the badge, even 0 pt, drops the Louvre at ≈ 6.8× whatever the dot
     margin; the manager's rule was to keep the Louvre, so the badge gets no line margin and a line may pass under it,
     as in the approved round 2 look. What the critic's line complaint really targets, a line between a name and its
     badge, is decision 6.
   - *Why whole*: the first implementation kept a marker whose name had no room: on the hidden Châtelet card at
     ≈ 3.8× that drew about 25 identical ochre squares over central Paris, 19 with no name. An unnamed badge doesn't
     say which place it is and competes with the dots the card asks about. Apple Maps does the same: a point of
     interest shows with its name or is culled at that zoom.
   - *Why the marker clears dots too*: the next rule let a marker sit under the dots; a dot drawn over the badge wiped
     out its glyph, so the Catacombs badge under Denfert-Rochereau read as "a station in a brown box" (critic, blind
     A/B round 3).
   - *Measured* (2027-01-02, throwaway web vitests: the `placeMap.ts` rule with the badge's dot margin and decision
     6's gap test, the Paris place fixture, the shared text measure `web/tests/textBox.ts`, the hidden Châtelet card
     zoomed from the fitted view anchored at Châtelet, landmarks whose marker is on screen; side in brackets; frames
     **without** the edge fades, which the AC 9 and AC 12 unit tests use as their tables):

     | Zoom (layout) | Before round 3 (1 pt dot test), 342 × 480 | Final (3 pt dot margin + gap), 342 × 480 | Final, 390 × 340 |
     |---|---|---|---|
     | ≈ 3.8× (3.36) | Place Vendôme, La Villette Park, Montsouris Park | La Villette Park [upper-right], Montsouris Park [below] | Montsouris Park [below] |
     | ≈ 6× (4.76) | Panthéon | Panthéon [left] | Panthéon [left] |
     | ≈ 6.8× (6.73) | Louvre, Notre-Dame, Panthéon, Musée d'Orsay, Sainte-Chapelle | Louvre [left], Panthéon [left] | Louvre [left], Panthéon [left] |

     The 3 pt margin drops Place Vendôme at 3.8× and Sainte-Chapelle at 6.8× (a dot ring within 3 pt of the badge);
     the gap drops Notre-Dame and the Musée d'Orsay at 6.8× (a line or dot between name and badge on every valid
     side). These sets hold in the no-fade frames above only. The real card's edge fades (`placeFades`) shrink its scale,
     so the Louvre is borderline in every real frame (web, with fades, layout 6.73: halo 1.65 pt from a dot ring in
     390 × 461.9, −0.89 pt in 340 × 493.9, so there it shows only from ≈ 11.3×); the margin stays 3 pt and is not
     tuned to it (manager, 2027-01-02). Measured alternatives in 342 × 480 at ≈ 6.8×: a 2 pt line
     margin with any dot margin from 0 to 3 gives the Panthéon and the Musée d'Orsay, no Louvre; 4 pt dots with 2 pt
     lines gives the Louvre only from ≈ 11.3×. The Catacombs never show on this fixture: Denfert-Rochereau's dot is
     on their point.
   - *Why not the alternatives*: a marker allowed under the dots loses its glyph (above); nudging a marker off the
     dots moves it up to 18 pt (≈ 500 m at 3.36×) from where the place is, on a map the user learns positions from; a
     cap of N unnamed markers by rank still draws badges that say nothing; a name allowed over dots breaks the approved
     look (names never over dots).
   - *Declined (critic round 3): skip landmarks in the edge fade at layout time.* The layout is fixed per zoom step
     (065, decision 2): a landmark skipped because it sat in the fade at layout time would stay hidden when a later
     pan brings it to the centre, and a landmark drawn would vanish mid-pan if the test ran again. The 40 pt fade
     already mutes what sits over the edge (decision 8: marker and name together).
5. **Same rule on every map that draws landmarks**: place cards and zoomable map cards (`PlaceMap`), 049's static
   square (`StationMapLayout`), and the web's `PlaceMap.svelte` and `StationMap.svelte` (`placeMap.ts`,
   `transitMap.ts`). iOS and web keep the same markers and put each label on the same side for the same card and
   zoom bucket (065 decision 7).
6. **No line or dot between a name and its badge** (critic round 3, accepted by the manager 2027-01-02). The
   marker and its name read as one unit only when nothing crosses between them: at ≈ 6× on the web (390 × 460 frame)
   the Musée d'Orsay's name took its upper-left side with line 5 running down between name and badge. A side's
   **gap** is the 4 pt strip between the marker's 16 pt box and its label. On right and left it is the 4 × 16 pt
   strip beside the box, spanning the marker's height only, whatever the label's height (the web's behaviour; a
   label taller than the box does not widen it). On every other side (above, below and the four diagonals, whose
   text sits above or below the badge's level) it is the 4 pt tall strip between the label's near horizontal edge
   and the box's near horizontal edge, spanning both their widths (on a diagonal, from the label's far end to the
   box's far side). A side is valid only when no station dot's box (ring included, no extra room) intersects its gap
   and no track segment hits it grown by the segment's half casing. No valid side: the landmark is dropped (decision
   1.2); a label is never drawn away from its badge. The gap leaves the badge out: a line under the badge alone
   drops nothing (decision 4). A track may still cross the label beyond the gap (the `leastTrack` fallback), as it
   may cross a station name. (Measured: with the label's near corner as a diagonal's gap, Orsay kept its upper-left
   side with line 5 beside the badge, so the full facing edge is used; a gap that included the badge would drop the
   Louvre on a line 0.1 pt from its square, too fine for iOS and web to agree on.)
7. **Accessibility**: unchanged (the map is one element; landmarks are decoration, hidden from VoiceOver). Increase
   Contrast: ochre on `background` is 4.7:1 (light) and 8.1:1 (dark, forest); no change needed. No motion.
8. **The landmark fades as one unit** (manager, 2027-01-02). On a map with edge fades (the 051 place card, the 052
   station map card), a landmark's marker and its name are drawn at one shared opacity: the **lowest** fade opacity
   found anywhere over the marker's 16 pt box plus its label's box, under the same profile as that map's edge mask
   (iOS `StationMap.featherMask` / the place card's feather, web `map-fade-x` / `map-fade-y` and the station card's
   SVG mask, lip included). The profile is separable and rises towards the centre, so over a box that is the x
   profile at the box's side nearer a left/right edge times the y profile at its side nearer a top/bottom edge; a
   box touching or crossing the frame edge gets 0. Landmarks (marker and label) are left out of the edge mask and
   drawn at that opacity instead, as the last layer on top of everything else (Design 3); every other layer keeps
   the mask. One top layer rather than split masks: masking markers and labels separately would fade the band twice.
   Without this a badge just inside the clear area drew at full strength beside its name half faded into the top
   feather (iOS, hidden Châtelet card at ≈ 3.8×, La Villette Park), and the pair stopped reading as one. The opacity
   is a draw-time value recomputed as the view moves: nothing is laid out again, no landmark is dropped or added, a
   pan still moves marker and label exactly with the map (decision 2, 065 decision 2, AC 10). 049's static square
   is the exception: it keeps its pre-066 structure (markers inside its feather mask, names after it; Design 3), no
   unit opacity; its landmarks stay 24 pt inside the edges.

Prototype (iOS `PlaceMap` path only, reference, not for merge; written before 065 and decision 4):
`docs/design/renders/066/prototype.patch`.

## Acceptance criteria
| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | On the Anvers station map card (front, light and dark) "Sacré-Cœur" is drawn in ochre sentence case beside an ochre columns badge centred on its point; no landmark name is uppercased or centred on its point on any map | UI (iOS + web screenshots) |
| 2 | The marker is 16 pt (web 16 px) at 1× (static square), 3.36×, 6× and 16×, on a paper halo, with the same glyph for every landmark | unit (marker box size per zoom, iOS + web); UI |
| 3 | Every landmark drawn has both its marker and its label; none has one without the other, on every map, zoom and card (hidden, front, revealed). A marker near a dot is not drawn: a synthetic landmark whose badge (16 pt box grown by the 1.5 pt halo) comes 2.5 pt from a station dot's outer box, with a clear side for its label, draws neither marker nor label; moved to 3.5 pt, it draws both, the marker centred exactly on its point. A track under a marker (outside every side's gap) drops nothing | unit (iOS `PlaceMapViewportTests`, `StationMapLayoutTests`; web `placeMap.test.ts`, `transitMap` test) |
| 4 | Draw order on the maps with edge fades (051 place card, 052 station card): base, lines, dots, marks, names, then landmarks (marker and label) on top, outside the edge mask. 049's static square keeps its pre-066 order: markers inside its feather mask before the dots, landmark names after the mask (Design 3, decision 8) | UI (web: on faded maps every landmark marker and label follows the dots group, the marks and the offered/revealed names in the SVG and lies outside the masked group); iOS: code review of the layer order in `PlaceMap` and `StationMap` |
| 5 | A landmark's badge (halo included) keeps ≥ 3 pt from every station dot's outer box; its label never overlaps a station dot (grown by `placeDotClearance`); neither overlaps a mark, another landmark's marker or label, an offered name or a revealed name (grown by `placeLabelClearance`); the marker keeps 16 pt more from the asked ring | unit (iOS `PlaceMapViewportTests`, `StationMapLayoutTests`; web `placeMap.test.ts`) |
| 6 | Landmarks are placed whole in server order: given two landmarks where the first's right side would cover the second's marker, the first takes its right side and the second is dropped (marker and label); given a first landmark with no valid side, it is dropped and the second is placed as if the first weren't there | unit (iOS + web, synthetic fixture) |
| 7 | Given a valid side clear of tracks, the label takes it, even when an earlier side in the order is valid but crossed (synthetic track through the right side, beyond its gap) | unit (iOS + web) |
| 7a | (Decision 6) A side whose gap a track or a dot crosses is not taken: a synthetic vertical track through the 4 pt strip between the marker's box and a right-side label makes the label take the left side; given a "below" label wider than its badge, a vertical track crossing that label's top edge 10 pt left of the marker's box makes "below" invalid, and a dot in the same spot does the same; the Orsay case (a track down through an upper-left label's bottom edge, between name and badge) makes upper-left invalid; with the gap of every side crossed, neither marker nor label is drawn. A horizontal track through the lower half of a "below" label, clear of its top edge, leaves "below" valid (then `leastTrack` applies) | unit (iOS `PlaceMapViewportTests`, `StationMapLayoutTests`; web `placeMap.test.ts`, `transitMap` test) |
| 8 | When no side is valid, neither the marker nor the label is drawn; a revealed name over a landmark's label or marker drops both | unit (iOS + web) |
| 9 | On the hidden 051 place card (Châtelet) at ≈ 3.8×, ≈ 6× and ≈ 6.8×, every marker on screen is named, every badge keeps ≥ 3 pt from every dot, no label overlaps a dot, and no track or dot crosses a landmark's gap. Measured example (unit, the 342 × 480 frame of decision 4 **without** edge fades, shared text measure): ≈ 3.8× shows exactly La Villette Park (upper right) and Montsouris Park (below); ≈ 6× exactly the Panthéon (left); ≈ 6.8× exactly the Louvre (left) and the Panthéon (left). On the real card (UI, with fades) only the invariant is checked: every marker on screen has its name, every badge keeps ≥ 3 pt from every dot, and no dot or line crosses a landmark's gap; which landmarks show is not asserted | unit (iOS + web); UI (iOS + web) |
| 10 | (065 AC 9) On a zoomable map, a pan of 120 pt in any direction moves every marker and its label by exactly the pan (± 0.5), keeps every side and removes none, including a marker or label crossing the frame edge; a pinch within one zoom bucket neither; the layout runs once per bucket | unit (iOS `FixedMapLabelsTests`, web `placeMap.test.ts`); UI (web: marker + label rects before/after a drag) |
| 11 | On 049's static square (the `["lines"]` card), markers and labels stay 24 inside the square; a marker whose box would leave it is dropped | unit (`StationMapLayoutTests`, web `transitMap` test); UI (existing `lines` shots) |
| 12 | iOS and web keep the same markers and put each label on the same side for the same fixture and zoom bucket, checked on an identical frame (same width, height and zoom anchor) with the shared text measure (web `tests/textBox.ts` and its iOS twin): the Anvers map card (added to `api/tests/fixtures/station-map/` and both clients' fixtures) and the Paris place fixture at 3.36× (in 390 × 340 **without** edge fades, measured: La Villette Park upper right, Montsouris Park below, Stade de France right, Bois de Boulogne left, Bois de Vincennes right, Parc des Princes lower left). Renders with different frames or real fonts may keep different landmarks; that is not a parity failure | unit (iOS + web) |
| 13 | Web test ids: the label keeps `study.place.landmark` (051 place map and 052 map card) / `study.map.place` (static square); the marker gets `study.place.landmarkMarker` (051 and 052, as since 065) / `study.map.placeMarker` (static square); neither is a tap target (a tap on a marker still picks the nearest station) | UI (web) |
| 14 | (Decision 8) Marker and label share one opacity, the lowest edge-fade opacity over the marker's box plus the label's box. Unit, the opacity function (iOS + web, same cases): a landmark whose marker box lies in the clear area and whose label box reaches 10 pt into the top fade gets the label's lowest opacity for both; mirrored on the left, right and bottom; a pair wholly in the clear area gets 1; a box touching the frame edge gets 0; on a map without fades, 1. A pan changes the opacity but not the marker's or label's position or side (AC 10 unchanged). Render: on the iOS hidden Châtelet card at ≈ 3.8×, La Villette Park's badge sits below the top fade while its name is in it: the badge is drawn at its name's opacity, no full-strength badge beside a faded name; same check on the web render of that card | unit (iOS `PlaceMapViewportTests` or `FixedMapLabelsTests`, web `placeMap.test.ts`); render (iOS + web, `place-landmark-fade`) |

## Screens & states
QA screenshots, light + dark, iOS and web (web at 390; the place card also at 1280), real API Paris deck:
- `stationmap-landmark`: 052 Anvers card, front: Sacré-Cœur badge + name beside it (AC 1).
- `stationmap-landmark-abbesses`: 052 Abbesses card, front (Sacré-Cœur is about 30 pt from the ring: dropped by the
  ring's + 16, or drawn away from it; either is correct).
- `place-landmarks-central`: hidden 051 place card on Châtelet at ≈ 3.8×, ≈ 6× and ≈ 6.8×: only named landmarks,
  every badge clear of dots, nothing between a name and its badge (AC 9).
- `place-landmark-pan-edge`: a marker and its label reaching the frame edge after a pan, moved with the map and
  faded together (AC 10, AC 14).
- `place-landmark-fade`: hidden 051 place card on Châtelet at ≈ 3.8×, La Villette Park's name in the top fade and
  its badge just below it, both at the same opacity (AC 14).
- `place-landmarks-6x`: a place card at 6× in central Paris (the design-critic's A/B render too).
- `lines-static`: the `["lines"]` square with its markers (AC 11).

Design reference for decision 4 (before: marker alone allowed; after: named or nothing), web, 390, light and dark:
`docs/design/renders/066/unit-{before,after}-{3.8x,6x}-{light,dark}.png`; the web rule as a patch on
the first implementation (reference, engineers own the code): `docs/design/renders/066/unit-rule.patch`. Both predate
the marker's dot test and round 3's margins and gap: the "after" renders still show the Catacombs and Canal
Saint-Martin badges under a dot, and badges close to dots or lines, which the rule now drops.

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
- Web (`data-testid`): `study.place.landmark` (051 place map and 052 map card), `study.map.place` (static square)
  (labels, kept); markers `study.place.landmarkMarker` (051 and 052, unchanged since 065), `study.map.placeMarker`
  (static square). QA reads their rects for AC 9, 10, 13.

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
- The 056 location map (`GeoMap`, no landmarks), roundels (057 N11), the start zoom, the reveal framing, the fades'
  size and profile (decision 8 only reads them for landmarks).
- New landmarks or other cities' landmark lists (backlog 134).

## Blind A/B history (design-critic, real full-screen renders, Anvers and Abbesses, light and dark)
- Round 1 (grey 8 pt diamond after an uppercased label): current 3, proposed 5: not a clear win, iterated.
- Round 2 (ochre columns badge, sentence-case label beside it): current 3, proposed 7: proposed wins clearly.
  Its fixes are folded in above (16 pt from the ring, sides away from the ring first, 2 pt off tracks, glyph question
  settled by the owner: one glyph).
- Round 3 (the unit rule, markers allowed under dots): a dot over a badge wiped its glyph (Catacombs under
  Denfert-Rochereau); the manager made the marker clear dots too (decision 4). The critic's frame / fade test for
  landmarks was declined (decision 2). Its follow-up: the badge keeps a real margin from dots (asked 4 pt; the
  manager set 3 pt and no line margin, decision 4; Sainte-Chapelle read as touching its
  dot at ≈ 6.8× and now drops there), and no line or dot may cross between a name and its badge (decision 6; Musée
  d'Orsay at ≈ 6×). Skipping landmarks in the edge fade at layout
  time was declined (decision 4).
- Critic note outside this spec (both versions): offered station names can cross a line ("Lamarck–Caulaincourt" over
  line 12 on the Abbesses card): backlog 179.
