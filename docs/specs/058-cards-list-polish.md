# 058 — Cards list polish: gap under the search bar, a loading cue, a clean search close

Status: ready
Owners: ios-engineer → code-reviewer → qa-validator (design-critic looks at the close recording)
Design reference: docs/design/reference/04-list-dark.jpg (the list); Apple Mail / Files search with scopes (the
system scope bar, spec 045).
Touches: iOS `DeckFeature/{DeckFeature,DeckView}.swift`, `ActivityClient/Activity.swift` (one field), unit tests;
QA `LaCarteUITests/DeckUITests.swift`. No API change. Docs: spec 029's `deck_loaded` row (done in this change).
Also (decision 5): the basic-note filter label "Questions" → "Q&A" on iOS (`DeckFeature.swift` `filterName`), web
(`web/src/state/deck.svelte.ts` `filterNames`, branch `fix/web-qa-label`) and the UI tests
(`LaCarteUITests/DeckFilterUITests.swift`, `web/e2e/deck-filter.spec.ts`); spec 045's lines are marked superseded.

## Owner feedback (2026-12-17, in-app, iOS 27.3, build 1.0.9 202612141850, Cards screen)
The activity log shows the Cards screen around all three (`deck_loaded` 12:17:49–12:19:43 UTC, 73 notes, a search
active at 12:17:49).
- `1694b1f0` "The padding between the picker below search and the first option is wrong."
- `8d24369a` "Clicking on the cross to stop the current search creates a glitchy animation."
- `5455cebf` "I had to wait some time for cards to load without visual cue." (A new app session started at
  12:19:18; its first `deck_loaded` came at 12:19:43, after the feedback at 12:19:38: the list was blank meanwhile.)

## Why it looks that way today
- **Gap.** `DeckView.list` is a `.plain` `List` with no top content margin; each row's top inset is
  `Theme.Spacing.s / 2` = 4 pt (`DeckView.swift:139-142`). So the first row's card sits 4 pt under the scope bar
  (searching) or the search field (idle), while the row's leading inset is 16 pt and rows are 8 pt apart. It reads
  as glued to the picker.
- **No loading cue.** `State.message` is nil for `.loading` (`DeckFeature.swift:82`), so `DeckView.content`
  (`DeckView.swift:84-90`) draws the `List` with no rows: a blank screen until the response. `phase` is `.loading`
  only when there is no cached deck (`showCachedDeck`, `DeckFeature.swift:280-287`): the first load of a session, a
  Retry, or clearing a search before any full load. A held or slow request (12:19 above) shows nothing.
- **Glitchy close.** Not reproduced yet (no simulator recording of it exists). Candidates, all in the close path:
  1. Two state changes for one tap. Close sends `query = ""` and `isSearching = false` as two bindings, in an order
     SwiftUI chooses. `.binding(\.query)` (`DeckFeature.swift:140-143`) swaps the rows to the cached deck (still
     filtered by the scope) and starts a load; `.binding(\.isSearching)` (`:148-153`) then resets the filter, swaps
     the rows again and starts a second load that cancels the first. If the two bindings land in separate
     transactions, the list redraws twice (results → filtered deck → full deck) while the scope bar collapses.
  2. A view swap. When the search showed a message (no matches), `content` replaces the `ScrollView` message with
     the `List` (`DeckView.swift:84-90`, `93-107`) mid-animation; `containerRelativeFrame(.vertical)` also tracks a
     container whose height is animating (the scope bar going away).
  3. `ScopeBarSelection` (`DeckView.swift:231-246`) sets the scope bar's index from `updateUIViewController` while
     UIKit animates the bar out.

## Goal
The Cards list sits at a clear distance from the search bar and its scopes, says it is loading when it is, and
closing a search is one smooth step back to the whole deck.

## User stories
- As the user, I see where the list starts under the search bar, searching or not.
- As the user, when my cards take a moment to come, I see that they are coming.
- As the user, closing a search takes me back to my deck without a flicker.

## Decisions
1. **Gap = `Theme.Spacing.m` (16 pt)** from the bottom of the bar above the list (search field when idle, scope bar
   when searching) to the first row's card, matching the row's leading inset. Implemented as a top content margin on
   the list (`.contentMargins(.top, …, for: .scrollContent)`, as Study does at `StudyView.swift:379`), not by changing
   the row insets (row spacing stays 8 pt). The bottom keeps the system margin. design-lead may change the value
   before implementation by editing this line; nothing else depends on it.
2. **Loading cue = the system `ProgressView()`**, centred in the list area, while `phase == .loading` (the
   AccessTokens pattern, `AccessTokensView.swift:49-52`). It shows at once, no delay: `.loading` only happens with no
   rows to show, so it never flashes over a list. No spinner during a search request (the previous rows stay, as
   today) or a background refresh (cached rows stay).
