# QA: 058 Cards list polish (iOS)

Verdict: **PASS** (re-validation of the FAIL on 7b288af: AC 1 and AC 9 fixed)
Date: 2026-12-19 · Simulator: iPhone 17 Pro / iOS 27 · Build: `feat/058-ios` at `2718e30`
Runs (gitignored, local): `qa/screenshots/058-mock-r2/` (both classes, `--record`), `058-mock-r2-repeat/` (listGap +
closeSearchOneStep, 4 iterations each, 2 parallel shards, host load average 36–53 at the start). Earlier FAIL runs:
`058-qa-final/`, `058-qa-close2/`, `058-qa-close3/`, `058-qa1/`
Commands:
- `scripts/ios-ui-test.sh --split --record 058-mock-r2 -only-testing:LaCarteUITests/DeckUITests -only-testing:LaCarteUITests/DeckFilterUITests`
  → ✅ `TESTS: 32 passed, 0 failed, 2 skipped` (3 shards)
- `scripts/ios-ui-test.sh --split 058-mock-r2-repeat -only-testing:…/testDeck_closeSearchOneStep -only-testing:…/testDeck_listGap -test-iterations 4`
  → ✅ 4 of 4 each: 24 closes, each one step on screen and exactly one `/notes?limit=500`. Idle gap 16.00 in all 8 measurements
- `scripts/e2e.sh`: not run. 058 has no API change and no `_liveAPI` flow. The live wiring is covered by the stub-server
  tests (`.live(server.url)`).
- Full UI suite: not run locally (by agreement, only the affected classes run locally; CI runs the full suite).

## Re-validation changes (2718e30)
- AC 11, manager decision: clearing the field during a scoped search keeps the scope, shows the cached People at once,
  and sends ONE request for the whole deck (`/notes?limit=500`, no `type`). `testDeck_closeSearchOneStep` now expects
  `type == nil` on the clear.
