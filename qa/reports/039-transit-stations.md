# QA: 039 Transit stations (line strips, lines cards, station view)

Verdict: **PASS** on re-run (see "Re-run" below). First run: FAIL (2 blocking bugs: iOS container ids `study.strip` / `study.lines` missing; web desktop strip clipped at 1440 × 900)
Date: 2026-12-03 · Simulator: iPhone 17 Pro / iOS 27 · Branch `subway-proposal` (HEAD 66f7a05 + these tests)
Runs: `qa/screenshots/039-mock/` (forest, report menu, deck, editor), `qa/screenshots/039-mock-strips/` (strips + lines,
light + dark), `qa/screenshots/039-e2e/` (live), `qa/screenshots/039-web/web/{chromium,webkit}/`
Commands:
- `scripts/ios-ui-test.sh --split 039-mock -only-testing:…/TransitUITests/{testTransit_stripForest,testTransit_noInlineEditReportMenu,testTransit_deckAndEditor}`: 3/3 ✅
- `scripts/ios-ui-test.sh 039-mock-strips -only-testing:…/TransitUITests/testTransit_studyStrips`: ❌ only on its final
  check (bug 1); every other assertion in light and dark passed (frames logged in `039-mock-strips/logs/`)
- `scripts/e2e.sh 039-e2e`: ✅ 15/15 (incl. new `testTransit_importedStrip_liveAPI`)
- `scripts/web-e2e.sh 039-web transit.spec.ts`: ✅ 13 passed, 7 skipped by design (WebKit: 390 light only)
- Full UI suite: not run locally (affected classes only; full suite is CI's job)
- API spot-check: scratch API (`/tmp`-style scratch DB, port 18391, never prod), curl + MCP streamable-HTTP client

New tests: `ios/LaCarteUITests/TransitUITests.swift` (+ `APIMode.mockTransit` in `Support.swift`),
`web/e2e/transit.spec.ts`, `scripts/e2e.sh` (live test added; it imports into the EMPTY API and deletes the network: net zero).

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1 | PASS (spot) | `GET /networks`: 6 bundled (Paris 321 stations/16 lines, Lyon 42/4, Marseille 29/2, Lille 60/2, Toulouse 37/2, Rennes 28/2), `bundled true`, `in_deck false`, licence + attribution; after import Paris `in_deck true`, id, angles, `lines_chosen null`, `cards 466`. pytest owns the rest |
| 2 | PASS (spot) | Paris all lines, both angles: 201, `notes_added 321, cards_added 466, new 466, warnings []`; my count from the bundle file: 321 stations, 405 (station,line) + 61 interchanges = 466 |
| 3 | PASS (pytest) | spot: re-import `lines:["1"]` leaves only line-1 notes, Nation keeps lines 1·2·6·9 in `station.lines` |
| 4 | PASS (spot) | reviewed La Défense (learning, due 23:12:02), re-import neighbours + line 1 → 200, `notes_removed 296, cards_removed 441, new 24`; the card kept id, state and due |
| 5–6 | PASS (spot + pytest) | `/cards/due` first: `Line 1: ? · Esplanade de La Défense` hidden 0 `from null`, then Esplanade (hidden 1, from null) … |
| 7 | PASS (spot) | `/notes?query=châtelet` → Châtelet, `station.lines` 1·4·7·11·14, neighbours per line + toward |
| 8 | PASS (spot) | `POST /notes {type: station}` → 422 "Station notes come from a network: use add_network." |
| 9 | PASS (spot) | path naming a missing station → 422 "Line A: 'Z' isn't in stations."; unknown angle → "Unknown angle 'map': use neighbours, lines." |
| 10, 12–15 | PASS (pytest) | not re-run by QA (spec: pytest-validated) |
| 11 | PASS (spot) | "No bundled network named 'Atlantis metro'. Bundled: Paris metro, Lyon metro, … For another network, pass data built from official open data." |
| 16 | PASS (spot) | MCP over HTTP: instructions mention `station`; tools `list_networks`, `add_network`, `remove_network`; `add_network` doc mentions official data and memory; prompt `learn_transit` listed; `list_networks` call OK |
| 17 | PASS iOS + web | iOS `039-mock-strips/study-strip-front-{light,dark}.png`: roundel "1" black on #FFBE00, "↑ La Défense" / "↓ Château de Vincennes", 4 stops in order, "?" in ink; web `web-study-strip-front-390-*.png`, `-1440-*` |
| 18 | PASS iOS + web (web: Space) | iOS: every strip label frame identical front vs revealed (logged, ±0.5 pt) on all 4 strips; `screen-sample compare` front→revealed: dot column 25–75 pt **0 pt**, label areas above/below the hidden row **0 pt** (light + dark). Web: `stripBoxes` identical ±0.5 px on Châtelet and Les Agnettes; `compare` dot column 0 px at 390 and 1440, light + dark. Rating row appears |
| 19 | PASS | iOS `study-strip-terminus-dark.png`: no `from`, 8 pt gap then the stroke starts at the "?" dot; `study-strip-longnames-*`: `to` null, stroke ends at the last dot; `study-strip-bis-*`: both ends at dots. Same on web |
| 20 | PASS (iOS id caveat, bug 1) | iOS `study-lines-front-dark.png`: République over 5 equal 44 pt circles with "?"; `study-lines-revealed-light.png`: 3 5 8 9 11 filled, name recedes, frames unchanged. Web: Châtelet 5 roundels; Gambetta "3bis" capsule: empty roundels are circles, the capsule's slot kept, no movement on reveal (`web-study-lines-bis-*`) |
| 21 | PASS (default size) | iOS: "Asnières–Gennevilliers–Les Courtilles" 2 lines (frame 209 × 49 pt), dot centred on it, no overlap (`assertTextsReadable`); web: ≤ 2 lines, not clipped. Largest-size scroll: **deferred** (no text-size tests, docs/testing.md) |
| 22 | PASS | stroke at (49, 300/450 pt) = **#FFBE00** in light, dark and forest; dot centres = background (#F9FAF5 / #1A1A1A / #0E1913); `039-mock/study-strip-forest-*.png` |
| 23 | PASS | double-tap on the revealed name: no field, no keyboard; double-tap on the card → report menu (`039-mock/study-strip-report-menu-light.png`) |
| 24 | PASS iOS + web | rows "Châtelet" then "Paris metro" (`039-mock/deck-stations-all-light.png`); "ch" → Châtelet only (`deck-stations-dark.png`), "châtelet" → Châtelet; web `web-deck-stations-390-*` |
| 25 | PASS iOS + web | `039-mock/editor-station-{light,dark}.png`, web `web-editor-station-390-*`: name, network, roundels 1 4 7 11 14, cards "Neighbours · 1", "Lines", attribution footer; no Save, no type picker, no text fields; new-note picker has no Station |
| 26–27 | PASS (unit, checked present) | `DecodingTests.swift` (station card/note, unknown `future` skipped), `web/tests/decoding.test.ts` |
| ids | **FAIL** | iOS `study.strip` and `study.lines` absent from the accessibility tree (bug 1) |

## Visual review (docs/design-system.md checklist)
- [x] background edge to edge, light + dark (+ forest)
- [x] nothing competes with the card; line colour only on stroke/rings/roundels; no blue tint
- [x] circle buttons aligned, 44 pt
- [x] long names wrap, no truncation (default size)
- [ ] web desktop 1440 × 900: strip's last label clipped (bug 3)
- [ ] web: 1-device-px seam in the stroke at row joins (bug 4, minor)
- Dynamic Type XL: deferred (user rule)

## Bugs
1. **iOS: `study.strip` and `study.lines` ids missing (blocking, spec "Accessibility identifiers").**
   `LA_CARTE_API=mock-transit`, first card. App UI hierarchy: `Other 'study.front'` (label "Line 1, toward Château de
   Vincennes: …") directly contains `study.strip.roundel`, `.from`, `.stop`, `.hidden`, `.to`; no element has
   `study.strip`. Same on République: no `study.lines` (`study.lines.station`, `study.lines.roundel` exist). The outer
   `.accessibilityIdentifier("study.front")` in `StudyCardView.station(_:)` replaces the inner container's id.
   Expected: both ids present, `study.front` wrapping them (web has both). Test: `testTransit_studyStrips` final check.
2. **iOS: the cross-faded label stays in the accessibility tree (minor; breaks the UI-test convention).** Front state:
   `study.back` "Châtelet" exists (opacity 0) inside `study.strip.hidden`; revealed: the "?" StaticText still exists
   over the name. Helpers that treat "`study.back` exists" as revealed (e.g. `revealCard` in `Support.swift`) are fooled.
   Expected: `study.back` absent (or hidden from accessibility) before reveal, the "?" hidden after.
3. **Web desktop: strip clipped at 1440 × 900 (blocking visual).** `web-study-strip-front-1440-dark.png`,
   `-revealed-1440-dark.png` (and light): Châtelet's strip (roundel + from + 5 stops + to) overflows the card area:
   "↓ Château de Vincennes" is cut in half above the rating row, while ~250 px of empty space sit above the strip.
   Steps: web-e2e user with Paris lines 1/3bis/13, serve Châtelet line 1, 1440 × 900. Expected: the whole strip visible
   (or scrollable with nothing half-cut at rest), as at 390 × 844 where it fits.
4. **Web: 1-device-px seam in the stroke (minor).** Stroke column at 1440 dark has single darker rows (#9E790B at
   y = 555 px, #C69507 at 997 px; light 390: #FDCF45 at 471 px), at row boundaries (crispEdges on fractional row
   heights); visible in `web-study-strip-revealed-1440-dark.png` below Châtelet's dot. Expected: continuous #FFBE00.

Not bugs, noted: the web wraps "Asnières–Gennevilliers–Les / Courtilles" (iOS breaks before "Les Courtilles"); the web
station view's button reads "Delete card" for a 2-card station.

Left for later: AC 21's largest-text-size scroll (deferred by rule); full UI suite (CI).

## Re-run (2026-12-03, HEAD c129790: iOS fix 58c7f5a, web fix 6a8b5b8)

Verdict: **PASS**. All 5 bugs above fixed; no regression in the re-run classes.

Runs (`LACARTE_AGENT=qa-039-2`):
- `scripts/ios-ui-test.sh --split --record 039-mock-r2 -only-testing:LaCarteUITests/TransitUITests -only-testing:LaCarteUITests/StudyUITests`:
  ✅ 9 passed, 0 failed, 3 skipped (the `_liveAPI` tests) → `qa/screenshots/039-mock-r2/` (+ `recordings/`)
- `scripts/e2e.sh 039-e2e-r2`: ✅ 15/15 (incl. `testTransit_importedStrip_liveAPI`) → `qa/screenshots/039-e2e-r2/`
- `scripts/web-e2e.sh 039-web-r2 transit.spec.ts`: ✅ 13 passed, 7 skipped by design (WebKit 390 light only) →
  `qa/screenshots/039-web-r2/web/{chromium,webkit}/`
- Full UI suite: not run locally (CI's job).

Test changes: `TransitUITests` drops the `assertTextsReadable(ignoring: ["study.back"])` allowance and adds
`assertOnlyShownLabel` (before reveal: no `study.back`, no text equal to the station name; after: no "?" text) on every
strip reveal; `transit.spec.ts` adds `expectStripVisible` (strip inside the viewport, its last label hit-testable and
above the rating row) and asserts `editor.delete` reads "Delete station".

| Bug | Result | Evidence |
|---|---|---|
| 1 `study.strip` / `study.lines` ids | FIXED | `testTransit_studyStrips` final check green (no missing ids, light + dark); `study.strip` frame logged (31, 240.7, 316.7 × 391.7 pt) |
| 2 faded label in the a11y tree | FIXED | `assertOnlyShownLabel` + `assertTextsReadable` (no allowance) green on all 4 strips, light + dark |
| 3 web strip clipped at 1440 × 900 | FIXED | `web-study-strip-{front,revealed}-1440-{light,dark}.png`: roundel → "↓ Château de Vincennes" whole, ~45 px above the rating row; `-longnames-revealed-1440-light.png` whole; `expectStripVisible` green |
| 4 web 1-px stroke seam | FIXED | scan of every stroke column (1440: x 1362–1373 px; 390: x 80–91 px) on all 30 strip PNGs (chromium + webkit): no off-colour run < 5 px; only gaps are dot holes (10 px, hidden dot 28 px) and roundel text |
| 5 web "Delete card" on stations | FIXED | `web-editor-station-390-{light,dark}.png`: "Delete station"; asserted in the test |

Re-checked criteria:
- AC 18 "nothing moves on reveal": iOS frames identical ±0.5 pt on all strips and the lines card (test);
  `screen-sample compare` front → revealed: dot column 25–75 pt **0 pt** on Châtelet, terminus, long names, 3bis, light +
  dark; Châtelet labels above/below the hidden row 0 pt; lines card row 0 pt. Recording (`testTransit_studyStrips.mp4`):
  during the reveal only the hidden label region changes (light 6.80 → 7.00 s, dark 30.45 → 30.65 s); dot column and
  label regions above/below: 0 events. Web: `stripBoxes` ±0.5 px (test) and `compare` 0 px on dot column and labels
  above/below the hidden row at 390 and 1440, light + dark; lines card 0 px.
- "?" ↔ name cross-fade (`Theme.Motion.standard`, easeInOut 0.25 s): the hidden-label region changes smoothly over 200 ms
  (10–90 % 133 ms) in light and dark, one monotonic event; the mid-fade frame (t 6.883 s) shows "?" fading under
  "Châtelet" on the same leading edge, nothing else moving.
- 390 + 1440 screenshots, light + dark, opened: `web-study-strip-front-390-light.png`, `-revealed-390-dark.png`,
  `-front-1440-light.png`, `-revealed-1440-dark.png`; iOS `study-strip-front-dark.png`, `study-strip-revealed-light.png`,
  `study-lines-revealed-dark.png`. Visual checklist: no item fails (the two unchecked items above are now fixed).