3. **Close = one change.** The engineer first reproduces the glitch with a recording (QA's `--record`, or a local
   one) and names the cause among the candidates above in the PR. Whatever the fix, the state after the close is
   reached in one step: the rows go from the search results to the full deck exactly once, and one load is sent. The
   list and the message stay in one container whose identity doesn't change when a message appears or goes (e.g. the
   message as an `.overlay` on the `List`), so the close never swaps views mid-animation.

   **One load per Close, whatever the timing** (manager's decision, 2026-12-19, after QA's FAIL on `ee8bbe9`). Close
   sends its two bindings (`query = ""`, `isSearching = false`) in either order, and under load they can arrive more
   than 1 s apart, so no timing-based debounce can merge them (one sent a `type=person` request, then a whole-deck
   one). The rule is state-based instead:
   - **Emptying the field during a search** (Close's first binding, or the field's x) sends one request for the
     **whole deck**: `GET /notes?limit=500`, no `q`, no `type`, whatever the scope. The scope's rows show at once as a
     slice of the cached deck (`deck` filtered by the scope); when the response comes, the rows are its slice for the
     scope still picked.
   - When a scope is on, that load sets `isWholeDeckRequested = true`. Any other load sets it back to `false`.
   - **Ending the search** (`isSearching = false`) resets the scope and the field and shows the cached full deck at
     once. It sends a whole-deck load **only if** `isWholeDeckRequested` is `false` or the field still held text
     (Close in the other order). It sends nothing when there was neither a scope nor a query (Close with nothing typed
     and All).
   - So every Close sends exactly one `/notes` request, whole deck, whatever the binding order and the gap between
     them: field first → the field's request, end-of-search sends nothing; end-of-search first → its request, the
     field is already empty so nothing more. Close with nothing typed and a scope picked → one request from the end
     of the search.
4. **Measure the wait.** `deck_loaded` gains `ms`: the request time (from the request start, after the typing
   debounce, to the response), from `continuousClock`. The next "it was slow" report then says how slow.
5. **"Questions" becomes "Q&A"** (manager's decision on QA's finding, 2026-12-19). With spec 056's Places as the
   fifth Cards scope, the system scope bar truncates "Questions" to "Questio…" on iPhone 17 Pro. The basic-note
   filter is named "Q&A" everywhere spec 045 said "Questions": the iOS scope bar segment, the empty states ("No Q&A",
   `No Results for "x"` + "in Q&A"), and web (`deck.filter.basic` option "Q&A", `aria-label="Filter: Q&A"`). Only
   the display name changes: the type stays `basic`, the ids stay `deck.filter.basic`. UI tests match the segment
   by its new label: `DeckFilterUITests.options` and `web/e2e/deck-filter.spec.ts` (AC 2 order list, the
   `["basic", …]` empty-state case). Merge order: 056 (iOS + web) lands on main first; then this branch
   (`feat/058-ios`) and `fix/web-qa-label` rebase on it and merge, so QA checks the five-segment bar with "Q&A"
   unclipped (AC 13). Neither label branch waits for the other: each side is consistent on its own.

## Design notes (design-lead, 2026-12-19): the close animation
- **Title stays large.** The "Cards" title that swung under the search field and then snapped above it was
  not a system animation: the List's rows, top margin and message animated along with the search bar's close
  (fixed in `7b288af` with `.animation(nil, value:)`). The large title stays; no inline title.
- **Apple comparison.** Files (Recents: large title, search drawer, iOS 27 simulator) closes a search like this:
  the field slides down from the bar, the title fades in above it, one motion of about 0.3 s, then nothing
  else moves. Contacts and Settings now put search at the bottom, so they don't compare.
- **Verdict on `7b288af` (`dev-058-review2/recordings/testClose.mp4`, all four closes): PASS.** Each close
  is one motion of 265 to 285 ms (luma track, `image-ops.py track`). The full deck is there from the first
  frame, the title fades in above the field, the rows follow the field down, and nothing moves afterwards.
  That is the Files choreography.
