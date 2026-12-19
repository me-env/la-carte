# 045 — Filter the card list by type

Status: ready
Owners: 045a ios-engineer ∥ 045b web-engineer → code-reviewer → qa-validator (no API part)
Amends: 002 / 014c (Deck search), web-app.md §5 (Cards sheet). Depends on: 014a (`GET /notes?type=`), 039 (stations).
Design reference: docs/design/reference/04-list-dark.jpg (the list); the control is Apple's own (Mail, Files,
Reminders: a filter `Menu` in the toolbar). Design note: design-lead, 2026-12-05 (decisions 2–5 below).
**Amended 2026-12-05 after iOS QA (design-lead): iOS uses `.searchScopes`, not a toolbar Menu** (decision 2, 4, 11;
ACs 1, 2, 4, 10, 16, 17). Why: the third toolbar button pushed the collapsed "Cards" title to the left (breaks 009a),
and the iOS 26 search bar replaces the toolbar while searching, so the Menu was hidden exactly when the filter is
used. Scopes sit directly under the search field, the Mail / Music pattern. Web unchanged.

## Goal
On the Cards screen, next to the search, the user picks which kind of card to see: All, Questions (basic), *(Superseded by spec 058 decision 5: "Questions" is now "Q&A".)*
People (person) or Stations (station). It narrows a big deck (a whole metro network next to a few questions) without
typing, and combines with the search text.

## User stories
- As the user, I tap the filter, pick People, and see only my person notes; the icon shows a filter is on.
- As the user, with People on, I type "bak" and see only people matching "bak".
- As the user, I pick Stations in a deck without stations and am told so, with one tap back to everything.
- On the web, I do the same with the filter button beside the search field.

## Decisions
1. **Filtered by the server, with the existing `type` query parameter.** `GET /notes` already takes
   `type=basic|person|station` and ANDs it with `query` (`deck.list_notes`; tested in `test_transit.py`). The clients
   already search server-side, so they send `type` with the same request. Client-side filtering was rejected: both
   clients load at most 500 notes (the API maximum), and one transit network is about 300 stations, so a deck can pass
   500 and a local filter would silently miss the older notes. It would also need a second code path next to the
   server search. **No API, model or MCP change** (`find_notes` already has `type`).
