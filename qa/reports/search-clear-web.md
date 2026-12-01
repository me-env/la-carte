# QA: Web cards, clearing a no-match search ("No cards yet" flash)

Verdict: PASS
Date: 2026-12-01 · Browsers: Chromium + WebKit (Playwright), branch `search-clear-web` at 0741001
Runs: `qa/screenshots/search-clear-web/web/{chromium,webkit}/` (screenshots are gitignored, local only)
Commands: `scripts/web-e2e.sh search-clear-web` (full web suite: 277 passed, 31 skipped by design, 0 failed) ✅
Test: `web/e2e/search-clear.spec.ts` (new)

## The bug
In /app/cards, search for something with no matches ("No matches"), then clear the search with the clear button or
by backspacing. "No cards yet" showed until the unfiltered `GET /notes` reload came back.

## How it is tested
- A `page.route` holds every unfiltered `GET /notes` after the clear (it is released only after the checks run).
  Each clear test held exactly 1 reload (`held-reloads … : 1` in `logs/playwright.log`), so the reload really was in
  flight while the screen was checked.
- A MutationObserver installed before the app loads records every text `deck.message` ever holds. The test fails if
  "No cards yet" shows up at any point, even for one DOM state that was never painted.
- With the reload held, the test checks for 3 rows within 250 ms, no `deck.message`, then the same again after 1.5 s
  and after the release.
- Covers clear button × backspace, phone (390 × 844, touch) × desktop shell (1440 × 900), Chromium and WebKit.
- **Positive control:** with `web/src/state/deck.svelte.ts` set back to its pre-fix version (main 55bb8ad) for a
  while, all 4 Chromium clear tests failed (`Expected: 3, Received: 0` rows during the held reload). The file was
  restored afterwards (`git checkout`), so the test does catch the bug.

## Acceptance criteria
| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Clearing (clear button) brings the full list back at once, no "No cards yet" frame, phone | PASS | `chromium/web-searchClear-noMatches-phone-clearButton.png` → `chromium/web-searchClear-held-phone-clearButton.png` (3 rows, count line, reload still held) |
| 2 | Same by backspacing to empty, phone | PASS | `{chromium,webkit}/web-searchClear-held-phone-backspace.png` |
| 3 | Same on the desktop shell (both ways) | PASS | `webkit/web-searchClear-held-desktop-backspace.png`, `*/web-searchClear-held-desktop-clearButton.png` (3 rows in the list pane, sidebar count 3) |
| 4 | A truly empty deck still shows "No cards yet", also after a no-match search is cleared | PASS | `*/web-searchClear-emptyDeck-phone.png`, `chromium/web-searchClear-emptyDeck-afterClear-phone.png` ("No cards yet / Ask your agent to add some") |
| 5 | No regressions in the deck/cards, desktop and other web specs | PASS | full `scripts/web-e2e.sh search-clear-web`: 277 passed, 0 failed, 0 flaky |

## Visual review (docs/design-system.md checklist, web)
- [x] No-matches, restored list and empty-deck states render as in the existing Cards screens; nothing moves when
      the list comes back (the field, the rows and the count line sit where the cards suite puts them).
- [x] The clear control is gone once the query is empty, and the focus ring stays on the field.
- [x] No console errors or CSP violations (helpers.ts auto-guard), apart from WebKit's known screenshot `<style>`
      refusal, which is allowed as in cards-screens.spec.ts.
- Accessibility (text size, screen reader): deferred (docs/testing.md).

## Bugs
None.