- **Accepted details** (mid-motion, smaller than the system's own fades; QA reads AC 10 with this note):
  - "ser" case: the reused `serendipity` row's slot is empty for about 3 frames (11.445–11.48 s), then the row
    draws in its new place.
  - The person row's avatar shows its grey placeholder for about 150 ms before the photo appears. That is the
    image load, not the close.
- **Alternative, not adopted:** `.toolbarTitleDisplayMode(.inlineLarge)` (title on the row of the gear and
  plus, like the reference's 04-list-dark) also closed cleanly in a scratch run. It would be a layout change,
  so it needs its own blind A/B. Not part of 058.

## Acceptance criteria
| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | Cards, idle: the first row's top edge (`deck.row.<id>`) is 16 pt (±1) below the search field's bottom edge | UI |
| 2 | Cards, searching with the scope bar shown (045): the first row's top edge is 16 pt (±1) below the scope bar's bottom edge; with People picked, the same | UI |
| 3 | Rows stay 8 pt apart and 16 pt from the screen edges (unchanged); the last row still scrolls clear of the tab bar | UI |
| 4 | While the first load of a session is in flight (stub holds the `/notes` response), `deck.loading` (a spinner) is shown centred and no `deck.message` is shown | UI |
| 5 | When the held load returns, `deck.loading` is gone and the rows show; a failed load shows the offline message (unchanged) and no spinner | UI + unit |
| 6 | With a cached deck (scene becomes active, a filter change with an empty search, clearing the search), no spinner appears at any time | UI + unit |
| 7 | Retry from the offline message shows the spinner until the response (phase `.loading`, as today) | unit |
| 8 | Closing a search (the search bar's close button) with a query and All: the rows change once, from the results to the full deck; exactly one `notes` request is sent, for the whole deck (`limit=500`, no `q`, no `type`) | unit (TestStore, both binding orders, and the two bindings with a clock advance of more than 1 s between them) + UI (request count and query string from the stub) |
| 9 | Same with a scope picked (People), with a no-match query (message shown), and with People and nothing typed: the scope bar and the message go, the full deck shows; exactly one `notes` request, for the whole deck (no `type=person` request at any point), in either binding order and with the bindings more than 1 s apart (decision 3). Field emptied first: the request goes out on the emptying and the end of the search sends none (`isWholeDeckRequested`) | unit (both orders, with and without a > 1 s gap) + UI (request count and query string from the stub) |
| 10 | The close in AC 8 and 9, recorded: every frame between the tap and 0.5 s after it shows either the search state or the final full deck; no blank list, no message flash, no frame with the filtered-only deck, no row drawn over the search bar | UI (recording, frames checked by QA; design-critic views it) |
| 11 | The field's clear button (x inside the field, search stays open): the current scope's slice of the cached deck shows at once and stays the scope's rows; one request, for the whole deck (`limit=500`, no `type`, decision 3); a Close right after sends no further request | UI + unit |
| 12 | `deck_loaded` carries `{count, query, ms}`; `ms` is the request time from the clock (TestClock in tests); never the search text | unit |
| 13 | The basic filter reads "Q&A" (decision 5). iOS: the scope bar reads All, Q&A, People, Stations (+ Places once 056 is merged), every label unclipped (no "…") on iPhone 17 Pro; picking Q&A with no basic notes shows "No Q&A"; Q&A + a no-match query shows "in Q&A". Web: the filter menu lists "Q&A" at the same place; with it picked the button's `aria-label` is "Filter: Q&A" and the empty states read the same as iOS | UI (iOS `DeckFilterUITests` + web `deck-filter.spec.ts`) + unit (iOS `filterName`, web `filterNames`) |

## Screens & states
Screenshots (light + dark) under `qa/screenshots/<run>/`:
- `deck-gap-idle`: Cards, idle, top of the list.
- `deck-gap-scopes`: search active, scope bar, All, keyboard dismissed.
- `deck-gap-scopes-people`: People picked.
- `deck-loading`: first load held, spinner.
- `deck-loading-done`: the rows after the hold.
- `deck-search-closed`: the full deck after the close (from a People + query search).
- `deck-filter-scopes-qa`: search active, scope bar with "Q&A" (five segments once 056 is merged), iOS; web
  `deck-filter-menu-qa`: the filter menu open.
- Recordings (`--record`): `DeckUITests` close tests, kept in `qa/screenshots/<run>/recordings/`.

## TCA shape (iOS)
- Module: `DeckFeature` (unchanged composition; child of `AppFeature`).
- State: one new field, `isWholeDeckRequested: Bool` (decision 3): the last load asked for the whole deck while a
  scope was on, so the end of the search needs no second load. Set by the load that empties the field during a
  search; cleared by any other load. The spinner reads `phase == .loading` (no field).
- `.binding(\.query)` with an empty field while searching: show the scope's slice of `deck`, load the whole deck.
  `.binding(\.isSearching)` to `false`: reset scope and field, show `deck`, load only unless `isWholeDeckRequested`
  and the field was already empty.
- Actions: none new.
- `Loaded` gains the request time (e.g. `ms: Int`) for the activity event.
- Dependencies: `continuousClock` (already there) for `ms`.
- Delegates: unchanged.
- `Activity.deckLoaded(count:query:ms:)` → `{"count", "query", "ms"}`.

## API / MCP changes
None. `deck_loaded`'s data is free-form on the server; spec 029's event table is updated in this change.

## Accessibility identifiers
- `deck.loading`: the spinner (new).
- Unchanged: `deck.row.<id>`, `deck.message`, `deck.retry`, the search field and scope bar (system).

## Out of scope
- Web Cards (`Deck.svelte` also shows nothing while `phase` is loading): backlog row 161.
- Making `/notes` faster (row 151 covers large decks; 73 notes should be fast, `ms` will tell).
- A spinner during search requests, skeleton rows, pull-to-refresh (spec 018: none).
- Changing the scope bar itself (system control, 045) or `ScopeBarSelection` beyond what the close fix needs.
