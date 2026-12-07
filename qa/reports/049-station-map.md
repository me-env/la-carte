# QA: 049 Station map (Paris map cards)

Verdict: **PASS** (final re-validation 2026-12-07 after 77753be / merge 36f0d92: the last open bug, iOS map labels in
the accessibility tree, is fixed; every criterion passes on iOS and web)
Date: 2026-12-07 (first run 2026-12-06, commit 81a0d27) · Simulator: iPhone 17 Pro / iOS 27 · Branch `feat/049` (worktree `la-carte-wt/feat-049`)

## Final re-validation, 2026-12-07 (after 36f0d92: labels, roundels, credit halo drawn in a Canvas)
Runs (iOS only; web is unchanged since its PASS below):
- `scripts/ios-ui-test.sh --split 049-mock -only-testing:…/StationMapUITests -only-testing:…/TransitUITests` ✅
  9 passed, 0 failed, 2 `_liveAPI` skipped (2.5 min, 3 shards). This includes `testStationMap_study` with the strict
  `assertMapOneElement` (no `XCTExpectFailure`) on all 6 map states × light/dark: 0 unidentified static texts inside
  `study.map` (was 18 to 145), `study.map.credit` still found and contained, and the gallery (light + dark).
  `qa/screenshots/049-mock/`.
- `scripts/e2e.sh 049-e2e -only-testing:…/testStationMap_importedMap_liveAPI -only-testing:…/testTransit_importedStrip_liveAPI`
  ✅ 2 passed. `qa/screenshots/049-e2e/` (La Défense: "Pont de Neuilly", roundel 1, credit, as before).

Canvas drawing unchanged: every study screenshot of the pre-fix run (`049-mock-study/`, 24 files) was pixel-diffed against
the new `049-mock/` (threshold 24/255, status bar excluded). Differences sit only on label and roundel glyph edges
(1.6k to 8k px per 2.6 Mpx screen); side-by-side zooms (Châtelet front light, La Défense) show the same names, positions,
halos (Pyramides over line 7, Hôtel de Ville over line 5, Pont de Neuilly over the Seine) and roundels: sub-pixel
antialiasing only. The credit area differs by at most 27 px. Gallery screens (`gallery-station-map-{1..6}-{light,dark}`)
were checked by eye: names, places, roundels, halos and credit as in the drawn-names table below, no clipped halo.

Bugs: none open. Former bug 1 (map labels 17× in the tree) is **closed**. Bug 3 below was closed by the spec amendment.

## Re-validation, 2026-12-07 (after 346c049)
Runs:
- `scripts/ios-ui-test.sh --split 049-mock -only-testing:…/StationMapUITests -only-testing:…/TransitUITests`:
  8 passed, **1 failed** (`testStationMap_study`, the strict one-element check, bug 2), 2 `_liveAPI` skipped.
  `qa/screenshots/049-mock/` (gallery, forest, menu, editor, Transit).
- `scripts/ios-ui-test.sh 049-mock-study -only-testing:…/StationMapUITests/testStationMap_study` (rerun once the
  one-element check stopped ending the test, so every later state still runs): **1 failed**, only on the 12 one-element
  checks (6 states × light/dark). Every other assertion of the walk passed: names in the label, reveal frames unchanged,
  0 changed map pixels, credit, roundels. `qa/screenshots/049-mock-study/` (all study states, light + dark).
- `scripts/e2e.sh 049-e2e -only-testing:…/testStationMap_importedMap_liveAPI -only-testing:…/testTransit_importedStrip_liveAPI`
  ✅ 2 passed. `qa/screenshots/049-e2e/`.
- `scripts/web-e2e.sh 049-web station-map.spec.ts transit.spec.ts` ✅ 26 passed, 14 skipped (WebKit 390 light only).
  `qa/screenshots/049-web/web/{chromium,webkit}/`. (A previous attempt sat 2.5 h in the Chromium 390 tests while the
  Mac stalled, a shell `ls` took over 2 min, and those 4 tests then failed on "element not found". The rerun right after was
  green in 52 s. Treated as host load, not a product failure.)

