# QA: Web line breaking (docs/design-system.md, "Line breaking")

Verdict: **FAIL**
Date: 2026-12-02 · Branch `typography-web` @ 3d3e967 · Chromium (Playwright `chromium` channel) + WebKit
Runs: `qa/screenshots/typography-web-wrap/web/` (line-breaking spec), `qa/screenshots/typography-web/` (full web suite)
Commands:
- `scripts/web-e2e.sh typography-web-wrap line-breaking.spec.ts`: ❌ 14 passed, 2 failed (`wrap_cards_390_light`, `wrap_cards_390_dark`, Chromium)
- `scripts/web-e2e.sh typography-web` (full suite): 289 passed, 31 skipped, 4 failed: the 2 above, plus `tokens_list` in
  both browsers. `tokens_list` was a test bug (a date check that breaks from 2 Dec, when "30 days on" lands in next
  year). Fixed in `web/e2e/settings.spec.ts`. The rerun passes in both browsers. Nothing else regressed.

Test: `web/e2e/line-breaking.spec.ts`. It runs at 390 × 844 (touch) and 1440 × 900, light and dark, at 2×, in both
browsers. It reads the computed `text-wrap-style` (or the `text-wrap` shorthand), `text-align`, `hyphens` and
`overflow-wrap`. It also checks `scrollWidth <= clientWidth` on the text, that its right edge stays inside the
window, and that `#study-stage` doesn't scroll sideways. The text check alone misses this bug: the `<p>` grows with
its word, so it never overflows itself. Screenshots are named `web-wrap-<state>-<width>-<scheme>.png`.

## Criteria
| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Long compound "Donaudampfschifffahrtsgesellschaftskapitän" (front) and answer "Kapitän der Donaudampfschifffahrtsgesellschaft" don't overflow | **FAIL** (Chromium 390) · PASS (Chromium 1440, WebKit all) | `chromium/web-wrap-compound-revealed-390-dark.png`, `chromium/web-wrap-compound-front-390-light.png`; good: `webkit/web-wrap-compound-revealed-390-light.png`, `chromium/web-wrap-compound-revealed-1440-light.png` |
| 2 | Short centred phrase "to run, ran, run" balances (`text-wrap-style: balance`, centred, `card-wrap`) | PASS | `webkit/web-wrap-phrase-revealed-390-dark.png`, `chromium/web-wrap-phrase-revealed-1440-light.png` |
| 3 | Long planet question leads: left-aligned, `pretty`, no overflow. Its answer leads too | PASS | `chromium/web-wrap-planet-revealed-390-light.png`, `webkit/web-wrap-planet-front-1440-dark.png` |
| 4 | Left-aligned `role="alert"` footnotes are `pretty`, not `balance`: `editor.error` (422 detail, 2 lines at 390) and `tokens.error` | PASS | `webkit/web-wrap-editor-error-390-light.png`, `chromium/web-wrap-tokens-error-390-light.png` |
| 4b | Centred `deck.error` is `balance` and centred | PASS | `chromium/web-wrap-deck-error-390-dark.png` |
| – | Base rules: `h1` "All caught up" is balanced. `card-wrap` computes `hyphens: auto` and `overflow-wrap: break-word`. `<html lang="en">` | PASS | asserted in `wrap_cards_*` |
| 5 | Regression: the existing web e2e suite | PASS (after the test-only `tokens_list` date fix) | `qa/screenshots/typography-web/logs/playwright.log` |

## Visual review
- WebKit, both widths: the compound hyphenates as "Donaudampfschifffahrtsge- / sellschaftskapitän", balanced and
  centred. The answer breaks at the space and the long word fits on its line. Light and dark both look clean.
- Chromium 1440: the compound wraps as "Donaudampfschifffahrtsgesellschafts / kapitän" with **no hyphen**. The
  break is an `overflow-wrap` break, not a hyphenation. It doesn't clip, so it meets "breaks instead of clipping".
  This Chromium build doesn't seem to hyphenate German words under `lang="en"`. Not counted as a bug. The spec
  only promises a break.
- Chromium 390: the compound is clipped at the right edge of the screen ("…gesell"), and so is the answer
  ("Kapitän der Donaudampfschifffahrts…"). The answer is pushed off-centre to the right. Bug 1.
- Short phrase, planet question, editor/tokens footnotes, deck error: even rag. There is no lone last word, and
  nothing is clipped. Footnotes are left-aligned, and the deck error is centred on one line. Light and dark both
  look clean.

## Bugs
1. **Chromium phone width: a long card word widens the study stage and gets clipped (no wrap).**
   Steps: in Chromium at 390 × 844, study a basic card with front `Donaudampfschifffahrtsgesellschaftskapitän` and
   back `Kapitän der Donaudampfschifffahrtsgesellschaft`, then reveal it.
   Expected: the word breaks or hyphenates inside the 342 px column, as WebKit does.
   Actual: the front is one line, 549 px wide, from x = 24 to x = 573 in a 390 px window. `#study-stage` has
   scrollWidth 597 and clientWidth 390, so it scrolls sideways. The front and the answer are clipped
   (`chromium/web-wrap-compound-revealed-390-dark.png`).
   Cause (measured): the card column sits in the stage's `grid` with an auto track. The track is sized to the
   content's min-content width. In Chromium, `overflow-wrap: break-word` doesn't lower min-content, so the track
   grows to the whole word. In a probe with a 200 px `display: grid` box and `card-wrap` text at 30 px, the text
   was 580.7 px wide and 1 line with `break-word`. With `overflow-wrap: anywhere` it was 200 px and 6 lines. In
   WebKit both were 200 px and 4 lines. Possible fixes are `overflow-wrap: anywhere` in `card-wrap`, or a
   `minmax(0, 1fr)` track / `min-w-0` on the card column. Either one also needs the design-system table/text
   updated: it documents `overflow-wrap: break-word`.
   Repro test: `wrap_cards_390_{light,dark}` in `web/e2e/line-breaking.spec.ts` (Chromium).

Left for the user: none. Accessibility (text sizes) deferred per docs/testing.md.
