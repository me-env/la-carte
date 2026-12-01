# QA: search-clear (iOS) — clearing a no-match search shows the deck at once

Verdict: PASS
Date: 2026-12-01 · Simulator: iPhone 17 Pro / iOS 27 · Branch `search-clear` (fix 4c5ed9b)
Runs: `qa/screenshots/search-clear-mock/` (local, git-ignored)
Commands: `scripts/ios-ui-test.sh search-clear-mock -only-testing:` 5 `DeckUITests` tests (✅ 5/5);
positive control on the pre-fix code (55bb8ad) with the new test (❌ as expected). No live API (`e2e.sh`) run:
the bug is client-side and needs a held reload, which only the stub server can do. Full suite: CI's job.

## What the tests do
- `testDeck_clearNoMatchSearchShowsDeckAtOnce` (light + dark): in-test stub API (`StubAPIServer` + `StubDeck`, 3 cards).
  After the first load, every **unfiltered** `GET /notes` is held open (`Response.hold`). Type "zzz" → no rows, system
  "No Results for “zzz”", no `deck.message`. Tap the field's clear button → all 3 rows within 1.5 s while the reload is
  still held; the test checks the unfiltered request did go out, then for 2 s keeps asserting the rows stay and
  `deck.message` never exists. Release the hold → same rows, still no message.
- `testDeck_clearNoMatchSearchOnEmptyDeck` (light + dark): empty stub deck → "No cards yet"; "zzz" → no-match state;
  clear → "No cards yet" again, no rows.
- Regression: `testDeck_search`, `testDeck_noMatchesSystemSearchState`, `testDeck_emptyDeck` still pass.

## Acceptance criteria
| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | No-match query shows the "no matches" state, not "No cards yet" | PASS | `deck-search-no-matches-light.png`, `-dark.png` |
| 2 | Clear → full list at once, no empty-deck frame (reload still held) | PASS | `deck-search-cleared-reload-held-light.png`, `-dark.png` |
| 3 | List unchanged once the reload lands | PASS | `deck-search-cleared-reload-done-light.png`, `-dark.png` |
| 4 | Truly empty deck still shows "No cards yet" (on open and after clearing a search) | PASS | `deck-empty-light.png`, `deck-empty-search-cleared-light.png`, `-dark.png` |
| 5 | Existing search / no-match behaviour unchanged | PASS | `deck-search-light.png`, `deck-search-cleared-light.png`, `deck-no-matches-light.png` |

Positive control: the same test on the pre-fix app fails at the 1.5 s row check (rows `[]`); the recording frame
after the clear shows "No cards yet" for the whole hold (`control/pre-fix-after-clear-reload-held-light.png`). The test
catches the reported bug deterministically, not by luck of polling.

## Visual review (docs/design-system.md checklist)
- [x] background edge to edge, light + dark
- [x] nothing competes with the content; system search empty state and "No cards yet" ContentUnavailableView as before
- [x] circle close button aligned with the search field
- [x] rows: one line each, truncation only on the long back (existing behaviour)
- deferred: Dynamic Type / VoiceOver (accessibility checks deferred, docs/testing.md)

## Bugs
None.
