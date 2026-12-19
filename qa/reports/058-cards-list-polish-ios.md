# QA: 058 Cards list polish (iOS)

Verdict: **FAIL** (AC 1: the idle gap is 14 pt, not 16; AC 9: Close sometimes sends 2 requests)
Date: 2026-12-19 · Simulator: iPhone 17 Pro / iOS 27 · Build: `feat/058-ios` at `7b288af`
Runs (gitignored, local): `qa/screenshots/058-qa-final/` (final run on 7b288af, both classes, `--record`),
`058-qa-close2/` and `058-qa-close3/` (close test with request timing, 1 + 4 iterations), `058-qa1/` (06a5bb8, before
the review fix, for the before/after close comparison)
Commands:
- `scripts/ios-ui-test.sh --split --record 058-qa-final -only-testing:LaCarteUITests/DeckUITests -only-testing:LaCarteUITests/DeckFilterUITests`
  → ❌ `TESTS: 30 passed, 2 failed, 2 skipped` (failed: `testDeck_listGap` (AC 1) and `testDeck_closeSearchOneStep` (AC 9))
- `scripts/ios-ui-test.sh --record 058-qa-close3 -only-testing:…/testDeck_closeSearchOneStep -test-iterations 4 -run-tests-until-failure` → ✅ 4 of 4
- `scripts/e2e.sh`: not run. 058 has no API change and no `_liveAPI` flow. The live wiring is covered by the stub-server
  tests (`.live(server.url)`).
- Full UI suite: not run locally (by agreement, only the affected classes run locally; CI runs the full suite).

## Tests written / changed
- `DeckUITests` (extension "Spec 058"), on a stub server so `/notes` can be held and counted. The deck has 2 people + 3 basics:
  - `testDeck_listGap`: AC 1–3. The gap is measured on pixels: the test scans up one column from the first card to the
    background, then to the bar's lowest drawn pixel. Frames are logged too.
  - `testDeck_firstLoadSpinner`: AC 4–6.
  - `testDeck_closeSearchOneStep`: AC 8, 9, 11. It samples the accessibility tree for 1.5 s after each close, and logs
    each `GET /notes` with its time after the tap.
  - Also tightened: `testDeck_clearNoMatchSearchShowsDeckAtOnce` (AC 11: exactly one unfiltered request per clear),
    and `testDeck_loadFailed` / `testDeck_offlineThenRetry` (AC 5: no `deck.loading` over the offline message).
- `DeckFilterUITests`: "Questions" → "Q&A". New `testDeckFilter_qaLabel` (AC 13). The scope-bar helpers moved to
  `Support.swift` (`deckScopeBar`, `deckScope`, `dismissDeckKeyboard`, `closeDeckSearch`) so both classes share them.

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1 | **FAIL** | Idle, light and dark: the search field's bottom is at y = 228.0 and the first card's top at 242.0, so the **visible gap is 14 pt** (spec: 16 ± 1). The accessibility frames give the same 14.00. Column runs at x = 340: `228.00–242.00 (14.00) (249,250,245)`, then the card `(255,255,255)`. The engineer's own `dev-058-after2/r058-idle-light.png` measures 14.00 too. Evidence: `058-qa-final/deck-gap-idle-{light,dark}.png`, log line `QA gap idle …: frame gap 14.00 … visible gap 14.00` |
| 2 | PASS | Searching, scope bar, keyboard down, on All and on People, light + dark: bar bottom 168.0, card top 184.0, **visible gap 16.00**. `deck-gap-scopes-{light,dark}.png`, `deck-gap-scopes-people-{light,dark}.png` |
| 3 | PASS | Rows: left and right insets 16 ± 1, 8 ± 1 apart (idle, scopes, People, scrolled to the end). After scrolling 23 rows to the end, the last row's bottom is at 835.7 of 874, clear of the sheet's bottom edge. The Cards sheet has no tab bar. `deck-gap-bottom-{light,dark}.png` |
| 4 | PASS | First `/notes` held: `deck.loading` at (191,529,20,20), centred horizontally (midX 201 = window midX), midY 539 in a list area of 228…874. For 1.5 s every sample is "spinner, no rows, no message". `deck-loading-{light,dark}.png` |
| 5 | PASS | Released: 5 rows, spinner gone, no message (`deck-loading-done-*`). Offline: "Can't reach your deck", no `deck.loading` (`deck-offline-light.png`, `deck-offline-retry-light.png`). The unit tests cover this too |
| 6 | PASS | Every reload held, then: scene reactivated, People picked with an empty search, the field cleared, the search closed. For 1.5 s after each, never a spinner and the cached rows stay (`testDeck_firstLoadSpinner`) |
| 7 | PASS (unit) | `DeckFeatureTests.onlyALoadWithNoRowsToShowIsLoading` |
| 8 | PASS | All + "ser" → Close: on screen in one step (frames below), and one request `/notes?limit=500` at +0.51–0.55 s, in 10 of 10 timed closes. The unit test runs both binding orders |
| 9 | **FAIL (intermittent)** | On screen the close is right every time: scope bar and message go, the full deck shows, no People-only frame. **Requests:** in the final run, 2 of the 4 People closes sent **two** requests, `["/notes?type=person&limit=500", "/notes?limit=500"]` (People + "bak" light, People + "ephemeral" dark; activities.tsv 20.629 and 66.977 in `058-qa-final/recordings/testDeck_closeSearchOneStep`). The final run had 3 shards in parallel. The 20 People closes in `058-qa-close2` and `058-qa-close3` (unloaded) each sent exactly one request. See bug 2 |
| 10 | PASS | Read with the design notes (design-lead, `design/058-title` d073e73). Frames at ~50 ms steps from each tap (`058-qa-final/recordings/testDeck_closeSearchOneStep.mp4`: All "ser" 8.17–9.10 s, People "bak" 16.81–17.79 s, no-match 63.17–64.11 s). Results or message, then the full deck in the next frame, with no blank list, no message flash and no filtered-only deck. No row is drawn over the search bar, and the title fades in above the field. The two accepted details (the empty "serendipity" slot for a few frames, the avatar placeholder) don't fail this. On 06a5bb8 (`058-qa1`), the "ser" close overlapped rows mid-animation and the large title swung under the field. Both are gone on 7b288af |
| 11 | PASS | Clear button on a no-match query in All, reload held: the rows are back within 1.5 s, no message, **exactly one** unfiltered request (`testDeck_clearNoMatchSearchShowsDeckAtOnce`). People + "bak" → clear button: the cached People deck [Ada, Bob] within 0.5 s, the scope bar stays, one request `type=person` with no query (`deck-clear-people-*`) |
| 12 | PASS (unit) | `DeckActivityTests.aLoadAndASearchLogTheCountWhetherAQueryWasActiveAndTheRequestTime`, `ActivityLogTests.deckLoadedEncodesTheContractKeys` |
| 13 | PASS | The scope bar reads All, Q&A, People, Stations, left to right, with no "…" (checked by eye on `deck-filter-qa-*`, `deck-gap-scopes-*`). A deck with no basic notes → Q&A shows "No Q&A". Q&A + "zzz" → `No Results for "zzz"` / "in Q&A". `deck-filter-qa-empty-*`, `deck-filter-qa-nomatch-*`. Places (056) isn't merged here |

