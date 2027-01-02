# 065 — Map labels stay put while panning

Status: ready
Owners: ios-engineer ∥ web-engineer → code-reviewer → qa-validator
Depends on: 051, 052, 057, 061 (merged); amends 057 N10, 061 N5, the 052 "Design notes" name rule, and 066's
placement (landmark markers: apply the same rule when 066 lands, whichever merges first).
Design reference: none new; the current 051 place card and 052 station map card renders.
No API or contract change.

## Goal
On every zoomable network map (051 place card, 052 station map card), a station name, a revealed answer/pick name and a landmark sit at one place relative to their point and do not jump,
flip side, appear or vanish because the user pans. A name partly outside the frame is cut by the frame and muted by
its 40 pt fade, like the lines and dots under it.

## User decisions (owner, recorded here)
- 2027-01-01: "Currently the names on the map move based on what's visible in the map. I want them fixed: they
  shouldn't move around if they cross the edge of what's visible and not visible."

## Current behaviour (int/map-place, 89981dd9)
Every label is re-laid out on every frame from the live viewport, and three tests use the visible frame:
- iOS `PlaceMap.swift:260` calls `drawnLabels(…, viewport:)` in `Layers.body`, so on every pan/pinch frame.
  Web `PlaceMap.svelte:202` (`placeLabels`) and `:237` (`mapCardLabels`) are `$derived` from `viewport`.
- **Landmarks** are dropped when their box leaves the frame inset by 24 (`landmarkBounds`):
  iOS `PlaceMapViewport.swift:102` and `:365`; web `placeMap.ts:614–627` (`visiblePlaces`). Because they are kept in
  server order and each one blocks the later ones, a landmark leaving the frame also lets another one appear.
- **Revealed answer/pick names** take the first side inside the clear area (frame minus fades): iOS
  `PlaceMapViewport.swift:383` and `:415` (`chooseSide` `fits`); web `placeMap.ts:571` and `:595`. Panning the name
  toward an edge flips it to the other side.
- **Offered station names** (052 card): the name's dot must lie inside the frame and its box 24 inside it (061 N5),
  iOS `PlaceMapViewport.swift:467` and `:473`; web `placeMap.ts:753` and `:765`. Names vanish, or hop to another
  side, near the edge. Only other dots within 50 pt of the frame count as obstacles (`:457`), so a name's side can
  also change when a neighbour's dot scrolls in.
- **Static square** (049 `StationMap`, the `["lines"]` card and any station card without `map.zoom`): names and
  landmarks keep 24 from the square's edge, iOS `StationMapLayout.swift:98`, `:216`, `:316`; web `transitMap.ts:46`
  (`edgeInset: 24`). The square never pans, so these never move while the user looks.

