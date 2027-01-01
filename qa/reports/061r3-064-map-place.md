# QA: 061 Revision 3 (map takes the stage, amended N12) + 064 (place card shows one line)

Verdict: **FAIL** (web at 1280 only; iOS and web 390 pass)
Date: 2027-01-01 · Simulator: iPhone 17 Pro / iOS 27 · Web: Chromium + WebKit (Playwright)
Tree: int/map-place 53a07761 merged into qa/map-place (iOS 1436b1d5 + c24113d3, web dab008e8 + 599edf5d)
Runs: `qa/screenshots/qa-mapplace-r4/` (iOS mock, on 1436b1d5), `qa/screenshots/qa-mapplace-e2e4/` (iOS live, on 53a07761,
with recordings), `qa/screenshots/qa-mapplace-web3/` (web, full set of the five specs), `qa-mapplace-web4/` +
`qa-mapplace-web5/` (web reruns after test fixes)
Commands:
- `scripts/ios-ui-test.sh --split 3 qa-mapplace-r4 -only-testing:…/PlaceMapUITests …/StationMapUITests …/GeoMapUITests
  …/MarketingUITests/testMarketing_5_appStore`: ✅ 25 passed, 0 failed, 4 skipped (the 4 `_liveAPI` tests)
- `UI_RECORD=1 scripts/e2e.sh qa-mapplace-e2e4 -only-testing:…/testPlace_againRequeueOneLine_liveAPI
  -only-testing:…/testPlace_importedPlace_liveAPI`: ✅ 2 passed
- `scripts/web-e2e.sh qa-mapplace-web3 e2e/{place,map-card-stage,station-map,geo,transit}.spec.ts`: ❌ 38 failed, all
  at 1280 / 1440 wide except 2 test bugs (fixed, see below) and 1 timing flake
- `scripts/web-e2e.sh qa-mapplace-web4 … --grep "place_oneLine|map_menuEditor_390|geo_heldInput"`: 12 passed, 1 failed
  (menuEditor, test bug); `qa-mapplace-web5 … --grep map_menuEditor_390`: ✅ 3 passed