2. **Control (design-lead, amended).** iOS: **search scopes**, no toolbar item. On the existing `.searchable`
   (`.navigationBarDrawer(displayMode: .always)`) add `.searchScopes($store.filter, activation: .onSearchPresentation)`
   with `Text("All").tag(NoteType?.none)` then `Text(type.filterName).tag(Optional(type))` per type. Tapping the
   search field shows the system scope bar (segmented, All · Questions · People · Stations) under the field; it stays *(Superseded by spec 058 decision 5: "Questions" is now "Q&A".)*
   while the search is active, keyboard up or dismissed, query empty or not, so the user can browse "People" with no
   text. The toolbar stays **Settings · Add** (unchanged since 009a), so the inline title stays centred. Rejected:
   Menu + scopes (still three buttons, title left), Settings folded into a menu (hides an unrelated action to make
   room), accepting a left title (breaks 009a's calm centred bar for one control). Web: a
   44 px icon button right after the search input on the same row (narrow sheet and wide list pane); narrow opens the
   existing `ActionSheet`, wide the manual `popover` anchored under the button. Not a `<select>`.
3. **Options, in order:** All, Questions, People, Stations (text only, no icons). The current one has the system *(Superseded by spec 058 decision 5: "Questions" is now "Q&A".)*
   checkmark (iOS) / an ink checkmark with `role="menuitemradio"` + `aria-checked` (web).
4. **Active state.** iOS: the selected segment of the system scope bar (system styling, no custom tint: the
   `.tint(Color?.none)` already on the content keeps it neutral; no accent fill). No toolbar glyph. Web: the
   `line.3.horizontal.decrease.circle` glyph in SVG, filled when active (ink circle, lines cut out in
   `--background`), `aria-label="Filter: People"` (`"Filter"` when All).
5. **Empty states** (iOS `ContentUnavailableView`, ink; web the existing message block, same copy):
   - Filter on, empty search, nothing of that type: title **"No People"** / **"No Questions"** / **"No Stations"**, *(Superseded by spec 058 decision 5: "Questions" is now "Q&A".)*
     description **"Show all cards to see the rest of your deck."**, button **"Show All"** (filter → All).
   - Filter on + search, no hits: title **`No Results for "x"`**, description **"in People"** (the active option),
     button **"Search All Cards"** (filter → All, search text kept).
   - Filter All: unchanged ("No cards yet" / `ContentUnavailableView.search(text:)` / web "No matches").
   - Offline / signed out: unchanged, whatever the filter.
6. **Combines with search (AND).** One request carries both: `GET /notes?limit=500&query=<q>&type=<t>`; either may be
   absent. The 0.3 s debounce stays on typing only; a filter change loads at once and cancels any load in flight
   (iOS shared `CancelID.load`; web `loadId`).
7. **Not persisted.** The filter lives in the screen's state and starts at All every time the Cards screen is
   created (iOS: the Deck sheet presented again; web: the sheet opened again, `/app/cards` re-entered). Like the
   query today. Nothing in UserDefaults / localStorage.
8. **No empty flash on change.** On a filter change the rows not of the new type disappear at once (local filter of
   the shown rows), then the response replaces the list. Picking All with an empty search shows the cached unfiltered
   deck at once (as clearing the search does today). The cached unfiltered deck (iOS `State.deck`, web `deck` and
   `total`) is only written by a load with **no query and no filter**.
9. **Saved notes.** A note added or edited in the editor while a filter is on is inserted/updated in the visible list
   only if its type matches the filter (it always goes into the cached unfiltered deck). Delete is unchanged.
10. **Counts (web).** The footnote / wide-header `countText` counts the visible rows, so with a filter on it reads the
    filtered count ("3 notes · 9 cards"), as it already does for a search.
11. **iOS: cancelling the search resets the filter** (it can only be seen while searching, so it must not stay on
    hidden). `.searchable(text:isPresented:)` binds a new `isSearching`; when it turns false (Cancel / the close
    button), filter → nil and query → "" (the system clears it), one load: the cached deck shows at once (decision 8).
    Dismissing only the keyboard keeps search active, scopes and filter.

## Acceptance criteria
| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | iOS: the toolbar is `deck.settings` · `deck.add` only (no filter button). Tapping `deck.search` shows a scope bar under the field. Web: `deck.filter` on the search row after `deck.search` (narrow and wide), outline glyph, label "Filter" | UI (iOS + web) |
| 2 | iOS: the scope bar reads All, Questions, People, Stations left to right, All selected at first (UI tests match segments by label). Web: tapping `deck.filter` lists the same options in that order (`deck.filter.all/basic/person/station`), checkmark on All *(Superseded by spec 058 decision 5: "Questions" is now "Q&A".)* | UI (iOS + web) |
| 3 | Picking People shows only person notes; Questions only basic notes; Stations only station notes. The request is `GET /notes?limit=500&type=person` (no `query` when the search is empty) *(Superseded by spec 058 decision 5: "Questions" is now "Q&A".)* | unit (both) + UI |
| 4 | iOS: with People picked, the People segment is selected (the list stays filtered after the keyboard is dismissed, query empty). Web: filled glyph, `aria-label` "Filter: People", checkmark on People; back on All: outline glyph | unit (web label) + UI |
| 5 | Filter + search combine: People + "bak" lists only person notes matching "bak"; the single request carries both `query` and `type`. Typing is still debounced 0.3 s; a filter change loads at once and a slower earlier response never overwrites it | unit (both) + UI |
| 6 | A filter change removes the non-matching rows at once, before the response; picking All with an empty search shows the cached full deck at once, with no "No cards yet" or blank flash | unit (both) |
| 7 | Filter on, empty search, no notes of that type (e.g. Stations on the `mock-notes` deck): "No Stations", "Show all cards to see the rest of your deck.", `deck.filter.showAll` "Show All"; tapping it sets All and lists the deck | unit (both) + UI |
| 8 | Filter on + search with no hits: `No Results for "x"`, "in People", `deck.filter.searchAll` "Search All Cards"; tapping it sets All, keeps the text, and lists the notes matching it across all types | unit (both) + UI |
| 9 | With the filter on All, every empty / error state is exactly as before 045 (No cards yet, search no-matches, offline + retry, signed out) | unit (both) |
| 10 | The filter does not persist: pick People, close the Cards screen, open it again → All, every type listed (web: outline glyph). iOS: also after a relaunch, and after Cancel on the search (decision 11: scope bar gone, whole deck listed at once, no blank flash). Web: also after a reload of `/app/cards` | unit + UI (iOS + web) |
| 11 | With People on, adding a basic note from `deck.add` does not show it in the list; adding a person note shows it first. After switching to All both are there | unit (both) |
| 12 | Deleting a row (swipe / menu) while filtered works as today and leaves the filter on | unit (both) |
| 13 | The cached unfiltered deck and web `total` are only updated by a load with no query and no filter: after loading People, clearing back to All shows the whole deck, and the wide header / sidebar total is not the filtered count | unit (both) |
| 14 | Web: `countText` (narrow footnote `deck.count`, wide header) counts the visible filtered rows | unit (web) + UI |
| 15 | Web: the menu closes on Esc, a click outside, or a choice; click outside closes the popover; focus follows the click (Esc and a choice return focus to `deck.filter`); options are `menuitemradio` with `aria-checked` | UI (web) |
| 16 | Light and dark: iOS scope bar is the system segmented style with no accent/blue fill; web glyph is ink in both states, legible on the background | UI (screenshots) |
| 17 | iOS: 009a unchanged: with a long deck scrolled until the large title collapses, the inline "Cards" is centred (`DeckUITests/testDeck_largeTitleCollapsesOnScroll` passes) | UI (iOS) |

## Screens & states
Screenshots (light + dark), iOS under `qa/screenshots/<run>/`, web under `.../web/` at 390 and 1280 wide:
- `deck-filter-idle`: Cards, iOS toolbar Settings · Add only / web outline filter glyph.
- `deck-filter-menu`: iOS search tapped, scope bar with All selected / web menu open, checkmark on All.
- `deck-filter-active`: People picked: person rows only (iOS: keyboard dismissed, People segment selected; web filled glyph).
- `deck-filter-search`: People + a matching query.
- `deck-filter-empty`: Stations on a deck without stations: "No Stations" + Show All.
- `deck-filter-search-empty`: People + a query with no hits: `No Results for "x"` / "in People" + Search All Cards.

iOS UI tests use `LA_CARTE_API=mock-notes` (basic + person, no stations: covers AC 3 for two types and AC 7);
station filtering is covered by unit tests and the web E2E against the live API (a seeded network). No fixture change.

## TCA shape (iOS)
- Module: `DeckFeature` (existing). No new module, no new dependency.
- State: `var filter: NoteType?` (nil = All; not persisted, `State.init` leaves it nil). `message` gains two cases:
  `.noneOfType(NoteType)` (filter on, query empty, no rows) and `.noFilteredMatches(NoteType)` (filter on, query set,
  no rows); `.noCards` / `.noMatches` only when `filter == nil`. A display name per type ("Questions", "People", *(Superseded by spec 058 decision 5: "Questions" is now "Q&A".)*
  "Stations") lives with the view or a `NoteType` extension in DeckFeature.
- State also: `var isSearching = false` (bound to `.searchable(isPresented:)`); `binding(\.isSearching)` to false
  sets `filter = nil` and loads as decision 11.
- Actions: `binding(\.filter)` (`.searchScopes` binds `$store.filter`); `showAllButtonTapped` (filter → nil, used by
  both empty-state buttons; it keeps the query). `binding(\.filter)` applies decision 8 and loads with no delay.
- `loadNotes` sends `apiClient.notes(query, filter)`; `notesResponse` writes `state.deck` only when
  `query.isEmpty && filter == nil`; `editor(.saved)` inserts into `notes` only when `filter.map { $0 == note.type } ?? true`.
- Dependencies: `APIClient.notes` becomes `@Sendable (_ query: String?, _ type: NoteType?) async throws -> [Note]`;
  live adds `parameters["type"] = type?.rawValue`; `inMemory` filters by type too. Update the ~19 call sites/overrides.
- Activity (029): `.deckLoaded` unchanged (no filter field).
- Delegate actions: none new.

## Web (045b)
- `api.ts`: `notes(query?: string, type?: NoteType)` adds `&type=<type>`.
- `DeckStore`: `filter = $state<NoteType | null>(null)`, `setFilter(type)` (decision 8, loads at once), `message`
  with the two new shapes (title, detail, action label), `saved` respects the filter, `deck`/`total` only from an
  unfiltered, query-less load. A new `DeckStore` per opening keeps decision 7 (check that it is re-created, or reset
  `filter` on open).
- `Deck.svelte`: the filter button in `searchField()`, its menu (ActionSheet narrow, popover wide), the empty-state
  button. Glyph added to `Icon.svelte` (outline + fill).

## API / MCP changes
None. Used as is: `GET /notes?query=&type=basic|person|station&limit=500` → `NoteRead[]`, newest first, AND of both
filters. If an engineer finds `type` + `query` untested together for basic/person, api-engineer may add one pytest;
not required.

## Accessibility identifiers
- `deck.filter`: the web filter button. iOS has none (system scope bar).
- `deck.filter.all`, `deck.filter.basic`, `deck.filter.person`, `deck.filter.station`: the web options. iOS scope
  segments don't expose identifiers; UI tests match them by label ("All", "Questions", "People", "Stations"). *(Superseded by spec 058 decision 5: "Questions" is now "Q&A".)*
- `deck.filter.showAll`: "Show All" in the no-notes-of-type state.
- `deck.filter.searchAll`: "Search All Cards" in the filtered no-results state.
- `deck.filter.cancel`: web only, the narrow action sheet's Cancel (accepted in review).
- Existing ids unchanged (`deck.search`, `deck.message`, `deck.count`, `deck.row.<id>`…). The empty-state title keeps
  `deck.message`.

## Parts (parallel)
- **045a iOS** (ios-engineer): `APIClient/**` (signature, live, in-memory, tests), `DeckFeature/**` + TestStore tests.
- **045b web** (web-engineer): `web/src/lib/api.ts`, `web/src/state/deck.svelte.ts`, `web/src/components/Deck.svelte`,
  `Icon.svelte` + vitest.
- **API**: none. Files don't overlap: 045a ∥ 045b, then code-reviewer, then qa-validator (XCUITest + Playwright).

## Out of scope
- Persisting the filter, multi-select, filtering by state (New, Reported, due) or by network / line.
- A filter in Study or in the widget.
- Counts per type in the menu.
- Keyboard shortcut for the filter on the web. An iOS filter visible outside search mode (toolbar Menu, rejected above).