## Decisions
1. **One layout per zoom step, in map coordinates.** Each zoomable map computes its labels from the map, the card
   (target, offered names, hidden landmarks, answer/pick) and the **zoom bucket** only, never from the view's centre
   or the frame's bounds. The bucket is 057's half octave (`GeoShape.zoomBucket`, web `geoShape.ts` `zoomBucket`);
   the layout is computed at the bucket's lower edge (`bucket · 2^-1/4`), the tightest spacing the bucket draws, so
   labels that clear each other there clear each other at every zoom of the bucket. *Manager, 2027-01-01:* the bucket
   that contains the card's start zoom (the start view, or the reveal framing once revealed, decision 3) is laid out
   at that zoom instead, so the view the card opens on keeps every label it has room for; every other bucket is laid
   out at its lower edge (iOS `Viewport.labelLayout`). A label is stored as its anchor
   (a unit point) plus a fixed offset in points (side and gap), and drawn at `viewport.point(anchor) + offset`. While
   the zoom stays within one bucket, labels move exactly with their points; at a bucket change the layout is redone
   (collisions may then drop or restore labels: allowed, the owner's complaint is about panning).
   Cache it like `cache.city` (iOS) / a `$derived` on the bucket (web); pan no longer recomputes labels.
2. **No frame tests in the label rules.** Remove, on the zoomable maps only: the `landmarkBounds` test (057 N10), the
   clear-area test for revealed names, the "dot inside the frame" and 24-pt inset tests for offered names (061 N5 for
   the 052 zoom), and the 50-pt "nearby" cull (all dots count, or cull by unit distance from the name's own dot).
   Collisions (dots, marks, tracks, other labels, the 066 marker) keep working as today, in points at the layout zoom.
   A label over the edge is clipped by the frame and fades under the existing 40 pt fade: nothing new to draw.
   *Manager, 2027-01-01:* this includes revealed answer/pick names: on a zoomable map they may run into the edge fade
   (no clear-area test). Zoom thresholds are checked at the layout zoom too: landmarks from 3× (`placeMinPlaceZoom`)
   means a bucket whose layout zoom is ≥ 3, so outside the start bucket they first appear at ≈ 3.36× (bucket 4's
   lower edge), not at 3×.
3. **Revealed names follow the same per-step rule** *(manager, 2027-01-01; replaces "kept for the card's life")*.
   The answer's and the pick's sides are chosen with today's order and tests except the clear-area test, as part of
   each zoom step's layout: the reveal step at the settled reveal framing's zoom (057 N4/N13 keeps both marks
   `revealMargin` inside the clear area), other steps at their layout zoom (decision 1). A pan never moves them; they
   are re-laid only when the zoom changes step, where a side may change.
4. **Roundels are not labels.** 057 N11's edge roundels stay pinned to the start / reveal view and vanish on the
   first move, unchanged. Labels laid out in the start bucket avoid them (as today) and keep their places when they
   vanish; the next bucket's layout ignores them.
5. **Static square: keep the 24 rule.** The 049 square (`StationMapLayout`, `transitMap.ts`) has one view per card:
   its labels are already chosen once and never move, so the owner's rule holds there as is. Its 24 inset decides
   where a name fits inside a frame that cannot be panned to show the rest; dropping it would leave names cut with
   no way to read them. 061 N5's 24 rule therefore stays for the static square and for roundels, and no longer
   applies to station names on the 052 zoom.
6. **Landmark markers (066) follow the same rule.** The marker stays centred on its point; the label's side is
   chosen by 066's order and tests at the layout zoom, without `landmarkBounds`; marker + label are one label for
   decision 1 (anchored at the landmark's point). 066's "inside `landmarkBounds`" test applies only to the static
   square. Whichever of 066 and 065 merges second adapts the other's code.
   *(066, 2027-01-01: written on top of this spec; its decision 4 also stops markers yielding to station dots, which
   settles this spec's QA observation 2.)*
7. **Same result on iOS and web.** For the same card and zoom bucket both clients keep the same labels on the same
   sides (the shared-fixture tests in `PlaceMapViewportTests` / `placeMap.test.ts` cover it).

## Acceptance criteria
| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | Label layout functions (iOS `drawnLabels`/`placeLabels`/`offeredNames`, web `placeLabels`/`mapCardLabels`/`mapNames`) take the zoom bucket, not a viewport: two views at the same zoom and different centres give identical labels in unit anchor + point offset | unit (iOS + web) |
| 2 | On a 051 place card at 4×, panning 120 pt in any direction moves every landmark and every revealed name by exactly the pan (± 0.5), keeps its side, and removes none, including one whose box crosses the frame edge | unit (iOS + web); UI (web: label rects before/after a drag) |
| 3 | A landmark or name whose box crosses the frame edge is drawn, cut at the frame, faded by the 40 pt fade (screenshot shows a partial name at the edge) | UI (iOS + web screenshots) |
| 4 | On a 052 station map card, the offered names shown at the start view are the same, on the same sides, after panning the target to each of the four edges at the same zoom | unit (iOS + web); UI (web rects) |
| 5 | A revealed answer's and pick's name sides after the reveal framing are unchanged after any pan and any pinch within a step (zoom bucket) | unit (iOS + web); UI (web rects) |
| 6 | Pinching within one zoom bucket moves labels with their points and changes no side or set; crossing a bucket may change the set (collisions) but a pan never does; landmarks show once the layout zoom is ≥ 3 (≈ 3.36× outside the start bucket) | unit (iOS + web) |
| 7 | Labels never overlap each other, a dot, a mark or a track-halo more than today's rule allows, at any zoom of a bucket (layout at the bucket's lower edge; the start bucket at the start zoom, so zooming out of the start within its bucket may tighten them) | unit (iOS + web) |
| 8 | The 049 static square (lines card, station card without `map.zoom`) is unchanged: names and landmarks 24 from the edge; 061 AC6's roundel/name 24 check now applies to roundels only on the 052 zoom | unit + existing UI shots |
| 9 | With 066 merged: a landmark's marker and label pan together and never switch side or vanish on pan | unit + UI |
| 10 | Pan stays smooth: labels are recomputed only on a bucket change (iOS: not in `Layers.body` per frame; web: `$derived` on the bucket) | unit (call count) / review |

## Screens & states
QA screenshots (light + dark, iOS and web), real API Paris deck:
- `place-pan-edge`: 051 place card revealed, panned so the answer's name crosses the right edge.
- `place-pan-start` / `place-pan-moved`: same card before and after a 120 pt pan (web: also the label rect deltas).
- `stationmap-pan-edge`: 052 Anvers card (front), zoomed in one step, panned so an offered name and Sacré-Cœur cross
  an edge.
- `lines-static`: the `["lines"]` square, unchanged.

## TCA shape (iOS)
None: DesignSystem-only (`PlaceMap`, `PlaceMapViewport`). No feature state or action changes.

## API / MCP changes
None.

## Accessibility identifiers
None new. Web keeps `study.place.landmark` / `study.map.place`; QA reads their rects for AC2, 4, 5.

## Docs to update (in the implementation change)
- 057 N10 and 061 N5: add "zoomable maps: superseded by 065 (no frame test; layout per zoom bucket)". Done.
- 052 "Design notes" name rule (done) and the rule comments in `PlaceMapViewport.swift:218` and `placeMap.ts:391`,
  `:725` (engineers, in code).

## Out of scope
- Station names crossing lines (backlog 179) and any new collision rule.
- Roundels (057 N11), the reveal framing, the start zoom, the fades.
- The 056 location map (`GeoMap`) and the 049 static square's layout.
