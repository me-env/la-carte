# QA: 045 Filter the card list by type

## Web (045b)

Verdict: **FAIL** (1 bug, AC 15)
Date: 2026-12-05 · Branch `filter-web` at `2883e23` (app code under test; the QA commit adds only tests, report, spec id)
Run: `qa/screenshots/045-web/` (screens in `web/chromium/` and `web/webkit/`, logs in `logs/`)
Commands: `scripts/web-e2e.sh 045-web` (full Playwright suite, Chromium + WebKit): ❌ 2 failed (both
`deckFilter_menu_1280`, bug 1), every other test passed, no regression in earlier features.
Tests: `web/e2e/deck-filter.spec.ts` (`deckFilter_screens_<390|1280>_<light|dark>`, `deckFilter_types_*`,
`deckFilter_noFlash_*`, `deckFilter_menu_*`, `deckFilter_reset_*`), against the real API. 390 × 844 with touch
(action sheet) and 1280 × 800 (popover), 2×. Screens light + dark in Chromium, light in WebKit.

### Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1 | PASS | `deck.filter` right after the search field, same row (centres < 2 px apart), label "Filter", outline glyph. `web-deck-filter-idle-390-light.png`, `web-deck-filter-menu-1280-light.png` |
| 2 | PASS | Options in order `deck.filter.all/basic/person/station` with text All, Questions, People, Stations; only All checked. `web-deck-filter-menu-390-dark.png` (action sheet), `web-deck-filter-menu-1280-light.png` (popover) |
| 3 | PASS | Each option shows exactly the API's ids for that type, stations included (Paris 3bis imported); one request `limit=500&type=<t>`, no `query`. `deckFilter_types_*`, `web-deck-filter-stations-390-light.png`, `web-deck-filter-active-390-dark.png` |
| 4 | PASS | People: `aria-label="Filter: People"`, filled disc, checkmark on People in the reopened menu; back on All: outline, "Filter". `web-deck-filter-active-*` |
| 5 | PASS | People + "bak" lists Josephine Baker only (not the "bakery" question); one request `query=bak&type=person` (typing debounced). A held Questions response released after People is picked does not replace People. `web-deck-filter-search-1280-light.png`, `deckFilter_noFlash_*` |
| 6 | PASS | (unit-owned; also checked on screen) with the People response held, the other rows go within 300 ms; with the unfiltered reload held, All shows the whole deck at once. A MutationObserver saw no state with 0 rows or a message. `deckFilter_noFlash_*` |
| 7 | PASS | Stations on a deck without stations: "No Stations", "Show all cards to see the rest of your deck.", `deck.filter.showAll` "Show All"; tapping it sets All and lists all 5 notes. `web-deck-filter-empty-390-light.png` |
| 8 | PASS | People + "thank": `No Results for "thank"`, "in People", `deck.filter.searchAll` "Search All Cards"; tapping it sets All, keeps "thank" and lists the gratitude question. `web-deck-filter-search-empty-1280-dark.png` |
| 9 | PASS | Unit-owned (vitest). The existing E2E for these states passed in the same run (`search-clear`, `cards`, `desktop`) |
| 10 | PASS | Starts at All (label, outline glyph, every type listed) after closing and reopening Cards, after re-entering through Study's Add/New card and the editor, and after a reload of `/app/cards`. Nothing in local/session storage. `deckFilter_reset_*` |
| 11 | PASS (unit) | Unit-owned; vitest not re-judged here |
| 12 | PASS (unit) | Unit-owned |
| 13 | PASS | Wide: with People on, the sidebar `nav.cards.count` still reads 5. `web-deck-filter-active-1280-*` |
| 14 | PASS | `deck.count` reads "2 notes · 2 cards" with People on (narrow footnote, wide header "1 note · 1 card" with "bak"). `web-deck-filter-active-390-dark.png`, `web-deck-filter-search-1280-light.png` |
| 15 | **FAIL** | Esc, Cancel, a choice and (narrow) a backdrop tap close the menu and put focus back on `deck.filter`; options are `menuitemradio` with `aria-checked`. Wide click outside: the popover closes but focus does not return to `deck.filter` (bug 1) |
| 16 | PASS | Computed colour of `deck.filter` equals `deck.add` in both states and schemes. Measured (screen-sample `at`): filled disc #1C1C1C in light, #F2F2F0 in dark, the same as the Add stroke; no accent |

Accessibility-only checks (text sizes, VoiceOver) deferred per docs/testing.md.

### Visual review (docs/design-system.md checklist)
- [x] background edge to edge, light + dark
- [x] nothing competes with the list; the glyph is ink, no tint, no accent
- [x] filter button aligned with the search field (narrow 44 px; wide matches the compact search field height of the desktop pane)
- [x] empty-state copy centred, wraps cleanly at 390
- [x] action sheet and popover match the existing row menu (`deck.menu`) styling
- Note (not a bug): in WebKit the focus ring shows on `deck.filter` after a menu choice made with the pointer
  (`webkit/web-deck-filter-stations-390-light.png`); Chromium shows none. It follows from focus returning to the
  button (AC 15) and WebKit's `:focus-visible` rules for programmatic focus.

### Bugs
1. **Wide: a click outside the filter popover does not return focus to `deck.filter` (AC 15).**
   Steps: 1280 × 800, open Cards, click `deck.filter`, click an empty spot of the detail pane (or of the list pane).
   Expected: the popover closes and `deck.filter` is focused (AC 15: "closes on Esc, a click outside, or a choice;
   focus returns to `deck.filter`").
   Actual: the popover closes, but focus is on the Shell's content container (`div[tabindex="-1"]`): the
   pointerdown handler focuses the button, then the click's default focus moves it to the container. Both
   Chromium and WebKit. Test: `deckFilter_menu_1280` (`web/e2e/deck-filter.spec.ts`, "click outside: focus back on
   deck.filter"); logs in `qa/screenshots/045-web/logs/`. Narrow (backdrop tap) is fine.