Fixes checked:
| Item | Result | Evidence |
|---|---|---|
| Bug 1: no line through a label's first or last letter | PASS | Châtelet now draws 6/7 (Louvre–Rivoli dropped), iOS `049-mock-study/study-map-front-{light,dark}.png`, web `chromium/web-study-map-front-390-light.png`. République's "Jacques Bonsergent" is dropped on iOS and Chromium. WebKit keeps it, and line 5 clears the "J" at 5× zoom. Zoomed checks: Les Halles, Pyramides, Opéra, Arts et Métiers (line 11 crosses mid-label at "r/t" or "s et", tier e), Hôtel de Ville ("V", mid-label) |
| Target roundels never dropped | PASS | République 3 5 8 9 11 present (`study-map-republique-*`, `web-study-map-republique-*`), Châtelet 1 4 7 11 14 present (11 at the top right) |
| No answer leak at La Défense | PASS | Only "Pont de Neuilly" (`study-map-terminus-*`, `049-e2e/study-map-live-front-light.png`, `web-study-map-terminus-*`). The iOS label no longer holds "Esplanade" (asserted, mock + live). Web asserts that no drawn label or place contains the station name |
| Band-only lines dropped | PASS | No 7bis on République (both clients) |
| Credit halo | PASS | Credit readable over strokes in the corner (Châtelet line 5, République line 5) |
| Châtelet bottom smear | PASS | Clean bottom edge on `study-map-front-*` and the web |
| Bug 2: one accessibility element for the map | FAIL then, **PASS** after 36f0d92 | See the final re-validation above |
| Bug 3: footer constant | Closed | Spec decision 17 amended (manager, 2026-12-06) |
| Sampled crossing (2 pt) | Accepted | Manager decision; no visible crossing found on any fixture |

Drawn names (screenshots + web `getBBox` texts):
| Station | iOS | Chromium | WebKit |
|---|---|---|---|
| Châtelet | Hôtel de Ville, Pont Neuf, Cité, Les Halles, Pont Marie, Pyramides + LOUVRE, SAINTE-CHAPELLE | same | same |
| République | Temple, Filles du Calvaire, Arts et Métiers, Goncourt, Parmentier; no place | same | + Jacques Bonsergent, + POMPIDOU CENTRE |
| Sentier | Bourse + LOUVRE | same | + Arts et Métiers |
| Grands Boulevards | Bonne Nouvelle, Opéra + LOUVRE | same | same |
| La Défense | Pont de Neuilly | same | same |

WebKit measures label text differently, so one more label fits on République and Sentier. Both maps were checked
clean at zoom (`webkit/web-study-map-{republique,sentier}-390-light.png`). The web test pins these WebKit sets
separately (`EXPECTED_WEBKIT`). Observation only: Safari users see one more name than iPhone and Chrome users.

CI shard `transit-maps` (Transit + StationMap): confirmed. It is named in `.github/workflows/ci.yml` and both classes
are `-skip-testing`'d in `rest`, so there is no double run. No other shard names either class. `docs/ci-cd.md` has the row
and "15 shards" (main: 14). Pre-existing, from main, for cicd-lead: the docs table still lists DeckFilter under `widget`,
although 5d1f04c moved it to `curves-lines`.

Test changes in this round (QA-owned):
- `StationMapUITests`:
  - `assertMapOneElement` is strict (no `XCTExpectFailure`). It runs on every map state and is recorded without ending the
    test.
  - The credit containment allows 0.5 pt (float rounding, 2e-5 pt).
  - La Défense expects "Pont de Neuilly" and no "Esplanade"/"Défense" (mock + live).
  - `chateletNames` and the Sentier list are kept: the label speaks every *offered* name, drawn or dropped
    (`StationMap.accessibilityLabel`), and Louvre–Rivoli and Arts et Métiers are still offered. Drawn names are judged
    on the screenshots.
- `web/e2e/station-map.spec.ts`:
  - The expected sets above are now exact, labels and places, with a WebKit override.
  - The leak check is a substring, not only an exact match.

