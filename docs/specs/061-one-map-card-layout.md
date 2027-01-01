# 061 — One layout for every map card

Status: ready (design-lead), revision 1 (N1–N9) and revision 2 (N10–N11) after the blind A/Bs, revision 3 (N12–N14, map size and place start zoom, 1.0.14 feedback), binding, at the end; A/B gate again before merge
Owners: ios-engineer ∥ web-engineer → code-reviewer → design-critic (blind A/B) → qa-validator
Depends on: 049, 051, 052, 054, 056, 057 (all merged). Leaves backlog 168 (057b: badges, labels, rings) as is.
Feedback: f5a3e6f7 (2026-12-25, 1.0.13, place card Châtelet): "Padding is wrong between title map and line number
and it's weird to have a map layout so different from the other ones"; repeats 6a74f702 (top → name → lines
padding) and a139c5f2 ("the map takes too much vertical space").
Touches: iOS `StudyFeature/StudyCardView.swift` (`placeCard`, `station` `.map` branch, `stationMap`, `locationCard`,
`mapAnswer`), `DesignSystem/Theme.swift` (tokens below), `DesignSystem/PlaceMap.swift` (`PlaceMapSlot` fades);
web `components/TransitCard.svelte` (place + map branches), `components/LocationCard.svelte`, `app.css`.

## Why

Four map cards, four layouts. Measured today (below): the map starts at four different heights (y 205 to 259 pt),
is three different sizes (340 square, 402 × ≈478, 402 × 470), the station name sits above the map on two cards and
below it on one, the name → line badges gap is 28 pt on the place card while its bar → name gap is 23 pt (the name is
pressed to the top bar, then floats away from its own badges), and the place card's map fills every point left.

## Measured: today (iOS, iPhone 17 Pro 402 × 874 pt, mock deck, light and dark identical ±2 pt)

Renders: `scripts/ios-ui-test.sh --split 3 design-maplayout-before` with `PlaceMapUITests/testPlace_study`,
`StationMapUITests/testStationMap_study`, `StationMapUITests/testStationMap_zoom`, `GeoMapUITests/testGeo_tour`.
Full screens in `qa/screenshots/design-maplayout-before/` (worktree `la-carte-wt/design-map-card-layout`), side by
side in `montage/fronts-{light,dark}.png` and `montage/revealed-{light,dark}.png` (place, station map, lines map,
location). Ink bands measured with `screen-sample.py --scale 3 bands <png> 0,40,402,834 --tol 12 --min-gap 6`;
frames from the code. All values pt. Top bar ink ends at 106.7, the action row's ink starts at 795.7 on every card.

| | Place (051) `study-place-*` | Station map, hidden (052 zoom) `study-map-*` | Lines map (049 `ask` lines) `study-linesmap-*` | Location, place-it (056) `study-geo-paris-place-*` |
|---|---|---|---|---|
| Layout code | own VStack, top-aligned, map fills the height left | in the card `ScrollView`, centred | in the card `ScrollView`, centred | 054: name + map centred, lifted 8 |
| Above the map | name + badges | nothing | nothing | name |
| Bar ink → first ink | 23.0 (name) | 138.3 (map) | ≈102 (map) | 69.0 (name) |
| Name → badges | `linesGap` 28 (ink 35.7) | n/a | 28 (ink 35.7), under the map | n/a |
| Title block → map frame | `Spacing.l` 24 | n/a | n/a | `placeMapGap` 24 |
| Map frame | 402 × ≈478 (fills; ≈259–737) | 340 × 340 (≈240–580) | 340 × 340 (≈205–545) | 402 × 470 (≈232–702) |
| Map centre y | ≈498 | ≈410 | ≈375 | ≈467 |
| Fades | 057 N4: ≈80 top/bottom, 48 sides | 40 feather (N7) | 40 feather | 80 top/bottom, 48 sides |
| Map → answer | 12 (+ leading: ink 19) to the result line | 24 to "?" / name (ink 36.7) | 24 to name, 28 to roundels | `placeAnswerGap` 24 (ink 32) |
| Answer ink | result 749–763 | "?" 613–637, name 616–633 | name 576–602, roundels 637–681 | result 731–745 |

Web today (code): place card name → badges `gap-4` (16 px, iOS 28), map `flex-1 min-h-50` (fills), result `mt-3`;
station/lines map `map-fit` square ≤ 340 (380 from `lg`), `gap-6` to the answer, lines block `gap-7`; location map
`h-place-map` 470 px. So the place card's badge gap even differs between iOS and web.

## The rule: one map-card stage

Every map card is three slots stacked in the stage (between the top bar and the action row, whose slot is
reserved on both faces as today): **title**, **map**, **answer**. The map has the same frame and the same centre on
every map card; the title hangs above it, the answer hangs below it, so a longer title or answer never moves the map,
and nothing moves on reveal.