## Visual review (docs/design-system.md checklist)
- [x] Background edge to edge, light + dark (all `deck-*` screenshots); the rows are surface on background with no separators
- [x] No default blue tint; the scope bar is neutral (`assertNeutral`: 0 tinted pixels)
- [x] The spinner is the system grey, small and centred, and nothing else is on screen while it shows
- [x] Long text truncates on one line by design (row back, "finding something good without looking fo…")
- [x] The scope labels fit with no clipping
- [ ] **Idle gap is 14 pt against 16 pt under the scope bar** (AC 1). The list starts 2 pt closer when idle than when searching
- Dynamic Type: deferred (no accessibility tests for now)

## Bugs
1. **AC 1: idle gap is 14 pt, not 16.** Open Cards (any deck) and don't search. The first card's top edge should be
   16 pt below the search field's bottom edge; it is 14 pt (field bottom y = 228, card top y = 242, light and dark,
   pixels and frames agree). Cause: `ios/LaCarteKit/Sources/DeckFeature/DeckView.swift:128`,
   `.contentMargins(.top, store.isSearching ? Theme.Spacing.m - Self.rowInsets.top : 0, …)`. When idle it adds 0 on top
   of the system's 10 pt + the row's 4 pt top inset. The comment above it ("The idle search field already has the
   system's own space under it") is wrong by 2 pt. An idle top margin of 2 pt would give 16. Check:
   `testDeck_listGap` (log `QA gap idle … visible gap`).
2. **AC 9: Close from a People search sometimes sends 2 requests.** Steps: People scope, type "bak" (or a no-match
   word), drop the keyboard, tap the search bar's Close. Expected: one `GET /notes?limit=500`. Actual: in 2 of 4
   People closes in a loaded run (3 parallel simulators), `/notes?type=person&limit=500` was sent and then
   `/notes?limit=500`. So a People load with an empty query went out before the filter was reset. Code:
   `ios/LaCarteKit/Sources/DeckFeature/DeckFeature.swift:145-161`. Both the `.binding(\.query)` and `.binding(\.isSearching)` paths use the 0.3 s
   debounce, which is about the length of the search bar's close animation. If the empty field arrives more than
   0.3 s before `isSearching = false`, the People load is no longer cancelled. No People-only frame showed in those
   runs' recordings, so the cost is one wasted request and a `deck_loaded` event for the wrong scope. 20 People
   closes on an unloaded simulator were clean. `testDeck_closeSearchOneStep` now logs each request's time after
   the tap, to confirm the cause the next time it fails.

## Notes
- The engineer's note said accessibility frames are offset from the pixels: 10 pt idle and 12 pt searching, against
  16 pt visible. On this simulator the frames match the pixels exactly (14.00 idle, 16.00 searching), so the test
  judges pixels and only logs frames.
- An early test-data mistake (two notes with the same id) crashed the app: `IdentifiedArray(uniqueElements:)` in
  `DeckFeature.swift:215` traps on a duplicate note id from `/notes`. The API never sends duplicates, so this isn't a
  058 bug, but the trap is a hard crash, not an error state.

Tooling request: none.
