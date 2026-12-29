# 064 — The place card names one line

Status: ready
Owners: api-engineer ∥ ios-engineer ∥ web-engineer → code-reviewer → qa-validator
Depends on: 051 (place card), 061 Revision 3 (layout). This lands after Rev 3, on top of `feat/061r3-ios` / `feat/061r3-web`.
Feedback: owner, 2026-12-29: "Placing a station should give only 1 line, otherwise you can just see where they cross.
It can just say there are others or not but not how many."
Design reference: no new screenshot. The badge row comes from 061 (N1, N10), and the "other lines" mark from design-lead's note below.
Touches: API `transit.py` (`_place_view`, texts only), `mcp_server.py` (INSTRUCTIONS wording), `tests/test_place.py`;
iOS `StudyFeature/StudyCardView.swift` (`placeCard` badge row), `APIClient/PlaceFixtures.swift` and
`Tests/APIClientTests/InMemoryAPIClientTests.swift` (the old text front); web `components/TransitCard.svelte` (place
badge row).

## Goal
Today the Châtelet place card shows roundels 1 4 7 11 14, so the user can find it by looking for where those lines
cross instead of knowing where it is. After this change, the hidden place card shows **one** line. When the station
has more lines, a plus mark says only that there are others. The revealed card shows every line, as it does today.

## Decisions
1. **Which line: the first of `transit.lines`, the same on every review.** `transit.lines` is already in network order
   (039), so Châtelet always shows 1, Montparnasse 4 and Pont Neuf 7. We keep it fixed rather than rotating it per
   review for three reasons:
   - The scheduler grades one card. If the hint changed between reviews, the same card would be easy one day (a
     telling line) and hard the next, and that would add noise to its stability instead of measuring memory.
   - The past card (038 back swipe) and undo re-render a card after its review. A line picked from the review count
     would change under the user's eyes on the way back.
   - Nothing new goes on the wire and nothing is computed on the device: the client takes `lines[0]`. If the owner
     later wants rotation, it becomes a server field (`place.shown_line`) in its own spec, and the client change is
     one line.

   Rejected options:
   - A per-station hash. It spreads the hints across lines, but it is still fixed and much harder to explain.
   - The line with the fewest stations. It gives away more, which is the opposite of the goal.
   - Rotating per review, for the reasons above.
2. **"Other lines" is a yes/no.** If `transit.lines.count > 1`, the card shows the mark (design note). With one line
   there is no mark. The mark never shows a number, and it never gets wider or repeats as the count grows.
3. **The revealed face shows all lines:** `transit.lines` in order, in the same badge row. The first roundel is the
   one the front showed. The edge roundels on the revealed map (057 N11) are unchanged.
4. **No JSON change.** `transit.lines` keeps every line on both faces: the reveal needs them, and old clients keep
   working (they show all lines, as before). Only the text versions change (decision 5), so `APIClient`, `types.ts`
   and the decoding tests stay as they are. The fixtures that quote the text front are updated.
5. **Text versions (agents, `quiz_me`, ask-AI).** The front follows the app: one line plus "and other lines", never
   the full list. The back gains the full list, because the app's reveal shows it.
   - Châtelet: front `Place on the map: Châtelet (line 1 and other lines)`, back
     `Next to Louvre–Rivoli, Hôtel de Ville, …; lines 1 · 4 · 7 · 11 · 14`.
   - Pont Neuf: front `Place on the map: Pont Neuf (line 7)` (unchanged), back `Next to …` (unchanged, no list for a
     single line).

   `card_view` computes `front` and `back` on every request; they are not stored, so no migration is needed.
6. **MCP INSTRUCTIONS.** Change "the app shows its name and lines" to "the app shows its name and one of its lines
   (and whether it has others)".

