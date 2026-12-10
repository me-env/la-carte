# QA: Landing page (/) desktop layout

Verdict: PASS
Date: 2026-12-10 · Branch `feat/landing-desktop` at 098df2d (tests added on top) · Browsers: Playwright Chromium + WebKit, web-render.sh (WebKit)
Spec: `docs/marketing/web-landing.md` "Layout" (2026-12-10), plus the owner's complaint "it does not use properly the space of the screen on pc".
Runs: `qa/screenshots/landing-desktop-web/web/{chromium,webkit}/landing-<w>-<scheme>-<state>.png` (48 full-page),
`qa/screenshots/landing-desktop/render/{set,testflight,unset}/landing-<w>-<scheme>-*.png` (24 full-page, 2x, with boxes.json)
Commands: `scripts/web-e2e.sh landing-desktop-web landing-layout` (✅ 54/54), `scripts/web-render.sh --root . --only landing
--width 390,768,1280x900,1440x900` x 3 store states (✅ 24 cases, 0 overflow/broken/CSP/console),
`design-review.py --mode web` on all 24 (✅ no FAIL/WARN), full web E2E suite `landing-desktop-full` (621/622; the one failure is a load flake on /connect, below)

Store states: `appstore` = LA_CARTE_APP_STORE_URL set (render `set`); `testflight` = only
LA_CARTE_TESTFLIGHT_URL=https://testflight.apple.com/join/TEST1234; `none` = neither (render `unset`).
`scripts/web-e2e.sh` gained a `beta` API (TestFlight URL + the fake PostHog key) for the TestFlight state.

## Criteria
| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | ≥960: hero copy + CTA and demo phone both in the first 1280x900 viewport | PASS | Measured (all 3 states, both browsers, 1280 + 1440): demo figure y 64 → 678, CTA bottom ≤ 519, browser link 483–503, all < 900. `render/testflight/landing-1280x900-light-unset.png`, `render/set/landing-1440x900-dark-set.png` |
| 2 | ≥960: one 960 frame, centred, three equal columns (56 gaps); copy over cols 1–2, phone fills col 3, copy centred on it; action row with "Or use it in your browser" beside the CTA | PASS | Asserted per test: frame left (vw−960)/2, demo x = left+2·(282.7+56), width 282.7; copy centre within 3 px of phone centre; browser link right of the CTA, same row (±4 px) |
| 3 | ≥960: gallery three across at column width, widget on the phones' bottom line, captions on one baseline | PASS | Asserted: shots x at the three column lefts, width 282.7; media bottoms equal ±1.5 px; three caption bottoms equal (rounded); each caption one line. `chromium/landing-1280-dark-testflight.png` |
| 4 | ≥960: feature lines three across, bold lead on its own line, left-aligned | PASS | Asserted: li x at the column lefts, same top. Same screenshots |
| 5 | ≥960: How it works: heading + lead line in col 1, diagram centred on cols 2–3, tops aligned | PASS | Asserted: heading x = frame left, lead visible, diagram centre within 2 px of cols 2–3 centre, top within 3 px of heading top |
| 6 | No horizontal overflow, nothing clipped, all widths | PASS | `scrollWidth ≤ clientWidth`; no visible element past either page edge; no text wider than its box; web-render overflow 0 on all 24 |
| 7 | 390: single centred column, CTA reachable, nothing clipped | PASS | Asserted: phone under the copy and centred, person + metro side by side, widget under them, its caption one line, lines stacked, no lead line; CTA and browser link scrolled into view and in the viewport. `render/testflight/landing-390-light-unset.png` |
| 8 | 768: same column, 640 max | PASS | Asserted hero copy ≤ 640 wide. `render/set/landing-768-dark-set.png` |
| 9 | `#app-store-link` / `#testflight-link` / `#web-app-link` / `#osm-credit-link` present when expected | PASS | Per state: App Store badge only with the App Store URL; TestFlight pill only with the TestFlight URL (href exact); "Coming soon to the App Store" with neither; browser link (`/app/`) and OSM credit (OSM copyright URL) always |
| 10 | Click events through analytics.js's allow-list | PASS | `landingClicks_testflight_{390,1280}` (both browsers): `testflight_clicked` once, `web_app_opened` once, OSM credit as `$autocapture`; `landingClicks_appstore_1280`: `app_store_clicked`. PostHog intercepted locally, off-site clicks cancelled (nothing opens on the Mac) |
| 11 | No console/CSP errors; images load | PASS | helpers.ts guard on every test (0 CSP, 0 console); every `<img>` complete with naturalWidth > 0 after scrolling the lazy ones in; web-render broken images 0, CSP/console 0 |
| 12 | Owner: "uses the space of the screen on pc" | PASS | At 1280/1440 the page is a 960 frame with the hero side by side (copy left, phone right) and every row three-up; first screen shows the product and the action. See the two desktop renders above |

## Visual review (docs/design-system.md, Web)
- [x] Light + dark backgrounds edge to edge; dark screens carry a visible ring (`render/set/landing-1440x900-dark-set.png`)
- [x] One filled pill (TestFlight) as the only strong action; App Store badge unmodified at 40 px
- [x] Captions short, one line, credit small under the metro caption at every width
- [x] Contrast measured ≥ 5.03:1 (design-review), no overflow, no broken image
- [x] 390 and 768 match the one-column rules; no desktop-only lead line below 960
- Accessibility checks (text size, VoiceOver): deferred (docs/testing.md)

## Notes (not defects)
- Neither-store state at ≥960: "Coming soon to the App Store" (15 px, secondary) sits beside the 17 px browser link;
  the spec's action row names only the pill/badge cases. Reads fine (`render/unset/landing-1280x900-light-unset.png`).
- Column 3 above the widget is empty by design (widget on the phones' bottom line).
- WebKit's own full-page capture injects a `<style>` the site's CSP refuses; the test drops only that one console line
  and CSP report logged during the capture (a Playwright artefact, not the page). The web-render.sh renders, which
  don't inject styles, show 0 CSP/console errors.

## Full suite
`scripts/web-e2e.sh landing-desktop-full`: 621 of 622 passed. Failed once: chromium `siteFunnel_connectClaude`
(`connector_copied` missing: the clipboard copy event on `/connect/claude`, under full-suite load). This branch doesn't
touch `/connect` or `copy.js`; `scripts/web-e2e.sh landing-desktop-rerun site-funnel --repeat-each 3` passed 78/78.
Treated as a pre-existing flake, not a regression of this branch.

## Bugs
None.
