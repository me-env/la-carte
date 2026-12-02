# 038 — Swipe back to a rated card and change its rating

Status: ready
Owners: api-engineer (038a) ∥ ios-engineer (038b) ∥ web-engineer (038c), each coding against the contract below →
code-reviewer → qa-validator. Built on 037 (branch `study-latency`).
Touches: `api/` (`models.py`, `db.py`, `deck.py`, `rest.py`, `mcp_server.py`, `analytics.py`),
`ios/LaCarteKit/Sources/{APIClient,ActivityClient,StudyFeature}`, `web/src/{lib,state,components}`,
`docs/architecture.md` and `docs/design-system.md` (done in this change). Closes backlog #10 (undo last rating).
Design reference: the system navigation pop (any UIKit/SwiftUI `NavigationStack` back swipe, e.g. Settings › General
→ Settings) for the gesture and its motion; Study's own revealed card and rating row (`study-card-revealed`) for
the revisited card.

## Goal
The user rated a card "Got it" but meant "Forgot". They swipe from the left edge, exactly like going back in any
iPhone app, and the card they just rated slides back in, answer shown, with the rating they gave. They pick another
rating: the card is rescheduled as if only that rating had ever been given, and they are back where they were. The web
app gets the same with a Back button and the `B` key.

## User stories
- As the user, I swipe back from the left edge and see the card I last rated, with its answer and the rating I gave.
- As the user, I keep swiping back through the cards I rated in this session, one per swipe.
- As the user, I tap another rating on a past card: my wrong rating disappears from my history and the schedule is
  fixed; I land back on the card I was studying (or "All caught up").
- As the user, I look back without changing anything: swiping forward (or tapping the rating I already gave) changes
  nothing.
- As a VoiceOver user, I reach the same through accessibility actions ("Previous Card", "Next Card", the escape
  gesture).
- As an agent quizzing the user, when they say "no, I meant hard", I replace the review with `review_card(...,
  replace_last=true)`.

## Decisions
1. **How far back: every card rated in this study session, one per swipe** (newest first), up to the last 100. One
   step only would miss the common "I noticed two cards later" case; a session stack costs the same (an array and an
   index). The session is the app's lifetime in memory: cleared on relaunch, sign-out and `unauthorized`; kept across
   background/foreground, deck edits and caught-up. A card rated twice in the session (a relearning step came due)
   keeps only its latest entry, since only a card's latest review can be replaced (decision 6).
2. **Native gesture, not a NavigationStack.** Study is the root screen (no navigation stack) and every rating already
   has its own transitions, so the stack is not modelled as navigation. The view adds a left-edge
   `UIScreenEdgePanGestureRecognizer` (through `UIGestureRecognizerRepresentable`) and drives a pop-style transition
   itself: the content below the top bar (card + rating row, or the caught-up content) follows the finger to the right
   with the system's left-edge shadow; the previous card sits underneath, starting 30 % of the width to the left and
   reaching 0 as the top layer leaves, under a dimming that fades out (UIKit's pop). Release commits past half the
   width or on a rightward flick (≥ 300 pt/s), otherwise it animates back; no bounce (`.smooth` / an interactive
   spring with 0 bounce). The top bar stays put; its centre slot cross-fades on commit. A right-edge pan on a past
   card is the mirror (the newer screen slides in from the right over the past card): one step forward.
   Reduce Motion: the same gesture cross-fades the two layers with the finger instead of sliding them.
3. **What a past card shows**: its front and back, revealed layout (question receded), not editable, no report/ask
   menu. The rating row echoes the given rating on its side exactly like a held drag's armed echo (spec 019: that
   side reads the grade, semibold; the other side secondary). The top bar's centre slot reads **"Rated Got it"**
   (`Rated <title>`, the row's titles: Forgot / Hard / Got it / Easy) instead of the counter.
4. **Changing the rating** on a past card: the row's button on the other side, or a drag (which grades with all four,
   as on a live card), sends the re-rate. Tapping the button on the given rating's side, or a drag released on the
   given rating, **keeps** it: no request, back to the live screen. A drag released in the dead zone does nothing.
   While the re-rate is in flight nothing else can be done on Study (buttons, drag, back/forward off). On success the
   entry's rating becomes the new one (swiping back again shows it), the live screen comes back with the forward
   transition (animated, not interactive), and the queue reloads (`fetchQueue`, no step notice): the re-rated card may
   now be due (e.g. Forgot → due in a minute) or no longer due. The visible live card stays first while the server
   still serves it (existing rule).
