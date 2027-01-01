# QA: 061 Revision 3 (map takes the stage, amended N12) + 064 (place card shows one line)

Verdict: **PASS** (final web re-validation on int/map-place 89981dd9, merged as 7a82f634: Bugs 2 and 3 fixed; iOS and
web 390 passed earlier and are unchanged by these web-only fixes)
Date: 2027-01-01 · Simulator: iPhone 17 Pro / iOS 27 · Web: Chromium + WebKit (Playwright)
Tree: int/map-place 53a07761 merged into qa/map-place (iOS 1436b1d5 + c24113d3, web dab008e8 + 599edf5d); re-run on
int/map-place 21884c5c (`md:pt-0`, web-only) merged as 55aed55b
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
- Re-run on 55aed55b: `LACARTE_AGENT=qa-mapplace-web scripts/web-e2e.sh qa-mapplace-web5 e2e/{place,map-card-stage,station-map,geo,transit}.spec.ts`
  (Chromium + WebKit; replaces the earlier menuEditor-only web5 folder): ❌ 163 passed, 12 failed, 19 skipped (11.5 min).
  Failures: `mapStage_1280{,x900}_{light,dark}` ×2 browsers (Bug 2) and `place_study_1280_{light,dark}` ×2 browsers (Bug 3).
  iOS not re-run: the change is web-only.
- Final re-run on 7a82f634 (spec 3466d402: 061 N13/AC16 start = max(box fit, width fill); web 4c1a3e57 + 89981dd9: names
  ≥ 24 px in on their text box): `LACARTE_AGENT=qa-mapplace-web scripts/web-e2e.sh qa-mapplace-web6
  e2e/{place,map-card-stage,station-map,geo,transit}.spec.ts` (Chromium + WebKit): 169 passed, 6 failed, 19 skipped;
  all 6 in place.spec.ts on QA's own width-fill formula (centred W / (3.2·s) = 240.8 % where the start is centred on the
  central box, so the fill reaching both sides is 246.0 %; test fixed). `qa-mapplace-web7 e2e/place.spec.ts`:
  ✅ 36 passed, 2 skipped (by design), 0 failed. map-card-stage, station-map, geo, transit: green in web6.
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
| 14 web 1280 (the R2 table AC 1 / 9 / 10 / 11, which R3 keeps): 246.1 at 1280 × 800, 286.1 at 1280 × 900 | PASS (55aed55b) | mapStage notes, both browsers, all five cards: 1280 × 800 map 246.1 × 640, top 284.9, name row top 152 (badges) / 212 (none); 1280 × 900 map 286.1, top 314.9, name tops 182 / 242; map → result 24. `web5/web/chromium/web-study-mapstage-*-1280*-light.png` |
| 15 map bottom → result 24 ± 1; result → action row ≥ 24 | PASS | iOS: `assertGap` in PlaceMap/GeoMap/StationMap; web mapStage 390: mapToResult 24 on all cards |
| 16 (amended 2027-01-01) start zoom = max(central-box fit, width fill) ± 2 %, same for two stations, pinch-out to 1× | PASS (final: iOS, web 390, web 1280) | Final (web7): 390 La Défense and Châtelet 193 % (rule 192.6); 1280 × 800 both 246 % (rule 246.0, the width fill, base reaches both side fades: `expectBaseFillsWidth` green both browsers, `qa-mapplace-web7/web/webkit/web-study-place-front-1280-light.png`); 1280 × 900 Pont de Neuilly 198 % (rule 198.2; the spec text's "195 %" is the centred estimate, inside AC 16's ± 2 %). Earlier pass: | iOS: La Défense and Châtelet 194.0 % vs fit 193.7 % (`testPlace_startView`), `r4/study-place-start-ladefense-light.png`, `r4/study-place-ladefense-1x-light.png`; web 390: 193 %. Web 1280 × 800 on 55aed55b: **183 %** (central-box fit 183.3 %), same for La Défense and Châtelet; 1280 × 900: 195 % (Pont de Neuilly), `web5/web/chromium/web-study-place-front-1280-light.png`. The base no longer reaches the side fades at 1280 × 800: Bug 3 |
| 17 lines-map card: name row → map 24 ± 1; N5 names ≥ 24 px in | PASS (final) | Final (web6), name text box (getBoundingClientRect, halo not counted, manager decision) → frame edge: 1280 × 800 Chromium "Cité" 64.7, WebKit "Pont Neuf", "Cité" 25.8; 1280 × 900 Chromium 3 names 35.9, WebKit 27.5; 390 six names ≥ 53.3; `map_lines_1440` Chromium: a subset of 049's six, ≥ 35.9. `qa-mapplace-web6/web/webkit/web-study-mapstage-lines-front-1280-light.png`, `…/chromium/web-study-mapstage-lines-front-1280x900-dark.png`: names in the clear area, none clipped or in the fade. Earlier pass: | `r4/store-13-lines-revealed-dark.png`, StationMap lines checks; web 390 mapStage |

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
- 1280 expectations are left at the spec's R2 numbers on purpose (Bug 1); they pass on 55aed55b unchanged.

