# 054 — Place card polish: start view, borderless map, shorter map, no line hint on the question

Status: frame part superseded by 057; start view, fixed map height and "no line hint on the place question" not built yet (backlog)
Owners: design-lead (design notes below) → architect (ACs, if needed) → ios-engineer ∥ web-engineer →
code-reviewer → design-critic → qa-validator.
Touches: iOS `DesignSystem/{Theme.swift,PlaceMap.swift,PlaceMapViewport.swift}`, `StudyFeature/StudyCardView.swift`
(`placeCard`); web `lib/placeMap.ts`, `components/PlaceMap.svelte`, `components/TransitCard.svelte`, `app.css`;
`docs/design-system.md` "Place map" entry (design-lead, with the implementation).
Depends on: 051 (place card, shipped in 1.0.9). Compatible with 052 (see "052").

## Owner feedback (2026-12-15, in-app, on the Porte de Clignancourt place card)
In-app feedback ids (left open until shipped): 1 = `23d1ea7c`, 2 = `a139c5f2`, 3 = `6a74f702`.
1. "It's too zoomed out, and it centers on what looks like a random point in the middle. There's a line (border)
   around the map that doesn't look good; it should blend into the background, no border."
2. "The map takes too much vertical space."
3. "The padding between the top of the app, the station name and its line badge is off, it looks weird."
(Also: slow to load. Not a design item: backlog row 164.)

Owner decision on revision 2 (2026-12-15): "placing the station should not show the line on which it is, it's too
much help." So the question side shows the station's name and the map, nothing else about its lines.

## Why it looks that way today
- **Start view = 051's fitted view (1×)**: the bounding box of every station, centred on the box's midpoint. Paris
  metro's long tails (line 7 south to Villejuif, line 13 north) pull that midpoint ≈ 0.19 units south of the dense
  core, and the box fits the frame's *width*, so in the tall frame the network is a small knot with empty paper
  above and below.
- **Frame**: a 1 pt `hairline` stroke around a hard rounded clip; the base map (roads, parks) stops on a hard edge.
- **Height**: the map takes every point left between the roundels and the result line (≈ 530 pt on a 402×874
  phone).
- **Title spacing**: iOS puts `linesGap` (28) between the name and the roundels but only `Spacing.l` (24) between
  the roundels and the map, so the badge reads as the map's caption rather than the name's; the name sits wherever
  the top of the stack lands.

## Design notes (design-lead, 2026-12-15, revision 3)

Revision 1 (core box start view, 380 pt map top-aligned under the top bar) was rejected by the owner: "why is it like
not centered? why is it so in the top of the phone?" The map was 1 km north-west of centre with termini visible on
one side and lines clipped on the other, and the block sat in the top half over a ≈150 pt empty band. Revision 2
(start view, frame, size, centring) was kept by the owner; revision 3 only moves the line roundels to the answer side
and re-centres the block without them:

