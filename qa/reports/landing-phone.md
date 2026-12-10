# QA: Landing page at phone and laptop widths (fix/landing-phone)

Verdict: PASS
Date: 2026-12-10 · Browsers: Playwright Chromium + WebKit · Branch head under test: 35221f2
Run: `qa/screenshots/landing-phone-web/web/{chromium,webkit}/landing-<w>-<scheme>-<state>.png` (96 full-page PNGs, local only)
Commands: `scripts/web-e2e.sh landing-phone-web landing-layout.spec.ts` on the branch (102 passed: 96 layout + 6 click
events). The same spec against main's site (temp worktree of `main`, `-g landingLayout`): 96 failed, as expected.

## What the spec now covers (`web/e2e/landing-layout.spec.ts`)
Widths 375, 390, 402, 440 (phones: isMobile, hasTouch, DPR 3), 768, 1280x900, 1440x900, 1512x982; light + dark; all
three store states (App Store, TestFlight, neither); Chromium and WebKit. 96 cases.

| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | `.widget` ≥ 160×160 below 960 px; 282.7±1 square from 960 px | PASS | every case; `webkit/landing-402-light-testflight.png`, `chromium/landing-375-light-testflight.png` |
| 2 | Phone widths: app icon, h1 text (its Range, not the block), widget, widget caption (figcaption and its text) centred within 1 px of the viewport centre | PASS | 48 phone cases |
| 3 | `#connect-link` has exactly 1 client rect at every width | PASS | all cases; `webkit/landing-1440-light-testflight.png` |
| 4 | Diagram: "study" / "over the API" right edges < left arrow x < right arrow x < "add cards, quiz" / "over MCP" left edges; gap between the groups ≥ 40 px | PASS | all cases; `webkit/landing-402-dark-testflight.png` |
| 5 | Every diagram `<text>` inside the SVG's own box (code-review request) | PASS | all cases |
| 6 | `scrollWidth === clientWidth` (and clientWidth = device width) | PASS | all cases |
| 7 | No console errors or CSP violations; every visible image loaded (`naturalWidth > 0`, widget checked explicitly) | PASS | `problems` fixture + `broken` list, all cases |
| 8 | Earlier landing layout (960 frame, columns, CTA in first screen, one-column order) still holds, incl. 1512 | PASS | all cases |

## The test catches the bug (run on main)
Same spec on main's site, first failing assertion per group:
- Chromium 375/390/402/440: `the widget image has a box` (the 0×0 widget). WebKit at the same widths passes it.
- Chromium 1280/1440/1512: `#connect-link on one line` (the link wraps on main).
- Everything else (WebKit all widths, Chromium 768): `'over the API' left of its arrow` (labels inside the arrows on main).

## Visual review (full-page screenshots opened)
- WebKit 402 light + dark (TestFlight): icon, title, CTA and browser link centred; the demo phone, person + metro side by
  side, the widget at about 170 px centred with its one-line caption; "How to connect" on one line; diagram labels on the
  outer side of the arrows with a clear centre gap, nothing touching the node edges; footer aligned. Dark: same, all
  surfaces/hairlines visible.
- WebKit 1440 light: 960 frame centred, hero copy beside the phone, the three gallery items on one bottom line, widget
  the column's width, feature lines three across, How it works lead in column 1 and diagram on columns 2-3.
- Chromium 375 light: widget present and centred (the fixed bug); same layout as WebKit.
- [x] background edge to edge, light + dark
- [x] nothing clipped or overflowing (measured)
- [x] long text wraps without truncation

Observations (not defects): at 375 in Chromium the OSM credit wraps to two centred lines under "Learn the metro"
(WebKit keeps one line); the arrows now sit inboard of the node centres (x 120/220 in a 340 viewBox), which reads as
symmetric and fine.

## Bugs
None.
