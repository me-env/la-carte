# QA: 045 Filter the card list by type (iOS part, search scopes)

Verdict: FAIL (the scope bar keeps the old segment selected after Show All / Search All Cards, and that segment can't
be re-picked; everything else passes, including AC 17)
Date: 2026-12-05 · Simulator: iPhone 17 Pro / iOS 27 · Branch `filter-ios` at b136a09 (app code) + main merged, tests on top
Re-validation after design-lead's amendment (decisions 2, 4, 11; ACs 1, 2, 4, 10, 16, 17): the filter is
`.searchScopes` under the search field, no toolbar Menu. Supersedes the earlier FAIL (009a collapsed title).

Runs: `qa/screenshots/045-mock/` (DeckFilterUITests, light + dark), `qa/screenshots/045-regress/` (DeckUITests + NotesUITests)
Commands:
- `scripts/ios-ui-test.sh --split 045-mock -only-testing:LaCarteUITests/DeckFilterUITests` (❌ 2 passed, 2 failed: Bug 1)
- `scripts/ios-ui-test.sh 045-mock-empty -only-testing:…/DeckFilterUITests/testDeckFilter_emptyTypeShowAll` (❌ Bug 1,
  rerun to get the dark screenshots; they were copied into `045-mock/`)
- `scripts/ios-ui-test.sh --split 045-regress -only-testing:…/DeckUITests -only-testing:…/NotesUITests` (33 passed, 1 failed, 4 skipped, 7.8 min: only `NotesUITests/testNotesStudy_personCaption`, which fails on `main` too and is handled separately)
- `scripts/e2e.sh`: not run (no `_liveAPI` test: the live client's `type` parameter is covered by `LiveAPIClientTests`,
  station filtering against a seeded network by the web E2E, as the spec plans). Full suite: CI's job.

`ios/LaCarteUITests/DeckFilterUITests.swift` rewritten for the scope bar (CI shard `widget`, unchanged): segments are
matched by label inside the system `scopeBar` segmented control (they expose no identifier, as the spec says).
- `testDeckFilter_scopesActiveSearch`: ACs 1, 2, 3, 4, 5, 8, 16; keyboard dismissal keeps the filter (empty query and "bak").
- `testDeckFilter_emptyTypeShowAll`: AC 7, then re-picking Stations.
- `testDeckFilter_cancelResets`: decision 11 / AC 10 (Close with and without a query, no blank flash, All on the next search).
- `testDeckFilter_resetWhenLeft`: AC 10 (close the sheet with search active, reopen; relaunch).

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1 | PASS | Toolbar = `deck.settings` · `deck.add` only (2 buttons in the nav bar, no `deck.filter`), no scope bar before tapping; tap `deck.search` → `scopeBar` at y 132–168 under the field (y 78–122). `deck-filter-idle-*.png`, `deck-filter-menu-*.png` |
| 2 | PASS | Segments All, Questions, People, Stations by ascending x (16/108/201/293), only All selected. `deck-filter-menu-{light,dark}.png` |
| 3 | PASS (UI: People + Stations; Questions + request shape: unit) | People → only …11. `deck-filter-active-*.png`. Request `limit=500&type=person`: `LiveAPIClientTests`, `pickingATypeShowsOnlyThoseNotesAndKeepsTheFullDeck` |
| 4 | PASS | People selected; keyboard dismissed (drag), search still active, scope bar shown, People still selected, list still filtered, query empty. `deck-filter-active-{light,dark}.png` |
| 5 | PASS | People + "bak" → the person; keyboard dismissed → "bak" and People kept, still filtered. `deck-filter-search-{light,dark}.png` |
| 6 | PASS (unit) | `pickingATypeShowsOnlyThoseNotesAndKeepsTheFullDeck`, `pickingAllShowsTheCachedDeckAtOnce` |
| 7 | **FAIL** | "No Stations" / "Show all cards…" / `deck.filter.showAll` "Show All" in quiet ink (0 tinted px) are right (`deck-filter-empty-*.png`); tapping it lists all 4 notes **but the scope bar still shows Stations selected** (`deck-filter-show-all-{light,dark}.png`), and tapping Stations again does nothing. Bug 1 |
| 8 | **FAIL** | `No Results for "ephemeral"` / "in People" / `deck.filter.searchAll` "Search All Cards" right (`deck-filter-search-empty-*.png`); tapping it lists ephemeral with the text kept, **but People stays selected** in the scope bar (`deck-filter-search-all-{light,dark}.png`). Bug 1 |
| 9 | PASS (unit) | `filteredEmptyStatesOnlyWithAFilterOn`; Deck/Notes empty-state UI tests in the regression run |
| 10 | PASS | Close (x) on the search with People (empty query and "bak"): scope bar gone, 4 rows in every sample of the first 1.5 s (no blank, no message), field empty; next search starts on All (`deck-filter-cancelled-*.png`). Sheet swiped down with People on, reopened → 4 rows, All (`deck-filter-reopened-*.png`); relaunch → All |
| 11 | PASS (unit) | `aSavedNoteShowsOnlyIfOfTheFilteredType` |
| 12 | PASS (unit) | `deletingWhileFilteredKeepsTheFilter` |
| 13 | PASS (unit) | `pickingATypeShowsOnlyThoseNotesAndKeepsTheFullDeck` |
| 14, 15 | n/a | Web only (web QA report) |
| 16 | PASS | System segmented scope bar, 0 saturated (accent/blue) pixels over its frame idle and with People selected, ink labels, light + dark (selected pill is a neutral grey / black). `deck-filter-menu-*.png`, `deck-filter-active-*.png` |
| 17 | PASS | `DeckUITests/testDeck_largeTitleCollapsesOnScroll` passes (failed before the amendment): collapsed inline "Cards" centred in the bar, Settings · Add on the right. `045-regress/deck-collapsed-light.png`, `deck-large-title-light.png` |

## Visual review (docs/design-system.md checklist)
- [x] background edge to edge, light + dark
- [x] nothing competes with the centered text, no default blue tint (the blue Search key is the system keyboard)
- [x] toolbar: Settings · Add in one glass group, same ink; scope bar neutral, aligned with the field (16 pt margins)
- [x] long text: "Show all cards to see the rest of your deck." and the no-results title wrap centred, no truncation
- [ ] Dynamic Type: deferred (no accessibility checks for now)

## Bugs
1. **The scope bar does not follow a filter reset from the empty-state buttons (ACs 7, 8).** Owner: ios-engineer.
   Steps (mock-notes, light or dark): open Cards, tap Search, tap Stations → "No Stations"; tap Show All.
   Expected: All selected in the scope bar, every note listed. Actual: every note listed, **Stations still selected**
   (`045-mock/deck-filter-show-all-{light,dark}.png`, `isSelected` read 3 s later). Tapping Stations again then does
   nothing (the list stays unfiltered; UIKit thinks it is already selected), so the user must tap another segment
   first. Same with Search All Cards: People + "ephemeral" → Search All Cards → ephemeral listed, People still
   selected (`045-mock/deck-filter-search-all-{light,dark}.png`). The reducer sets `filter = nil`
   (`showAllButtonTapped`), so the store is right; the system scope bar does not pick up a programmatic change of the
   `.searchScopes` selection. Cancel → reopen is fine (the bar is rebuilt). Tests:
   `DeckFilterUITests/testDeckFilter_emptyTypeShowAll` (line "selected segment after Show All" and the re-pick check),
   `testDeckFilter_scopesActiveSearch` ("selected segment after Search All Cards").

Not 045: `NotesUITests/testNotesStudy_personCaption` fails the same way on `main`; handled separately, ignored here.
