# 042 — Long answer layout

Status: ready
Owners: ios-engineer (042a) ∥ web-engineer (042b) → design-critic (blind A/B) → qa-validator
Design reference: `docs/design-system.md` "Line breaking" (person description as the prompt), spec 017 (#16, layout D)

## Goal
A long revealed answer reads like the long person description already does as a prompt: left-aligned, an even
rag with no stub, the block centred under its centred neighbours. Two user bug reports, confirmed on main (ab54eb5).

## Bugs (today)
1. **Basic card, 3+ line answer under a centred question.** iOS: left-aligned on the column's left edge, greedy
   wrap (lines 344/352/119 pt, last line 34 %). Web: even rag, but the block's centre sits ~30 px left of the column
   centre.
2. **Person card without a photo, description revealed** (name → description). iOS: centred in `captionWidth`
   (a caption with no photo above it): 7 narrow lines, last 48 %. Web: full column, centred, `text-balance`, with a
   notch (a line wider than the one above).

## Rules
| Case | Layout |
|---|---|
| Basic answer, 3+ lines, centred question | Left-aligned, even rag (pretty), block centred on its widest line. Width: the column, or layout D's question width when the question's widest line is ≥ 85 % of the column (iOS only; web has no layout D) |
| Basic answer under a leading (3+ line) question | Unchanged: shares the column's left edge (#16) |
| Basic answer, 1–2 lines | Unchanged: centred, balanced |
| Person description revealed, **no photo** on the card, 3+ lines | As the prompt description: left-aligned, even rag, block centred, full column |
| Person description revealed, no photo, 1–2 lines | Centred, balanced, full column |
| Person description revealed **with a photo** | Unchanged caption (centred, balanced, caption width) |

"No photo" = the card shows no photo row (`photo` field empty, or not in the card's prompt/answer rows).

## Acceptance criteria
Measured on the drawn lines (iOS: line frames from the UI test or render boxes; web: `Range.getClientRects()`).
Tolerances: centre ±4 pt/px. Column = the card text column (`max-w-card` on web).

| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | Basic card, centred question, synthetic back B (below) revealed at 390 pt/px wide: ≥ 3 lines, every line left-aligned on one left edge, the last line ≥ 50 % of the widest | UI (iOS + web) |
| 2 | Same card: the centre of the answer block (left edge + widest line / 2) is within 4 pt/px of the column centre | UI (iOS + web) |
| 3 | Same card, iOS, question whose widest drawn line is ≥ 85 % of the column: the answer block is no wider than that line and centred on it (layout D kept) | unit (`referenceWidth`) + UI |
| 4 | Basic card with a 3+ line question: the answer's left edge equals the question's left edge (±1), as today | UI (regression) |
| 5 | Basic card with a 1–2 line answer: centred, line widths unchanged from main (amended 2026-12-05: a wider second line is an older defect, backlog follow-up) | UI (regression) |
| 6 | Person card, no photo, name → description, synthetic description P revealed: ≥ 3 lines, one left edge, last line ≥ 50 % of the widest, block centre within 4 pt/px of the column centre, block wider than iOS `captionWidth` (uses the full column) | UI (iOS + web) |
| 7 | Person card, no photo, short description ("Audio lead, North Radio.") revealed: 1–2 lines, each centred (line centre within 4 of the column centre), no line wider than the one above | UI (iOS + web) |
| 8 | Person card **with** a photo, description revealed: unchanged caption (centred, balanced, within caption width), same line breaks as on main | UI (regression) |
| 9 | Line-breaking rules still hold on cases 1 and 6: breaks only at spaces, no line starts with a dash or a number cut from its word, no overflow, text unchanged | UI (web: `person-lines.spec.ts` checks; iOS: `StudyLineBreakUITests`) |
| 10 | Light and dark, iPhone 17 Pro and web 390 × 844 + 1440 × 900 | UI |

Synthetic texts (never real card content):
- **B** (basic back, front "Platform repo?"): "The shared configuration repository and build system that owns service routes, releases, and cluster settings."
- **P** (person, no photo, name "Lise Moreau"): "PRX (radio side). Head of audio/video distribution projects, North Radio group. Main scoping contact: ingest workflow, SFTP drop to the partner portal; entry point for the named radio tech contact (compliance referent still TBD)."
- Layout D question (AC 3): "Which internal tool owns the service routes and the release settings?" (or any 2-line front whose widest line is ≥ 85 %).

## Implementation
**042a iOS** (`StudyFeature/StudyCardView.swift`, `DesignSystem/` only):
- Basic answer: when `answerAlignment == .leading` **and** `promptAlignment == .center`, draw the back with
  `EvenText(text, font:, alignment: .leading)` instead of `Text` + `.placed(.leading…)`. Offer it the column, or
  `answerWidth` (layout D) when set; EvenText centres its block in the width offered. The edit field (`editing ==
  .back`) keeps today's layout. Under a leading question nothing changes.
- `personText`: a revealed, non-prompt description on a card with no photo row uses the prompt rules: drop the
  `captionWidth` frame; `EvenText(.leading)` when it measures 3+ lines, else `EvenText(.center)`. Reuse the existing
  line measure of the prompt description; add a measure for the revealed one only if needed. With a photo: unchanged.
- Unit tests: the alignment/width decisions as pure static functions (e.g. `answerUsesEvenText(question:answer:)`,
  `descriptionWidth(hasPhoto:isQuestion:)`).

**042b web** (`web/src/` only):
- `CardFace.svelte`: a leading answer under a centred question is centred as a block the way `PersonCard` centres
  its leading prompt description (`text-left`, even rag, the paragraph centred in the column). If the box stays
  wider than its widest line (the ~30 px offset), shrink it to the widest line (measure with `Range.getClientRects`
  in the existing `ResizeObserver` effect) so AC 2 holds. Under a leading question: unchanged.
- `PersonCard.svelte` `descriptionClass`: when not the prompt and the card shows no photo, use the prompt branch
  (measure lines for it too: `leads` → `max-w-card text-left text-balance`, else centred balanced). With a photo:
  unchanged. Keep `descriptionRuns` and `paragraphs`.
- vitest for any new pure helper in `lib/cardText.ts`.

No API, MCP or `types.ts` change.

## Design system (design-lead)
`docs/design-system.md` "Line breaking" table, after 042 lands:
- Row "Card text, leading (3+ lines)" → split: **under a centred question** (basic answer): iOS `EvenText(alignment:
  .leading)`, web `text-left` even rag, block centred on its widest line; **under a leading question / leading
  question itself**: default `Text` / `text-pretty`, on the column's left edge (#16).
- Row "Person card description, prompt (3+ lines)" → "Person card description, prompt or revealed without a photo".
- Row "Person card description, caption" → "…, caption (under a photo)".

## Process
042a ∥ 042b → code-reviewer → **design-critic blind A/B**: for each case (B under a centred question; P revealed
without a photo; each on iOS and web, light), renders of main and of the branch, unlabelled and in random order,
rated; ship only if the branch wins → qa-validator (extends `StudyLineBreakUITests` and `web/e2e/person-lines.spec.ts`,
synthetic cards added in the tests).

## Screens & states
Screenshots (light + dark): `study-basic-long-answer`, `study-basic-long-answer-layoutD`,
`study-person-nophoto-description-long`, `study-person-nophoto-description-short`,
`study-person-photo-description` (regression); web the same with the `web-` prefix at 390 and 1440 wide.

## TCA shape (iOS)
View only: no State, Action or dependency change in `StudyFeature`.

## Accessibility identifiers
Existing: `study.front`, `study.back`, `study.answerHint`. No new ones.

## Out of scope
- Basic card 3+ line **questions** (still on the left edge; backlog 118 asks the user).
- The caption under a photo, station cards, the widget, the edit field's layout.
- Backlog 118 follow-ups (EvenLines doc/stub base, `descriptionRuns` caps).