| Slot | Rule | iOS | Web |
|---|---|---|---|
| Map frame | The screen's full width (057 bleed), height `mapCardHeight` = **340** (= `Station.maxWidth`, the square cards' side today). Short stage: shrinks to the height that keeps the title and answer slots whole, never under `mapCardMinHeight` 240; under that the stage keeps 240 and the slots stack from the stage's top (Spacing.m in). Same frame on the place card, the 052 zoom card (was a 340 square: `PlaceMap` takes any frame) and the location cards. The 049 static map (`StationMap`, lines ask and fallback) keeps its fixed 340 square, centred in the band: same height, same centre | `Theme.Station.mapCardHeight = maxWidth`, `mapCardMinHeight = 240`; replaces `placeMapHeight` 470 / `placeMapMinHeight` | `--spacing-map-card: 340px`, **not** × `--card-scale` (see "Addition: web stage"), `min-h-60`; replaces `h-place-map` and the `flex-1` place slot |
| Map fades | One feather on all four sides of every map: `mapFeather` **40** (057 N7's square value). The bleed frame no longer uses 80 / N4's shrink at the top and bottom: 0.18 × 340 = 61 would eat a third of a 340 band. Sides: 40 too (was 48) | `PlaceMapSlot` and `mapCardFrame` pass `EdgeInsets(40)` | `map-fade-y` / `map-fade-x` with `--map-fade-*: 40px` on the map-card slot |
| Map position | One fixed block (title box, map, answer box) centred in the stage, never less than `placeTitleHeadroom` 20 under its top (N1, N12 as amended; `MapCardStage.block`) | as written; out of the card `ScrollView` for all four (the place and location cards already are; the 049/052 cards leave it too: nothing scrolls once the map is fixed) | `grid grid-rows-[minmax(var(--spacing-map-title),1fr)_minmax(240px,var(--spacing-map-card))_minmax(var(--spacing-map-answer),1fr)] pb-4`, title `self-end`, answer `self-start` (see "Addition: web stage") |
| Title slot | Station name (`.cardFace`, recedes on reveal as today), then its line badges when the card has them. **Name → badges `Spacing.m` 16** (one header, not two blocks). **Title → map frame `Spacing.l` 24** | new `Theme.Station.mapTitleGap = Spacing.m`; `placeMapGap` 24 stays | `gap-4`, `pb-6` |
| Answer slot | Its text 24 under the map frame on every card (`placeAnswerGap`): the place / location result line, the hidden station's "?" → name (`mapAnswer`, unchanged), the location name-it answer row. Reserved on both faces as today | place result: `placeAnswerGap` 24 (was 12) | `pt-6` (place result was `mt-3`) |

Per card:

- **Place (051)**: title = name + badges (filled, as today); map; answer = result line. Changes: map 340 tall
  instead of filling (≈478 → 340, −29 %), centred; name → badges 28 → 16; map → result 12 → 24.
- **Station map, hidden (049/052)**: title slot empty; map; answer = "?" → name (unchanged). Changes: the 052 zoom
  map becomes the bleed 402 × 340 frame (was the 340 square; the 40-pt feather stays); centre moves ≈410 → 443.
- **Lines map (049, `ask` lines)**: title = name + "?" badges, filled on reveal in place (the name and roundels move
  **from under the map to above it**, as on the place card); map (static 340 square); answer slot empty. Changes:
  block order, name → badges 28 → 16, centre ≈375 → 443.
- **Location (056)**: place-it: title = name; map; answer = result row. Name-it: title empty; map with its marker;
  answer = name row. Changes: map 470 → 340, fades 80/48 → 40.
- The plain lines card (039, no map) keeps `linesGap` 28: it is a centred question, not a map card.

Expected geometry on 402 × 874 (from the measured stage ink 106.7–795.7): map frame ≈ y 273–613 on all four;
place card badges ≈ 213–249, name frame ≈ 160–197, bar ink → name ink ≈ 60 (was 23); result text from ≈ 637.
Web 390 × 844: the same arithmetic in its stage.

Why 340 and not 470 or "the height left": it is the height the two square cards already have, so three of four
cards barely move and the owner's "too much vertical space" is answered on the two tall ones; the place and location
maps pan and pinch (051, 056), so a smaller start frame costs a pinch, not an answer. Why centre the map and not
the stack: the map is the dominant shape; if it sits at the same y on every card, flipping between card kinds reads
as one screen (the owner's "so different from the other ones").

Accessibility: unchanged ids, VoiceOver order title → map → answer (the lines map's `study.lines` block now comes
before `study.map`). Large Dynamic Type (capped at `.accessibility2` as today): the title grows upward and the
answer downward; when a slot no longer fits, `H` shrinks to 240, then the stack starts at the top. Reduce Motion:
no new motion.

## Acceptance criteria

iOS on iPhone 17 Pro and web at 390 × 844 and 1280 × 800, mock deck, light and dark, both faces:

1. The map frame (`study.place`, `study.map`, `study.geo` element frames) is 340 ± 1 pt tall on the place, station
   map, lines map and location cards (web: 340 px at 390 × 844, ≈ 259 at 1280 × 800, ≈ 299 at 1280 × 900 and taller, N6), the
   same width (N7), and its top is the same ± 1 on all four, front and revealed.
1a. *(N1, N2)* The name row's frame top (`study.place.station`, `study.lines.station`, `study.geo.name`, `study.map.answer`) is the same ± 1 on all four cards; on iPhone
   17 Pro it is ≈ 195 pt and the map ≈ 308–648 (N1's arithmetic).
2. Every map card: name row bottom → badge row top = 16 ± 1; badge row bottom → map frame top = 24 ± 1. The badge
   row is reserved (one roundel row tall) on cards without badges (N2), so location place-it's name → map is 76.
3. Map frame bottom → result line frame top (`study.back` or the reserved slot) = 24 ± 1 on every card (N3).
3a. *(N3)* Hidden station (052) and location name-it fronts show "?" in the name row; revealed, the name replaces it
   in the same frame (± 0.5), and nothing appears in the badge row.
4. The lines map card shows its name and roundels above the map; nothing else in it changes (roundels fill on reveal).
5. No element of any map card moves on reveal (frames equal ± 0.5 between front and revealed shots), as today.
6. Every map's four edges fade to the paper over 40 pt **of screen** (web: CSS px at every window size, N4): the
   outermost row/column = paper, fully opaque at 40 in, the 049 static square and the 052 zoom included, on the
   front, revealed (after any reveal reframe) and after a pan or pinch. No roundel box, and no station-name box on
   the 049 static square, is within 24 pt of a frame edge (N5; names on the 052 zoom: spec 065).
7. iPhone SE (3rd gen) 375 × 667: all four cards show the title, the whole map (≥ 240 tall) and the answer slot
   without scrolling or overlap.
8a. *(N9)* `study.front` exists on every map card's front; on iOS the 038 back-swipe works from the screen edge
   (x = 0) on every map card.
8. Existing behaviour ACs of 049/051/052/056/057 still pass except where this spec replaces their size, position or
   fade numbers (051 "map fills", 054 470, 057 N4 shrink, 049 "answer under the map" for `ask` lines).

## Process: blind A/B before merge

The proposal exists only as this description until built, so the blind A/B runs on real renders: once
ios-engineer's branch is green, QA (or design-lead) exports the same four cards (fronts and revealed, light and dark)
from main and from the branch, full screens at the same scale; design-lead labels them A/B at random with neutral
file names and hands them to design-critic. If the branch doesn't clearly win, it doesn't ship as-is.

## Design notes for engineers

- iOS: one private `mapCardStage(title:map:answer:)` in `StudyCardView` used by all four cards replaces the three
  hand-tuned stacks (place `VStack(spacing: 12)` + `24`, the scroll-view square stack, `locationCard`'s spacer
  pair); keep the per-card `study.front` / `study.back` containers and their ids. Tokens only: `Spacing.m`,
  `Spacing.l`, `placeTitleHeadroom`, `mapCardHeight`, `mapCardMinHeight`, `mapFeather`.
- Remove `placeMapHeight`, `placeMapMinHeight`, `placeFadeFraction`, `placeFadeMin` once unused; update the gallery
  (`LA_CARTE_SCREEN=station-map`, `GeoMapGallery`) to the 340 band.
- Web: one `MapCardStage` snippet or component shared by `TransitCard.svelte` and `LocationCard.svelte`; drop
  `map-fit`, `map-fit-lines`, `--map-answer`, `--map-lines`, `h-place-map` once unused.
- QA: frames via the ids above; fades via `screen-sample.py` at the slot's edges.

## Addition: web stage (manager-approved 2026-12-25)

Found by web-engineer at 1280 × 800: from `md` the study column (`md:h-study`, capped at 720) leaves ≈ 424 px of grid
rows, and `1fr minmax(240px, 340px × 1.25) 1fr` let each card's own title and answer decide how far the map shrank
(≈ 250 / 294 / 333 px on the place, lines-map and hidden-station cards), which breaks AC1 and AC5's "same frame".
Measured on the branch (a053543, `web-render.sh`, Chromium numbers from web-engineer): at `lg` the title slot is
name 49 + 16 + roundels 44 + 24 = 133, the hidden station's answer slot 24 + 49 = 73; at scale 1 they are 123 and 63.

**Rule: the slots, not their content, size the map.** The title and answer slots get fixed minimum heights, the
worst case of any map card, and the map takes what is left up to 340:

- `--spacing-map-title` = one `text-card-1` line + 16 + one 44 px roundel row + 24 (≈ 123 px);
  `--spacing-map-answer` = 24 + one `text-card-1` line (≈ 63 px). Set them from the measured line boxes, in `app.css`
  next to `--spacing-map-card`.
- Rows `minmax(var(--spacing-map-title), 1fr) minmax(240px, var(--spacing-map-card)) minmax(var(--spacing-map-answer), 1fr)`.
  The minimums are lengths, not `auto`, so no card's text changes a track; the map track reaches 340 before the
  two `1fr` slots share the rest equally (centred map, as on iOS) and gives way first when the stage is short.
- **Map cards don't take `--card-scale`** (map height, title and answer type stay at their scale-1 sizes from `lg`):
  on desktop the limit is the column's height, not its width, and the 1.25 scale only buys a bigger name and a
  smaller map (with it the slots need 206 px and the map would sit under its 240 floor at 1280 × 800).
- **Every map card keeps the place card's stage padding** `md:pb-8` (design-system.md "Web desktop height"), not
  `md:pb-16 lg:pb-24`: one stage for all four, the 2× gap rule still met (32 + the row's 16 = 48 = 2 × 24).
- A title longer than its slot (a name that wraps) grows upward out of it; the map never moves.
- The 049 static square (lines map, fallback) takes the band's height as its side when the band is under 340.

Result, the same on all four cards and both faces: 390 × 844 map 340, centred; 1280 × 800 map 240 (424 − 186 = 238:
the 2 px come out of the `pb-4` lift); 1280 × 900 and any taller window (column capped at 720) map ≈ 278, slots at
their minimums. AC1 for web from `md` reads: the map frame is the same height ± 1 on all four cards (≈ 240 at
1280 × 800, ≈ 278 at 1280 × 900) with the same centre ± 1.

Docs that still name removed tokens or replaced numbers (`map-fit`, `map-fit-lines`, `--map-answer`, `--map-lines`,
`--map-max`, `h-place-map`, `placeMapHeight` 470, `placeMapMinHeight`, `placeFadeFraction`, `placeFadeMin`):
`docs/design/web-app.md` (§6 table, §15) and `docs/design-system.md` (StationMap, Place map) are updated in this
commit; specs 049 (web map box), 051 (map fills), 052 (`map-fit` frame, rows 5 and "Frame"), 054 (`placeMapHeight`
470) and 057 (`placeFadeFraction` / `placeFadeMin`) keep their text as history and get a one-line "superseded by
061" note when 061 merges (architect).

## Revision 1, after the blind A/B (design-lead, 2026-12-25)

The branch won 12 of 12 blind pairs (mean 6.7 against 4.25), and design-critic still blocked five defects; web QA on
`qa/061` (8ad025b) added five findings. **N1–N9 are binding and replace whatever above contradicts them** (the
"Map position" row, the title / answer slot rows, "Expected geometry", the web stage's `1fr` rows and its
"Result" paragraph).

**N1. One fixed block, centred: the stage is anchored by its content, not by the map (critic 1, 5).** The title box,
24, the map, 24 and the answer box have fixed heights (N2, N3) and stack as one block; the block is centred in the
stage (N12 as amended: at least `placeTitleHeadroom` 20 under the stage's top). Every card has the same block, so the name, the badges, the map and the
result line sit at the same y on every map card, and spare height splits above and below instead of all landing
under the map. iOS: `VStack(spacing: 0) { titleBox; map.frame(height: H).padding(.vertical, Spacing.l); answerBox }`
centred in the stage (`MapCardStage.block`, see N12); the flexible `maxHeight: .infinity` slots go.
`H` = min(`mapCardHeight`, stage − title box − answer box − 48), never under `mapCardMinHeight` (then the block
starts at the stage's top, Spacing.m in, as before). iPhone 17 Pro (stage ink 106.7–795.7, block 89 + 24 + 340 + 24
+ 20 = 497): name frame ≈ 195, badges ≈ 248–284, map ≈ 308–648, result ≈ 672–692, then ≈ 104 to the action row
(was ≈ 183 of dead space under the map). *Why:* pinning only the map let a one-line title float 65 pt lower than a
name + badges title; centring the whole block pins everything and balances the empty space.

**N2. The title box is the worst case, always reserved: a name row and a badge row.** Name row = one `.cardFace`
line (iOS: a hidden "Ag" template sizes it, so it follows Dynamic Type; web: `--spacing-map-name` = `2rem * 1.15`),
the text bottom-aligned in it so a wrapped name grows upward and moves nothing else. Then 16 (`mapTitleGap`), then
the badge row = one roundel row (iOS 36, web 44), empty on cards without badges. *Why:* the same name y on every
card (critic 1); the cost is a 76 gap from a badge-less name to its map (location place-it), accepted for the fixed
frame.

**N3. Cards with no title put the question in the name row (critic 2).** The hidden-station card (049/052) and the
location name-it card show "?" in the name row, `.cardFace`, `ink`; revealed, the name replaces it in the same frame
(iOS `.contentTransition(.opacity)`, plain swap under Reduce Motion; web cross-fade, `motion-reduce` swap), in `ink`
(it is the answer, so it does not recede like a prompt name). The badge row stays empty: the station's lines are its
sibling `lines` card's question. Ids move with the text (`study.map.answer`, location `study.back`). So the answer
box holds only a result line: 24 + one `placeResultFont` / `text-subheadline` line (iOS ≈ 20, web
`--spacing-map-answer` = `24px + 0.882rem * 1.4`), reserved on every card (empty on the station and lines cards).
*Why:* the name of the station is always in the same place on every map card, and the 150–180 pt gap above the
map is gone. Lines map unchanged (name + "?" roundels in the title).

**N4. Fades are 40 of screen, every layer, every framing (critic 4, QA fades).** Web: `PlaceMap.svelte` and
`StationMap.svelte` draw the feather in viewBox units, so it shrinks to ≈ 28–32 px from `md`; convert it to
`40 · viewBoxSide / renderedSide` (or mask the SVG with the CSS `map-fade-*` like the place card). iOS and web: the
mask is the slot's last layer, over the camera transform and every overlay (roundels, names, rings, marks), so the
revealed place card's reframe (pair 12: the river and line 1 hard-clipped at the right edge) fades like the front.
40 stays (no amendment): AC6 as revised.

**N5. Edge content sits inside the fade, measured on the frame actually drawn (critic 4, QA badges).** 057 N11's
`edgeRoundels` scene uses the map's real frame, W × H (402 × 340, 390 × 340, 640 × H), not a 340 / 300 square, with
`inner` = the frame inset by 40 on all four sides in screen units. Station names on the 052 zoom keep their whole
box ≥ 24 from every frame edge (else dropped, like a collision); the reveal fit keeps the target, the pick and their
roundels inside `inner`. 057 AC14 must hold on the new frames, including Grands Boulevards' line 7 roundel on the
390 × 340 zoom card, which the branch lost; N12's fixture lists are re-derived for the bleed frames (QA updates
fixtures, architect notes it in 057). *Why:* badges 10–20 px from the edge read as clipped, and they are the cue.
*Zoomable maps: superseded by 065 (no frame test; layout per zoom bucket).* The 24 rule now applies only to the 049
static square and to roundels; station names on the 052 zoom have no frame test (a name over the edge is cut by the
frame and muted by the fade).

**N6. Web desktop: the numbers (critic 3).** The critic's "≈ 130" is the review sheet's scale: the panels show a
1280-px window 610 px wide (× 0.477), and 277.8 × 0.477 = 132. The element rects are right (map 240 at 1280 × 800,
277.8 at 1280 × 900, same on all four cards; web-engineer and QA agree). The finding holds in kind (a small band
over a lot of window), and N1–N3 answer it inside the column: rows become `var(--spacing-map-title)
minmax(240px, var(--spacing-map-card)) var(--spacing-map-answer)` with `content-center pb-4` (block centred, the
8 px lift kept), `--spacing-map-title` = name row + 16 + 44 + 24 ≈ 120.8, `--spacing-map-answer` ≈ 43.8 (the "?"
left the answer box). Stage rows = column − 92 (bar) − 116 (rating row) − 32 (`md:pb-8`) − 16 (`pb-4`):
1280 × 800 (column 680) → 424 − 164.6 = map **≈ 259** (was 240); 1280 × 900 and taller (column 720) → 464 − 164.6
= map **≈ 299** (was 278); 390 × 844: 340. The column's 720 cap stays: web-app.md §15.4's blind A/B rejected a
taller column (the rating row read as docked), and the window margin around it is that decision, not this card's.

**N7. "Same frame" includes the width (QA).** From `md` the location map sits in the study column like the other
three (`md:max-w-measure`, 640), replacing 056's full-window width at desktop (iPhone and 390 web: screen width, as
all four already are). *Why:* a 1048 × 340 letterbox next to a 640 × 340 band is two layouts again.

**N8. Start zoom: 057 N15's formula stands (QA).** `z0 = max(1, max(W, H) / (3.2 · s))` on the new frames gives
1× on iPhone (402 × 340: s = 130, 402 / 416) and at 390 (390 / 416), so 100 % there is correct, not a regression;
1280 × 900 (640 × 299, clear 219, s ≈ 109.5): **1.83**; 1280 × 800 (640 × 259, s ≈ 89.5): **2.23**. QA updates 057 AC17's
expectations to these.

**N9. Engineering bugs, no design change (QA iOS).** `study.front` must exist on every map card's front (AC8a).
038's back-swipe strip starts at the screen edge (x = 0) on full-width maps; the map's pan and pinch don't take it.

Next: engineers implement N1–N9 on their branches; design-lead reruns the blind A/B (same twelve pairs, new key)
before merge.

## Revision 2, after blind A/B round 2 (architect, 2026-12-27)

The branch won 9 of 12 pairs (mean 7.4 against 6.0). The critic found two defects. **N10–N11 are binding and replace
what N2 and the web stage's "Map cards don't take `--card-scale`" say against them.** Numbers come from QA's round-4
frames (`qa/reports/061-one-map-card-layout.md`, "Measured"): iOS map 306.3–646.3, name row 40.7, roundel row 44;
web name row 39.1 at scale 1, map tops 263 / 275.1 / 305.1.

**N10. The title hugs the map; the map top stays put.** On the hidden-station, name-it and location place-it cards
the "?" or the name floated 84 pt above the map over the empty, reserved badge row (badges → map is 24 elsewhere).
The owner's words: "Padding is wrong between title map and line number". Rule:
- The title box keeps its reserved height (name row + 16 + roundel row + 24), so the block, the map and the result
  line stay exactly where N1 puts them (same map top on every map card, both faces).
- Inside it the content is **bottom-aligned to the map**. Card with badges: name row, 16, badges, 24, map. Card
  without badges: name row, 24, map. No empty badge row is drawn. The spare height sits above the name row, under the
  top bar.
- This **reverses N2's "same name y on every card" and its "badge row reserved even when empty"**. The name y now
  differs between cards with and without badges (by 60 on iOS). The map y stays the same on every card, and the map is
  the dominant shape.
- Badges belong to the card, not the face. Place and lines map show badges on both faces (lines: "?" roundels, filled
  on reveal). Hidden station and location (both directions) show none on either face (N3). So no card gains badges on
  reveal. If one ever does, it reserves its badge row on the front too. Nothing moves on reveal (N3, AC5).
- iOS: `titleBox` = `VStack(spacing: Spacing.m) { nameRow; if hasBadges { badges } }`, then
  `.padding(.bottom, Spacing.l)`, `.frame(height: reserved, alignment: .bottom)`. Web: the title cell is
  `flex flex-col justify-end gap-4 pb-6`, and the badge row renders only when the card has badges. The track stays
  `var(--spacing-map-title)`.

| (frame tops/bottoms) | map | with badges: name row / badges | without badges: name row |
|---|---|---|---|
| iOS iPhone 17 Pro (pt) | 306.3–646.3 | 181.7–222.4 / 238.3–282.3 (unchanged) | **241.6–282.3** (was 181.7) |
| Web 390 × 844 (px) | 263–603 | 140–179.1 / 195–239 | **199.9–239** |
| Web 1280 × 800 (after N11) | **284.9**–531 (246.1) | 152–200.9 / 216.9–260.9 | **212.0–260.9** |
| Web 1280 × 900 (after N11) | **314.9**–601 (286.1) | 182–230.9 / 246.9–290.9 | **242.0–290.9** |

**N11. Web map-card title back at the card scale.** On the web the map-card name ink is 161 × 24.5 px against 200 × 31
for main's place title. That is a ratio of 1.25 = `--card-scale` from `lg`: the `map-card-type` utility pins
`--text-card-*` to scale 1, and `--spacing-map-name` = `2rem × 1.15` does too. iOS has no card scale: the map-card name
already uses `.cardFace` like every other card. Parity rule: **drop `map-card-type`; `--spacing-map-name:
calc(var(--text-card-1) * var(--text-card-1--line-height))`** (the scaled token). The map height, the roundels (44) and
the result line stay unscaled. From `lg` the name row grows 39.1 → 48.9 px. On short desktop stages the map gives that
back: 255.9 → **246.1** at 1280 × 800 and 295.9 → **286.1** at 1280 × 900 and taller. That stays over the 240 floor.
390 × 844 is unchanged. N8's start zoom follows from the formula on the new frames, so QA re-pins it.

### Acceptance criteria, revision 2 (replace 1a and 2; the rest stand)

9. *(N10)* On every map card, front and revealed, the map frame top is the same ± 1: iOS 306.3. Web: 263 at 390 × 844,
   284.9 at 1280 × 800, 314.9 at 1280 × 900. UI-validated.
10. *(N10)* Place and lines-map cards: name row bottom → badge row top = 16 ± 1 and badge row bottom → map top = 24 ± 1.
    iOS name row 181.7–222.4. UI-validated.
11. *(N10)* Hidden station (049/052) and location place-it / name-it cards: no badge row in the layout, and name row
    bottom ("?" or name) → map top = 24 ± 1. iOS name row top 241.6 ± 1, web 199.9 / 212.0 / 242.0. UI-validated.
12. *(N10)* Reveal moves nothing: every frame (name row, badges, map, result) equal ± 0.5 between front and revealed
    on all map cards. A card has badges on both faces or on neither. UI-validated + unit (the card's `hasBadges` does
    not depend on `revealed`).
13. *(N11)* Web at 1280 × 800: the map-card name's computed `font-size` equals main's place title (`--text-card-1` at
    `--card-scale` 1.25 = 42.5 px), and its ink box equals main's place title for the same name ± 1 px (critic: 200 × 31). At 390 × 844 it is 34 px as before.
    Map height 246.1 ± 1 (1280 × 800) and 286.1 ± 1 (1280 × 900), the same on all cards. UI-validated (Playwright).

Docs: `docs/design-system.md` (map-card stage, web desktop height) and `docs/design/web-app.md` (§6 row, §15) are
updated in this commit. Next: ios-engineer and web-engineer implement N10 (web also N11) on their branches. QA re-pins
the frames, and design-lead reruns the blind A/B.

## Revision 3, the map fills the stage and the place card starts on the network (design-lead, 2026-12-29)

Feedback on 1.0.14, the Paris metro place card: bfbbb891 "I think we can improve the design of this page. I think the
map is too small." and a22716aa "The map should be a bit more zoomed in." Backlog 174(1): ≈ 160 pt empty between the
map and "Show answer". **N12–N14 are binding and replace `mapCardHeight` = 340 (the "Map frame" row, N1's `H`) and
N8's place start zoom.** N1's block, N10's title, the fades (40), the answer box and "nothing moves on reveal" stand.

Measured (iOS `StudyRenders` `place-q`, light, `screen-sample.py --scale 3 bands`, ink in pt): today the map frame is
306–646 but the whole network draws in ≈ 190 × 250 of it, because the fitted view frames the basemap's ±1.6 square,
not the stations; the line-14 tail to Orly sets the height, so the core of Paris is ≈ 110 pt across. Under the map:
157 pt of paper to "Show answer" (the reserved result line, then nothing).

**N12. The map takes the stage.** `H` = stage − title box − answer box − both gaps, clamped to `mapCardMinHeight`
240 … `mapCardHeight` **520** (now a cap, so a Pro Max does not get a poster). **Amended 2027-01-01 (design-lead,
after 1f746c61; the first figures, H ≈ 468 from a prototype with an 89 pt title box, are superseded):** the built title
box is 100.67 (name row 40.67 + 16 + roundel row 44) and the owner approved the renders with the name ≈ 43 under the
bar, so the title stays there and the band gives the difference. iOS (`MapCardStage.block`): room = stage − title box −
answer box − both gaps; H = clamp(room − `placeTitleHeadroom`, 240, 520) with `placeTitleHeadroom` = 20
(`Spacing.l − Spacing.xs`); the block's top = max((room − H) / 2, min(`placeTitleHeadroom`, room − H)), so it is
centred, never closer than 20 to the stage's top, and on a stage where only the 240 floor fits the headroom gives way
before the block overflows. Below room 240 it starts `Spacing.m` down, as before (AC7). (The old 8 pt
`placeOpticalLift` is gone.) iPhone 17 Pro (stage 122–766): **title box 142–242.67, map frame 266.67–722
(H = 455.3), answer box 746–766; bar ink → name ink 43 ± 2**; revealed: map ink → result 31, result → rating row 34.
Web 390 × 844: the same visible rule, **bar ink → name ink 43 ± 2 px**: the stage keeps 6 px of headroom over the
block (`pt-1.5`), taken from the map, so the map row (`minmax(240px, var(--spacing-map-card))`) resolves to ≈ 462;
`--spacing-map-card` stays 520 px, the cap. Map ink → "Show answer" 93 ± 2. iOS and web match on the visible gap, not
on H: each band is its own stage's remainder. Start zoom (N13) is width-bound on both, 1.937 ± 2 %, so the shorter
band does not change it. Short stages are unchanged
(the 240 floor and the top-anchored fallback, AC7). *Why:* the map is the card's answer surface, and the spare height
was the owner's "too small". The cap is 520, not unbounded: past ≈ 1.3 × width a portrait map reads as a poster and
the name drifts away from it.

**N13. The place card starts framed on the network, not the basemap.** Start view (amends 057 N15 for place cards;
amended 2027-01-01): centre = the middle of the stations' central box, zoom = **max(box fit, 057 N15's width fill)**,
never under 1×. *Box fit* = the largest zoom that fits that box in the clear area less `mapFeather / 2` each side;
*width fill* = 057 N15's `max(W, H) / (3.2 · s)`, so the base still reaches both side fades (057 AC17 holds for
place cards). On phones the width fill is never the larger, so nothing changes there (iOS and web 390: 193–194 %,
box fit); web 1280 × 800 starts at the width fill (≈ 229 %; the box fit alone, 183 %, left bare paper inside the side
fades); web 1280 × 900 stays at the box fit (195 %). The **central box** is the 5th–95th percentile of station x and of station
y, so outlying tails (Paris: line 14 to Orly, 1 to La Défense, 11 east) run on into the fade instead of shrinking the
core. Paris on iPhone 17 Pro: z0 ≈ 1.94 on the 455.3 frame (width-bound), ≈ 312 pt per unit against 130 today (≈ 2.4 × linear), 289
of 321 stations inside the clear area, the rest in the fade or just past it, every line visibly leaving the frame
toward them. Same start for every card of a network (no hint from the framing: it does not depend on the target).
1× stays the pinch-out floor, so the whole network is one pinch away; the reveal framing (051 decision 7) is
unchanged. *Why:* "more zoomed in" without hiding the search area: the dense core, where most targets are, reads
without pinching, and a tail target is found by following its line (the badges name it).

**N14. The other map cards share the frame (one stage, 061's point).**
- 052 zoom ("?" station) and location cards (paris / france / world): take N12's `H` as is. Their start framings
  already use the frame's shorter side (052 `window`) or fit their area, so they gain context, not a different zoom.
- 049 static square (lines map, and the fallback before the network map loads): its side becomes **min(frame width,
  `H`)** (iPhone 17 Pro: 402, was 340), geometry scaled, labels at their own Dynamic Type size, bottom-aligned in the
  band so N10's "title hugs the map" holds (the prototype kept 340 centred and the "?" floated ≈ 48 pt above it:
  don't ship that). If scaling `StationMap` is more than a parameter, keep 340 and pin it to the band's top instead.
- Web: the same rules (parity, AC1). 390 × 844: `--spacing-map-card` becomes the stage's remainder, capped at 520 px;
  desktop is height-bound already (map 246 / 286 at 1280 × 800 / 900, N11), so there only N13 (and its width-fill floor at 1280 × 800) changes
  what you see. `placeMap.ts`'s start uses the same central box.

Tokens: `Theme.Station.mapCardHeight` 340 → **520** (now a cap, no longer `maxWidth`); web `--spacing-map-card: 520px`. Accessibility and Reduce Motion: no new
motion; Dynamic Type grows the title box and `H` gives the room back, as before.

Prototype (iOS, place / 052 / location only, not 049, not web): `MapCardStage.block` with
`min(max(room, mapCardMinHeight), mapCardHeight)` and a
`Viewport.placeStart(size:insets:stations:)` with the central box, ≈ 18 lines; renders were made from it for the A/B.

### Acceptance criteria, revision 3 (replace AC1's 340 and AC9's 306.3; the rest stand)

14. *(N12, amended 2027-01-01)* iPhone 17 Pro: the map frame is 455.3 ± 2 pt tall (266.7–722), bar ink → name ink 43 ± 2, on every map card (049 included, at its band), its top
    the same ± 1 on all of them, front and revealed; iPhone SE keeps AC7. Web 390 × 844: bar ink → name ink 43 ± 2 px, map ≈ 462 ± 2 px, map ink →
    "Show answer" 93 ± 2.
15. *(N12)* Map frame bottom → result line top = 24 ± 1 (AC3), and the result line → action row ink ≥ 24.
16. *(N13, amended 2027-01-01)* Place card start on Paris: zoom = max(central-box fit, 057 N15's width fill) ± 2 %
    (unit test on `placeStart` with the Paris fixture, both branches: iPhone 17 Pro and 390 × 844 → the box fit,
    193–194 %; 1280 × 800 → the width fill, ≈ 229 %, with 057 AC17's "base reaches both side fades"; 1280 × 900 →
    the box fit, 195 %), identical for two different target stations; pinch-out reaches 1× and shows every station.
17. *(N14)* Lines-map card: name row bottom → map top 24 ± 1 (N10 holds with the bigger square).

Blind A/B (design-critic, 7 pairs: place front and revealed light/dark, 052 "?", location Lyon dark and Eiffel
Tower light, with the prototype at 16 pt margins, H ≈ 436): **the proposal won 7 of 7, mean 7.3 against 5.3** (place
fronts 7–4 twice, reveals 8–6 twice, "?" 8–6, location 6–5 and 7–6). The critic's must-fix on balance (52 above the
title against 104 under the map) is N12 as written (the 16 pt margins dropped, the map +32), re-rendered and measured, not re-judged blind. Its
"fit every terminus" is declined: that fit was tried first and gives z0 ≈ 1.0 on Paris (line 14 to Orly sets the
height), which is the owner's complaint. Tails run into the fade instead, and the owner should confirm that trade.
Findings in both versions, not this revision: station labels on strokes ("Hôtel de Ville" on line 11, "Louvre–Rivoli"
against 7, backlog 174(2)), and on location cards a start view with no country outline (Lyon), river polylines that stop
mid-map, low-contrast dark rivers, and metro lines on the Paris location map heavier than the place card's (new backlog
items).

Next: ios-engineer and web-engineer implement N12–N14 on a branch, QA re-pins
frames (057 AC17's start zoom, 061 AC9 → AC14), design-lead reruns the blind A/B on the built branch before merge.