| Part | Decision | iOS (`Theme.Station`) | Web |
|---|---|---|---|
| Start view | Centred on the network's **median station** (median of the `x`s, median of the `y`s; Paris: (−0.0415, −0.2002), at Châtelet), the same for every card of the network (gives nothing away). Zoom: the largest that fits, inside the frame inset by `placeStartMargin` on each side, the box **symmetric about that centre** whose half-width / half-height is the larger distance from the centre to the 5th / 95th percentile `x` (`y`). Symmetric, so the lines run out through all four edges about equally. Then 051's clamp. Paris: ≈ 1.79× in 362 × 470 (iOS), 1.78× in 354 × 470 (web), the width binds, so the zoom is the one the owner approved at 460. Percentile = sorted value at index `round(f·(n−1))`. First size and every new card; pinch out still reaches 1×; reveal framing unchanged | `placeStartTrim = 0.05`, `placeStartMargin = Spacing.l + Spacing.s` (32); `Viewport.start(stations:size:)`, pure, unit-tested | `PLACE_START_TRIM`, `PLACE_START_MARGIN = 32`; `startViewport(map, frame)` |
| Frame | No border, no rounded clip. One mask over the whole drawing fades every edge over `placeFeather` = 24 pt (one depth on all four sides), horizontal × vertical gradients intersected so corners fade round; stops 0 → 0.35 (8) → 0.8 (16) → 1 (24). The map's paper is the card's paper. Hit-testing unchanged | `placeFeather: CGFloat = 24`; `.placeMapFrame()` = clip + mask, no stroke; `placeFrameRadius` removed | two `linear-gradient` mask-images, `mask-composite: intersect`; drop `rounded-sheet border border-hairline` |
| Map size | Card content width, **height `placeMapHeight` = 470 pt** (54 % of a 402×874 screen; today ≈ 524 pt boxed), shrinking to the height left (min 240) on short screens. The start zoom is width-bound, so it is the one the owner approved at 460 (1.78×); the frame shows 5 pt more of the tails each way. 480–520 were tried: the bands shrink, but the revealed badge + result line no longer fit between the map and the rating row | `placeMapHeight = 470`, `placeMapMinHeight = 240` | `h-[470px] shrink min-h-60` |
| Vertical position | **The name + map pair is centred in the stage**, between the top bar and the action row (whose slot is already reserved on both faces), **lifted 8 pt to the optical centre** (the action row's labels sit 30 pt inside their 44 pt-plus slot, so the geometric centre reads low). The answer row is *not* part of the centred pair: it hangs under the map, in the bottom band. This replaces revision 2's centring, whose reserved result row made the block sit ≈ 16 pt high. 402×874 web: name ink 151–181 pt, map 206–676 pt, top bar ink → name ink 105 pt, map ink → "Show answer" ink 122 pt. A two-line name shifts the pair by half a line each way | `Spacer(minLength: 0)` above; below, `Spacer(minLength: 0)` + an 8 pt optical lift (superseded by spec 061 N12: `MapCardStage.block`, `placeTitleHeadroom`; the lift token is gone) | wrapper `flex flex-1 flex-col`: `<div class="flex-1">` above the name, `<div class="flex-1 pb-4">` below the map |
| Question side | **The station's name only**, then the map at 24 (`Spacing.l`). No roundels, no empty roundel rings (their count would hint), no line colour anywhere (the name stays `ink`), no line highlighted or dimmed on the map: every line is drawn as on any other card of the network. VoiceOver reads the name and "Map", never a line | `placeMapGap = Spacing.l` (039's lines card keeps `linesGap` 28); the roundel row and `placeTitleGap` are removed from the place card | `mt-6` on the map; roundel group removed from the question |
| Answer side | **The answer row, 24 pt under the map, at the same place in every revealed state**: the station's line roundels, 36 pt (the strip card's size, `LineRoundel` default), centred, wrapping, 8 apart; then 4 below, the result line in `subheadline` ("Right", "You picked … · … away"; nothing when the user gave up), as 051. One spacing step for the column: name → map 24, map → badge 24. It hangs below the map (overlay, out of the pair's layout), so the badge never moves between "gave up", "right" and "wrong", and nothing moves on reveal. Both fade in on reveal (Motion "standard"; Reduce Motion: fade only). Why there: it is where 049's station-map card shows its answer (under the map), it reads as the answer's caption, and it fills the band the question side leaves free. Roundels and result share no line ("[4] You picked Barbès" would read as Barbès's line). The name dims to `ink-receded` on reveal as today. Measured at 402×874 web: badge 700–735 pt in every state; map ink → badge 33; wrong pick: result ink 745–758, → "Forgot" ink 31; gave up: badge → "Forgot" ink 54 | `placeMapGap = Spacing.l`, `placeAnswerGap = Spacing.l`; the row is `.overlay(alignment: .bottom)` on the map with `.alignmentGuide(.bottom) { $0[.top] - placeAnswerGap }` | `absolute inset-x-0 top-full mt-6 flex flex-col items-center gap-1` in the map's `relative` wrapper; map `mt-6` |
| Loading / error / motion | Unchanged, centred in the map's slot (no border: the spinner alone holds it); Reduce Motion as 051 | | |

