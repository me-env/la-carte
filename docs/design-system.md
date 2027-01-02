# Design system

Reference: **Vyst** (App Store id 6760647645). Screenshots in `docs/design/reference/`
(re-download with `scripts/fetch-design-refs.sh`). We borrow its *feel*, not its screens.

## Principles
1. **One thing on screen.** The card's text, centered, large. Everything else is quiet.
2. **Paper, not UI.** Flat warm background, no cards-within-cards, no gradients, no borders unless needed.
3. **Chrome is small and round.** Actions are 44pt circular icon buttons tucked into the corners.
4. **Calm motion.** Short ease-in-out fades/slides (0.25–0.35s). Nothing bounces.
5. **Quiet text hierarchy.** One strong weight per screen; metadata is small and grey.

## Tokens (`DesignSystem/Theme.swift`)

| Token | Light | Dark | Forest | Use |
|---|---|---|---|---|
| `Theme.background` | `#F9FAF5` | `#1A1A1A` | `#0E1913` | every screen |
| `Theme.surface` | `#FFFFFF` | `#252525` | `#16241B` | circle buttons, list rows |
| `Theme.ink` | `#1C1C1C` | `#F2F2F0` | `#EEF2EC` | primary text, icons |
| `Theme.secondaryInk` | `#9D9D9B` | `#8A8A88` | `#83938A` | metadata, hints |
| `Theme.recededInk` | `#8A8A88` | `#8A8A88` | `#83938A` | text that steps back but must stay readable: every question once its answer shows (spec 017 #16, #17, #18). On `background`: 3.3 / 5.0 / 5.6:1, the large-text floor (3:1) in light; card questions are ≥ 19 pt medium at every text size. A person's receded body-size description is the one 4.5:1 exception (already read, user 2026-11-29) |
| `Theme.switchTrack` | `#1C1C1C` | `#8E8E93` | `#8E8E93` | a `Toggle`'s on track (white knob stays visible in dark, spec 041) |
| `Theme.hairline` | black 8% | white 8% | white 8% | dark/forest button border |
| `Theme.accent` | `#B8325A` | `#ED6E8C` | `#ED6E8C` | pink: the logo's line, then very small amounts only (rule below) |

Themes (spec 004): System, Light, Dark, Forest. Forest forces the dark color scheme. Tokens are
`ThemeColor` `ShapeStyle`s that resolve from the environment (`\.appTheme` + `colorScheme`); the root
applies the user's choice with `.appTheme(_:)`, which sets the window's `overrideUserInterfaceStyle`
(not `preferredColorScheme`, which leaves open sheets stuck when switching back to System). It's stored under the `theme` key with `@Shared(.appStorage)`
and picked in Settings → Appearance. QA can force a theme with the `-theme forest` launch argument.

Always use tokens, never literal colors.

**Accent: pink, in very small amounts**. `Theme.accent` = `#B8325A` light /
`#ED6E8C` dark and forest (text on `background`: 5.50 / 5.98 / 6.18:1, AA).
It may appear **only** in these places:
1. The logo's line outside the card (`LaCarteLogo`, launch/loading marks, app icon, brand files): the one larger
   pink use, by the user's choice of logo.
2. The text cursor and selection in text fields (`.tint(Theme.accent)` on the field itself, not the screen): editor, Settings, deck search (spec 009), Study inline edit (spec 010). While a field is focused on Study, the counter (rule 4) is hidden, so only one pink element shows.
3. The widget's today mark only: the ring while today is pending; once studied it is a plain run mark, no accent (spec 024).
4. The number in Study's counter (`study.remaining`), whatever the unit ("8 to review", "1 at risk", "15 new"):
   the number only, never the unit, the milestones popover, its bars and checkmarks, or the "… done" notices (specs 009, 021).
5. A fifth of the `RatingDial`'s dots while a drag is held toward Forgot (spec 019 §3, user request 2026-11-22):
   the one colour cue that tells Forgot from Hard. It grows in with the scatter and is gone on release; the only
   moment two pink elements share the screen (with rule 4), and it is transient.
6. The memory chart's lead line (spec 035): the logo's line, moved into the chart when the caught-up mark is tapped
   (rule 1's line, so the logo is gone when it shows). Its prediction part is the same pink at 55 %. Every other
   chart line is ink.

Never: backgrounds, fills bigger than the logo's line, card text, body text, buttons/icons/toolbars, the rating row,
error or empty states. Swipe-delete stays the **system red** (hue 3°, vs the pink's 346°), so the pink never means
"destructive". At most one accent element visible at a time on a screen.

**Content colours: transit lines (spec 039).** A line's official colour and text colour come from the data
(`TransitLine.color` / `textColor`) and are content, not UI: the one exception to "tokens only", and only inside
`LineRoundel`, `TransitStrip` and `TransitLinesRow` (`Color(hex:)` lives there; web: inline-SVG `fill` / `stroke`
attributes in `TransitCard.svelte`).
- Drawn only as that line's stroke, its stop rings and its roundel fill (roundel label in `textColor`). Never text
  outside a roundel, backgrounds, buttons, selection, or any role of the accent.
- Unaltered in every theme: no dimming, tinting, opacity or dark-mode variant. Stop dots are filled `background`,
  every label is a token (`ink` / `recededInk`).
- Contrast floor 1.5:1 against `background` (light, dark, forest); the roundel's number carries the line's identity,
  so colour is never the only cue. Every bundled colour clears it (lowest: Paris 1 `#FFBE00` 1.59:1 on light, Paris 14
  `#62259D` 1.88:1 on dark). Below the floor the fix is a 1 pt `recededInk` edge, never a recolour (none needed in v1).
- Our own drawing in the system font: never an operator's map artwork or typeface (e.g. RATP's Parisine).
- Sizes: spec 039 "Design notes" (`TransitStrip`, `LineRoundel`, lines card).
- Station map (spec 049): strokes, dot rings and roundels in data colours, unaltered; base layers (`mapSea` water with a
  `mapCoast` shore, `mapPark`, `mapRoadColor`; spec 057), the line casing (`background`), labels and the target in tokens; same 1.5:1 floor,
  held over water and parks by the casing. Landmarks (spec 066): `mapLandmark` ochre (light `#8A6A2E`, dark and forest
  `#CFAE6E`; 4.7:1 / 8.1:1 on `background`), on their marker and their name.
- Map layer order (spec 066), every map that draws landmarks: base (water, parks, roads) → lines → landmark markers →
  station dots → marks (ring, selected, pick, answer) → names (landmark names, offered and revealed names).

| Type | Font | Use |
|---|---|---|
| `.cardFace` | `.largeTitle` medium (34 at default size) | the card question, ≤ 24 chars (spec 017) |
| `.cardFaceMedium` | `.title` medium (28) | the card question, 25–60 chars |
| `.cardFaceSmall` | `.title2` medium (22) | the card question, > 60 chars or a line break (minimum; leading-aligned); also a short answer (≤ 24 chars) under such a question (spec 017 #16) |
| `.cardAnswer` | `.title2` (22) | a short answer (≤ 24 chars) under a question that isn't long; a longer answer is `.body` |
| `.screenTitle` | `.title` bold (28) | list screen titles ("Cards") |
| `.body` | `.body` (17) | list row text, card back |
| `.meta` | `.footnote` (13) | dates, counts, status lines |

All styles are text styles, so they scale with Dynamic Type; the sizes are the defaults.

Card type options (spec 041, Settings › Appearance, device-local, off by default): **Card font** `System` (the table
above) or `American Typewriter` (regular face for every card weight, `.body` answers at 19/17, +0.3 × size line
spacing; web stack `"American Typewriter", "Courier New", Courier, monospace`, line height 1.45), and **Heavier first
letter** (each word's first character one weight step heavier, same colour: SF medium → semibold, regular → medium;
American Typewriter → Semibold). Card text in Study only (basic sides, person text); chrome, transit cards and the
widget stay SF.
Layouts must reflow at accessibility sizes (`dynamicTypeSize.isAccessibilitySize`) rather than clip.
Study caps the card text, the `study.remaining` counter and the rating row at `.accessibility2` so they fit one
screen; longer card text scrolls (its scroll indicators flash on reveal).

Spacing `Theme.Spacing.xs/s/m/l/xl` = 4/8/16/24/40 (`xs` only for a caption tight under its sample). Radius `Theme.Radius.row` 12, `Theme.Radius.photo` 20 (card-face photo, continuous). Photo sizes `Theme.Photo.thumbnail/preview/card/cardCompact` = 44/88/240/160 pt (card is a width, 4:5 portrait; compact at accessibility sizes; spec 014). Screen side margin 16–24.

### Line breaking
Short centred text is balanced (even lines, so no full line sits over a stub). Paragraphs avoid one short word alone
on the last line. Long words hyphenate rather than clip. Text is never justified: our columns are narrow, and
justified text gets uneven gaps that line up into "rivers". The card column (≈ 34 em) is already a good reading
width, about 45–75 characters per line.

| Text | iOS (SwiftUI) | Web (`/app`, site) | Why |
|---|---|---|---|
| Card text, centred (≤ 2 lines) | `.balancedLines()` (`DesignSystem/LineBreaking.swift`); off for one-word text | `text-balance card-wrap` | Even lines read as one idea; breaks land after commas |
| Card text, leading (3+ lines), under a centred question (basic answer) | `EvenText(alignment: .leading)` (pretty): left-aligned, even rag, no stub, the block centred on its widest line | `centredBlockClass` (`lib/cardText.ts`): `self-center text-left text-balance card-wrap`, the box fitted to its widest line (`fitToWidestLine`), block centred | Under a centred question a block on the left edge looked misaligned (spec 042) |
| Card text, leading (3+ lines), under a leading question, or the leading question itself | default `Text` (avoids a lone last word, see below) | `text-pretty card-wrap` (`leadingClass`) | Good rag; no lone last word; on the column's left edge (#16) |
| Person card description, prompt, or revealed on a card without a photo | Full column. 3+ lines: `EvenText(alignment: .leading)` (pretty) (`DesignSystem/EvenLines.swift`): left-aligned, even rag, last line ≥ about half the measure, the block centred on its widest line (on the centred hint and buttons). 1–2 lines: centred and balanced | `PersonCard.svelte`: 3+ lines `max-w-card text-left text-balance` (Chromium's pretty leaves a stub once "(Jul 2026–Feb 2027);" stays whole), the box fitted to its widest line (`fitToWidestLine`) so the column centres the block; 1–2 lines `max-w-card text-center text-balance`; short runs joined by `descriptionRuns` (`lib/cardText.ts`, nowrap, ≤ 3 words / 24 chars) | Its neighbours are all centred: a block on the left edge looked misaligned, a stub looked unfinished (user, Dec 2026) |
| Person card description, caption (under a photo only) | `EvenText(alignment: .center)` (balanced) in the caption width (photo + `l` each side) | `text-balance`, `w-full max-w-caption` (`--container-caption`), same `descriptionRuns`; long chains (year ranges, phone numbers) are left to normal wrapping | Centred and even: no stub, no dash at a line start, no number cut from its word; a notch (a line wider than the one above) only where unbreakable words force it, as small as possible. The photo's width cost up to 9 typewriter lines |
| Person card description with a shape (spec 063: a spaced " — " or 2+ sentences, > 24 characters, no line breaks) | `PersonDescriptionText` (`DesignSystem/PersonDescription.swift`): headline (text before " — ", or the first sentence) over one line per sentence / "; " item, all centred and balanced, `Spacing.m` apart; detail lines at the caption measure. Question: headline `cardFaceSmall`, details `body`. Answer/caption: headline `body`, details `subheadline`, all `ink`. Only separators dropped; for display each line gets a capital first letter (unless its first word has one inside, "iOS") and a closing full stop; hint `xl` below a shaped prompt; VoiceOver reads the raw string | `PersonCard.svelte` with the same parser in `lib/cardText.ts` (spec 063) | The role reads first; the writer's own punctuation gives the structure, nothing new to type (owner, Dec 2026). Never heavier than the name; items twice the leading apart so a wrapped item stays one (design-critic 2026-12-29) |
| Titles, empty and caught-up messages | `.balancedLines()` | `h1–h3, button, [role="status"]`: `text-wrap: balance` (base rule) | A 2-line title must not end on a stub |
| Footnotes, guide paragraphs, alert text | default `Text` / system `Form` footers | `p, li`: `text-wrap: pretty` (base rule) | No lone last word |
| Buttons, rows, chips | one line; system controls | `text-wrap: balance` if they ever wrap | Labels should fit; when they wrap, keep the lines even |
| Tokens, URLs, codes | `.lineLimit(1)` + truncation or monospaced block | `break-all` / `overflow-wrap: anywhere` | They have no word breaks |

Measure it, don't eyeball it: `uv run scripts/design-review.py --mode text <render> --box x,y,w,h` (or `--boxes`) checks each block's line count, widths, last line, notches, stub, centring (`--centered`) and leading edge (docs/testing.md, "Study renders").

What each platform already does, verified in Dec 2026 (iOS 27.2 SDK, renders):
- **SwiftUI `Text`** wraps like TextKit's `.standard` strategy: it avoids a one-word last line and hyphenates a
  word too long for the line (with the English hyphenation rules, so "Donaudampfschifffahrtsge-sellschaft"). It
  has no balanced wrapping, line-break strategy or hyphenation setting. It ignores a paragraph style's
  `hyphenationFactor`, and `TextRenderer` only draws lines that are already broken. Hence `BalancedLines`, a
  `Layout` that proposes the narrowest width that keeps the line count (the CSS `balance` algorithm). Don't add
  `.typesettingLanguage` to fix German hyphenation: it also tightens line spacing by about 20%.
- **`BalancedLines` is for 2-3 lines only.** It picks one width for SwiftUI's greedy wrapping. On a 5-line paragraph
  the narrowest width that keeps 5 lines is barely under the column (word granularity), and greedy wrapping at that
  width pushes a long word down early ("Solutions Engineer, Field / Engineering ..."): the lines grow toward the
  bottom, the last one full (a staircase). CSS `balance` has the same limit, which is why browsers cap it at 4-6 lines.
  Longer text uses `EvenText` / `EvenLines`, which picks every break at once (Knuth-Plass minimum raggedness, measured
  with the card font in TextKit, 2 pt to spare) and draws the lines with explicit breaks. It breaks only at spaces
  (never inside "full-time" or "Jul 2026–Feb 2027"), never starts a line with a number cut from its word
  ("Feb / 2027") or with a dash (a spaced dash ends the line instead), breaks each paragraph (a writer's line break)
  on its own, never ends on a stub (last line under half the widest), and leaves one-line text and words wider than
  the line to `Text`. Balanced, a notch (a line wider than the one above) costs far more than an uneven line, so one
  only comes where unbreakable words force it, and as small as they allow; it is not a hard rule, since together with
  the dash and number rules it can't always hold. It takes the greedy line count, or up to two more lines only when
  that is what keeps the dash and number rules and, balanced, the stub rule. Pretty (leading), a stub costs 100× the shortfall
  squared (the last line's distance under half the measure), so a looser rag above wins over a stub (spec 042).
- **Web**: `text-wrap: balance` works in Chrome 114+, Firefox 121+ and Safari 17.5+ (Chrome up to 6 lines, Firefox
  up to 10). `text-wrap: pretty` works in Chrome 117+ (last 4 lines only) and Safari 26+ (whole paragraph: evens the
  rag, avoids short last lines). Firefox falls back to normal wrapping. `hyphens: auto` needs `lang`
  (`<html lang="en">`). `card-wrap` = `hyphens: auto; hyphenate-limit-chars: 10 4 4; overflow-wrap: break-word`, plus
  `-webkit-hyphenate-limit-before/after: 4` so Safari < 27.3 keeps the 4 + 4: a word of 10+ letters may hyphenate (4+ letters on
  each side), and anything longer still breaks instead of being clipped (`hyphenate-limit-chars`: Chrome 109+, Firefox 137+, Safari 27.3+). Balance never makes a box narrower, so
  don't balance a box that is sized to its text and has a background.
- **Punctuation**: both follow Unicode line breaking (UAX #14). A line never ends on "(" or an opening quote, and
  never starts with ")", ",", "." or "?". Balance then tends to put the break after a comma ("courir, couru, /
  courant (v., irregular)", "How tall is the Eiffel Tower, / including its antennas, in metres?"). Renders of
  glossary cards ("le chat (m.)", "to run, ran, run", "330 m (1,083 ft)") showed no broken pairs, so there is no
  custom break pass. If a card's number and unit must never split, the card text itself carries a no-break space
  (U+00A0); the app adds none.
- **Not used**: `hanging-punctuation` (Safari only; our text is centred or short), justification, manual `\n` in UI copy
  (it breaks at other widths and text sizes).

## Components
- `CircleIconButton(systemImage, accessibilityLabel:)` — 44pt Liquid Glass circle, like the system toolbar buttons on
  Deck, Settings and the editor. SF Symbols at regular weight: `list.bullet`, `plus`, `xmark`, `checkmark`, `gearshape`,
  `arrow.uturn.backward`. Chrome only (Study top bar), never inside content (spec 020). The icon is a fixed 17pt (the toolbar glyph size) so the 44pt circle never grows with Dynamic Type; instead the
  button supports the large content viewer (long-press shows the icon and its label large), the system
  fallback for fixed-size chrome.
- List row (deck, spec 002): surface fill, radius 12, meta line on top (due left, state right), front and back
  one line each.
- Swipe-to-delete: `Button("Delete", role: .destructive)`, the system destructive red. It is the one sanctioned
  non-token color; keep `.tint(Theme.ink)` off the `List` so it doesn't turn the action ink.
- `CardPhoto(url:style:)` (spec 014) — a person's photo from a URL (`AsyncImage`) in a fixed frame: `.thumbnail`/`.preview` circles (deck row, editor), `.card` 4:5 rounded rect (Study). Loading = `hairline` fill, failure/none = `person.fill` in `secondaryInk`, 1 pt `hairline` stroke, label "Photo". Never logs the URL.
- `LineRoundel(line:)` / `TransitStrip(transit:revealed:)` / `TransitLinesRow(lines:revealed:)` (spec 039): a
  station card is a vertical line strip, not text: one stroke in the line's colour headed by its roundel, stops as
  `background`-filled ringed dots with `.title3` `recededInk` names, the hidden stop a larger dot with "?" (`.cardFace`)
  that cross-fades to the name (`.cardFaceSmall` `ink`), termini as "↑ / ↓ name" `.subheadline` at the stroke's ends.
  Values: spec 039 "Design notes"; colours: "Content colours" above.
- `StationMap(map:revealed:)` (spec 049, values in its "Design notes"): a 340 pt Paris map square (in spec 061's map-card stage: centred in the 340 band, same frame as every map card; web `grid-rows-map-card`, `docs/design/web-app.md` §6), our own drawing
  of bundled OpenStreetMap layers, never tiles or MapKit (their labels give stations away and don't fit the paper
  card). Rules engineers follow:
  - **Quiet base.** Water, parks, streets are flat token fills 1.13–1.29:1 against `background` in every theme, no
    outlines, no names. Lines get a 1.5 pt `background` casing, so a line always meets paper.
  - **Two kinds of label, told apart at a glance.** Station names (direct neighbours): `.footnote` regular `ink`,
    sentence case. Places (landmarks, spec 066): a 16 pt `mapLandmark` continuous rounded square (corner 4.5) holding
    `building.columns.fill` (9 pt bold, paper) on a 1.5 pt paper halo, centred on the point at every zoom, its halo
    3 pt off every dot (`placeLandmarkDotMargin`; else neither marker nor name); the name beside it, `.footnote`
    semibold `mapLandmark`, sentence case. Both names one line, 2 pt `background` halo. Never italics, never a third
    style.
  - **One line, or nothing.** A map label never wraps, truncates or shrinks; one that fits nowhere is dropped (a
    neighbour stays in the accessibility label). Priority: target, roundels, neighbours (nearest the
    target first), landmarks in server order (each a marker and its name, or nothing; spec 066), then the other
    lines' roundels. A later label never moves an earlier one.
  - **A label belongs to its dot.** 4 pt off the ring, beside before diagonal before above/below (above/below may
    slide sideways, away from the target before toward it), away from the target first; never on or within 4 pt of another
    dot; from its anchor (the point touching its dot) every other dot at least twice as far as its own, every other
    ring farther from the label than its own, and no dot on the label's row within 12 pt of either end.
  - **No name reads as the answer.** The target's row and column are a keep-out: a label enters only beyond its own
    dot with that dot on its row (row band) or in its column (column band), so the dot is really between it and the target, and stays 12 pt farther from the target's ring than from its own.
  - **Context beats a clean line.** A busy station must still show names. Prefer slots crossing no line, then only
    its own lines; if none fits, another station's line may cross the middle of the label steeply under its halo
    (strokes inside the box ≤ 1.5 × its height), never run along it and never enter its first or last letter (the glyph box's ends, 0.4 × its height each; a line
    just past the end is cut by the halo). Its own lines may cross it too, but not through the body of a first or last
    letter. Places
    may use the fade band and a second row at 24 pt, 6 pt clear of every dot.
  - **Roundels ride the stroke.** Every roundel offset is walked along the stroke's polyline, so it stays centred on
    a curve.
  - **Same layout on both faces.** One layout per payload; reveal changes what is drawn (strokes, roundels, receded
    off-line dots on a lines card), never where labels are.
- **Place map** — `PlaceMap(map:pick:answer:hiddenPlaces:insets:zoom:center:onTap:)` in a `PlaceMapSlot` (spec 051, 057;
  values in its "Design notes"; web `PlaceMap.svelte`, numbers in `lib/placeMap.ts`): the whole network on 049's
  paper, panned and zoomed with Apple Maps' manners (iOS a `UIScrollView`: pinch at the fingers, momentum,
  rubber-banding; web drag, wheel, pinch). Rules engineers follow:
  - **Sizes never scale with the geometry.** Strokes, casings, roads, dots and rings step with the zoom along one
    curve, `placeSize(range, zoom)` (min at 1×, max at `placeMaxZoom` 16×, log-linear: 4× is halfway), as Maps
    thickens roads. Marks (selected, pick, answer) and labels keep a fixed size.
  - **Every dot alike and neutral** (paper fill, `secondaryInk` ring): no colour, no interchange size, no name while
    hidden. Landmarks only from `placeMinPlaceZoom` (3×), 049's place style (spec 066's marker and name).
  - **No frame, a fade (spec 057).** The place card's map runs full width and fades on all four sides
    (`.mapCardFrame()`, 056 revision 2); every map fades over `mapFeather` (40) per spec 061, the 052 square's
    target, names and roundels opaque. No border, hairline or radius. Water is 056's lake (`mapSea` + 1.5 pt
    `mapCoast` shore), parks `mapPark`, both shaped by `GeoShape` per zoom half-octave. The map's paper is the
    card's paper.
  - **Pending = tint + solid dot.** A selected dot is a 16 pt `ink` dot with a 3 pt paper halo; the whole card
    (map included) cross-fades to `placeTint`, one step deeper than the paper, never a hue. The solid dot alone
    carries the state under Increase Contrast.
  - **Reveal, never a verdict.** The answer is 049's target; a wrong pick keeps its mark receded (`recededInk` dot,
    paper ×) with its name in `secondaryInk`; no red, no score. The result line (`placeResultFont`, `ink` for
    "Right", `secondaryInk` for "You picked X · 0.4 km away") has its row reserved on both faces.
  - **Labels never cover a dot.** A landmark is a marker and its name, or nothing (spec 066): the marker keeps its
    halo 3 pt off every dot (`placeLandmarkDotMargin`; a line may pass under it) and needs room from marks (the asked
    ring + 16), offered names and earlier landmarks (`placeLabelClearance` 4); its name takes the first side clear of
    every station dot (`placeDotClearance` 1), every mark, offered name and earlier landmark, with no line or dot
    between it and its marker, preferring one 2 pt off the tracks; no side, no landmark at this zoom. A revealed name
    tries right, left, above, below, then the diagonals, for a side clear of tracks and landmarks too (else the least
    track under it). A dot under a label would be a candidate answer the user can't see; a dot is never drawn on a
    marker (spec 066). A landmark fades as one unit: out of the edge mask, marker and name drawn at the lowest fade
    opacity over their two boxes (`EdgeFade`, the mask's own profile; 0 touching the frame's edge), so a badge never
    stays at full ink beside a faded name.
  - **One map-card stage (spec 061).** Place, station map, lines map and location cards share one stack: title slot,
    map, answer slot. The map is the full width, 340 tall (iOS `mapCardHeight`, web `--spacing-map-card`), never
    under 240, with one 40 feather on all four sides; it has the same frame and centre on every map card and both
    faces. The title box (reserved height: one name row + 16 + one roundel row) + 24 + map + 24 + one result
    line is one fixed block, centred in the stage and lifted 8 (061 N1–N3), so the map and result sit at the same y on
    every map card; inside the title box the name (and badges, only when the card has them) are bottom-aligned 24
    above the map, spare height above the name (061 N10); a card with no title shows "?" in the name row and its name there on reveal; a
    short stage shrinks the map, not a slot. Fades are 40 of screen on every layer and framing; roundels and names
    stay ≥ 24 inside the frame (N4, N5).
  - **Web desktop height.** Every map card's stage keeps `md:pb-8` instead of `md:pb-16 lg:pb-24` (48 px from the
    answer to the rating labels = the 2× rule over the 24 px gaps) and keeps the map and roundels unscaled: the column's
    height is the limit, so the map is ≈ 246 px at 1280×800 and ≈ 286 at 1280×900 and taller; the name takes
    `--card-scale` like every card face (061 N11) (column capped at 720, 061 N6); the
    location map sits in the 640 column like the others (N7).
  - **Gallery:** the `PlaceMap` #Preview (fitted, zoomed, selected, right, wrong); full-screen renders
    `screen-study-place-*` (`ScreenColorTests/StudyRenders`) and the web harness `study-place-*` / `app-study-place*`.
- **Station map, zoomable** — a `["map"]` station card once its network map is loaded (spec 052, values in its
  "Design notes"): `PlaceMap` with `target`, `names`, `roundels`, started on the 049 window. 051's map (frame,
  neutral dots, size curve, landmarks) plus 049's cues that carry the question:
  - **Target always, names from 3×.** 049's 26 pt `ink` ring at every zoom; the offered names (049 style) only at
    ≥ `placeMinPlaceZoom`, re-placed at every view, away from the target first, each reading as its own dot's
    (target ring ≥ `mapNameTargetMargin` 12 pt farther than its own dot's ring); no side, no name.
  - **Roundels at rest only.** 049's roundels show at the start framing (ridden onto their strokes) and fade out on
    the first pan or zoom, for the rest of the card: once the map moves there is no window edge for them to mark.
  - **Gone from 049:** the fade (the frame says "move me"), line-coloured rings and the interchange dot (the strokes
    already carry the colour; rings turn to confetti zoomed out).
- Multi-select rows (note directions, spec 014c): checkmark rows (ink `checkmark`, `.isSelected` trait), not `Toggle` switches, so no green or low-contrast track.
- `ContinueWithGoogleButton(isLoading:action:)` (spec 030c) — Google's "Continue with Google" pill to their
  branding guidelines: Google Sans Medium (bundled subset), the unaltered standard-colour "G" (`Brand.xcassets`),
  Google's Light theme in light and Dark theme in dark/forest, 50 pt, full width. Google's colours are the one
  third-party literal palette, kept inside this file. Never tint, glass or restyle it; a future Sign in with Apple
  button gets the same size.
- Settings rows (spec 003): text field on a `surface` row, radius 12, 44pt min height, like the deck search field.
- **Memory chart** (`MemoryChart` in `CurvesFeature`, spec 035; tokens `Theme.Chart`). Swift Charts, Health-trend
  quiet: no grid, no legend, no plot background, no dashes. One line per card (retrievability sawtooth):
  | Line | Look |
  |---|---|
  | lead (the card just reviewed) | `accent`, 2 pt, full history in the window |
  | today's others | `ink` 35 %, 1 pt, full history |
  | older cards (all-cards chart: nothing reviewed today) | `ink`, 0.5 pt, each strand at `olderStrandOpacity` (0.35) in one layer drawn at `olderLayerOpacity(isDark:)` (0.2, 0.12 dark/forest), so overlaps cap at the layer's tone; 30 samples crowded toward the review; the layer fades in over the plot's leftmost 15 % (`olderEntryFade`); above 150 cards an evenly spaced 150 are drawn; **only their current decay** (last review → end): old teeth add noise, not meaning |
  | prediction (after now) | the same line at 55 % of its opacity, same width, solid |
  | now | `secondaryInk` 50 % hairline (0.75 pt), full plot height |

  Axes: y from the **lowest plotted value** to 100 % (user, 2026-12-01), **unlabelled** (owner, 2026-12-06: labels
  pushed the plot off centre; the chart sits centred like the mark it replaces). The plot keeps `Chart.floorMargin`
  (12 pt) empty below the floor line (`.plotDimension(startPadding:)`), so no line runs along the plot's bottom edge
  (user, 2026-12-02). x labels: "Now" centred under its hairline (a `RuleMark` annotation, so it never drifts),
  shifted to stay whole inside the plot when now is at its edge (a first day), the window's end date flush with the
  plot's right edge, and its start date flush left only when now is more than 25 % into the window (across that
  threshold). All labels `.meta` `secondaryInk`, one baseline. No toggle (owner, 2026-12-06): tapping the chart
  plays the morph back to the mark; while it shows, the caught-up texts read "Forgetting curves" / "The chance you
  recall each card, fading over time." (spec 035 amendment). Draw order:
  older, today's, lead on top. No 90 % reference line (tried: noise without a label, a third y label with one). Size:
  content width (24 pt side margins), 4:3; while it shows, the caught-up group lifts by `Chart.liftAbove` (120 pt) to
  sit at the optical centre. Renders: `docs/design/renders/035/`.

## Liquid Glass (iOS 26; audit `docs/design/glass-audit-2026-11-22.md`)
Uniform by **layer**, not by material: glass where Apple's own apps put it, nowhere else.
- **Controls layer = glass**, from the system: toolbars and `ToolbarItem` buttons, `.searchable`, `Menu`,
  `.pickerStyle(.menu)`, `.contextMenu`, `.alert`, `.confirmationDialog`, sheets at a *partial* detent. Never
  `.presentationBackground(...)` on a partial-detent sheet, and no opaque row fills on it (rows sit on the glass,
  `.listRowBackground(Color.clear)`). Custom glass only where there is no system bar: `CircleIconButton`
  (`.glassEffect(.regular.interactive(), in: .circle)`) and its peer, Study's milestone counter (`study.remaining`,
  `.buttonStyle(.glass)`: the system glass capsule, 44 pt tall, `.meta` secondary ink with only the number pink),
  Study's top bar only. The milestones popover (`study.milestones`) is system glass: `.popover` +
  `.presentationCompactAdaptation(.popover)`, no `.presentationBackground`, no fills; rows only (no title, buttons or
  sentences): done = `.body` secondary ink + `checkmark`, current = `.body` ink + "done/total" + an ink `ProgressView`.
  Step notices ("At risk done", "Reviews done", "15 new done") are plain notice-slot text like "Reported": secondary
  ink, no accent (spec 021).
- **Content layer = opaque tokens**: the card face, "Show answer" and the rating row (quiet text, not glass),
  messages and their actions ("Open Settings", "Try again": quiet text), deck rows, form rows (`Theme.surface`), full-height sheets (`Theme.background`; the system makes large
  detents opaque anyway). Never `.glassEffect` or materials on content.
- Widget: keep the removable `containerBackground(for: .widget)` so the system can apply its own glass on
  clear/tinted Home Screens.
- Reduce Transparency / Increase Contrast: system glass handles them; custom glass (only `CircleIconButton`) uses
  `.glassEffect`, which does too. Don't add your own fallback.

## Loading and waiting (specs 060, 067)
How long a wait lasts decides what fills it, counted from the moment the content is missing:
- **Under 2 s: show nothing new.** Keep the previous frame (or the empty background). The owner likes a fast app
  with no loading cue at all; a spinner that flashes for a moment reads as a glitch.
- **Past 2 s: a system `ProgressView`**, centred where the content will be, faded in with `standard`. No custom
  animation, no text. Use `DelayedProgress` (DesignSystem), which does the 2 s wait itself. (Web: the pulsing loading
  mark, same 2 s.)
- **Routinely over 1 s: don't make the user wait. Show the last known content (cached) at once** and replace it
  quietly when the answer lands: no spinner on top, no flash, rows that didn't change don't move. Study already
  does this (spec 040 snapshot); a screen that is often over 1 s needs a cache, not a better spinner.
- New content simply appears (no fade longer than `standard`). An error shows only once the load has really failed
  (spec 059): requests give up after 10 s without data (spec 067), so no wait lasts longer than that.
- **Offline**: the logo at rest (64 pt, as on the caught-up screen), one line, the retry button. "No internet
  connection" when the phone has no usable network, "Can't reach your deck" when the server fails (spec 067).

The app logs every wait (`screen_state`, spec 060) and the server's daily health check flags a Study load over 1 s
and a Cards list without rows for over 300 ms, so a screen that breaks this rule shows up in `list_feedback`.
Known gap (backlog 171): Cards shows its spinner at once and takes ~550 ms for 73 notes with no cache across visits.

## Motion (`Theme.Motion`)
`standard` ease-in-out 0.25 s (fades, reveals) · `logoDrawIn` 0.9 s · `logoTilt` 1.0 s (the launch mark's card laying flat from a 3D tilt) · `loadingPulse` 0.8 s · `curvesMorph` ease-in-out 1.0 s (the caught-up mark becoming the memory chart, spec 035). Every animation has a
Reduce Motion variant (a fade or nothing). Full motion principles: `docs/design/brand.md`.

## Logo (`DesignSystem/LaCarteLogo.swift`)
A portrait card crossed by the forgetting curve as one thick line: cut out of the card inside it, pink outside it.
Built from shapes in tokens (`ink` card, `accent` line; the cut-out shows what's behind). Geometry constants are
generated into `LaCarteLogoGeometry.swift` by `docs/design/brand/render.py` (don't edit by hand).
`LaCarteLogo(progress:)` is animatable (0 → 1: the card settles, then the curve is drawn) and can be used with
`matchedGeometryEffect`. `LaCarteLaunchMark()` draws in once while its card lays itself flat from a 3D tilt (frames: `RenderTests/launchMark`), 64 pt above Study's "All caught up" (`study.logo`); never at app launch, so nothing delays the first card; `LaCarteLoadingMark()` draws and erases the curve.
`LaCarteLogo(release:)` (0 → 1) lets go of the line: the card and its cut-out fade, the line inside the card fills in
pink and the reset bar narrows to the stroke, leaving `LaCarteLogo.centreline` (unit square) stroked at
`LaCarteLogo.lineWidth`, the start of the memory chart morph (frames: `RenderTests/logoRelease`, on `background` only).
Both honor Reduce Motion (static mark / opacity pulse). The line's first stroke-width grows from zero width, so
nothing pops in or out at the start of a draw or the end of an erase (a round cap alone is a full dot).
Sources, SVG/PNG exports and the app icon: `docs/design/brand/` (regenerate with `uv run docs/design/brand/render.py`). Usage rules for
everyone, marketing included: `docs/design/brand.md`. Native-feel audit: `docs/design/native-audit.md`.

## Widget (`DeckWidget`, specs 007, 024, 047)
systemSmall and systemMedium, one kind. System content margins, leading-aligned, no borders or icons,
`Theme.background` via `containerBackground(for: .widget)`. The status line is Study's counter ("8 at risk",
"8 to review", "6 new", "All caught up", `DeckStats.status`); medium splits it into the hero number and its unit:
```
small                        medium: left = 007's block, right = small's grid + label, both bottom-aligned
┌───────────────────┐        ┌──────────────────────────────────────┐
│ 8 to review       │ .body  │ 8                ■ ■ ■ ■ ■ ■ ●       │ hero .cardFace ink, monospaced digits
│ ■ ■ ■ ■ ■ ■ ●     │ medium │ to review        ● ● ● ● ● ● ●       │ ("All caught up" / "No cards yet": .body
│ ● ● ● ● ● ● ●     │ ink    │                  ● ● ● ● ● ● ●       │  medium, detail .meta secondaryInk)
│ ● ● ● ● ○ ● ◎     │        │                  ● ● ● ● ○ ● ◎       │
│ 60-day streak     │ .meta semibold ink ("Start a streak today": .meta secondaryInk)
└───────────────────┘        └──────────────────────────────────────┘
```
**Grid** (`StreakGrid` maths, `StreakGridView` draws): 4 × 7, always full, oldest top-left, today last, 19 pt pitch
(133 × 76 pt). Older periods coarsen by unit; every shape has the same ink area (~64 pt²):

| Unit | Mark |
|---|---|
| day | circle Ø 9 |
| week | rounded square 8.5, radius 2 |
| month | rounded pentagon, point up, circumradius 5.5, corner 1.2 (0.25 pt low) |
| year | rounded 5-point star, radii 7.4 / 3.7, corner 1.2 (0.5 pt low) |

| Status | Look (all themes) |
|---|---|
| run | `ink`, solid |
| older | `secondaryInk` 60 %, solid |
| missed | `secondaryInk` 35 %, solid |
| frozen (day only) | hollow circle, 1.5 pt inside stroke: `ink` in the run, `secondaryInk` 60 % before it |
| today, pending | 2 pt `accent` ring over a `secondaryInk` 35 % fill |
| today, studied | a plain run circle (`ink`), like any studied day; no accent |

Unavailable: only "Can't reach your deck" (`.meta`, `secondaryInk`). The theme comes from the App Group: System
follows the Home Screen, Light/Dark force it, Forest = forest palette + dark. Tinted/clear Home Screens
(`widgetRenderingMode != .fullColor`): `ink` → `.primary`, `secondaryInk` → `.secondary` (the 35 % and 60 % opacities
kept), and only today's accent is `.widgetAccentable()` (the `todayPending` ring);
frozen and today stay distinct by stroke. Gallery
(`LA_CARTE_SCREEN=widget`) and renders (`ScreenColorTests/WidgetRenders`): 170 × 170 / 364 × 170 pt tiles,
`Theme.background`, radius 22.

## Screen patterns from the reference
| Vyst | la-carte |
|---|---|
| Editor: single word centered, icons in corners (01, 02) | **Study**: card front centered; tap reveals back below in `ink` as the question recedes to `recededInk`; "Show answer" then a quiet "Forgot / Got it" text row at the bottom (specs 001, 011); dragging the revealed card shows a 96-dot `RatingDial` around the finger whose order is the grade: the dots settle into 3 evenly spaced rings (29 / 32 / 35 dots), one size, toward Got it / Easy (up, right) and scatter with varied sizes toward Hard / Forgot (down, left); Easy links each ring's dots into three full chains with thin lines (grown in only past 60 % of the way from Got it, so Got it never shows a line), Forgot turns a fifth of the dots pink; the row echoes the grade (specs 011, 019). A left-edge swipe brings back the last rated card like a navigation pop (follows the finger, previous layer from −30 % under a fading dim, commit past half or on a flick, no bounce): revealed, the row echoing the given grade, "Rated Got it" in the top bar's centre slot (spec 038) |
| Notes list in dark (04) | **Deck**: list of cards, add + settings in the title row, search field below (spec 002) |
| Detail sheet with title + word count + round actions (03) | **Card editor** and **Settings** sheets: title top-left, round `checkmark`/`xmark` top-right (specs 002, 003) |
| Theme (05) | Settings → Appearance: System / Light / Dark / Forest (spec 004) |
| Editor, one centered message (01, 02) | **Setup/error message** ("Connect your deck", "Token rejected"): `.body` ink message, `.meta` `secondaryInk` detail, quiet text button ("Open Settings"), centered (spec 008) |

## Web (`api/src/la_carte_api/site/`, spec 030h)
The landing, privacy and support pages are the app on paper: same tokens, same quiet. `site.css` is the only
stylesheet; its `:root` block mirrors `Theme.swift` (light, and dark through `prefers-color-scheme`; forest is
app-only). Rules:
- **Colours:** tokens only (`--background`, `--surface`, `--ink`, `--ink-secondary`, `--hairline`). One web-only
  token: `--ink-secondary` light is `#6B6B69` (5.1:1), because `secondaryInk` `#9D9D9B` (2.6:1) is too faint for
  paragraphs; dark keeps `#8A8A88` (5.0:1). `prefers-contrast: more` turns secondary text into ink.
- **Pink:** none in the page chrome. The app icon carries the brand's pink; screenshots carry the app's own.
  Links are ink with a secondary-ink underline, never pink or blue.
- **Type:** the system font stack (`system-ui, -apple-system, …`), 17 px body (on iPhone Safari the body follows
  Dynamic Type through `-apple-system-body`), the iOS text styles in rem (`--text-large-title` 34 … `--text-footnote`
  13). Weights: 600 for headings and bold leads, 700 only for a text page's `h1`.
- **Layout:** one column, 640 px max, side margin 24 (20 at phone width) plus the safe areas; 72 px between
  sections (56 on a phone). Text pages are left-aligned; the landing is centred. **Landing from 960 px** (owner:
  "doesn't use the space on PC", 2026-12-10): one 960 px frame (`--measure-wide`) in three equal columns that every
  section shares, 120 px between sections; the hero's copy spans columns 1–2 (title at `--text-display` 60 px) and the demo
  phone fills column 3, so the first 1280×900 screen shows the product and the action; feature lines one step up
  (20 px), shot captions 15. The TestFlight link is
  the site's one filled pill (`.primary`'s look) at every width. Phone screens and the widget get `--screen-ring`
  (a stronger ring in dark, where a dark screen meets a dark page). Rules per width: `docs/marketing/web-landing.md`,
  "Layout". Like Apple's product pages: wider, not busier; no new colours or elements.
- **Media:** phone screens are frameless, rounded at 12% of their width (`border-radius: 12% / 5.52%`), with a
  hairline ring and, in light only, a soft shadow (black 6%, blur 24). The widget is rounded at 13% (an iOS small widget). Light and
  dark stills through `<picture>`; videos are `muted autoplay loop playsinline` with a poster, and under
  `prefers-reduced-motion` the poster replaces the video (`.motion` / `.still`).
- **App icon:** `icon.svg` with the iOS icon mask (`border-radius: 22.37%`) and a 1 px `--hairline` ring, never a
  bare square; the consent page does the same. Centre the icon's box geometrically, never with a page-level nudge or
  a heavier edge (both lost blind A/Bs, 2026-12-10): the mark's black card sits right of the tile's centre, so on the
  cream page the icon can read a little right of a centred title; that is the icon art's balance, fixed in the art
  if at all (brand decision), not in CSS.
- **Grid tracks:** never a percentage track (`grid-template-columns: 100%`) on a grid item sized by a percentage of
  its area: Chromium collapses it to 0 (the widget vanished at phone width, 2026-12-10); use `minmax(0, 1fr)`. Check
  layout changes in WebKit and Chromium at phone widths.
- **Diagrams:** a label sits on the outer side of its arrow, never between two arrows where it pairs with the
  other arrow's label (landing "How it works", 2026-12-10).
- **Third-party artwork** (since 2026-11-29): official files only, committed byte-for-byte with their SHA-256 pinned
  in a test, used as their owner's guidelines say: Apple's App Store badge (only when the URL is set) and Sign in
  with Apple logo, Google's "G". Never redraw, recolour or re-export them; CSS may scale (aspect kept) and crop.
  One exception (user decision 2026-11-30, spec 033f): T3 Code's mark on `/connect`, cut out of its app icon (the
  square removed, nothing else changed), our file's hash pinned with the source commit.
- **Consent page** (`oauth.py`, `STYLE`): one column centred 48 px above the middle (optical centre). Two 44 px
  pills: Sign in with Apple (black on light, white on dark) and Continue with Google (Google's Light / Dark button
  colours, its "G" cropped at 22 px from the bundle's 40 px icon-button SVG scaled 1.1x, 11 px to the title).
- **Code blocks** (`/connect`, spec 033c): `pre > code` (inline `code` in running text), monospaced system stack
  (`ui-monospace, SFMono-Regular, Menlo, monospace`) at 15 px (`--text-subheadline`), `--surface` fill, 1 px
  `--hairline` ring, radius 12, padding 12 × 16, 16 px above. They wrap (`pre-wrap`, `overflow-wrap: anywhere`),
  never scroll sideways; `user-select: all`, so one click selects the block even without the script.
- **Copy buttons:** a plain ink text button, 15 px weight 500, 44 px tall hit area; "Copy" → "Copied" for 2 s. No
  icon, no pink, no system blue. Hidden until `/site/copy.js` runs (select-all is the fallback). It always sits
  inside its block, never floating between a block and the next line: wider than a phone (481 px up) top-right on
  the first line, with a 72 px right gutter (its 44 px hit area reaches the block's edge) so wrapped code never runs under it; at phone width on its own row at
  the block's bottom-right (40 px bottom padding), so the code keeps the full width and a URL doesn't break
  mid-word. A note after a block is 16 px below it; consecutive `<details>` rows stack with no extra margin.
- **Connect page structure** (v2 designed 2026-11-30 in `docs/design/connect.md`: a logo grid, one page per app,
  one button; it replaces this bullet once specced and built): the text page as is (brand bar, 640 px column, 20 px `h2`, footer); `h3` per client
  at 17 px weight 600 with the maker beside it in 13 px `--ink-secondary`; steps in an `ol`; notes in 15 px
  `--ink-secondary`; extras in `<details>` with the system disclosure marker (no custom chevrons), the summary in
  ink with 10 px vertical padding.
- **No** JavaScript, web fonts, external resources, gradients, banners, carousels, device frames or Vyst icons.
  One JavaScript exception: `/site/copy.js`, a same-origin file loaded (`defer`) only by `/connect` under CSP
  `script-src 'self'` there alone; it only shows the Copy buttons and writes to the clipboard (no network, no
  storage). Never inline scripts, never a second script without a spec.

## QA visual checklist
Screen visuals are judged on real-view renders (`scripts/ios-test.sh --render`) or UI-test screenshots, never hand-built mocks. Glass is judged only on UI-test screenshots.
Study screen catalogue: `scripts/ios-test.sh --render -only-testing:ScreenColorTests/StudyRenders` writes
`screen-study-<state>-<theme>-<scheme>.png`; the states are listed in
`ios/LaCarteKit/Tests/ScreenColorTests/StudyRenders.swift` (docs/testing.md).

- Background is `Theme.background` edge to edge, light **and** dark.
- Nothing competes with the centered text; no default iOS blue tint (button tint = ink). Pink appears only in the 6 accent places.
- Buttons are the circle style, 44pt hit area, aligned to the same top margin.
- Card text never truncates. Size and alignment follow its length (`CardText`, spec 017): a word or a short question is big and centred, a paragraph is smaller and leading-aligned, and the answer is always one tier below the question. One axis per card (spec 017 #16, user 2026-11-28): a question of 3+ rendered lines is leading at the column's 16 pt edge and its answer, whatever its length, shares that edge; a question of 1-2 lines is centred and its answer centres at 1-2 lines, leads at 3+. Weight transfer on every card (spec 017 #17): the answer is drawn in `ink` and on reveal the question (a person card's name or description prompt too, never the photo) crossfades to `recededInk` (`Motion.standard`, kept under Reduce Motion). Anything longer scrolls.
- Dynamic Type at XL doesn't break layout.
