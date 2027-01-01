# 063 Person description layout

Status: **approved by the owner** (2027-01-01). Design notes by design-lead; iOS implemented, web next.
Backlog: 162. Owner feedback `b01bf782` (2026-12-11, "is that really the prettiest way we can show the text"),
`4a2ad891` (2026-12-27, a person card with a role, " — ", then details: "could use the ':,-' to improve
formatting"), Telegram thread 65d8cb (person-card layout).

## Problem

Owners and agents write long person descriptions like
"Role, Team, City. — Works on X: a, b and c; also Y." Today (specs 014d, 042) the whole string is one
`EvenText` paragraph. The role, which a review needs first, is lost in a 5–6 line block; the writer's own
structure (" — ", ";", sentences) is reflowed as running text, leaving a dash hanging at a line end; and on a card
with no photo a left-aligned block hangs under a centred name.

## Decision: shape the description from its punctuation

It stays **one free-text `description` field**: no new field, no migration, no API change. Agents keep writing
plain text. The app derives a shape when it draws the text. The stored text, copy, edit, search and VoiceOver all
keep it exactly as written.

### Parsing (one pure function, same rules on iOS and web)

iOS: `PersonDescription(_:)` in `ios/LaCarteKit/Sources/DesignSystem/PersonDescription.swift` (built and
unit-tested: `DesignSystemTests/PersonDescriptionTests`). Web: port it to `web/src/lib/cardText.ts` with the same
cases as vitest tests.

1. Trim. A description of ≤ 24 characters (`CardText.shortLimit`), or one with the writer's own line breaks,
   is **left as it is**: one paragraph, today's 042 layout.
2. **Headline**: the text before the first spaced em dash `" — "` (or spaced en dash `" – "`). Without one, the
   first sentence, if there are at least two. A sentence ends at `. ` / `! ` / `? ` followed by an uppercase
   letter, unless the word before the period is one letter (an initial, "J. Smith") or a known abbreviation
   (Mr, Mrs, Ms, Dr, St, Jr, Sr, Inc, Ltd, Co, vs, No, Prof, approx, Dept, e.g, i.e). A headline longer than 80
   characters isn't one, and the text stays one paragraph.
3. **Detail lines**: the rest, split at sentence ends and at `"; "`, in order.
4. Only the separators go (the dash and a `;`). The writer's full stops, commas and colons stay. A colon does
   not split ("Works on the ledger: refunds, payouts and reconciliation" is one line): splitting it made two-level
   lists, and a label reads best with its list.
5. Display only, each shaped line is drawn as a sentence (`PersonDescription.displayed`):
   - A first word that is all lowercase gets a capital first letter ("also mentors…" → "Also mentors…"). A first
     word with a capital inside ("iOS", "eBay") is left as written.
   - A line that doesn't end in `.` `!` `?` `…` or `:` gets a closing `.`. Every line then ends the same way,
     headline included (round 2 found a mix of lines with and without full stops).
   The stored text, copy and VoiceOver keep the writer's text.
6. A spaced hyphen `" - "` is **not** a separator (ranges such as "2019 - 2024").
7. Stray punctuation: every line (headline included) is trimmed of `, ; : - – —` and spaces at both ends, so a
   list dash ("- runs the rota"), a dangling comma or colon ("Role: — …", "Projects: ; …") or a lone "-" item never
   shows. A line left empty is dropped; a headline left empty means no shape (one paragraph). Inner punctuation
   stays ("2019 - 2024: rates, FX", "e-mail").

### Layout

Everything is centred, each line balanced (`EvenText(alignment: .center)`). Detail lines keep the caption measure
(`Theme.Photo.card + 2 × Spacing.l` = 288 pt) on every card, so a no-photo card reads as a column too. The headline
takes the row's width. A shaped description replaces 042's leading 3+-line block. An unshaped long paragraph keeps
042 as it is.

| Side | Headline | Detail lines | Gaps |
|---|---|---|---|
| Question (the description is the prompt) | `CardFont.cardFaceSmall` (title2 medium, 22 pt), `ink` | `CardFont.body` (17 pt regular), `ink` | `Spacing.m` between headline and each item |
| Answer or caption (name or photo asked) | `CardFont.body` (17 pt regular), `ink` | `CardFont.subheadline` (15 pt regular, new `CardFont`), `ink` | `Spacing.m` between headline and each item; the name is `s` above, unchanged |
| Revealed, it was the prompt | both recede to `recededInk` as today (weight transfer, spec 017 #17) | | |

Why:
- The role reads first: it gets its own line and the larger size. It is never shown through colour, since
  `secondaryInk` fails 4.5:1 at 15 pt.
- On reveal the headline is regular weight, never heavier than the name above it. Round 1 had a medium headline,
  and the critic flagged that the role outranked the name.
- With 15 pt details, three items fit under the photo without scrolling.
- `m` (16 pt) between items is about twice a wrapped line's leading, so a wrapped item never reads as two. Round 1
  used 8 pt (a ratio of 1.24), and the critic found the items blurred together.
- On the question side the headline is always `cardFaceSmall`: with details under it, 34 pt shouted.

Other requirements:
- Card style (spec 041): fonts go through `CardFont`, so typewriter and first letter apply. American Typewriter
  has one face, so its headline differs from its details by size only. Check this in QA renders.
- Dynamic Type: all text styles, and the existing scroll handles overflow.
- VoiceOver: one element that reads the **original** string (`.accessibilityElement(children: .ignore)` plus a
  label), with its punctuation and case. Existing ids (`study.front`, `study.back`) stay on the row.
- Reduce Motion: no new motion. The description prompt's reveal crossfade (`CrossFadeStack` in `personPrompt`)
  already swaps the question style for the caption style, and both are now `PersonDescriptionText`.

### iOS change (ios-engineer)

Two lines in `StudyCardView` made the proposed renders:
1. `personText`, the non-name branch: `EvenText(text, font: font, alignment: alignment)` →
   `PersonDescriptionText(text, isQuestion: isQuestion, font: font, alignment: alignment)`.
2. `personPrompt`: above the hint ("Photo and name?"), use `Theme.Spacing.xl` instead of `m` when the prompt is a
   shaped description (`PersonDescription(text).headline != nil`). With `m` the hint sat as far below as the
   items sit from each other, so it read as one more item (round 2). With `xl` the visible gap is about twice
   the item gap. For an unshaped description, `PersonDescriptionText` falls back to exactly
today's `EvenText`. Check that `backMeasure` (042's alignment probe) still measures the raw string; it only matters
for the fallback. Card list rows, the note editor and the widget are unchanged (one-line previews).

### Web change (web-engineer)

`PersonCard.svelte`: when the parsed shape has a headline, render it as a `<span class="block">`
(`text-card-small font-medium` as the prompt, `text-base` as the answer). Render one `<span class="block">` per
detail line (`text-base` as the prompt, 15 px as the answer, `ink`, `max-w-caption mx-auto`). Use
`text-center text-balance` and `mt-4` between blocks, and apply `descriptionRuns` to each line. Put an
`aria-label` with the raw string on the wrapper. Unshaped descriptions keep today's path, and `fitToWidestLine` /
`leads` apply only there. Same fixtures as the iOS renders for web-e2e screenshots.

### MCP guidance (api-engineer, small)

Agents already write this shape. Making it explicit keeps it predictable and costs nothing. In the server
instructions (`api/src/la_carte_api/mcp_server.py`, the person bullet near line 59 and the `make_cards` /
`add_people` text near line 192), after "the shortest useful description", add:
*"If more is worth keeping, write the role first, then ' — ', then details separated by '; ' (e.g. "Staff
Engineer, Payments, Oslo — owns the ledger; runs on-call"). The app shows the part before ' — ' as a headline
and each '; ' part on its own line."*
The server does no validation or rewriting.

## Renders (design-lead, 2026-12-29)

`scripts/ios-test.sh --render -only-testing:'ScreenColorTests/StudyRenders/personDescriptionShapes()'` writes
`screen-study-063-<short|dash|list>-<desc-q|name-rev|nophoto-rev>-<light|dark>-….png` with synthetic people.
Run it before and after the iOS change for QA's comparison.

## Blind A/B (design-critic, 2026-12-29)

- Round 1: current 5 / proposal 7.5. Fixed afterwards: the item gap (8 → 16 pt), full stops stripped (kept now),
  a medium headline that outranked the name (regular now), and a measure for detail lines.
- Round 2: current 4.5 / proposal 7.5. The critic said "ITERATE once for 1–2, then show the owner without
  another A/B round". Fixed afterwards: consistent end punctuation, and the hint gap.
- Not done, deliberately. Merging short ";" items back into one line when they fit: the stacked lines' uneven
  outline is the writer's structure, and merging hides it. Splitting at ":": a label reads best with its list.
- Flagged by the critic, outside this spec: on answer screens the name is the recalled answer, yet it is drawn
  receded above an `ink` description. That is the spec 017 #17 weight transfer (the prompt recedes); worth
  revisiting with the owner separately.

## Open for the architect

- ACs: the parsing cases (as the unit tests), the three sides × light/dark/forest renders, a VoiceOver label equal
  to the raw string, web parity on the same fixtures (`web/src/lib/cardText.test.ts`).
- Whether the web Cards list preview uses the shape too (proposal: no).
