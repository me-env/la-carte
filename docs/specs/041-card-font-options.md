# 041 — Card font options: American Typewriter and a heavier first letter

Status: ready
Owners: ios-engineer ∥ web-engineer → code-reviewer → design-critic (blind A/B against today) → qa-validator
Touches: `ios/LaCarteKit/Sources/{DesignSystem,SettingsFeature,AppFeature,StudyFeature}` (+ tests),
`web/src/{lib,state,components}` (+ vitest), `docs/design-system.md` (done in this change). `api/`: nothing.
Design reference: the Study screens as they are (`study-card`, `study-answer`); prototype branch `type-explore`
(not merged: `DesignSystem/CardType.swift`, `ScreenColorTests/StudyTypeRenders.swift`), round-2 sheet variants
"Am. Typewriter, tuned" and "SF + 1st letter semibold" (rest of the word at full ink).

## Goal
The owner (2026-12-03): add American Typewriter as a card font and "heavier first letter" as an option; both
opt-in, the default look doesn't change. After this ships the user can pick the card font and turn the first-letter
accent on in Settings, on iOS and on the web, and Study draws the card text that way.

## Decisions
1. **Two independent settings**: a **Card font** picker (`System` default, `American Typewriter`) and a **Heavier
   first letter** toggle (off by default). Any combination works. The picker is an enum so a later font is one case.
2. **Where**: the existing **Appearance** section of Settings, under the theme control, on iOS and on the web.
3. **Device-local**, like the theme: iOS `@Shared(.appStorage)` (same store as `theme`), web `localStorage` (same
   as `theme`). Not synced, no API change. Defaults: `cardFont = system`, `cardFirstLetter = false`.
4. **Scope: card text in Study only**: a basic card's front and back, a person card's name and description text, on
   the current card and on a revisited past card (spec 038). **Not**: transit cards (their strip has its own
   typography), the Deck list, the note editor, the rating row, the counter, any chrome. **Widget: no**: it shows
   deck stats (streak, count, next due), never card text.
5. **American Typewriter, tuned** (prototype `americanTypewriterTuned`): regular face (`AmericanTypewriter`) for
   every card text weight; questions at the same size as today's tier; `.body`-style answers at 19/17 of the SF size
   (the face reads smaller in running text); extra line spacing of 0.3 × point size (the face sets tight, ~1.15 vs
   SF ~1.4). Size tiers, alignment and axis rules (spec 017) are unchanged: tiers come from characters, the axis from
   lines measured **in the chosen font**.