5. **Failures**: network or 5xx → stay on the past card, notice "Couldn't change the rating" (counter slot, like
   "Couldn't send the report"), retry by rating again. 404 or 409 (card deleted, or the review can no longer be
   changed) → the entry leaves the stack, back to the live screen, same notice. 401/403 → `unauthorized` like a
   failed review (history cleared).
6. **Server: replace in place, scheduled from the stored prior state.** `ReviewLog` gains the rest of the card's FSRS
   state before the review (`state_before`, `step_before`, `difficulty_before`, `due_before`; `stability_before` and
   `last_review_before` exist since 021). `deck.replace_last_review` restores those fields onto the card, applies the
   new rating with `review_datetime` = the review's original `reviewed_at` (the same `_balanced_due`, with that time
   as `now`), and **updates that `ReviewLog` row in place**: `rating` and `confidence` change, `reviewed_at` and the
   `*_before` fields stay. So `review_history`, `struggling_cards`, `/stats` (`reviewed_today`, ladder, streak),
   `/cards/curves` and sibling burying see one review, at its original time, with the new rating; nothing is
   double-counted and a re-rate after midnight doesn't move the review to another day.
7. **Limits** (else 409 `{"detail": "This review can no longer be changed"}`): only the card's **latest** review;
   it must be **at most 24 h old** (`deck.REPLACE_WINDOW`); it must have been recorded after this change
   (`due_before` not null; older rows can't be restored); over REST, the request's `reviewed_at` must match that
   latest review within 1 s (the app sends the `last_review` of the card it got back from its rating), so a review
   someone else added since (an agent's quiz, another device) is never overwritten. A missing card is 404.
8. **MCP**: no new tool. `review_card` gains `replace_last: bool = False`; true replaces the card's latest review
   under decision 7's limits (no `reviewed_at` check: the agent is correcting what it just sent). Its docstring and
   the server instructions' quiz paragraph say when to use it.
9. **Analytics (036/037)**: a replace emits **`review_replaced`** `{rating, previous_rating, source, duration_ms}`
   (not `review_rated`, which would double count ratings). `Server-Timing` and the `la_carte_api.http` line cover it
   as any request (`PUT /cards/{card_id}/review`). The app does **not** measure a re-rate as `study_latency` (the
   next screen is already loaded; it would skew the 037 numbers); a back swipe drops a pending 037 measure.
10. **Activity log (029)**: one new kind **`rerated`**, logged when the re-rate is sent (029's timing rule), card =
    the re-rated card, `data` `{rating, previous_rating, input: "button"|"drag"}`. A failed re-rate logs
    `api_error {request: "rerate", …}`. Going back, going forward and keeping log nothing; the revisited card logs no
    `card_shown`, and coming back to the live card logs one only if the live card changed (existing rule).
11. **Web (`/app`)**: same model in the study store. A `B` key and a Back icon button (`study.previous`,
    `arrow.uturn.backward`, label "Previous card", in the top bar left of the centre slot, shown only when there is an
    older card to go to) step back one card; `Esc` returns to the live card; the rating keys/buttons on a past card
    follow decision 4 (the given rating's key/button keeps, another re-rates). Transition: the past card fades in
    (`motion-safe:`), no slide. No browser-history entries.

## API / MCP changes
- **Migration** (`db._migrate`, like 021's columns): nullable `reviewlog.state_before INTEGER`,
  `step_before INTEGER`, `difficulty_before REAL`, `due_before DATETIME`, added in place; rows from before read NULL.
  `deck.review_card` writes all six `*_before` fields from the card before scheduling (`due_before` always set, also
  for a new card).
- **REST**: `PUT /cards/{card_id}/review` — replace the card's latest review.
  Request: `{"rating": "again"|"hard"|"good"|"easy", "reviewed_at": "2026-12-02T09:14:03.120Z", "confidence"?: 0–1}`
  (`ReviewReplace`: `ReviewCreate` + `reviewed_at`, ISO 8601 with offset). Response 200: the rescheduled `Card`
  (same schema as `POST`). Errors: 404 card not found; 409 decision 7; 422 validation. No new response type.
- **MCP**: `review_card(card_id, rating, confidence=None, replace_last=False)`; with `replace_last=true` the tool
  error on decision 7 carries the same message. Docstring adds: "`replace_last=true`: the user meant another rating
  for the review you just recorded: the card is rescheduled as if only `rating` had been given then, and that review's
  rating is replaced (history shows only the new one). Only the card's latest review, within 24 h." Instructions
  (quiz paragraph): "If the user corrects a rating, call `review_card` again with `replace_last=true`."
  `review_history` docstring: "A corrected rating shows only its new value."
- **PostHog**: new event `review_replaced` (decision 9).
- **iOS contract**: `APIClient.rerate: (Card.ID, Rating, _ reviewedAt: Date) async throws -> Reviewed` (`PUT`, body
  `rating` + `reviewed_at` ISO 8601 with fractional seconds; `serverMs` from `Server-Timing` as 037). `InMemoryAPIClient`
  keeps each card's state before its last review and restores it, then applies its naive scheduling; no prior review
  → `APIError(409)`. `Activity.rerated(cardID:rating:previousRating:input:)`, kind `rerated`; `Activity.Request`
  gains `rerate`. No new decoded type (`DecodingTests` unchanged: the response is `Card`); `APIClientTests` covers
  the request.
- **Web contract**: `api.rerate(id, rating, reviewedAt)` → `PUT` with `{rating, reviewed_at}` → `Card`. `types.ts`
  unchanged (no new response shape); `decoding.test.ts` unchanged; the request is covered where `api.review` is.

## Acceptance criteria
| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | A review writes `state_before`, `step_before`, `difficulty_before`, `due_before` equal to the card's fields before it (new card: learning, step 0, nulls, its due); the migration adds the four columns to an old DB without touching rows, idempotently | pytest |
| 2 | Replace = only the new rating: card A reviewed `good` at t then replaced with `again` at t+5 min ends with exactly the FSRS fields (state, step, stability, difficulty, due, last_review = t) of the same card reviewed once `again` at t in a copy of the deck taken before the first review (same seeded rng); the same for a new card and for a review-state card whose interval goes through `_balanced_due` | pytest |
| 3 | After that replace, `review_history(card_id=A)` lists one entry, rating `again`, `reviewed_at` = t; `struggling_cards` counts A once with `again: 1`; `/stats` `reviewed_today`, `streak`, `reviews_done`, `at_risk_done` equal those before the replace; `/cards/curves` shows A's review as `again`. Replacing `again` with `good` removes A from `struggling_cards` | pytest |
| 4 | `PUT /cards/{id}/review` returns 409 with the decision 7 message when: the card has no review; the latest review is 24 h + 1 s old; it predates this change (`due_before` null); `reviewed_at` differs from the latest review by > 1 s (a second review was added since). 404 for an unknown or deleted card, 422 for a bad rating. A 409 changes nothing (card and log identical) | pytest |
| 5 | MCP `review_card(..., replace_last=true)` replaces as AC 2 and returns the card; with nothing replaceable it errors with the decision 7 message; without the flag it records a new review as before | pytest |
| 6 | Key set: a replace emits one `review_replaced` with `rating`, `previous_rating`, `source` (`ios` / `web` / `mcp`) and integer `duration_ms`, and no `review_rated` | pytest |
| 7 | iOS reducer: after rating card 1 (`good`) and card 2 (`again`), `backSwiped` shows card 2 with given rating `again`, a second `backSwiped` card 1 (`good`), a third does nothing; `forwardSwiped` steps toward the live card, then to live; the live card, its reveal and the queue are untouched throughout, and no request is sent | unit (TestStore) |
| 8 | iOS reducer: on a past card `ratingTapped(.good)` when the given rating was `.again` sends `rerate(card, .good, card.lastReview)`; on success the entry reads `.good`, Study is back on the live screen and the queue reloads (no step notice); `ratingTapped` on the given rating's side and a drag released on the given rating send nothing and return to live; a drag released on another grade re-rates with it | unit |
| 9 | iOS reducer: a re-rate failing with a URL error keeps the past card with notice `rerateFailed`; 404/409 removes the entry, returns to live, same notice; 401 goes to `unauthorized` and clears the history; while a re-rate is in flight, ratings, drags, back and forward do nothing | unit |
| 10 | iOS reducer: back is off while editing, while a rating or report is in flight, during a drag, and in `loading`/`empty`/`offline`/`notSetUp`; from `caughtUp` it shows the last rated card; a card rated again keeps only its latest entry; the stack keeps the last 100; sign-out clears it | unit |
| 11 | iOS activity: a re-rate logs `rerated {rating, previous_rating, input}` for the card, then nothing on success; a failure logs `api_error {request: rerate}`; back/forward/keep log nothing; a re-rate logs no `study_latency`; `backSwiped` while a 037 measure is pending drops it (no `study_latency` follows) | unit (activity spy) |
| 12 | `Activity.rerated` encodes kind `rerated`, the card id and exactly `{rating, previous_rating, input}`; `APIClientTests`: `rerate` sends `PUT cards/<id>/review` with `rating` and `reviewed_at`, and reads `serverMs` | unit |
| 13 | UI: rate the first mock card Got it, then a left-edge swipe (from x = 0 to 70 % of the width) shows that card's front and back, the row reads "Got it" semibold, `study.rated` reads "Rated Got it" | UI |
| 14 | UI: a short slow left-edge drag (to 20 %, released slowly) leaves the live card in place; a swipe that starts 40 pt inside the card does not go back (it is a rating drag) | UI |
| 15 | UI: on the past card, tap `study.rate.again`: back on the live card; swipe back again: `study.rated` reads "Rated Forgot" | UI |
| 16 | UI: from the past card a right-edge swipe returns to the live card unchanged (same front, counter back); tapping `study.rate.good` on a card rated Got it returns to live without a change | UI |
| 17 | UI: rate the last mock card → "All caught up"; a left-edge swipe shows that card with "Rated …"; re-rating it Forgot returns to Study with the card due again (mock: due in 10 min → still caught up, `study.nextDue` shows the sooner time) | UI |
| 18 | UI (VoiceOver path): `study.card` offers the accessibility action "Previous Card"; `study.pastCard` offers "Next Card" and the rating actions; performing "Previous Card" shows the past card | UI |
| 19 | Live (`e2e.sh`): rate a card Got it, swipe back, rate Forgot; `GET /activity` has `rated` then `rerated {rating: again, previous_rating: good}`; MCP `review_history(card_id)` lists one review, `again` | UI (live) |
| 20 | Web: after rating a card, `study.previous` appears; clicking it (or `B`) shows the card with `study.rated` "Rated Got it"; clicking `study.rate.again` sends `PUT` and returns to the live card; `Esc` and the given rating's key return without a request; `?` lists `B` "Previous card"; `study.previous` is absent before any rating | vitest + Playwright |
| 21 | Existing Study tests (iOS, web) pass with only mechanical changes (`reviewResponse` carrying the rating) | unit / vitest |

## Screens & states
Light + dark, mock deck:
- `study-revisit`: a past card after a back swipe (front + back, row echo, "Rated Got it").
- `study-revisit-caughtup`: the last card revisited from "All caught up".
- `study-backswipe-midway`: the transition frozen at 40 % (DEBUG launch argument `-backSwipePreview 0.4`, like
  `swipePreview`): live card shifted right with its shadow, past card underneath at −18 %, dimmed. For design review.
- `study-rerate-failed`: the past card with "Couldn't change the rating" (mock: DEBUG `-rerateFails 1`).
- Web: `web/study-revisit` (phone and ≥ 1024 px).
No-regression: `study-card`, `study-card-revealed`, `study-caughtup` unchanged.

## TCA shape (iOS)
- Module: `StudyFeature` (unchanged composition). `APIClient`: `rerate`. `ActivityClient`: `rerated`, `Request.rerate`.
- State (new):
  - `history: [Rated]` (oldest → newest, ≤ 100), `struct Rated: Equatable { var card: Card; var rating: Rating }`.
  - `revisiting: Int?`: index into `history` of the card shown; nil = the live screen.
  - `isRerating: Bool`.
  - Computed: `revisited: Rated?`; `canGoBack` (phase `studying` or `caughtUp`, no edit, not `isReviewing` /
    `isRerating`, no drag, no menu, and an older entry exists); `canGoForward` (`revisiting != nil`, not
    `isRerating`); `canRerate` (same as `canGoForward`). `canRate` / `canReport` gain `revisiting == nil`. `rowEcho`
    while revisiting with no drag: `RowEcho(rating: revisited.rating, isArmed: true)`.
  - `Notice.rerateFailed` ("Couldn't change the rating").
- Actions:
  - View: `backSwiped`, `forwardSwiped` (gesture committed, or accessibility action). `ratingTapped`,
    `swipeChanged`, `swipeEnded` keep their names and route to keep/re-rate while revisiting (decision 4).
  - `reviewResponse(Result<Reviewed, any Error>, rating: Rating)` (gains the rating, to append the entry on success).
  - `rerateResponse(Result<Reviewed, any Error>, cardID: Card.ID, rating: Rating)`.
- The gesture's progress is view state (`@State`/`@GestureState`); only the commit reaches the reducer. The past card
  layer sends no `cardAppeared`. Sign-out / `unauthorized` / `notSetUp` clear `history` and `revisiting`.
  `autoRefreshFired` / foreground refetch also wait for `!isRerating`.
- Dependencies: `apiClient`, `activity` (unchanged set).
- Delegate actions: none.

## Accessibility identifiers
- `study.pastCard`: the revisited card's container (its `study.front` / `study.back` / `study.rate.*` keep their ids;
  at rest only the visible layer is in the accessibility tree).
- `study.rated`: the top bar's "Rated <title>" text while revisiting.
- Accessibility actions: "Previous Card" on `study.card` and on the caught-up content when `canGoBack`, and on
  `study.pastCard` when an older entry exists; "Next Card" on `study.pastCard`; the escape gesture
  (`accessibilityAction(.escape)`) on `study.pastCard` returns to the live screen. The rating actions on
  `study.pastCard` follow decision 4. VoiceOver focus moves to `study.pastCard` on back.
- Web: `study.previous` (button; `study.back` already names the revealed answer), `study.rated`, `study.pastCard`.
- The re-rate failure uses the existing non-step notice id (`study.reportNotice`).

## Phases (all three start now, in parallel worktrees branched from `rerate`; the contract above is fixed)
- **038a, api-engineer** (`api/**`): columns + migration, `deck.replace_last_review`, `PUT`, MCP flag + texts,
  `review_replaced`. Deployable alone.
- **038b, ios-engineer** (`APIClient/**`, `ActivityClient/**`, `StudyFeature/**`): state/actions, edge-pan
  representable + pop transition, in-memory `rerate`, DEBUG `-backSwipePreview` / `-rerateFails`. Codes against
  the in-memory client.
- **038c, web-engineer** (`web/**` except `e2e`): store, `B`/`Esc`, `study.previous`, `api.rerate`, `?` sheet row,
  web-app.md §4 key row.
- **QA** after all three merge: XCUITest ACs 13–18 (mock), 19 (live), Playwright AC 20; screenshots above.
  design-critic looks at `study-backswipe-midway` and `study-revisit` against a system back swipe before the user sees it.

## Out of scope
- Going back to cards rated in an earlier app session (the API allows 24 h; the app keeps only its session).
- Undoing a report, an inline edit, or a broken-photo skip; editing or reporting a past card.
- A visible back button on iOS (the gesture + accessibility actions are the iOS idiom); browser-history entries or a
  forward-one-step key on the web.
- Changing a rating from the deck/card list, or replacing anything but a card's latest review.
- Measuring re-rate latency.
