# QA: Web line breaking (docs/design-system.md, "Line breaking")

Verdict: **PASS** (re-validation; the first pass at 3d3e967 was a FAIL, see "History" below)
Date: 2026-12-02 · Branch `typography-web` @ 8ea0038 (fix: `#study-stage` grid gets `grid-cols-1`, one `minmax(0,1fr)` track) · Chromium (Playwright `chromium` channel) + WebKit
Runs: `qa/screenshots/typography-web-wrap/web/` (line-breaking spec), `qa/screenshots/typography-web/` (full web suite)
Commands:
- `scripts/web-e2e.sh typography-web-wrap line-breaking.spec.ts`: ✅ 16 passed (8 Chromium, 8 WebKit), 0 failed
- `scripts/web-e2e.sh typography-web` (full suite): ✅ 293 passed, 31 skipped, 0 failed

Test: `web/e2e/line-breaking.spec.ts`. It runs at 390 × 844 (touch) and 1440 × 900, light and dark, at 2×, in both
browsers. It reads the computed `text-wrap-style` (or the `text-wrap` shorthand), `text-align`, `hyphens` and
`overflow-wrap`. It also checks `scrollWidth <= clientWidth` on the text, that its right edge stays inside the
window, and that `#study-stage` doesn't scroll sideways. Screenshots are named `web-wrap-<state>-<width>-<scheme>.png`.

## Criteria
| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Long compound "Donaudampfschifffahrtsgesellschaftskapitän" (front) and answer "Kapitän der Donaudampfschifffahrtsgesellschaft" don't overflow | PASS (both browsers, both widths) | `chromium/web-wrap-compound-revealed-390-dark.png`, `chromium/web-wrap-compound-front-390-light.png`, `webkit/web-wrap-compound-revealed-390-light.png`, `chromium/web-wrap-compound-revealed-1440-light.png` |
| 2 | Short centred phrase "to run, ran, run" balances (`text-wrap-style: balance`, centred, `card-wrap`) | PASS | `webkit/web-wrap-phrase-revealed-390-dark.png`, `chromium/web-wrap-phrase-revealed-1440-light.png` |
| 3 | Long planet question leads: left-aligned, `pretty`, no overflow. Its answer leads too | PASS | `chromium/web-wrap-planet-revealed-390-light.png`, `webkit/web-wrap-planet-front-1440-dark.png` |
| 4 | Left-aligned `role="alert"` footnotes are `pretty`, not `balance`: `editor.error` (422 detail, 2 lines at 390) and `tokens.error` | PASS | `webkit/web-wrap-editor-error-390-light.png`, `chromium/web-wrap-tokens-error-390-light.png` |
| 4b | Centred `deck.error` is `balance` and centred | PASS | `chromium/web-wrap-deck-error-390-dark.png` |
| – | Base rules: `h1` "All caught up" is balanced. `card-wrap` computes `hyphens: auto` and `overflow-wrap: break-word`. `<html lang="en">` | PASS | asserted in `wrap_cards_*` |
| 5 | Regression: the existing web e2e suite | PASS (293 passed, 0 failed) | `qa/screenshots/typography-web/logs/playwright.log` |
| 5b | Regression: person cards share the stage grid. Photo, name and description stay centred, photo keeps its size | PASS | `typography-web/web/chromium/web-study-person-revealed-390-light.png`, `…/web-study-person-revealed-1440-dark.png`, `…/web-study-person-front-1440-light.png` |

## Visual review
- Chromium 390 (the bug from the first pass): fixed. The front is 2 lines, "Donaudampfschifffahrtsges /
  ellschaftskapitän", centred, its ink 24–366 pt in a 390 pt window (24 pt margins both sides). The answer
  "Kapitän der / Donaudampfschifffahrtsgesellschaft" breaks at the space, is centred, and the long word fits.
  Nothing is clipped, light and dark (`chromium/web-wrap-compound-revealed-390-dark.png`, `…-front-390-light.png`).
  The break is an `overflow-wrap` break with no hyphen, at an arbitrary point ("…ges / ellschaft…"). Chromium
  doesn't hyphenate German under `lang="en"`. It meets "breaks instead of clipping". Not counted as a bug:
  WebKit hyphenates ("…ge- / sellschaftskapitän").
- Chromium 1440: "Donaudampfschifffahrtsgesellschafts / kapitän", unchanged from the first pass.
- WebKit, both widths: unchanged and clean.
- Short phrase, planet question (left-aligned, leading, even rag), editor/tokens footnotes, deck error: unchanged
  and clean in light and dark.
- Person cards (the same stage grid): at 390, 768 and 1440, light and dark, the photo, name and description are
  centred. The photo is not stretched by the `1fr` track. Measured with `screen-sample.py compare` against
  `qa/screenshots/qa-seedcheck-web/` (main, before this branch): 390 front/revealed and 768 front/revealed are
  0 pt offset in both browsers. 1440 rows are 0 pt apart, except the counter row (+5 to 7 pt). The horizontal
  shift is the desktop sidebar, which the older baseline doesn't have. The photo is the same size.

## Bugs
None open.

## History
First pass @ 3d3e967: FAIL. In Chromium at 390, a long card word widened `#study-stage` (auto grid track sized to
min-content; Chromium's `overflow-wrap: break-word` doesn't lower min-content). The front was clipped at 549 pt
wide and the stage scrolled sideways (scrollWidth 597 / clientWidth 390). Fixed in 8ea0038 with a
`minmax(0,1fr)` track. The `tokens_list` date check in `web/e2e/settings.spec.ts` was fixed in 9aa3168 (test bug).

Left for the user: none. Accessibility (text sizes) deferred per docs/testing.md.
