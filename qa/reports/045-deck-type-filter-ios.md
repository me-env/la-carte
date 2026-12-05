# QA: 045 Filter the card list by type (iOS part, search scopes)

Verdict: PASS
Date: 2026-12-05 · Simulator: iPhone 17 Pro / iOS 27 · Branch `filter-ios` at 04aa237 (scope-bar fix for bug 1), tests on top
Re-validation after the fix for bug 1 of the previous FAIL (scope bar kept the old segment after Show All / Search All
Cards). Earlier rounds: design-lead's amendment (decisions 2, 4, 11; ACs 1, 2, 4, 10, 16, 17), the filter is
`.searchScopes` under the search field, no toolbar Menu.

Run: `qa/screenshots/045-fix/` (DeckFilterUITests light + dark, DeckUITests, NotesUITests)
Commands:
- `scripts/ios-ui-test.sh --split 045-fix -only-testing:LaCarteUITests/DeckFilterUITests -only-testing:LaCarteUITests/DeckUITests -only-testing:LaCarteUITests/NotesUITests`
  → 37 passed, 1 failed, 4 skipped (7.1 min, 3 shards). All 4 DeckFilterUITests pass. The one failure is
  `NotesUITests/testNotesStudy_personCaption` ("description wider than the caption block"): a stale test on this
  branch, already updated on `main` by f9f800f (spec 042, no-photo description uses the full column); goes away when
  `main` is merged. Not 045.
- `scripts/e2e.sh`: not run (no `_liveAPI` test: the live client's `type` parameter is covered by `LiveAPIClientTests`,
  station filtering against a seeded network by the web E2E, as the spec plans). Full suite: CI's job.

`ios/LaCarteUITests/DeckFilterUITests.swift` (CI shard `widget`, unchanged): segments are matched by label inside the
system `scopeBar` segmented control (they expose no identifier, as the spec says). This round adds the re-pick checks:
after Search All Cards, People is tapped again → "in People" and People selected (`deck-filter-search-all-repick-*`);
after Show All, Stations is tapped again → "No Stations" and Stations selected (`deck-filter-show-all-repick-*`).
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
| 7 | PASS | "No Stations" / "Show all cards…" / `deck.filter.showAll` "Show All" in quiet ink (`deck-filter-empty-*.png`); tapping it lists all 4 notes **with All selected** in the scope bar (`deck-filter-show-all-{light,dark}.png`); tapping Stations again → "No Stations", Stations selected (`deck-filter-show-all-repick-{light,dark}.png`) |
| 8 | PASS | `No Results for "ephemeral"` / "in People" / `deck.filter.searchAll` "Search All Cards" (`deck-filter-search-empty-*.png`); tapping it lists ephemeral with the text kept **and All selected** (`deck-filter-search-all-{light,dark}.png`); tapping People again → `No Results for "ephemeral"` / "in People", People selected (`deck-filter-search-all-repick-{light,dark}.png`) |
| 9 | PASS (unit) | `filteredEmptyStatesOnlyWithAFilterOn`; Deck/Notes empty-state UI tests in the regression run |
| 10 | PASS | Close (x) on the search with People (empty query and "bak"): scope bar gone, 4 rows in every sample of the first 1.5 s (no blank, no message), field empty; next search starts on All (`deck-filter-cancelled-*.png`). Sheet swiped down with People on, reopened → 4 rows, All (`deck-filter-reopened-*.png`); relaunch → All |
| 11 | PASS (unit) | `aSavedNoteShowsOnlyIfOfTheFilteredType` |
| 12 | PASS (unit) | `deletingWhileFilteredKeepsTheFilter` |
| 13 | PASS (unit) | `pickingATypeShowsOnlyThoseNotesAndKeepsTheFullDeck` |
| 14, 15 | n/a | Web only (web QA report) |
| 16 | PASS | System segmented scope bar, 0 saturated (accent/blue) pixels over its frame idle and with People selected, ink labels, light + dark (selected pill is a neutral grey / black). `deck-filter-menu-*.png`, `deck-filter-active-*.png` |
| 17 | PASS | `DeckUITests/testDeck_largeTitleCollapsesOnScroll` passes (failed before the amendment): collapsed inline "Cards" centred in the bar, Settings · Add on the right. `045-fix/deck-collapsed-light.png`, `deck-large-title-light.png` |

## Visual review (docs/design-system.md checklist)
- [x] background edge to edge, light + dark
- [x] nothing competes with the centered text, no default blue tint (the blue Search key is the system keyboard)
- [x] toolbar: Settings · Add in one glass group, same ink; scope bar neutral, aligned with the field (16 pt margins)
- [x] long text: "Show all cards to see the rest of your deck." and the no-results title wrap centred, no truncation
- [ ] Dynamic Type: deferred (no accessibility checks for now)

## Bugs
None. Bug 1 of the previous round (scope bar not following Show All / Search All Cards, old segment not re-pickable)
is fixed at 04aa237: verified in light and dark by assertion (`isSelected`) and on screen.

Not 045: `NotesUITests/testNotesStudy_personCaption` fails on this branch only because its test predates f9f800f on
`main`; merging `main` brings the updated test.

## Re-validation: Close-reset race fix

**Verdict: PASS** (branch `filter-cancel-race`, fix at c58bba3 + 00d71af, 2026-12-05, iPhone 17 Pro sim, mock API)

Bug: People + "bak", then Close on the search ~0.4 s later, sometimes left the list filtered to People
(1 in 3 local runs of `testDeckFilter_cancelResets`) instead of resetting to every note (decision 11 / AC 10).

| Run | Command | Result |
|---|---|---|
| `045-race-iter` | `scripts/ios-ui-test.sh 045-race-iter -only-testing:LaCarteUITests/DeckFilterUITests/testDeckFilter_cancelResets -test-iterations 10 -run-tests-until-failure` | **10/10 passed** (each iteration light + dark, ~39.7 s each), TEST EXECUTE SUCCEEDED |
| `045-race-class` | `scripts/ios-ui-test.sh 045-race-class -only-testing:LaCarteUITests/DeckFilterUITests` | **4/4 passed** (cancelResets, emptyTypeShowAll, resetWhenLeft, scopesActiveSearch; light + dark), 2.7 min |

- End state after the racy Close (People + "bak"): asserted each iteration, scope bar gone, all 4 notes
  listed, no blank flash, field empty. Screenshots `deck-filter-cancelled-{light,dark}.png` (taken after the
  first Close in the test) show the whole deck: Ada Example, serendipity, la carte, ephemeral, no scope bar, empty
  "Search" field, in both appearances.
- The other class screenshots (`active`, `empty`, `idle`, `menu`, `reopened`, `search*`, `show-all*`) match the
  states verified above; `deck-filter-reopened-dark.png` shows All selected with all 4 notes.
- Logic: the stale-reply drop + reload is covered by the unit test
  `DeckFeatureTests/aLateAnswerForTheClosedFilterIsDroppedAndTheDeckReloaded` (late People answer → all notes, one reload).

Screenshots: `qa/screenshots/045-race-iter/`, `qa/screenshots/045-race-class/` (not committed).