## Bugs (closed in the final re-validation)
1. **Closed (36f0d92).** **iOS: map labels and map roundels are still in the accessibility tree, 17 times per label** (was bug 2). The fix
   in 90aa42d (`.accessibilityHidden(true)` on the labels' `ForEach` and on the halo `ZStack`, in
   `DesignSystem/StationMap.swift`) does not change what XCUITest sees. The count is identical to before the fix.
   - Repro: `scripts/ios-ui-test.sh <run> -only-testing:LaCarteUITests/StationMapUITests/testStationMap_study`.
   - The failure lists every unidentified static text inside `study.map`'s frame:
     - Châtelet front: 145 (each of the 6 names and 2 places × 17, plus the 9 map roundel numbers);
     - Châtelet lines card: 141;
     - La Défense: 18 ("Pont de Neuilly" × 17 + roundel "1");
     - Grands Boulevards: 59; République: 95; Sentier: 42.
   - Tree dump: `qa/screenshots/049-mock-study/logs/StationMapUITests_testStationMap_study.txt`, "static texts, per label".
   - Expected: `study.map` is one element (spec), so no static text inside it apart from `study.map.credit`.
   - The map's roundel numbers (`LineRoundel`) leak too; they were never hidden.
   - Verify the fix with this test, which is now strict and fails until it is fixed. Don't rely on the modifiers alone.

# First run, 2026-12-06 (commit 81a0d27, kept for history)

The screenshot folders cited below were overwritten by the 2026-12-07 runs (same names; `049-mock-gallery` and
`049-e2e-transit` are from the first run).

## Tests added or changed (QA-owned)
- `ios/LaCarteUITests/StationMapUITests.swift` (new): `testStationMap_study` (light + dark: Châtelet map front/revealed, Châtelet
  lines map front/revealed, La Défense, Grands Boulevards, République, Sentier), `_forest`, `_menuNoEdit` (light + dark), `_editor`
  (light + dark), `_gallery` (light + dark), `_importedMap_liveAPI`.
- `ios/LaCarteUITests/Support.swift`: `.mockStationMap` (`LA_CARTE_API=mock-station-map`).
- `ios/LaCarteUITests/TransitUITests.swift`: `testTransit_importedStrip_liveAPI` imported bundled Paris, which is now drawn as
  maps. It now imports **Lyon metro line A** (a bundle without map data, AC 3 / 29): Perrache's strip, revealed in place,
  `map: false`. A first attempt that read the Paris bundle file from the host disk hung for 10 minutes before any request:
  the simulator's read of `~/Documents` is behind a macOS privacy prompt. Don't do that in UI tests.
- `web/e2e/transit.spec.ts`: same change (Paris as agent `data`). The 039 assertions and screenshot names are unchanged.
- `web/e2e/station-map.spec.ts` (new): `map_station_*`, `map_lines_*`, `map_menuEditor_*` (390 + 1440, light + dark, Chromium;
  WebKit 390 light).
