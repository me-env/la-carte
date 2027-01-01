# 063 Person description layout

Status: in-progress (approved by the owner 2027-01-01; iOS implemented in `0110a6c1`, web on `feat/063-web`,
MCP wording below for api-engineer). Design notes by design-lead.
Owners: ios-engineer (done) / web-engineer / api-engineer (MCP wording only) / qa-validator
Design reference: this spec's renders (`screen-study-063-*`, below); layout base specs 014d, 042, 017 #17.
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
2. **Headline**: the text before the first spaced em dash `" — "`. Without one, the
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
6. A spaced hyphen `" - "` or spaced en dash `" – "` is **not** a separator (ranges such as "2019 - 2024" or
   "Head of Sales 2019 – 2024, Oslo").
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
(`text-card-3 font-medium` (22 px, like `cardFaceSmall`) as the prompt, `text-base` as the answer). Render one `<span class="block">` per
detail line (`text-base` as the prompt, 15 px as the answer, `ink`, `max-w-caption mx-auto`). Use
`text-center text-balance` and `mt-4` between blocks, and apply `descriptionRuns` to each line. Mark the shaped lines
`aria-hidden="true"` and add the raw string once in an `sr-only` span (AC 17). Unshaped descriptions keep today's path, and `fitToWidestLine` /
`leads` apply only there. Same fixtures as the iOS renders for web-e2e screenshots.

### MCP guidance (api-engineer, small): decided, yes

Agents already write this shape, and the app now rewards it, so the server says so once. It stays a nudge for
descriptions that are *longer than a role anyway*: the "shortest useful description" rule and the minimalist-card
rule are unchanged, so a one-role description ("Mistral CEO") is still the default. No validation, no rewriting.

Exact wording (ASCII quotes as in the surrounding text; the dash is U+2014 with a space each side):

1. `INSTRUCTIONS`, the `person` bullet (`api/src/la_carte_api/mcp_server.py` ~line 59). After
   `description (optional free text, e.g. "Mistral CEO").` insert:
   ```
   If more is worth keeping, put the role first, then " — ", then the details separated by "; "
   (e.g. "Staff Engineer, Payments, Oslo — owns the ledger; runs on-call"): the app shows the
   role as a headline and each detail on its own line.
   ```
2. `ADD_PEOPLE` prompt (~line 192), after `the shortest useful description (e.g. "Mistral CEO").` insert the same
   three lines, indented to the bullet. `ADD_PEOPLE` is a `str.format` template: the wording has no braces, keep it so.
3. The `add_notes` tool description (~line 340) is not changed (it points to the instructions).

pytest (api-engineer): `INSTRUCTIONS` and the rendered `add_people` prompt each contain
`then " — ", then the details separated by "; "`.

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

## Acceptance criteria

Parsing: one case per row, the same inputs and expected outputs in iOS `DesignSystemTests/PersonDescriptionTests`
(exists) and web `web/src/lib/cardText.test.ts` (to port). "No shape" means `headline == nil` (web: `null`) and the
text is drawn exactly as before this spec.

| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | A description of ≤ 24 characters after trimming ("Pastry chef, Lyon.") has no shape. | unit (iOS + web) |
| 2 | A description containing a line break ("Head of Sales, Oslo.\nAsk about the Q3 plan.") has no shape. | unit (iOS + web) |
| 3 | The text before the first spaced em dash `" — "` is the headline, the rest gives the details: "Head of Platform, Northern Europe, Copenhagen. — Previously ran developer relations at Contoso (2019–2024); joined Fabrikam in Sep 2025." → headline "Head of Platform, Northern Europe, Copenhagen.", details ["Previously ran developer relations at Contoso (2019–2024)", "joined Fabrikam in Sep 2025."]. | unit (iOS + web) |
| 4 | A spaced en dash `" – "` or hyphen `" - "` never splits ("Board member 2019 – 2024 at the Oslo rowing club" → no headline). | unit (iOS + web) |
| 5 | Without a dash, a text of two or more sentences has its first sentence as headline ("Product designer at Northwind, Lisbon. Leads the onboarding redesign." → "Product designer at Northwind, Lisbon." / ["Leads the onboarding redesign."]). A single sentence without a dash has no shape. | unit (iOS + web) |
| 6 | A period after a one-letter word or a listed abbreviation (Mr, Mrs, Ms, Dr, St, Jr, Sr, Inc, Ltd, Co, vs, No, Prof, approx, Dept, e.g, i.e; case-insensitive) does not end a sentence, nor does one followed by a lowercase letter ("Works with Dr. Moreau at St. Anne hospital in Lyon", "Reports to J. Smith on the platform team, Berlin" → no shape). | unit (iOS + web) |
| 7 | A headline longer than 80 characters (after trimming) means no shape. | unit (iOS + web) |
| 8 | Details are split at sentence ends and at `"; "`, in order; a colon does not split ("Works on the ledger: refunds, payouts and reconciliation; runs the on-call rota. Mentors two new hires." → 3 lines, the colon kept in the first). | unit (iOS + web) |
| 9 | Only the dash and `;` separators are removed; full stops, commas, colons, "etc." and "..." stay ("Chef, Lyon — bakes bread, cakes, etc.; teaches classes..." → ["bakes bread, cakes, etc.", "teaches classes..."]). | unit (iOS + web) |
| 10 | Every line, headline included, is trimmed of spaces and `, ; : - – —` at both ends; empty lines are dropped; a headline left empty means no shape ("Designer, Studio North: — - leads the brand work,; -; Projects: ; mentors juniors -" → "Designer, Studio North" / ["leads the brand work", "Projects", "mentors juniors"]; ":, — runs the bakery…" → no shape). Inner punctuation stays ("covers 2019 - 2024: rates, FX", "e-mail first"). | unit (iOS + web) |
| 11 | Drawn lines (`displayed`): an all-lowercase first word gets a capital ("also mentors…" → "Also mentors…"), a first word with an inner capital stays ("iOS lead" → "iOS lead."); a line not ending in `. ! ? … :` gets a closing "."; "(2019–2024) contractor?" is unchanged. | unit (iOS + web) |
| 12 | Question side (the description is the prompt, not revealed): the headline is drawn in `cardFaceSmall` and each detail in `body`, all `ink`, centred, each line balanced, `Spacing.m` (16 pt) between blocks; detail lines are at most 288 pt (web: `max-w-caption`) wide. | unit (screen test `shapedPersonDescriptionIsCentred`) + UI screenshot |
| 13 | Question side: the answer hint ("Photo and name?") sits `Spacing.xl` below a shaped description and `Spacing.m` below an unshaped one. | UI screenshot |
| 14 | Answer side (name or photo asked, revealed), with and without a photo: the name is unchanged above; the headline is `body` regular and the details `subheadline` (15 pt), `ink`, centred, detail lines within 288 pt also on a no-photo card. | unit (screen test) + UI screenshot |
| 15 | Revealing a description prompt crossfades as today; the shaped headline and details recede to `recededInk` (spec 017 #17), with no other motion. | UI screenshot |
| 16 | An unshaped description is drawn exactly as spec 042 (a 3+-line block left-aligned with an even rag, centred as a block): `personDescriptionWrapsEvenly` still passes. | unit (screen test) + UI screenshot |
| 17 | VoiceOver / screen readers read a shaped description once, as the **raw stored string** (punctuation and case as written, no added full stops or capitals), not line by line. iOS: one element with `accessibilityLabel` = raw string. Web: the raw string in an `sr-only` span and the shaped lines `aria-hidden="true"` (an `aria-label` on a generic `div` is not reliably announced). | unit (iOS: label check; web: vitest/DOM) + UI (iOS `staticTexts[raw]` exists inside `study.front` / `study.back`; web Playwright `toContainText` on the accessible text) |
| 18 | The stored text never changes: no API request carries a shaped value; the note editor, card lists, search and the widget show the raw string (card lists and the widget stay one-line previews). | UI (open the note editor on a shaped person: field shows the raw string) |
| 19 | Light and dark: all shaped text uses `ink` / `recededInk` tokens, legible in both; with the typewriter card style (spec 041) the headline is visibly larger than the details. | UI screenshots |
| 20 | Web parity: the same fixtures give the same headline and lines (rows 1–11) and the same layout (rows 12–17) on the web study screen. | unit (vitest) + web e2e screenshots |
| 21 | MCP: `INSTRUCTIONS` and the `add_people` prompt contain the wording in "MCP guidance" above; nothing else in the API changes. | unit (pytest) |

## Screens & states: QA screenshots

Fixtures: synthetic people only, the three renders' descriptions (`short` "Pastry chef, Lyon.", `dash`, `list`, as
in `StudyRenders.personDescriptionShapes`) plus `unshaped` (the one-sentence fixture of
`personDescriptionWrapsEvenly`). Each in light and dark; names `study-063-<shape>-<side>`:

| Side | Meaning | Shapes |
|---|---|---|
| `desc-q` | description is the prompt, not revealed | short, dash, list, unshaped |
| `desc-rev` | the same, revealed (receded prompt) | list |
| `name-rev` | name asked, revealed, with photo | short, dash, list, unshaped |
| `nophoto-rev` | name asked, revealed, no photo | dash, list |

Plus `study-063-list-desc-q-typewriter` (light) for row 19, and `cards-063-editor-list` (note editor, raw string) for
row 18. Web (`qa/screenshots/<run>/web/`): the same `desc-q`, `name-rev` and `nophoto-rev` for `dash`, `list` and
`unshaped`, light and dark. Full screens, never crops.

## TCA shape (iOS)

None: no State, Action or dependency changes. `PersonDescription` / `PersonDescriptionText` are pure
`DesignSystem` types used by `StudyCardView` (done in `0110a6c1`).

## API / MCP changes

No endpoint or model change, so no `APIClient` / `types.ts` / decoding change. MCP server text only (see "MCP
guidance").

## Accessibility identifiers

Unchanged. `study.front` stays on the prompt row and `study.back` on the revealed answer, on iOS and web; the
shaped text is one element inside them (row 17), so no per-line ids. `study.answerHint` and `study.photo` unchanged.

## Out of scope

- The web Cards list preview and the iOS card list rows: they keep the raw one-line preview (decided: no shape).
- The note editor, the widget, search and copy: raw string.
- Merging short `;` items back into one line, splitting at `:` (see the A/B notes).
- The receded name on answer screens (the critic's spec 017 #17 note): a separate question for the owner.
- Any new field, migration or API validation of the description.
