# 061 — One layout for every map card

Status: ready (design-lead), blind A/B gate before merge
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
| Map frame | The screen's full width (057 bleed), height `mapCardHeight` = **340** (= `Station.maxWidth`, the square cards' side today). Short stage: shrinks to the height that keeps the title and answer slots whole, never under `mapCardMinHeight` 240; under that the stage keeps 240 and the slots stack from the stage's top (Spacing.m in). Same frame on the place card, the 052 zoom card (was a 340 square: `PlaceMap` takes any frame) and the location cards. The 049 static map (`StationMap`, lines ask and fallback) keeps its fixed 340 square, centred in the band: same height, same centre | `Theme.Station.mapCardHeight = maxWidth`, `mapCardMinHeight = 240`; replaces `placeMapHeight` 470 / `placeMapMinHeight` | `--spacing-map-card: 340px` (× `--card-scale`, so 380-ish from `lg` as `--map-max` today), `min-h-60`; replaces `h-place-map` and the `flex-1` place slot |
| Map fades | One feather on all four sides of every map: `mapFeather` **40** (057 N7's square value). The bleed frame no longer uses 80 / N4's shrink at the top and bottom: 0.18 × 340 = 61 would eat a third of a 340 band. Sides: 40 too (was 48) | `PlaceMapSlot` and `mapCardFrame` pass `EdgeInsets(40)` | `map-fade-y` / `map-fade-x` with `--map-fade-*: 40px` on the map-card slot |
| Map position | Centre = the stage's centre lifted by `placeOpticalLift` 8 (054's optical centre). Made by giving the title and answer slots equal flexible height: `VStack(spacing: 0) { title.frame(maxHeight: .infinity, alignment: .bottom); map.frame(height: H); answer.frame(maxHeight: .infinity, alignment: .top) }.padding(.bottom, 2 * placeOpticalLift)` | as written; out of the card `ScrollView` for all four (the place and location cards already are; the 049/052 cards leave it too: nothing scrolls once the map is fixed) | `grid grid-rows-[1fr_auto_1fr] pb-4`, title `self-end`, answer `self-start` |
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
   map, lines map and location cards (web: 340 px × card scale), and its vertical centre is the same ± 1 on all four,
   front and revealed.
2. Place and lines map cards: station name frame bottom → first roundel frame top = 16 ± 1; last roundel row
   bottom → map frame top = 24 ± 1. Location place-it: name frame bottom → map top = 24 ± 1.
3. Map frame bottom → answer text frame top (`study.back` or the reserved slot) = 24 ± 1 on every card that has one.
4. The lines map card shows its name and roundels above the map; nothing else in it changes (roundels fill on reveal).
5. No element of any map card moves on reveal (frames equal ± 0.5 between front and revealed shots), as today.
6. Every map's four edges fade to the paper over 40 pt (pixel on the outermost row/column = paper; at 40 pt in, the
   drawing is fully opaque), the 049 static square included.
7. iPhone SE (3rd gen) 375 × 667: all four cards show the title, the whole map (≥ 240 tall) and the answer slot
   without scrolling or overlap.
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
  `Spacing.l`, `placeOpticalLift`, `mapCardHeight`, `mapCardMinHeight`, `mapFeather`.
- Remove `placeMapHeight`, `placeMapMinHeight`, `placeFadeFraction`, `placeFadeMin` once unused; update the gallery
  (`LA_CARTE_SCREEN=station-map`, `GeoMapGallery`) to the 340 band.
- Web: one `MapCardStage` snippet or component shared by `TransitCard.svelte` and `LocationCard.svelte`; drop
  `map-fit`, `map-fit-lines`, `--map-answer`, `--map-lines`, `h-place-map` once unused.
- QA: frames via the ids above; fades via `screen-sample.py` at the slot's edges.