6. **Heavier first letter** (design-lead's final round): in each word, the first character is drawn **one weight
   step heavier, same colour** (no tone change on the rest of the word, never bold): SF medium → semibold, SF
   regular → medium; American Typewriter has no medium, so its accent is the regular face drawn with a thin stroke in the text colour (iOS: a stroke ≈1.75 % of the point size drawn by a `TextRenderer`, since SwiftUI `Text` ignores `.strokeWidth`; web `-webkit-text-stroke: 0.45px currentColor`), not Semibold (design-critic 2026-12-03: Semibold read as random bold letters). A word is a run of letters or
   digits (`Character.isLetter || isNumber`), split on anything else, except that an apostrophe (' or ’) between two word characters stays inside the word ("cell's", "l’homme"); characters are grapheme clusters, so "é",
   flags and emoji sequences are never cut. Words shorter than 3 graphemes, counted over the whole word including an inner apostrophe ("I'm" is accented; "東京" is not), ("a", "of", "in") are never accented (design-critic blind A/B 2026-12-03). Emoji and
   punctuation are never accented. Text without spaces (CJK) is one word: only its first character is heavier.
7. **Inline editing** (spec 010): the field uses the chosen font and spacing but no accent (a text field can't hold
   per-letter weights); the accent comes back on save or cancel.
8. **Fallback**: glyphs missing from American Typewriter (CJK, emoji, rare scripts) come from the system cascade
   (iOS: PingFang/Hiragino/Apple Color Emoji automatically; web: the font stack below). Nothing is drawn as a box.
9. **Web font stack**: `"American Typewriter", "Courier New", Courier, monospace`, so Safari on Apple devices shows
   the same face as iOS and other systems get the nearest typewriter face. No web font is bundled (American
   Typewriter is not licensed for that). Weights: question 500 → accent 600, answer 400 → accent 500; American
   Typewriter accent 600; line height 1.45 with the typewriter font.
10. **Analytics**: none (the theme isn't tracked either).

## User stories
- As the user, I pick American Typewriter in Settings and my cards read like typed index cards.
- As the user, I turn on "Heavier first letter" and each word's first letter stands out a little, in either font.
- As the user, I change nothing and Study looks exactly as before.

## Acceptance criteria
| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | Settings › Appearance shows `settings.cardFont` (a menu picker row "Card font": "System", "American Typewriter") and `settings.firstLetter` (a toggle "Heavier first letter") under `settings.theme`; a fresh install shows "System" and the toggle off | unit + UI |
| 2 | With both defaults, Study renders exactly as before this spec (existing Study UI tests and render snapshots unchanged; design-critic confirms in the blind A/B that A and today are the same) | UI |
| 3 | Picking "American Typewriter" makes the card text on Study (front before reveal; front and back after reveal) American Typewriter; chrome (counter, "Show answer", rating row, toolbar) stays SF | UI (screenshot) |
| 4 | Turning "Heavier first letter" on makes each word's first character one weight step heavier in the same colour, in either font, on the question and on the answer; the receded question after reveal keeps the accent in `recededInk` | UI (screenshot) + unit (word splitting) |
| 5 | Both settings survive an app relaunch (iOS) and a page reload (web), and apply to Study without a relaunch | unit + UI |
| 6 | Light and dark: AC 3 and 4 hold in both schemes (and forest on iOS); text colours are the same tokens as today | UI (screenshot) |
| 7 | Long text with American Typewriter: a 3+-line question and a long answer wrap at the column edge with no truncation, clipping or overlap, lead-aligned per spec 017; a centred 1–2 line question stays balanced; anything longer than the screen scrolls | UI (screenshot) |
| 8 | CJK and emoji fallback: a card "東京 — Tokyo 🗼" / "日本の首都 🇯🇵" renders every glyph (no boxes) with American Typewriter on, with and without the accent; with the accent only the first character of each word is heavier, emoji unchanged | UI (screenshot) + unit (splitting: "東京" one word, "🗼" not accented, "🇯🇵" kept whole, "é" composed or decomposed kept whole) |
| 9 | Person card: name and description use the chosen font and accent; the photo and transit cards are unchanged | UI (screenshot) |
| 10 | Inline edit with American Typewriter on: the field shows the same font and spacing; the text doesn't jump when editing starts or ends (accent aside) | UI |
| 11 | The past card (spec 038 revisit) uses the same font and accent as the current one | UI |
| 12 | Web: the same controls (`settings.cardFont`, `settings.firstLetter`) and AC 1–8 hold in the web app; the stored keys are `cardFont` (`system` \| `americanTypewriter`) and `cardFirstLetter` (`true` \| `false`); an unknown stored value reads as the default | vitest + Playwright |
| 13 | The accented text is still one string to the reader: selecting/copying card text on the web copies it unchanged; on iOS "Ask about this card" copies the plain text | unit |

## Screens & states
Settings › Appearance: theme control, then "Card font" row (menu), then "Heavier first letter" toggle. No footer,
no preview.

Study: unchanged layout; only the card text's face, spacing and per-word weights change.

Screenshots (`<screen>-<state>`, light + dark; iOS in `qa/screenshots/<run>/`, web in `…/web/`):
- `settings-cardtype` (Appearance section, typewriter picked, toggle on)
- `study-typewriter-short-q`, `study-typewriter-short-a`
- `study-typewriter-long-q`, `study-typewriter-long-a` (AC 7)
- `study-firstletter-short-a` (SF + accent), `study-typewriter-firstletter-long-a` (both)
- `study-typewriter-cjk-emoji` (AC 8, accent on)
- `study-typewriter-person` (AC 9)
- `study-default-short-a` (AC 2, compare with the last QA run's `study-answer`)

Design-critic: blind A/B of today vs each option (typewriter; SF + accent; both) on short, long and dense cards,
light and dark, full screens. The verdict is "fine to offer as an option", not "better than default".

## TCA shape (iOS)
- **DesignSystem**: `public enum CardTypeface: String, CaseIterable, Sendable { case system, americanTypewriter }`
  and `public struct CardStyle: Equatable, Sendable { var typeface: CardTypeface; var firstLetter: Bool }` with
  `static let standard`. `@Entry var cardStyle: CardStyle = .standard` in `EnvironmentValues`. `CardFont` gains
  `font(_ style: CardStyle) -> Font`, `uiFont(_ size:, style:)` (TextKit measuring of spec 017 uses the same face and
  spacing), `lineSpacing(_ style:)`, and `text(_ string:, style:) -> Text` building the accented `Text` (the
  prototype's `CardFont.text`, minus the opacity/ORP/min-length switches). No globals: the prototype's
  `nonisolated(unsafe) static var current` must not ship. American Typewriter is a system font: nothing bundled.
- **SettingsFeature**: shared keys next to `.theme`:
  `SharedKey.cardTypeface` = `.appStorage("cardFont")`, default `.system`;
  `SharedKey.cardFirstLetter` = `.appStorage("cardFirstLetter")`, default `false`
  (both readable from launch arguments `-cardFont americanTypewriter -cardFirstLetter "<true/>"` (plist syntax, so the Bool key reads it), like `-theme`, for UI
  tests). State: `@Shared(.cardTypeface) var cardTypeface`, `@Shared(.cardFirstLetter) var cardFirstLetter`.
  Actions: `cardTypefacePicked(CardTypeface)`, `firstLetterToggled(Bool)`; each only writes its shared value.
- **AppFeature**: State reads the same two `@Shared` values; `AppView` sets `.environment(\.cardStyle, …)` next to
  `.appTheme(store.theme)`.
- **StudyFeature**: no state or action change. `StudyCardView` reads `@Environment(\.cardStyle)` and draws/measures
  card text with it (basic sides, person text, the inline field's font, the past card).
- Dependencies, delegates: none new.
- Tests: `SettingsFeatureTests` for both actions writing shared state; DesignSystem unit tests for word splitting
  (AC 8, 13), the face per weight (AC 4) and the answer scale/line spacing (decision 5).

## Web
- `web/src/lib/cardType.ts`: `CardTypeface`, `storedCardTypeface`, `storedFirstLetter`, setters (mirrors
  `theme.ts`), and `accentSegments(text): { text: string; accent: boolean }[]` using `Intl.Segmenter`
  (grapheme) with the same word rule as iOS (`\p{L}|\p{N}`, excluding graphemes with U+FE0F or U+20E3, so emoji like 1️⃣ ℹ️ Ⓜ️ are never accented).
- Applied as `data-card-font="typewriter"` on `<html>` (set before CSS loads like the theme,
  in `public/theme.js`), so CardFace/PersonCard style the card text through CSS; accent spans are rendered only when
  the toggle is on (default DOM unchanged, AC 2).
- `SettingsStore`: `cardTypeface`, `firstLetter`, `setCardTypeface`, `setFirstLetter`; Settings.svelte uses the
  existing `PickerRow` and a toggle styled like iOS.
- Line measuring in `CardFace` (`lineCount`) already reads the computed line height: keep it working with 1.45.

## API / MCP changes
None.

## Accessibility identifiers
- `settings.cardFont`: Card font picker (iOS menu picker / web `PickerRow`)
- `settings.firstLetter`: Heavier first letter toggle
- Study ids unchanged (`study.front`, `study.back`, …): the accent must not split them into several elements.

## Out of scope
- Word-by-word (RSVP) display (separate, opt-in, own spec).
- Other fonts (Courier Prime, IBM Plex Mono, Special Elite were explored; not shipped), recognition-point accent,
  tone change on the rest of the word.
- Syncing the settings across devices; any API or MCP change.
- Card font in the Deck list, note editor, widget, transit cards, web marketing pages.
- A live preview in Settings.
- VoiceOver and text-size criteria (deferred until release).


## Switch colour (design-critic 2026-12-03)
The Settings switch knob is white in every state, like a native iOS switch. The on track is ink in light and mid grey (~#8E8E93, systemGray) in dark, so the white knob stays visible; same on web and iOS.