## Design note (design-lead, binding)
**The mark** is a bare plus glyph, with no ring, fill or capsule. A ring holding "?" already means "a hidden line" on
the lines card, so a ringed mark would read as one more unknown roundel. A text such as "and other lines" would
compete with the name, and "+4" would be a count.
- iOS: `Image(systemName: "plus")`, `.font(.title3.weight(.semibold))`, `Theme.recededInk`. It sits in a
  `Theme.Station.roundelSmall` (28) square frame, centred on the roundel's vertical middle, `Theme.Spacing.s` after
  the roundel (the row's own spacing). Accessibility: `.accessibilityElement(children: .ignore)`, label "and other
  lines".
- Web: a `<span>` holding "+", `text-ink-receded font-semibold text-xl`, in a `size-7` box (centred), after
  `LineRoundel size={44}` in the same centred `flex-wrap gap-2` row, with `aria-label="and other lines"`.

**The reveal.** The row stays centred on both faces. The hidden content ("1 +") and the revealed content
("1 4 7 11 14") sit in one `ZStack` (web: one grid cell, both children at `col-start-1 row-start-1`), both centred,
and cross-fade on opacity with `Theme.Motion.standard` (web: the standard duration and easing tokens). No position
is animated: the "1" fades from its hidden spot into its revealed spot, so a re-centre under the cross-fade is
accepted. Under Reduce Motion the cross-fade stays and nothing slides or scales. The reserved one-roundel-row height
(061 N1/N10) holds the name and the map still. Wrapping beyond one row follows 061 unchanged.

**A single-line station** shows the roundel only, with no mark, on both faces, and nothing animates.

iOS needs no new `DesignSystem` component: `placeCard` composes `LineRoundel` with the glyph. If a second caller
appears, design-lead can promote it to a `TransitLinesRow` variant.

## User stories
- As the user, the Châtelet place card says "Châtelet", shows roundel 1 and a quiet "+". I follow line 1 and pick
  the right junction from memory, not from where five colours cross.
- Once it is revealed, I see 1 4 7 11 14 and learn its other lines.
- Pont Neuf (line 7 only) shows 7 and nothing else.
- As an agent quizzing by text, I ask "Where is Châtelet (line 1 and other lines)?" and grade the answer against the back.

## Acceptance criteria
| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | API: Châtelet's place card `front` is `Place on the map: Châtelet (line 1 and other lines)`, and its `back` is `Next to ` + its neighbours (051 order) + `; lines 1 · 4 · 7 · 11 · 14`. Pont Neuf's are `Place on the map: Pont Neuf (line 7)` and `Next to ` + its neighbours, with no `; lines` | unit (pytest) |
| 2 | API: Châtelet's place `transit.lines` is still the five lines in network order with their colours (JSON unchanged; 051 AC 4 test still passes) | unit (pytest) |
| 3 | MCP `INSTRUCTIONS` contains "one of its lines (and whether it has others)" and no longer contains "shows its name and lines" | unit (text present) |
| 4 | Hidden Châtelet place card (iOS and web): exactly one `study.lines.roundel`, labelled "1", and one `study.lines.more`, labelled "and other lines". No element on the card shows 4, 7, 11, 14 or a count | UI (both) |
| 5 | Hidden La Défense place card (line 1 only): one `study.lines.roundel` ("1") and no `study.lines.more` | UI (both) |
| 6 | Revealed Châtelet place card (after Show answer, a right tap or a wrong tap): five `study.lines.roundel` labelled 1, 4, 7, 11, 14 in that order, and no `study.lines.more` | UI (both) |
| 7 | Nothing moves on reveal (061 N1): the frames of `study.place.station` and `study.place` are equal ± 1 pt / px before and after the reveal, and the badge row's height is unchanged | UI (both) |
| 8 | Past card: a back swipe onto a rated Châtelet place card shows the revealed row (five roundels, no mark) | UI (iOS) |
| 9 | iOS: the place row's content is one function of `(lines, revealed)`, unit-tested with 1, 2 and 5 lines. The hidden output for 2 lines equals the one for 5 lines (first roundel + mark); 1 line gives the roundel only on both faces | unit (iOS) |
| 10 | Web: the same rule, as a `placeLines(lines, revealed)` helper or the component branch, vitest-tested as in AC 9 | unit (web) |
| 11 | The mark is drawn in `recededInk` / `text-ink-receded` in light and dark (screenshot check) and is never read as a roundel: no ring, no fill | UI (screenshot) |

## Screens & states
QA captures each shot in light and dark, on iOS and web (390 wide; web also 1280 × 800):
- `study-place-oneline-front`: Châtelet hidden, showing "Châtelet", roundel 1, the plus mark and the map.
- `study-place-oneline-revealed`: Châtelet after Show answer, showing 1 4 7 11 14.
- `study-place-oneline-single`: La Défense hidden, with one roundel and no mark.

The existing `study-place-*` shots of the hidden face (front, zoomed, loading, error, hidden-menu) change and are
re-taken. Only the affected UI test classes run locally (PlaceMapUITests, and the MarketingUITests place test that
counts roundels).

## TCA shape (iOS)
No new state, actions or dependencies, and `StudyFeature` is untouched. All the changes are in the view:
- `StudyCardView.placeCard`'s `badges:` closure stops using `TransitLinesRow(…, revealed: true, …)`.
- Instead, it shows the design note's row: `lines.prefix(1)` + the mark while hidden, all `lines` once revealed
  (`isRevealed`, so past cards show the revealed row).
- The 049 lines-map card keeps its "?" roundels: it asks for the lines and is unchanged.

## API / MCP changes
- No endpoint or JSON change (decision 4).
- `transit._place_view`: the `front` / `back` texts of decision 5.
- `mcp_server.INSTRUCTIONS`: decision 6. Spec 051 decision 9 gets a one-line note: "text front superseded by 064".
- Fixtures that quote the old text front: `ios/LaCarteKit/Sources/APIClient/PlaceFixtures.swift` (Châtelet's
  `front` and `back`), `InMemoryAPIClientTests` (`due[1].front`) and `api/tests/test_place.py::test_place_text`. The
  station-map and transit fixtures that quote `1 · 4 · 7 · 11 · 14` belong to other angles (lines, map) and stay
  unchanged.

## Accessibility identifiers
- `study.lines.roundel` (existing): one per shown roundel, labelled with its line.
- `study.lines.more` (new, iOS `accessibilityIdentifier`, web `data-testid`): the plus mark on a hidden place card
  with 2+ lines, labelled "and other lines". It is not interactive, and it is absent on single-line cards and once the
  card is revealed (iOS: hidden from accessibility while faded out; web: `aria-hidden` / not rendered).

## Out of scope
- Rotating the shown line per review, or a server-chosen line field (decision 1; a later spec if the owner asks).
- The 049 lines-map card and the 052 hidden-station map card (their fronts don't list the lines).
- Location cards (056), the cards list, and the edge roundels on the revealed map (057 N11).
- Dynamic Type and VoiceOver test passes (deferred until release).
