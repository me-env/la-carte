# 048 — A (re)learning card due within 15 s is shown now

Status: ready
Owners: api-engineer (048a) ∥ ios-engineer (048b, mock only) → code-reviewer → qa-validator
Amends: [014a](014a-notes-api.md) (servable queue and `next_due`: a (re)learning card is servable 15 s before its
due), [001](001-study.md) AC 12 (`next_due` is when the next card becomes servable, not its raw `due`),
`docs/architecture.md` (sibling burying / servable queue paragraph, done in this change). No change to 018 or 040:
their timers already fire at `next_due`, which now means "15 s before the card's due" for a (re)learning card.
Design reference: none new. Study's screens as they are (`study-card`, `study-caughtup` from the 040 QA runs).

## Goal
The owner: "when no card is due right now but the next one is due within 15 seconds, show that card straight away
instead of the 'Next card in 15 s' countdown." That card is almost always a (re)learning step the user just failed.
After this ships, Study never makes the user wait out the last 15 s of a learning step, on iOS, on the web and for
agents (MCP), with no client release.

## How it works today (code read, 2026-12-06)
- **API.** `deck._candidates` gives every non-reported card a `ready` time: `card.due` for a `learning` /
  `relearning` card (never buried), else `max(due, every sibling's hold)`. `deck._queue(now)` serves `ready <= now`
  (one per note) and returns `next_due = min(ready > now)`. That one queue backs `GET /cards/due`, MCP `due_cards`,
  `stats.due`, `stats.due_new`, `stats.next_due`, the ladder's `reviews_total` and `Note.next` (spec 028).
  `GET /cards/due?at=` (spec 040) already evaluates the queue at a later moment; MCP `due_cards` has no look-ahead.
- **iOS.** When the queue is empty Study shows "All caught up" and `study.nextDue` = `StudyView.nextDueText`
  ("Next card " + `next_due` relative, a `TimelineView` ticking every second). `StudyFeature.armAutoRefresh` sleeps
  `min(max(next_due − now, 1 s), 30 s)` then sends `.autoRefreshFired`, which promotes the `upcoming` cards fetched
  with `upcomingCards(at: next_due)` (040, synchronous) and refetches. The device never decides what is due.
- **Web (034).** Same shape: `study.svelte.ts` `armAutoRefresh` sets a timeout for `next_due` (1–30 s), then
  `refresh()`; `format.ts` `nextDueText` renders the subtitle. Plain `/cards/due?limit=`, no `at`.
- **Mock (iOS UI tests).** `InMemoryAPIClient.readyAt` mirrors the API's ready rule (`card.due` for a learning card),
  so mock UI tests see what the API would serve.

## Decisions
1. **The server decides: a (re)learning card is servable 15 s before its due.** `deck.LEARNING_LEAD =
   timedelta(seconds=15)`, named once in `deck.py`. In `_candidates.ready_at`, a `learning` / `relearning` card's
   ready time becomes `card.due - LEARNING_LEAD` (was `card.due`). Nothing else changes in the API. Because every
   number reads the same queue, `/cards/due`, MCP `due_cards`, `stats.due`, `stats.next_due`, the ladder and
   `Note.next` all move together, and no client can disagree with another.
2. **Why server-side, not a client look-ahead.** A client look-ahead (`/cards/due?at=now+15s`) would need the
   constant and the fetch change on iOS and web, would leave MCP and `/stats` (so the widget's `DeckStats.status`)
   saying "nothing due" while Study shows a card, and would serve any card due within 15 s, reviews included
   (decision 3). The server change is one line, needs no client release (installed iOS builds and the web app follow
   `next_due` already), and keeps the API the single source of truth. The constant exists on the API only; the iOS
   in-memory mock mirrors it once (`learningLead`, next to `siblingBury`), as it mirrors `SIBLING_BURY`. Web: none.
3. **(Re)learning cards only.** For these cards FSRS is unaffected: py-fsrs 6.3.3 counts elapsed time in whole days
   (`(review - last_review).days`); a learning step is 1 or 10 min after the last review, so a review up to 15 s
   earlier has `days_since_last_review == 0` either way and takes the same short-term update (same stability,
   difficulty, next step or interval); the next due is timed from the actual review, so it is 15 s earlier too (the
   interval is kept). A **review** card is different: its due is exactly `last_review + N days`, so answering it 15 s early
   makes FSRS see `N − 1` elapsed days (a 1-day review would even take the same-day short-term path). So review cards
   keep their exact due (see "Question for the owner").
4. **Scheduling logs.** `ReviewLog` stores the real `reviewed_at` and `due_before`; a log may now have
   `reviewed_at` up to 15 s before `due_before`. Nothing reads that difference: `replace_last_review` restores
   `due_before` as is, memory curves and at-risk use stability and `last_review`. No migration, no new field.
5. **Sibling hold-back.** Unchanged: a (re)learning card is still never buried, and a hold still ends at
   `min(t + 6 h, sibling.due)`, computed from the reviewed sibling's real `due`. Case: note with A (relearning, due
   `T`) and B (review, held by A until `T`). At `T − 15 s` A becomes servable, B is still held until `T`; the queue
   serves A (one card per note; a (re)learning card wins anyway). Once A is reviewed, its new due sets B's new hold
   as today. So the lead never frees a sibling early.
