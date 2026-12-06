# 047 — Widget count = Study's counter

Status: ready
Owners: ios-engineer → qa-validator
Amends: [007](007-widget.md) AC 16 / VoiceOver, [024](024-streak-widget.md) decision 9 and AC 9, 14; closes the
widget line of [021](021-new-cards-per-day.md) "Out of scope" (backlog #49)
Design reference: `docs/design/renders/024/streak-widget-v3.png` (layout unchanged; only the words change)

## Goal
The widget's number and its words always match what Study's top bar says at the same moment: "8 at risk",
"8 to review", "6 new", or "All caught up". Today they can disagree.

**The bug (user report, 2026-12-06).** Widget "16 to review", app "8 to review". `/stats` then: `due` 16,
`due_new` 8, `reviews_total` 9, `reviews_done` 1, `at_risk_total` 0, `new_today` 0, `milestone` 15. The widget
shows 024's `toReview` = (16 − 8) + min(8, 15) = 16, reviews and new cards together. Study shows the ladder's
current step (021 v3), Reviews: 9 − 1 = **8 to review**. The new cards come after, as their own step.

## Decisions
1. **One computation.** `Ladder` (today `StudyFeature/Ladder.swift`, internal) moves unchanged to the `APIClient`
   module (`APIClient/Ladder.swift`) and becomes `public`. `APIClient` already owns `DeckStats` and is the one module
   both `StudyFeature` and `DeckWidget` depend on, so no new module and no new dependency. The unit strings
   ("at risk", "to review", "new") exist only there.
2. **What the widget shows**, a new `DeckStats.status` next to `Ladder` in `APIClient`, from `/stats` alone,
   first match wins:

   | # | Condition | `status` | Small status line | Medium hero / detail |
   |---|---|---|---|---|
   | a | `total == 0` | `.empty` | "No cards yet" | "No cards yet" / "Ask your agent to add some" |
   | b | `due == 0` | `.caughtUp` | "All caught up" | "All caught up" / "Next at 18:40" (unchanged) |
   | c | `Ladder(stats:).counter` = (n, unit) | `.count(n, unit)` | "8 at risk" / "8 to review" / "6 new" | "8" / "at risk" … |
   | d | otherwise (every step done, cards still due) | `.count(due, "to review")` | "3 to review" | "3" / "to review" |

   - Row b before c: `due == 0` is exactly when Study is caught up (`due` = `len(queue)`, the queue `/cards/due`
     serves), and Study hides its counter then. So a ladder step left open by a buried card (021 decision 5.1, edge)
     never shows as "1 at risk" on the widget while the app says "All caught up".
   - Row d mirrors Study's fallback "{cards in the loaded batch} to review". When the ladder has no current step,
     `due_new` is 0 (a new step is open as long as new cards are due), so `due` counts the same cards as the batch
     (they differ only above Study's batch cap of 100, accepted as in 024 decision 9).
   - `DeckStats.toReview` is deleted (its only users are the widget and one decoding test).
3. **Study uses the same type.** `StudyView.counterValue` stays `store.ladder?.counter ?? (store.cards.count,
   "to review")`: same `Ladder`, now imported from `APIClient`. Study keeps the batch count in its fallback because
   it may have cards before it has stats.
4. **Freshness: no new mechanism.** The widget fetches `/stats` itself (`DeckWidgetProvider`, its own token, spec
   030c) and reads nothing the app computed. It can lag the app only when:
   - the app is open: the widget isn't visible, and the app reloads every timeline when its scene goes to
     `.background` (`AppView`, 007 AC 21), so the Home Screen fetches the post-rating `/stats`;
   - time passes (a review falls due, local midnight, an agent adds cards): the existing refresh, at most 30 min,
     at local midnight, and at `next_due` when caught up (007 AC 21);
   - the fetch fails: the widget shows its last fetched stats (`widget.lastStats`, 007 AC 20) through the same
     `status`, so it shows the counter Study showed when that fetch happened. No staleness marker (unchanged).
   Writing the app's own `/stats` into `widget.lastStats` after each rating would only help when the widget's fetch
   fails right after the app backgrounds; not worth a new dependency in `StudyFeature` (out of scope).
5. **No visual change.** Same fonts, colours, layout and pink rule as 024 (the widget's number stays `ink`, not
   Study's pink). Only the number and the unit words change.

## User stories
- As the user, the widget and the app's top bar always say the same thing: if the app says "8 to review", so does
  the widget.
- As the user back from a break, the widget says "8 at risk", like the app.

## Acceptance criteria
| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | `Ladder` lives in `APIClient` (public); `StudyFeature` has no `Ladder.swift`; `LadderTests` move to `APIClientTests` unchanged and pass; `StudyLadderTests` and every other StudyFeature test pass unchanged | unit + review |
| 2 | `DeckStats.status`, the user's report: `due 16, due_new 8, reviews 1/9, at_risk 0/0, new_today 0, milestone 15` → `.count(8, "to review")` | unit |
| 3 | `status` for 021's five mockup states (021 "Mockup states" table, with `due` set ≥ 1) equals their counter: "8 at risk", "22 to review", "6 new", "11 new", "8 to review" | unit |
| 4 | `status` rows a, b, d: `total 0` → `.empty`; `due 0` with an open at-risk step (at risk 13/14) → `.caughtUp`; every step done (`reviews 5/5, due_new 0, new_today 0`) with `due 3` → `.count(3, "to review")` | unit |
| 5 | No drift: for every fixture of AC 2–3, `Ladder(stats:).counter` (what Study's top bar shows) equals `status`'s count and unit; for AC 4 row d, Study's fallback with a batch of `due` cards gives the same text | unit (APIClientTests, one parameterised test) |
| 6 | `DeckWidgetEntry.statusText` (small line, and the lowercased VoiceOver part) is "No cards yet" / "All caught up" / "{n} {unit}", from `status` only. The medium hero shows `n` and the detail line shows `unit` in case c/d; a/b unchanged | unit (DeckWidgetTests) |
| 7 | VoiceOver reads e.g. "9-day streak, today still to do, 8 at risk"; "…, 6 new"; "3-day streak, studied today, all caught up" | unit (`accessibilityText`) |
| 8 | Unavailable, signed out, refresh policy and the cache fallback are unchanged; a cached stats renders through `status` like a fresh one (`Content.make(.failure, cached:)` then `statusText` = the cached ladder's counter) | unit |
| 9 | Fixtures (`DeckWidgetEntry.scenarios`) carry realistic ladder fields: every scenario with `due > 0` gets `reviewsTotal`/`reviewsDone`; `eightHundred` becomes `due 64, due_new 60, new_today 14, reviews 0/4` → "4 to review" (was 5). Three scenarios are added: `atRisk` (at risk 6/14, reviews 6/52, due 86, due_new 40 → "8 at risk"), `report` (the user's stats → "8 to review"), `newStep` (reviews 52/52, due 40, due_new 40, new_today 9 → "6 new") | unit + review |
| 10 | Gallery and `WidgetRenders` show the new scenarios in both families, light / dark / forest; the longest line ("999 to review") still fits on one line in small at the default text size | UI (gallery screenshots) + renders |
| 11 | Docs: `docs/architecture.md` ladder paragraph says `Ladder` lives in `APIClient` and drives Study's counter and the widget; `docs/design-system.md` Widget section names the status line as "Study's counter" | review |

## Screens & states
Layout unchanged (024 "Screens & states"). The small status line / medium hero + detail per `status` row, see
decision 2.

Screenshots QA must capture (gallery, light + dark + `-theme forest`, cropped by `widgetGallery.tile.<id>`):
`widget-small-atRisk`, `widget-medium-atRisk`, `widget-small-report`, `widget-medium-report`,
`widget-small-newStep`, `widget-medium-newStep`, plus `widget-small-eightHundred` (now "4 to review") and the
existing `widget-small-three` (caught up) and `widget-small-zero` (empty) as regression. Forest names end in
`-forest`.

## TCA shape (iOS)
No reducer change. `StudyFeature.State.ladder` keeps its type (`Ladder`, now `import APIClient`).
- `APIClient/Ladder.swift`: `Ladder` moved, `public` on the type, `init(stats:)`, `Row`, `current`, `rows`,
  `counter`, `notice(after:)`.
- `APIClient/Ladder.swift`, next to it:
  ```swift
  public enum DeckStatus: Equatable, Sendable { case empty, caughtUp, count(Int, unit: String) }
  extension DeckStats { public var status: DeckStatus }   // decision 2
  ```
  `toReview` removed.
- `DeckWidget`: `statusText`, `hero`, `detail` switch on `stats.status`; nothing else changes.

## API / MCP changes
None. `/stats` already returns every count used (021).

## Accessibility identifiers
No change. New gallery tiles use the existing pattern: `widgetGallery.tile.atRisk`, `widgetGallery.tile.report`,
`widgetGallery.tile.newStep`.

## Out of scope
- The app writing its `/stats` to `widget.lastStats` after each rating; a "stale" marker on the widget.
- Pink on the widget's number, the ladder's progress (n/total) or popover rows on the widget.
- Lock Screen widgets (backlog #14): when specced, they reuse `DeckStats.status`.
- The web app (no widget; its own counter follows 021 already).
