# QA: Web study screen on large screens (docs/design/web-app.md §15)

Verdict: **FAIL** (one regression: République map loses its "Temple" label at 1440×900; everything §15 asks for passes)
Date: 2026-12-10 · Branch `feat/web-large-screen` at `5672035` (worktree `la-carte-wt/web-large`) · Chromium + WebKit (Playwright)
Runs: `qa/screenshots/web-large/` (affected specs, `--baseline 3b4e480`, i.e. before the change → `web-large-base/`),
`qa/screenshots/web-large-ls/` (new spec, final), `qa/screenshots/web-large-full/` (full suite)
Commands: `scripts/web-e2e.sh --baseline 3b4e480 web-large e2e/large-screen e2e/station-map e2e/person-lines e2e/study e2e/desktop-screens e2e/screens e2e/desktop.spec` (❌ 2 regressions, below),
`scripts/web-e2e.sh web-large-ls e2e/large-screen` (✅ 33 passed), `scripts/web-e2e.sh web-large-full` (❌ 550 passed, 2 failed: the same two)

## New test: `web/e2e/large-screen.spec.ts`
At 1280×800, 1440×900, 1920×1080, light + dark (Chromium; WebKit 1440 light), for a word, person, station map and lines
map card: question side, revealed, and the next card. Measures text by its Range rects and pictures by their boxes (only
visible ink), merges them into vertical bands, and checks the card → row-label gap ≥ 64 and ≥ 2× the largest gap between
bands; the rating row (`#study-rating-row` box and its label tops) doesn't move on reveal or to the next card (word → person
crosses card types); the row's lowest ink keeps ≥ 100 px to the window bottom; the stage doesn't scroll. Plus the report
menu centred on the content pane at 1280/1440, and Cards' filter/row menus staying popovers (not action sheets) when wide.
Checked against `3b4e480` (before the change): the same spec fails there at 1440 (gaps 17.6–36.8 px for person/map/lines,
report menu centred on the window at 720), so it discriminates.

## Acceptance criteria (§15.3 / §15.6)
| # | Criterion | Result | Evidence |
|---|---|---|---|
| 1 | Card → row gap ≥ 64 and ≥ 2× the card's largest inner gap, all four types, both sides, 3 sizes | PASS | Measured (same at every size; labels at 640/710/800): word front 305–325, word revealed 247–267 (inner 25); person front 223 (inner 18), revealed 119 (inner 18); map front 124 (inner 23), revealed 133 (inner 32); lines 114 (inner 28). `web-large-ls/web/chromium/web-large-{word,person,map,lines}-{front,revealed}-{1280,1440,1920}-{light,dark}.png` |
| 2 | Rating row doesn't move on reveal or between cards | PASS | `expectRowStill` ≤ 0.5 px, all 24 Chromium + 4 WebKit runs; `…-next-*.png` |
| 3 | Not docked: row keeps room above the window bottom | PASS | key-cap bottom → window bottom ≥ 100 px at 1280×800 |
| 4 | Stage fits (no scroll) for these cards | PASS | `stageOverflow ≤ 0` in every state |
| 5 | Map cap 380 from lg (340 below) | PASS | `station-map.spec.ts` `expectCleanLayout` now uses the viewport's cap; label square stays the SVG's 340 viewBox (getBBox is in viewBox units) |
| 6 | Report menu centred on the content pane at 1280/1440 | PASS | centre = 232 + pane/2 within 1 px, 300 wide; `web-large-report-menu-{1280,1440}-{light,dark}.png` |
| 7 | Cards row/filter menus at 1280/1440 | PASS (n/a for centring) | When wide they are popovers at the pointer/button (§14.7), never the action sheet; no `dialog[open]`. `web-large-cards-{filter,rowmenu}-{1280,1440}-*.png` |
| 8 | `study.spec.ts` "photo box after reveal", "Forgot → Hard moves nothing" | PASS | full suite |
| 9 | `person-lines.spec.ts` at 1280×720, long caption | PASS (expected scrolling, pre-existing) | stage scrolls 27 px on the revealed/caption states (was 25 on `3b4e480`); 1440×900: 25 px, unchanged from baseline. `person-lines/*-1280-*.json` |
| 10 | Phone screenshots unchanged | PASS | every 390 PNG vs `3b4e480`: identical or anti-alias noise only (max 76 px over a threshold of 16/255 on one map stroke, no bbox shift); 768 (md) changes as specified (`md:pb-16`) |
| 11 | Desktop screenshots at 1280/1440 updated | PASS | regenerated in `web-large-full/`; all inspected below |
| 12 | Existing suites | **FAIL** | `map_station_1440_{light,dark}`: bug 1 |

## Visual review (full screens, light + dark)
- [x] Background edge to edge, sidebar + pane, both schemes
- [x] Card and row read as one centred group with clear space between; the row no longer touches the person caption or the map's name
- [x] Pictures bigger at lg (photo 214 × 267, map 319 px, at all three sizes), never crowding the row
- [x] Report menu centred over the pane, scrim over everything
- [x] Long text wraps, no truncation (person-lines)
- [ ] Text cards at 1920×1080 leave 276–329 px between card and row: reads loose but intended (§15.5, declined after round 3); flag only if the owner finds them disconnected
- Accessibility (text sizes, VoiceOver): deferred (docs/testing.md)

## Bugs
1. **République's station map drops the "Temple" label at 1440×900 (regression).** `scripts/web-e2e.sh web-large e2e/station-map --project=chromium`
   → `map_station_1440_{light,dark}`: "République labels" expected `Arts et Métiers, Filles du Calvaire, Goncourt, Parmentier, Temple`
   (the spec 049 measured set, same as iOS, and what `3b4e480` draws), actual has no `Temple`. 390 is unaffected. Cause (likely): the
   map is drawn larger now (≈319 px vs 292 at 1440×900), and the label sizes are measured with `getBBox()` on text rendered at that
   scale, so rounding (`Math.ceil`) tips Temple's box over its slot; the label set then depends on the window size. Either measure
   label sizes independent of the drawn scale so every size draws the same set, or (design lead's call) accept a size-dependent set
   and record the desktop set in spec 049. Screens: `qa/screenshots/web-large/web/chromium/web-study-map-republique-1440-light.png`
   (no Temple) vs `qa/screenshots/web-large-base/web/chromium/web-study-map-republique-1440-light.png` (Temple left of the hub).