6. **Order.** A (re)learning card ready within the lead joins the (re)learning group, ordered by `due`, ahead of
   due reviews and new cards (spec 022 order unchanged). It matters only for MCP and a refetch; Study's batch keeps
   its order until it runs out.
7. **Ladder, counter, widget.** `stats.due` counts the card 15 s earlier; `due_new` is unchanged (the card has a
   review). `reviews_total` counts queue cards last reviewed before local midnight: a card failed today isn't one,
   so the ladder steps don't move; a card failed before midnight and due just after counts 15 s earlier, as it would
   at its due. Study's counter (`Ladder`) and the widget's `DeckStats.status` (047) both read these same `/stats`,
   so they keep agreeing: while the card is in the lead window `due ≥ 1`, so the widget shows a count, not
   "All caught up", exactly like Study shows the card. The widget's "Next at 18:40" may read one minute earlier
   when `next_due` crosses a minute boundary: accepted.
8. **Countdown edge.** If Study is caught up and the next card is a (re)learning card due in, say, 40 s, the
   subtitle counts down to `next_due` = due − 15 s ("Next card in 25 sec."). At 0 the existing timer fires
   (`armAutoRefresh` targets `next_due`), and on iOS the 040 `upcoming` answer (asked `at: next_due`, which now
   includes that card) is promoted in the same action, so the card replaces the caught-up screen with no round
   trip; the web refetches once. So the countdown never shows the last 15 s of a learning step, and the subtitle
   never shows a time under the lead for such a card. If the queue empties while a learning card is due within
   15 s, Study goes straight from the rated card to that card (it is already in `/cards/due`): no caught-up frame.
9. **Clock skew** is handled as today: a client that fires early gets an empty queue and the same `next_due` and
   re-arms (≥ 1 s); one that fires late just shows the card later.

## User stories
- As the user, I fail a card, finish the rest, and the failed card comes back without a "Next card in 12 sec."
  wait.
- As the user, caught up with a failed card coming back in 40 s, I see the countdown, and the card appears when it
  reaches zero, 15 s before the step ends.
- As an agent quizzing over MCP, `due_cards` returns that failed card right away too.

