# QA: 045 Filter the card list by type (iOS part)

Verdict: FAIL (every 045 criterion passes; one regression in spec 009a's collapsed title, needs a design decision)
Date: 2026-12-05 · Simulator: iPhone 17 Pro / iOS 27 · Branch `filter-ios` at b1a032c (app code), tests added on top
Runs: `qa/screenshots/045-mock/` (DeckFilterUITests, light + dark), `qa/screenshots/045-regress/` (DeckUITests + NotesUITests)
Commands: `scripts/ios-ui-test.sh --split 045-mock -only-testing:LaCarteUITests/DeckFilterUITests` (✅ 3/3, 92 s),
`scripts/ios-ui-test.sh --split 045-regress -only-testing:…/DeckUITests -only-testing:…/NotesUITests` (❌ 31 passed, 2 failed, 4 skipped: see Bugs; `personCaption` also fails on `main`),
`scripts/e2e.sh`: not run (no `_liveAPI` test added: the iOS live client's `type` parameter is covered by
`LiveAPIClientTests`, station filtering against a seeded network by the web E2E, as the spec plans). Full suite: CI's job.

New class `ios/LaCarteUITests/DeckFilterUITests.swift` (CI shard `widget`, skipped in `rest`):
`testDeckFilter_menuActiveSearch`, `testDeckFilter_emptyTypeShowAll`, `testDeckFilter_resetWhenLeft`, each light + dark.

## Review question: are `deck.filter.<type>` reachable?
No. Probe (`app.buttons["deck.filter.person"]` and any element type) after opening the menu: none of
`deck.filter.all/basic/person/station` exists. The open menu exposes four Buttons labelled "All", "Questions", "People",
"Stations" (the current one `Selected`), with no identifier. The tests select rows by label, like `menuOption` in
SettingsUITests. **Spec amendment for the architect:** in "Accessibility identifiers", say the option ids are not
exposed by a Picker inside a Menu on iOS; iOS UI tests match the rows by label (the web keeps the ids).

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1 | PASS | `deck.filter` (label "Filter") left of `deck.settings`, left of `deck.add`, same row (frames 231/287/345, y 82); outline glyph. `045-mock/deck-filter-idle-{light,dark}.png` |
| 2 | PASS | Menu rows in order All, Questions, People, Stations (y ascending), only All `Selected` (checkmark). `deck-filter-menu-{light,dark}.png` |
| 3 | PASS (UI: People; Questions/Stations + request shape: unit) | People → only the person row (…11). `deck-filter-active-*.png`. Request `limit=500&type=person`, no query: `LiveAPIClientTests`, `pickingATypeShowsOnlyThoseNotesAndKeepsTheFullDeck` |
| 4 | PASS (accessibility value deferred) | Filled glyph: 2633 / 2763 ink pixels in the glyph box vs 1179 / 1327 idle (light/dark); checkmark on People when reopened (`deck-filter-menu-people-*.png`); back to outline after Show All, reopen and relaunch. Accessibility value: deferred (no VoiceOver checks, docs/testing.md); note below |
| 5 | PASS | People + "bak" → the person only. `deck-filter-search-{light,dark}.png`. Single request + debounce + no stale overwrite: `filterAndSearchCombineAndAFilterChangeLoadsAtOnce` |
| 6 | PASS (unit) | `pickingATypeShowsOnlyThoseNotesAndKeepsTheFullDeck`, `pickingAllShowsTheCachedDeckAtOnce` |
| 7 | PASS | Stations → "No Stations" / "Show all cards to see the rest of your deck." / `deck.filter.showAll` "Show All"; tap → all 4 notes, outline glyph, checkmark on All. `deck-filter-empty-*.png`, `deck-filter-show-all-*.png` |
| 8 | PASS | People + "ephemeral" → `No Results for "ephemeral"` / "in People" / `deck.filter.searchAll` "Search All Cards"; tap → ephemeral listed, text kept. `deck-filter-search-empty-*.png`, `deck-filter-search-all-*.png` |
| 9 | PASS (unit) | `filteredEmptyStatesOnlyWithAFilterOn`; existing Deck/Notes UI empty-state tests in the regression run |
| 10 | PASS | People, swipe the sheet down, reopen → 4 rows, outline glyph, checkmark on All (`deck-filter-reopened-*.png`); People then relaunch → same |
| 11 | PASS (unit) | `aSavedNoteShowsOnlyIfOfTheFilteredType` |
| 12 | PASS (unit) | `deletingWhileFilteredKeepsTheFilter` |
| 13 | PASS (unit) | `pickingATypeShowsOnlyThoseNotesAndKeepsTheFullDeck` |
| 14, 15 | n/a | Web only (web QA report) |
| 16 | PASS | Glyph ink in both states, 0 saturated (accent/blue) pixels in its box, light + dark; filled glyph legible on the glass toolbar in both (`deck-filter-active-{light,dark}.png`) |

Empty-state buttons are quiet ink text (review request): `deck.filter.showAll` and `deck.filter.searchAll` have no
blue/accent pixel and no bordered fill (0 saturated samples over their frame), text matches ink within tolerance 30,
light + dark (`deck-filter-empty-*`, `deck-filter-search-empty-*`).

## Visual review (docs/design-system.md checklist)
- [x] background edge to edge, light + dark
- [x] nothing competes with the centered text, no default blue tint (the keyboard's blue Search key is the system keyboard)
- [x] toolbar glyphs aligned in one glass group: Filter · Settings · Add, same ink
- [x] long text: the no-results title and "Show all cards…" description wrap centred, no truncation
- [ ] Dynamic Type: deferred (no accessibility checks for now)

## Observations (non-blocking)
1. **`deck.filter` exposes no accessibility value.** `filter.value` reads `""` idle and with People on, though the view
   sets `.accessibilityValue(store.filter?.filterName ?? "All")` on the `Menu`. Part of AC 4, deferred with the other
   VoiceOver checks; for ios-engineer when accessibility is revisited (the checkmark and glyph carry the state visually).
2. **The filter is hidden while the search field is active.** On iOS 26+ the active search bar takes the toolbar's
   place (`deck-filter-search-*.png`, `deck-filter-search-empty-*.png`): with a query typed, the user can't see or change
   the filter until they cancel the search. "in People" in the empty state names it, and a typed query with rows shows
   no hint of the filter. Matches the spec's chosen control (decision 2); for design-lead to judge, not a spec failure.

## Bugs
1. **Collapsed "Cards" title is no longer centred (regression of 009a, caused by the third toolbar button).**
   `DeckUITests/testDeck_largeTitleCollapsesOnScroll` fails on `filter-ios` twice in a row (045-regress, 045-retry) and
   passes on `main` (3017212). Steps: 24-note deck, open Cards, drag a row up until the large title collapses.
   Expected (009a): inline "Cards" centred in the bar. Actual: inline "Cards" sits on the left (x ≈ 16–60 pt), beside
   the wider Filter · Settings · Add glass group (x 227–386 pt); the system has no room to centre it.
   Evidence: `qa/screenshots/045-retry/deck-collapsed-inline-title-left.png` (frame from the run's recording, t = 8.4 s),
   log `qa/screenshots/045-retry/logs/DeckUITests_testDeck_largeTitleCollapsesOnScroll.txt`.
   This is native layout, not a code slip: **design-lead decides** whether a left inline title is accepted (then the
   architect amends 009a/045 and QA relaxes the centring assertion) or the toolbar changes. Owner: design-lead → architect.

Not 045: `NotesUITests/testNotesStudy_personCaption` ("nophoto-long: description wider than the caption block",
345 > 289 pt) fails the same way on `main` (3017212); pre-existing, for the manager's backlog (Study caption, owner
ios-engineer / qa-validator to confirm which side is stale).