- Full iOS suite: not run locally (CI's job; only the affected classes run here, docs/testing.md).

The c24113d3 merge (short-stage headroom rule) came in after the mock run. The live run on the merged tree measured the
same 17 Pro frames (map 266.67–722, name row top 142), so the mock run still holds for the iPhone 17 Pro. iPhone SE
(AC 7) was not run locally.

## Acceptance criteria

### 061 Revision 3 (amended N12, 2027-01-01)
| # | Result | Evidence |
|---|---|---|
| 14 iOS: map 455.3 ± 2 (266.7–722) on every map card, same top, front + revealed | PASS | place, station map, lines (049 square 402, bottom 722), location place/name-it, fallback: every band 266.67 + 455.33 (logs `qa-mapplace-r4/logs/*`, `assertMapCardFrame`); `r4/study-place-oneline-front-light.png` |
| 14 iOS: bar ink → name ink 43 ± 2 | PASS | `r4/study-place-oneline-front-dark.png`: bar ink ends 106, name ink starts 149.67 → **43.7** (screen-sample `bands`). Badge cards only: cards without a badge row put the name 24 above the map (N10, name row top 202) |
| 14 iOS: map ink → "Show answer" unchanged (80) | PASS | `r4/study-place-oneline-front-light.png`: map ink ends 715.7, "Show answer" ink 795.7 → 80 (dark 86: the dark map fade reaches the background sooner) |
| 14 web 390 × 844: bar ink → name ink 43 ± 2, map ≈ 462 ± 2, map ink → Show answer 93 ± 2 | PASS | `web3/web/chromium/web-study-place-oneline-front-390-light.png`: bar ink 30–46.5, name ink 89 → **42.5**; map frame 205.1 + 461.9 (mapStage notes, both browsers); map ink → Show answer 94 (tol 20) |
| 14 web 1280 (the R2 table AC 1 / 9 / 10 / 11, which R3 keeps): 246.1 at 1280 × 800, 286.1 at 1280 × 900 | **FAIL** | Bug 1 |
| 15 map bottom → result 24 ± 1; result → action row ≥ 24 | PASS | iOS: `assertGap` in PlaceMap/GeoMap/StationMap; web mapStage 390: mapToResult 24 on all cards |
| 16 start zoom = central-box fit ± 2 %, same for two stations, pinch-out to 1× | PASS (iOS, web 390) | iOS: La Défense and Châtelet 194.0 % vs fit 193.7 % (`testPlace_startView`), `r4/study-place-start-ladefense-light.png`, `r4/study-place-ladefense-1x-light.png`; web 390: 193 %. Web 1280 × 800: **181 %** (was 183 %, spec "start zoom unchanged"), 1280 × 900: **193 %** (was 195 %): Bug 1 |
| 17 lines-map card: name row → map 24 ± 1 | PASS | `r4/store-13-lines-revealed-dark.png`, StationMap lines checks; web 390 mapStage |

### 064
| # | Result | Evidence |
|---|---|---|
| 1–3 (API, MCP text) | unit (api-engineer); not re-checked here | — |
| 4 hidden Châtelet: one `study.lines.roundel` "1" + one `study.lines.more` "and other lines", nothing else | PASS (iOS + web) | iOS log: roundels [(161, 198.67, 44, 44)] only, one mark (the tree leak of the previous QA pass is fixed); `r4/study-place-oneline-front-light.png` / `-dark.png`; web `web4/web/chromium/web-study-place-oneline-front-390-light.png` |
| 5 La Défense: one roundel, no mark | PASS | `r4/study-place-oneline-single-dark.png`, `web4/web/*/web-study-place-oneline-single-*` |
| 6 revealed (Show answer / wrong / right): 1 4 7 11 14, no mark | PASS | `r4/study-place-oneline-revealed-dark.png`; iOS log "more marks []"; web place_oneLine (both browsers, 390 + 1280) |
| 7 nothing moves on reveal | PASS | iOS station/map frames equal; web "reveal deltas" all 0 |
| 8 past card shows the revealed row | PASS | `r4/study-place-past-light.png` (five roundels, no mark, "Rated Forgot") |
| 9 / 10 (unit) | engineers' tests | — |
| 11 mark in recededInk, no ring/fill | PASS | mark #8A8A88 light and dark (previous pass, re-seen on the r4 shots) |
| Again re-queue: no frame of the hidden face shows the revealed row | PASS | iOS live: 20 samples after the re-serve, all hidden = ["1"]; recording `e2e4/recordings/testPlace_againRequeueOneLine_liveAPI.mp4` 53.9–54.5 s: the card fades in as "Châtelet / 1 +" from blank, no 4 7 11 14 on any frame. Web: 2 793–2 798 samples per Again, "flash frames 0", both browsers |

## Visual review (docs/design-system.md checklist)
- [x] background edge to edge, light + dark (iOS r4, web 390 + 1280)
- [x] nothing competes with the name; the "+" reads as receded text, not a roundel
- [x] top-bar circle buttons aligned, 44 pt
- [x] long text: n/a to these cards (unchanged)
- [ ] Dynamic Type XL: deferred (no accessibility checks for now)

## Test changes in this pass (qa-owned)
- `ios/LaCarteUITests/Support.swift`: `MapCardStage.height` 455.3, name row tops 142 / 202 (amended AC 14).
- `web/e2e/*`: 390 band 461.9, map top 205.1, name tops 82 / 142; `390x462` roundel lists (measured: same as 468);
  `place_oneLine` waits out the API's ≈ 1 min learning step after Again (it timed out at 15 s: Châtelet is the only card
  left); `map_menuEditor` clears the selection left by its double-click before the right-click (a selection keeps the
  browser's Copy menu by design, Study.svelte `oncontextmenu`); lines answer box excluded from the result-line check.
- 1280 expectations are left at the spec's R2 numbers on purpose (Bug 1).

## Bugs
1. **Web 1280: the amended 6 px headroom also shrinks the desktop map (061 R2 table / AC 16–17 regress).**
   `web/src/components/MapCardStage.svelte` (dab008e8) adds `pt-1.5` to `study.front` at every size. The amendment only
   changes 390 × 844 ("Web 390 × 844: … take the 6 px from the map"; R3 keeps the rest of the R2 table; "Start zoom
   unchanged on both").
   Repro: `scripts/web-e2e.sh <run> e2e/map-card-stage.spec.ts e2e/place.spec.ts --grep "1280"`.
   Expected at 1280 × 800: map 246.1 tall, top 284.9, name row top 152 (badges) / 212 (none), start zoom 183 %. At 1280 ×
   900: map 286.1, start zoom 195 %. Actual: map **240.1**, top 290.9, name tops 158 / 218, zoom **181 %**; at 1280 × 900
   map **280.1**, zoom **193 %**. Knock-on failures: lines card label "Pont Neuf" 15.6 px from the 240.1 frame's edge (N5
   wants ≥ 24), `map_roundels_1440` and `map_lines_1440` (640 × 280 frame, no N12 roundel list for it), `geo_name_paris_world_1280`
   (Brest map 280.1). Fix: apply the headroom only where the amendment asks for it (the phone-width layout), or have
   the architect amend the 1280 table and N13's 1280 zoom values; then QA updates the 1280 numbers.

Flake, not filed: `geo_heldInput_1280` (click while held 173 ms, limit 150) failed once during the parallel iOS run,
passed on the rerun.

Tooling request: the live re-queue test needs ≈ 1 min of wall clock per Again because the API's learning step is real
time (iOS 45 s wait, web three Agains ≈ 3 min per variant). A test-only API hook to set a card's due time (or a shorter
learning step in the e2e seed) would cut `place_oneLine` from 1.7 min to ≈ 20 s per variant.