- `scripts/e2e.sh`: `testStationMap_importedMap_liveAPI` is in the default live list.
- CI: new named shard `transit-maps` (Transit + StationMap, ≈ 11 min estimated) in `.github/workflows/ci.yml`. Both classes are
  skipped in `rest`. `docs/ci-cd.md` shard table updated: 15 shards. **cicd-lead to confirm**: no existing named shard had
  ≈ 6 min of room, and the rule forbids `rest`.

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1–18 | PASS (unit) | `scripts/api-test.sh` green, `api/tests/test_station_map.py`. Live check of decisions 10, 11 and 14 below |
| 19 | PASS | `049-mock/study-map-front-{light,dark}.png` (final run; pre-fix `049-mock-study/`), `049-web/web/chromium/web-study-map-front-{390,1440}-{light,dark}.png`. 340 pt square centred; base map; strokes along tracks, fading at the edge; ringed centre; roundels at the edge crossings; credit bottom-trailing (≤ 6 pt from both edges, asserted); "?" under the map; the name absent from the tree before reveal |
| 20 | PASS | `study-map-revealed-*`: name replaces "?"; map, credit and slot frames unchanged (±0.5 pt); **0 changed pixels** in the map square across the reveal (`changedPoints`, logged); rating row only after reveal. Web: Space, boxes ±0.5 px |
| 21 | PASS | `study-linesmap-front-{light,dark}.png`, `web-study-linesmap-front-*`: no stroke, no map roundel, no line colour; every non-centre dot the same grey ring; "Châtelet" + five "?" roundels; the map label names no line |
| 22 | PASS | `study-linesmap-revealed-*`, `study-linesmap-forest-revealed-light.png`: strokes and map roundels of 1 4 7 11 14 only; row filled `1 4 7 11 14`; off-line dots receded (visibly dimmer; web `opacity-30`); labels, dots, name and roundel row don't move (frames asserted). Labels identical on both faces (compared front/revealed shots) |
| 23 | PASS | `study-map-shared-*`, `web-study-map-shared-*`: 8 + 9 drawn side by side along the shared track (web: two `study.map.stroke` paths, butt caps) |
| 24 | PASS (FAIL in the first run, fixed 2026-12-07; current drawn names in the re-validation table) | First run: names drawn as expected, iOS = web: Châtelet 7/7 + Sainte-Chapelle; République 6/8 + Pompidou Centre; Grands Boulevards Bonne Nouvelle, Opéra + Louvre; Sentier Bourse, Arts et Métiers + Louvre; La Défense Esplanade de La Défense, Pont de Neuilly. No wrapped label; no overlap (web `getBBox()`). **But bug 1**: line 7 runs through the last letter of "Louvre–Rivoli" (Châtelet, both cards, both clients) |
| 25 | PASS | Light / dark / forest: `study-map-front-{light,dark}`, `study-map-forest-light`, `study-linesmap-forest{,-revealed}-light`. Base layers and dots use tokens; line colours unchanged (web: data colours as attributes) |
| 26 | PASS | `study-map-menu-{light,dark}.png`, `web-study-map-menu-390-*`: the map-data row shows the full `map.attribution`. iOS: tapping it brought Safari to the foreground (`study-map-menu-safari-light.png` is black: Safari was still drawing). The URL is from the unit test. Web: `href` https://www.openstreetmap.org/copyright, `_blank`, `noopener`. A double tap on the revealed name opens no editor and no keyboard |
| 27 | PASS (see bug 3) | iOS `editor-station-map-{light,dark}.png`: "Map", the IDFM attribution, then `editor.station.mapCredit` "Map data © OpenStreetMap contributors (ODbL)" under it. The mock's map note holds only the map card; "Map next to Lines" is a unit test. Web `web-editor-station-map-390-*`: "Map", "Lines" (one note through the real API) |
| 28 | PASS (unit) | Decoding tests in `scripts/api-test.sh` / engineers' suites (not re-run by QA beyond the API) |
| 29 | PASS | `TransitUITests` (4 mock tests) green, screenshots `049-mock/study-strip-*`, `study-lines-*`, `deck-stations-*`, `editor-station-*` as in 039. Web `transit.spec.ts` green |

## Live API (decisions 10, 11, 14)
- **Startup conversion, measured end to end** (QA script, two real APIs on one SQLite file):
  - The pre-049 API (`main` 6ceba45) imported Paris lines 1 + 4 (75 cards).
  - Châtelet: line-1 strip rated Good, line-4 strip rated Again, lines card rated Good. Then the 049 API started on the same DB.
  - Châtelet now has `["map"]` with the id and due of the **Again** card (the weakest) and `["lines"]` unchanged (same id, same due).
  - The network shows `map: true`, 74 cards. All 52 due cards are `transit.angle` `map`, none `neighbours`.
  - A second start changed nothing (same ids). No `network_sync_failed` in the logs.
- **gzip**: `GET /cards/due?limit=20` with `Accept-Encoding: gzip` → `content-encoding: gzip`.
- **App, live** (`testStationMap_importedMap_liveAPI`, passed):
  - Paris line 1 was imported into the empty e2e API (`map: true`). The first card is La Défense's map card, with "Esplanade de La Défense" and "Pont de Neuilly" in the label.
  - Revealed in place. `049-e2e/study-map-live-{front,revealed}-light.png`.
- `testTransit_importedStrip_liveAPI` (Lyon A → strips, `map: false`): passed, `049-e2e-transit/study-strip-live-{front,revealed}-light.png`.

