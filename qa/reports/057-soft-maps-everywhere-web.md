# QA: 057 Soft maps everywhere (web)

Verdict: **PASS** (round 2: spec 057 decision (e) sets AC 17's zoom to N15 on the slot as built, 228 % at 1280 × 800)
Round 2: tree + `origin/design/057-check` @ c53f35e (decision e); `origin/feat/057-web` unchanged. The two AC 17 asserts in
`web/e2e/place.spec.ts` now expect 228 % ±1 % (`expectZoomNear`); every front still asserts z0 = `startZoom(measured slot)`.
`scripts/web-e2e.sh qa057w2 place.spec.ts --project=chromium --project=webkit`: **28 passed, 0 failed, 2 skipped** (WebKit
forest/loadError scoping), 106 screenshots in `qa/screenshots/qa057w2/web/`. 1280 × 800 front reads 228.0 %.
Date: 2026-12-24 · Chromium + WebKit (Playwright 1.65.1), light + dark, 390 × 844 / 1280 × 800 / 1280 × 900 / 1440 × 900, 2×
Tree: `qa/057-web` = `origin/feat/057-web` @ fb522c3 (review round 3) + `origin/design/057-check` @ c1cacb6 (spec round 3)
Runs: `qa/screenshots/qa057w/` (web/chromium, web/webkit, logs/results.jsonl, logs/playwright.log)
Commands: `scripts/web-e2e.sh qa057w place.spec.ts geo.spec.ts station-map.spec.ts transit.spec.ts`:
**89 passed, 6 failed, 19 skipped** (skips are the specs' own WebKit/forest scoping). All 6 failures are the same assertion:
`AC 17: 1280 × 800 front: expected "Zoom 229%", received "Zoom 228%"` (place_study_1280 light/dark and
place_hiddenInput_1280, both browsers). geo.spec.ts and transit.spec.ts: all green (no regression).
Proposed renders: every name in `qa/screenshots/057-baseline/web/chromium/` (168) is now in
`qa/screenshots/057-proposed/web/chromium/`, from this run (the 29 missing place renders are filled).

## Test changes (web/e2e)
- `place.spec.ts`
  - AC 1 replaces "map keeps a side margin". The map is the stage's content width + 48 (±1); at 390 it spans 0…390.
    No border, radius or shadow anywhere from the SVG up to the slot. The slot's outermost device rows and columns are
    the paper (≤ 4/255; `pixels.ts` reads the screenshot).
  - N15 start zoom: every front expects `startZoom(slot)` = N4 fades + `max(1, max(W,H)/(3.2 s))`. 390-wide must be
    105–115 % (measured **105.4 %**, slot 390 × 495.9). At 1280 × 800 the literal `Zoom 229%` is asserted (AC 17, the
    failure). Keys: `+` doubles from z0, `-` returns to z0, and `-` again reaches 1× and stops there. The wheel-anchor
    check is now relative to its start zoom. The 1× drag/no-pan check runs only at 100 %; at z0 > 1 the drag is undone
    by a reverse drag.
  - `emptySpot()` replaces 051's "0.85 s" corner, which hits a dot at 229 %. It picks a spot with no dot within 40 px,
    also 30 px to its right. place_hiddenInput looks for it again after its drag, which pans now, and returns to 1×
    before the double-click.
  - New checks:
    - AC 12: spinner and error block centred in the slot (dx, dy ≤ 1), no border or ring, full width.
    - AC 17 / N15: the base reaches both side fades (a non-paper pixel within 70 px of each side at mid-height).
    - N10: NOTRE-DAME is labelled on the wrong state.
    - N9: the 1280 wrong-state slot is landscape (w > 1.5 h). The column is `md:h-study`, 680 px at 800, and doesn't
      move (x, y, w, h and the name's y within 0.5 px) across La Défense front, right, Châtelet front and wrong.
    - Fronts show no `study.place.roundel`.
  - New test `place_revealRoundels_1280x900_{light,dark}`, for AC 15. Pont de Neuilly is the answer and La Défense the
    pick. The roundels are checked against the answer ring and labels, against each line's own stroke, and against
    the frame; no roundel on the front; the roundels survive a wheel on the frozen card.
- `station-map.spec.ts`
  - Châtelet "≥ 5 of 7 names" → ≥ 4 when the square is under 340 (decision b). The comments no longer mention the
    hairline.
  - New `map_roundels_{390,1440}_{light,dark}` (AC 14): Châtelet and Grands Boulevards at the 052 start framing. N12's
    exact list where the square is 340 or 300. Everywhere: served lines first, no roundel within 33 pt of the target,
    none on a label, plus `expectCleanLayout`. Grands Boulevards has 7, Opéra and LOUVRE.
  - New `map_feather_{390,1440}` (AC 16). A solid probe rect goes into the app's own masked group; everything unmasked
    is hidden. The 50 % depth is read from each edge's midline, expected at 30–34 pt × side/340 with the four edges
    within 2 pt. A colour check rejects a stale repaint.
- New `pixels.ts`: a minimal PNG decoder (node:zlib) for these pixel reads.

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1 | PASS | `place_study_*`: map = stage content + 48 (390: 0…390); no border/radius/shadow. Outermost rows/cols vs paper (max channel diff): Chromium ≤ 1, WebKit bottom 4 at 1280 (≤ 4/255, invisible). `web-study-place-front-390-{light,dark}.png`, `web-study-place-front-1280-light.png` (chromium + webkit) |
| 2–4 | not UI (engineer's vitest); screens consistent | wrong state framed in the clear area: `web-study-place-wrong-{390,1280}-{light,dark}.png` |
| 5 | n/a (iOS) | — |
| 6 | PASS | 052 square: no border/radius (`expectCleanLayout`, screenshots `web-study-map-front-390-{light,dark}.png`); target, names and roundels opaque; 052 AC 5 start framing passes (Châtelet 927 % / 936 %) |
| 7 | PASS (visual) | flat water, roads under it, parks without outline: `web-study-place-wrong-*.png`, `web-study-map-front-*.png`, `web-study-geo-paris-place-front-*.png` |
| 8–10 | not UI (vitest) | — |
| 11 | PASS | place_study / place_gaveUp / place_reduceMotion: one tap reveals, no pending frame; geo_place: Inhale on the free pin (geo.spec.ts green) |
| 12 | PASS | `study.place.loading` centred (dx 0, dy 0), `study.place.retry` block centred (dx −0.008), slot 390 wide, border 0, radius 0, no ring: `web-study-place-loading-390-light.png`, `web-study-place-error-390-light.png` |
| 13 | PASS | transit.spec.ts and geo France/world green: `web-study-strip-*.png`, `web-study-geo-place-front-390-light.png` (Lyon; its data issues are backlog 165) |
| 14 | PASS | Châtelet 340: **1, 4, 7, 11, 14, 3, 10** (= N12), 7/7 names. Grands Boulevards 340: **8, 9, 1, 4, 5, 7, 11, 12, 14** (= N12), names Opéra + LOUVRE. Same in WebKit. At 1440 × 900 the square is **318.25** (not 300): Châtelet 1, 4, 7, 11, 14, 3, 9, 10 with 4 names (Chromium) or 5 (WebKit); GB the N12 list. Invariants hold everywhere. `web-study-map-roundels-*-{390,1440}-{light,dark}.png` |
| 15 | PASS | 1280 × 900: revealed roundels = **"1"**, on line 1's stroke, clear of "Pont de Neuilly", "La Défense" and the ring (≥ 33), inside the frame; front 0; line 3's corner end has none (decision a). `web-study-place-wrong-pontdeneuilly-1280x900-{light,dark}.png` |
| 16 | PASS (Chromium measured; WebKit informational) | 50 % depth, 340 square, B and C: top 31.5 / bottom 33.06 / left 31.94 / right 32.56 (spread 1.56). 1440 (B 318.25: 29.5–30.2; C 267.9: 24.4–25.8, i.e. 30–34 × side/340). WebKit 340: 31.2–32.2, but WebKit repaints the probe only partly (stale band tiles visible on `web-study-map-feather-c-probe-390-light.png` in webkit/), so those numbers aren't asserted. WebKit real renders checked by eye: `web-study-map-feather-b-{390,1440}-light.png` |
| 17 | **PASS** (round 2, decision e) | 1280 × 800 front reads **Zoom 228%** (= N15 on the built slot, asserted ±1 %): the slot is **640 × 274.125** (Chromium) / 274.156 (WebKit), not N4/N15's 640 × 273, so z0 = 640 / (3.2 · 87.8) = 2.280. The app's z0 matches N15's formula on its own slot (the test asserts both). Base reaches both side fades (non-paper within 70 px: left 13–14, right 10–14 levels). 390 × 844 starts at 105.4 % (in 105–115). At 1280 × 900 the slot is 640 × ≈314 → **199 %**, not 229 % (see spec note 2) |
| N10 | PASS | wrong state (Châtelet, pick Les Halles) landmarks: LOUVRE, **NOTRE-DAME**, every web size/scheme |
| N9 | PASS | 1280 wrong-state slot landscape (640 × 274); the column is `md:h-study` 680 px and doesn't move between fronts, right and wrong |

## Visual review (docs/design-system.md checklist)
- [x] Background edge to edge, light and dark. No box, hairline or radius on any map (A, B, C, D); every edge fades into
  the paper, on desktop too (no hard edge by the sidebar).
- [x] Nothing competes with the centred name; line colours unchanged; roundels opaque on their strokes; landmark
  labels with halos.
- [x] Texts wrap/fit: no clipped label; roundels clear of labels (measured).
- [ ] Dynamic Type: deferred (no a11y checks for now).
- Observation (no bug): at 1280 × 800 the front's network is a ~275 px island centred in a full-width base band
  (`web-study-place-front-1280-light.png`). N15 accepts this trade-off.

## Bugs
None open. Round 1's only bug, resolved by spec decision (e) (no app change):
1. ~~**AC 17: the 1280 × 800 place front starts at 228 %, not 229 %.** Repro: `scripts/web-e2e.sh run -g place_study_1280_light`
   (or open any place card at 1280 × 800). Expected `study.place` data-value "Zoom 229%"; actual "Zoom 228%". Cause: the
   slot is 274.125 px tall, not 273, so N15's z0 = 2.280. The slot is `web/src/components/TransitCard.svelte:152`
   (`relative -mx-6 min-h-50 flex-1`, the height left in the `md:h-study` column); z0 is `web/src/lib/placeMap.ts:141`.
   The formula is right. Either the spec accepts "z0 per N15 on the built slot" (228 % at 1280 × 800), or the layout
   gives the slot exactly 273 px. **Manager decision needed.** If AC 17 is amended, change the literal in
   `web/e2e/place.spec.ts` (`"AC 17: 1280 × 800 front"`, two places) and this run is a PASS.~~ Done in round 2.

## Spec notes (for the architect, not app bugs)
1. AC 14 / decision (b) speak of "052's Châtelet at 300²", but the 1440 × 900 web stage draws the square at **318.25**,
   so web has no 300 square in the e2e sizes. N12's 300 lists are covered by the unit tests only.
2. AC 17 says "1280 × 800 / 900 starts at Zoom 229%". With N9 (`md:h-study` = clamp(600, 100dvh − 120, 720)), 900 gives a
   ~314 px slot and N15 gives **199 %**, which is what the app shows. N4's "1280 × 900 … +180" line predates N9.
3. N13's "QA: that render shows a 3 on the olive stroke" is superseded by decision (a): no 3 there, accepted.

Tooling request: AC 16 needs the fade's alpha, and the drawing isn't uniform, so I inject a probe rect into the masked
group. WebKit repaints that only partly, so WebKit's fade depth can't be measured reliably. A test hook that draws the
masked layer as one solid fill (e.g. `?probe=mask`) would make the measurement exact on both engines.
Disk: the first full run died on ENOSPC (the Data volume had 1.4 GB free). Later runs kept Playwright's temp on the
external SSD (`TMPDIR=/Volumes/…/la-carte/tmp-qa057w`).