- `dismissDeckKeyboard` (Support.swift) allows a second drag if the first is dropped under load, as `tapKeyboardDone`
  does for the Done key. It failed once at "keyboard still up". In these runs no retry was needed (no `QA: keyboard-dismiss
  drag dropped` line).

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
| 1 | PASS | Idle, light and dark: field bottom y = 228.17, first card top 244.17, **visible gap 16.00** (frames 228.00 → 244.00). Same in all 8 repeat measurements. Now equal to the gap under the scope bar (AC 2). `058-mock-r2/deck-gap-idle-{light,dark}.png`, log `QA gap idle …: visible gap 16.00` |
| 2 | PASS | Searching, scope bar, keyboard down, on All and on People, light + dark: bar bottom 168.0, card top 184.0, **visible gap 16.00**. `deck-gap-scopes-{light,dark}.png`, `deck-gap-scopes-people-{light,dark}.png` |
| 3 | PASS | Rows: left and right insets 16 ± 1, 8 ± 1 apart (idle, scopes, People, scrolled to the end). After scrolling 23 rows to the end, the last row's bottom is at 835.7 of 874, clear of the sheet's bottom edge. The Cards sheet has no tab bar. `deck-gap-bottom-{light,dark}.png` |
| 4 | PASS | First `/notes` held: `deck.loading` at (191,529,20,20), centred horizontally (midX 201 = window midX), midY 539 in a list area of 228…874. For 1.5 s every sample is "spinner, no rows, no message". `deck-loading-{light,dark}.png` |
| 5 | PASS | Released: 5 rows, spinner gone, no message (`deck-loading-done-*`). Offline: "Can't reach your deck", no `deck.loading` (`deck-offline-light.png`, `deck-offline-retry-light.png`). The unit tests cover this too |
| 6 | PASS | Every reload held, then: scene reactivated, People picked with an empty search, the field cleared, the search closed. For 1.5 s after each, never a spinner and the cached rows stay (`testDeck_firstLoadSpinner`) |
| 7 | PASS (unit) | `DeckFeatureTests.onlyALoadWithNoRowsToShowIsLoading` |
| 8 | PASS | All + "ser" → Close: on screen in one step (frames below), and one request `/notes?limit=500` at +0.51–0.55 s, in 10 of 10 timed closes. The unit test runs both binding orders |
| 9 | PASS | People + "bak" and People + "ephemeral" → Close: one step to the full deck (steps `["full"]`), and **exactly one** `/notes?limit=500` at +0.21–0.23 s. That held in all 4 People closes of `058-mock-r2` and all 16 of `058-mock-r2-repeat` (loaded, 2 shards in parallel). The earlier `type=person` request is gone. `deck-close-people-before-*`, `deck-close-nomatch-{before,after}-*` |
| 10 | PASS | Read with the design notes (design-lead, `design/058-title` d073e73). Frames at ~50 ms steps from each tap (`058-qa-final/recordings/testDeck_closeSearchOneStep.mp4`: All "ser" 8.17–9.10 s, People "bak" 16.81–17.79 s, no-match 63.17–64.11 s). Results or message, then the full deck in the next frame, with no blank list, no message flash and no filtered-only deck. No row is drawn over the search bar, and the title fades in above the field. The two accepted details (the empty "serendipity" slot for a few frames, the avatar placeholder) don't fail this. On 06a5bb8 (`058-qa1`), the "ser" close overlapped rows mid-animation and the large title swung under the field. Both are gone on 7b288af |
| 11 | PASS | Clear button on a no-match query in All, reload held: the rows are back within 1.5 s, no message, **exactly one** unfiltered request (`testDeck_clearNoMatchSearchShowsDeckAtOnce`). People + "bak" → clear button: the cached People deck [Ada, Bob] within 0.5 s, the scope bar stays with People selected, and one request `/notes?limit=500`: no query and no `type`, per the manager's decision (`deck-clear-people-{light,dark}.png`) |
| 12 | PASS (unit) | `DeckActivityTests.aLoadAndASearchLogTheCountWhetherAQueryWasActiveAndTheRequestTime`, `ActivityLogTests.deckLoadedEncodesTheContractKeys` |
| 13 | PASS | The scope bar reads All, Q&A, People, Stations, left to right, with no "…" (checked by eye on `deck-filter-qa-*`, `deck-gap-scopes-*`). A deck with no basic notes → Q&A shows "No Q&A". Q&A + "zzz" → `No Results for "zzz"` / "in Q&A". `deck-filter-qa-empty-*`, `deck-filter-qa-nomatch-*`. Places (056) isn't merged here |

## Visual review (docs/design-system.md checklist)
- [x] Background edge to edge, light + dark (all `deck-*` screenshots); the rows are surface on background with no separators
- [x] No default blue tint; the scope bar is neutral (`assertNeutral`: 0 tinted pixels)
- [x] The spinner is the system grey, small and centred, and nothing else is on screen while it shows
- [x] Long text truncates on one line by design (row back, "finding something good without looking fo…")
- [x] The scope labels fit with no clipping
- [x] The idle gap and the gap under the scope bar are both 16 pt (AC 1, 2)
- Dynamic Type: deferred (no accessibility tests for now)

## Bugs
None open. Fixed since the FAIL on 7b288af:
1. AC 1: idle gap 14 pt → 16.00 pt (`058-mock-r2/deck-gap-idle-*`).
2. AC 9: People close sent `type=person` and then the whole deck → one whole-deck request in 20 of 20 People closes.

## Notes
- The engineer's note said accessibility frames are offset from the pixels: 10 pt idle and 12 pt searching, against
  16 pt visible. On this simulator the frames match the pixels exactly (14.00 idle, 16.00 searching), so the test
  judges pixels and only logs frames.
- Duplicate note ids from `/notes` no longer crash the app: the first one is kept (unit test
  `aRepeatedNoteIDKeepsTheFirst`). This was not checked on screen: the API never sends duplicates.

Tooling request: none.