## Visual review (docs/design-system.md checklist + brief)
- [x] Background edge to edge, light + dark + forest. No default blue tint.
- [x] No wrapped map label (iOS screenshots; web: every label one line).
- [ ] No label crossed through its first or last letter by another station's line: **bug 1** (Louvre–Rivoli).
  - Checked at 6× zoom: Arts et Métiers (line 11 between words), Bonne Nouvelle (line 4 at the "N" of the second word) and Hôtel de Ville (line 5 through "V") are mid-label crossings cut by the halo, which tier (e) allows.
- [x] Faded off-line dots on a revealed lines card.
- [x] The same labels on both faces (front vs revealed, lines card).
- [x] The corner credit is present on every map.
  - Observation, not blocking: on Grands Boulevards (line 11) and Châtelet (line 5) a faded stroke passes under the credit's text in the fade band.
- [x] The hold menu on a map card shows the data row.
- Dynamic Type / VoiceOver: deferred (docs/testing.md). Bug 2 is recorded because it breaks the spec's one-element contract, not as a VoiceOver test.

## Bugs (first run; all closed: 1 and 3 on 2026-12-07, 2 after 36f0d92)
1. **Another station's line runs through the last letter of "Louvre–Rivoli"** (design notes, Neighbour rejects, tiers c–f:
   no other line in a label's first or last letter; AC 24). Both clients, the same shared layout.
   - Repro iOS: `LA_CARTE_API=mock-station-map`, first card (Châtelet map); also the Châtelet lines card.
     `uv run scripts/image-ops.py crop qa/screenshots/049-mock-study/study-map-front-light.png 45,355,150,390 --zoom 6`.
   - Repro web: Paris lines 1, 4, 8, 9, Châtelet's map card, `web-study-map-front-390-light.png`.
   - Expected: line 7 (pink, not a Louvre–Rivoli line) clears the final "i", or the slot is rejected.
   - Actual: the stroke runs vertically flush against the "i". The halo cuts it, but the letter sits on the line (and line 1's casing meets the same end).
   - Also check République: its own line 5 runs through the "J"/"a" of "Jacques Bonsergent", in the first-letter zone
     (`049-mock-gallery/gallery-station-map-6-light.png`, crop 145,165,215,200 at 8×). This is borderline under the
     `mapLabelEndInset` rule: confirm it with the same fixture test.
   - Fix in the shared layout rule (`StationMap.Layout` / `lib/transitMap.ts`). The fixture tests should then assert that no other line falls in the end zone, for every label of every fixture.
2. **iOS: the map labels are in the accessibility tree 17 times each** (the text plus its 16 halo copies).
   - The spec says `study.map` is one accessibility element. On Châtelet's front the tree holds 146 static texts, e.g. "Pyramides" × 17 and "SAINTE-CHAPELLE" × 17, as children next to `study.map` (`049-mock*/logs/StationMapUITests_testStationMap_study.txt`, "static texts, per label").
   - VoiceOver would read each name 17 times, and per-element UI queries become slow (an editor test took 243 s until QA switched to one tree snapshot).
   - Fix: hide the halo copies (`.accessibilityHidden(true)`) and make the labels part of the single `study.map` element, e.g. by moving `.accessibilityElement(children: .ignore)` onto the outer `ZStack` that also holds the labels and the credit, keeping `study.map.credit` reachable.
   - `testStationMap_study` records this as a non-strict expected failure, so it turns into a pass once fixed.
3. **Minor, architect to rule: the station view footer is shorter than decision 17.** Both clients show "Map data ©
   OpenStreetMap contributors (ODbL)". Decision 17 says the footer "shows the same text" as the menu row (the full
   `map.attribution`). AC 27 only asks for "the OSM credit".

## Tooling request
- `scripts/ios-ui-test.sh` summary counts a test with an `XCTExpectFailure` issue as neither passed nor failed (`TESTS: 0 passed, 0 failed, 0 skipped` for a passing run with one expected failure), which reads like nothing ran. Count it as passed (with "N expected failures").
- Two `ios-ui-test.sh` runs with the same `<run>` name wipe the first run's screenshots. A `--keep` / append mode would avoid
  rerunning whole classes to rebuild a report folder.