Rejected (revision 3): roundels under the name on the answer side only (a reserved 80 pt hole under the name on the
question side, or the map moving on reveal); empty roundel rings on the question (their count is a hint); the roundel
inside the map's answer label (collides with the label placement on both clients, small at 28 pt); roundels and the result
text on one line ("[4] You picked Barbès" reads as Barbès's line).
Rejected (revision 2): centring on the 5–95 % box (revision 1: reads off-centre); top-aligned block (dead band); filling all the
height left (≈ 524 pt, the owner's "too tall"); 380 / 420 pt maps centred (≈ 80 / 110 pt bands); a full-width bleed
(edge swipes, 038); a smaller roundel (shared with 039).

**052 compatibility.** 052's map card shares `.placeMapFrame()`: it gets the 24 pt fade too; its framing insets its
window 20 pt + and centres its target, so nothing it needs sits in the fade. 052 keeps its 340 square and its own
start framing (`Viewport.window`); `Viewport.start` is for place cards only.

**Unchanged.** Zoom limits (1…16), size curve, dots, selection, tint, reveal framing, labels, landmarks, gestures,
identifiers, the result line.

## Acceptance criteria (for architect to finalise)
1. Hidden place card: no border around `study.place` (light, dark, forest); every edge fades over 24 pt.
2. `study.place` is the content width × 470 pt on a 402×874 phone (iOS and web).
3. Start view unit test on both clients, Paris fixture: centre (−0.0415, −0.2002) ± 0.001, zoom 1.790 ± 0.01 in
   362×470, 1.782 ± 0.01 in 354×470; every card of the network starts there; pinch out still reaches "Zoom 100%".
4. Name → map `Spacing.l`; map → line roundels `Spacing.l` once revealed.
5. 402×874, hidden: the pair is centred between the top bar and the action row, 8 pt high (± 4); revealing moves nothing (screenshots hidden + revealed, light + dark).
6. The question side shows no line information: no `study.lines.roundel` (filled or empty) before reveal, no line
   colour on the name, every line drawn as on the network's other place cards, and the accessibility tree names no line.
7. Revealed: the station's line roundels (36 pt, `study.lines.roundel`) 24 pt under the map, at the same y whether the
   user gave up, was right or wrong; the result line 4 pt under them, clear of the rating row; the name and the map do not move (hidden vs revealed screenshots).

## Blind A/B record (design-critic, 2026-12-15, revision 3)
Front + revealed (+ wrong pick from round 3), light, 402×874, web, vs the shipped card; four short rounds, the proposal
iterated between them: proposed **7 / 7.5 / 7.5 / 7**, current **3 / 4 / 3 / 3**. Every round, the shipped card failed on
the badge giving the line away and on its zoomed-out boxed map. **The proposal stays under the 8 bar**, and the reason
was the same each round: two balanced but large empty bands (≈ 105 / 116 pt by ink) above the name and under the map.
Once the badge row is gone, only a taller map can fill them, which runs into the owner's height complaint (at 500 pt they
drop to ≈ 100, scored 7.5). Changes made after the critic's notes: the answer row moved out of the centred block,
and the badge sits at one fixed y in every state, using a single 24 pt step. Notes declined: an inline "(4) You picked …"
(it reads as the pick's line); dropping the answer's map label (that belongs to 051's reveal, out of scope). For the
owner: is a 500 pt map OK now that the badge is gone? Same zoom, bands ≈ 100 pt.

Rejected (revision 3, critic rounds): the answer row centred in the bottom band (the badge moved between "gave up" and
"wrong"); 480–520 pt maps with the answer row (no room for badge + result line above the rating row on the web stage).

## Blind A/B record (design-critic, 2026-12-15, revision 2)
Hidden + revealed, light + dark, 402×874, web: proposed **8/10**, current **4/10** (revision 1 had scored 8 / 4 too,
then was rejected by the owner, so this round measured the owner's two complaints). Measured on the proposal: line ink
centroid −5 / −8 pt from the frame centre, ink margins L 28 / R 31 / T 62 / B 61 pt (current: L 66 / R 96, core 37 pt
high); top bar → name 73 pt, map ink → "Show answer" 106 pt (current: 47 / 158 pt). Critic's notes for the
implementation pass: the block sits ≈ 16 pt high (map 476 pt, or 16 pt more above the name, would even it out); the
revealed framing pans the network ≈ 100 pt down for a northern answer (a reveal-framing follow-up, out of this spec).