## Test changes, final pass
- `place.spec.ts`: `startZoom` = max(box fit, width fill) with the width fill taken from the central box's centre
  (the base's ±1.6 units reaching both side edges); the literal 183 / 195 expectations replaced by that rule.
- `station-map.spec.ts`: Châtelet on the 286 square asserted by rule (non-empty subset of 049's six, no landmark,
  each name's text box ≥ 24 px in); labels measured with getBoundingClientRect in `expectEdgeClearance`.
- `map-card-stage.spec.ts`: `edgeClearance` measures names and landmarks (`study.map.place` added) on their text box.

## Bugs
All fixed; history below.
1. **Fixed in 21884c5c (verified on 55aed55b).** Web 1280: the amended 6 px headroom shrank the desktop map. Now 246.1 /
   286.1, tops 284.9 / 314.9, name rows 152 / 182, start zoom 183 % / 195 %. Knock-ons cleared: `map_roundels_1440`,
   `map_lines_1440` (Chromium; WebKit skips it by design), `geo_name_paris_world_1280` pass in both browsers.
2. **Fixed in 4c1a3e57 + 89981dd9 (verified on 7a82f634).** Web 1280: lines-map card station labels sit closer than 24 px to the map frame's edge (061 N5).** Not a headroom
   knock-on: on the 246.1 frame it still fails. The 049 square at 1280 is 246.1 / 286.1 wide (N14, min(width, H)), labels
   at their own size, and no label is dropped near the edge.
   Repro: `scripts/web-e2e.sh <run> e2e/map-card-stage.spec.ts --grep "mapStage_1280"` (Châtelet lines card, front and revealed).
   Measured (label box → nearest frame edge, N5 wants ≥ 24): 1280 × 800 Chromium "Pont Neuf" 17.8; WebKit "Pont Neuf"
   21.8 and **"Pyramides" −0.5** (the label crosses the frame's left edge, visible in
   `qa-mapplace-web5/web/webkit/web-study-mapstage-lines-front-1280-light.png`: "Pyramides" starts at the square's left
   edge, inside the fade); 1280 × 900 "Hôtel de Ville" Chromium 16.9, WebKit 23.5. Expected: every `study.map.label`
   box ≥ 24 from each frame edge, else dropped (N5), on both faces. Fix in `web/src/components/StationMap.svelte` /
   `web/src/lib/transitMap.ts` label placement (measure the label box on the frame drawn, drop it when it is within 24).
3. **Fixed by spec 3466d402 (start = max(box fit, width fill)) + 4c1a3e57 (verified on 7a82f634: 246 %, base reaches both
   side fades).** Web 1280 × 800: the place card's start view leaves paper strips inside both side fades (057 AC 17 / critic item 2
   regress; spec conflict to settle).** With N13's central-box fit (183 % on the 640 × 246.1 frame) the Paris base is
   ≈ 490 px wide in a 640 px frame: no non-paper pixel within 70 px of either side at mid-height (left 0, right 0, both
   browsers, La Défense and Châtelet). See `qa-mapplace-web5/web/chromium/web-study-place-front-1280-light.png`: the
   base ends ≈ 80 px short of the frame's left and ≈ 70 px short of its right, the fades run over empty paper.
   1280 × 900 (195 %) still fills. 061 R3 N13 says it "replaces 057 N15 for place cards", but also "desktop … only N13
   changes what you see", and 057 AC 17 (the base reaches both side fades at 1280 × 800 / 900) was a critic fix.
   Repro: `scripts/web-e2e.sh <run> e2e/place.spec.ts --grep "place_study_1280"`.
   Action: architect decides. Either the desktop start is `max(N13 fit, width fill)` (≈ 229 % at 1280 × 800, as 057
   N15) and web-engineer implements it, or 057 AC 17 is retired for place cards and QA drops the check.

Flake, not filed: `geo_heldInput_1280` (click while held 173 ms, limit 150) failed once during the parallel iOS run,
passed on the rerun.

Tooling request: the live re-queue test needs ≈ 1 min of wall clock per Again because the API's learning step is real
time (iOS 45 s wait, web three Agains ≈ 3 min per variant). A test-only API hook to set a card's due time (or a shorter
learning step in the e2e seed) would cut `place_oneLine` from 1.7 min to ≈ 20 s per variant.