## Acceptance criteria
| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | API: with only a `relearning` card due at `now + 10 s`, `GET /cards/due` serves it, `stats.due` is 1, `stats.next_due` is null, and MCP `due_cards` returns it; same for a `learning` card | unit (pytest) |
| 2 | API: with only a `relearning` card due at `now + 20 s`, `/cards/due` is empty, `stats.due` is 0 and `stats.next_due` = its due − 15 s; `GET /cards/due?at=<that next_due>` serves it | unit (pytest) |
| 3 | API: a `review` card due at `now + 10 s` is not served; `stats.next_due` = its due (unchanged). A card held by a sibling's hold ending at `now + 10 s` is not served; `next_due` = the hold end (unchanged) | unit (pytest) |
| 4 | API, siblings: note A (relearning, due `now + 10 s`, reviewed 1 min ago) + B (review, due yesterday): the queue serves A, not B; `stats.due` counts the note once; `Note.next` = A with `ready_at` = A's due − 15 s | unit (pytest) |
| 5 | API, order: a relearning card due at `now + 10 s` comes before an overdue review and a new card in `/cards/due` | unit (pytest) |
| 6 | API, FSRS: rating `good` on a relearning card (last review 10 min before its due) at due − 10 s gives the same `stability`, `difficulty`, `state`, `step` and `due − review time` (same `rng`) as rating it at due; the log has `reviewed_at` = the review time, `due_before` = the old due; `replace_last` on it restores the old due | unit (pytest) |
| 7 | API, ladder: a card failed today and due within 15 s leaves `reviews_total`, `reviews_done`, `at_risk_*` and `due_new` unchanged versus 16 s earlier; only `due` (+1) and `next_due` change | unit (pytest) |
| 8 | `LEARNING_LEAD` is defined once in `deck.py` and used only in `_candidates`; `docs/architecture.md` states the rule | review |
| 9 | iOS mock: `InMemoryAPIClient` mirrors decision 1 (`learningLead = 15`, defined once beside `siblingBury`; `readyAt` returns `due − learningLead` for a (re)learning card): `dueCards` serves a relearning card due in 10 s and not a review card due in 10 s; `stats().nextDue` = due − 15 s for a relearning card due in 20 s; `upcomingCards(at: thatNextDue)` serves it | unit (APIClientTests) |
| 10 | iOS mock hook `LA_CARTE_RELEARN_IN=<s>`: like `LA_CARTE_DUE_IN`, but every card is `relearning`, last reviewed 10 min before its due, and the deck follows the real clock | unit (APIClientTests) + review |
| 11 | Launch with `LA_CARTE_API=mock`, `LA_CARTE_RELEARN_IN=10`: Study shows `study.front` at once; "All caught up" never appears | UI |
| 12 | Launch with `LA_CARTE_RELEARN_IN=25`: Study shows "All caught up" and `study.nextDue` starts with "Next card in" and reads ≤ 10 s; the card (`study.front`) replaces it about 10 s after launch, before the cards' due (judged on the app's reload, as `testStudy_autoRefreshAtNextDue` does) | UI |
| 13 | Launch with `LA_CARTE_DUE_IN=10` (review cards): "All caught up" with the countdown; the card shows only once its due has passed (reviews are not pulled early) | UI |
| 14 | No contract change: iOS `DecodingTests`, web `decoding.test.ts`, `scripts/web-test.sh` and every existing StudyFeature / DeckWidget unit test pass unchanged | unit |

## Screens & states
No new screen or state. QA captures, light + dark, from AC 11–12:
`study-neardue-card` (AC 11: the card shown at launch), `study-neardue-countdown` (AC 12: caught up, "Next card in
… sec."), `study-neardue-switched` (AC 12: the card after the switch).

## TCA shape (iOS)
No reducer or view change. `StudyFeature`'s timer, `upcoming` promotion (040) and `nextDueText` already act on
`next_due`. 048b touches only `APIClient/InMemoryAPIClient.swift` (`learningLead`, `readyAt`, the
`LA_CARTE_RELEARN_IN` hook) and `APIClientTests`.

## API / MCP changes
- `deck.py`: `LEARNING_LEAD = timedelta(seconds=15)` beside `SIBLING_BURY`; `_candidates.ready_at` returns
  `card.due - LEARNING_LEAD` for `LEARNING`. Update the `_candidates` / `_queue` docstrings.
- REST and MCP shapes: unchanged. `/cards/due`, `/stats`, `/notes` (`next.ready_at`) and MCP `due_cards` /
  `deck_stats` follow from decision 1. The MCP `due_cards` docstring and server instructions need no change (they
  say a (re)learning card is never held back; still true).
- All-sides contract rule: nothing to change in `api/` models, `APIClient` (beyond the mock), `DecodingTests`,
  `web/src/lib/types.ts`, `api.ts` or `decoding.test.ts`; `next_due` keeps its type and meaning "when the next card
  becomes servable".
- Web: no code change. Deploying the API is enough for the web app and for installed iOS builds.

## Accessibility identifiers
No new ones. Used by the tests: `study.front`, `study.message`, `study.nextDue`.

## Out of scope
- Review cards and sibling holds due within 15 s (decision 3; see the owner question in the backlog row).
- A client-side look-ahead, a setting for the lead, or a different lead per side.
- Web E2E for the lead: the live API has no way to seed a relearning card due in seconds; pytest (AC 1–7) covers
  the server and the web app has no code change.

## Question for the owner
Review cards whose due falls in the next 15 s (e.g. you study at the same time every day, so yesterday's cards come
due one by one while you're caught up) still show the countdown. Pulling them 15 s early too would make FSRS count
one day less for each of them (a 1-day card would be treated as reviewed the same day). Keep reviews exact (this
spec), or accept that cost?
