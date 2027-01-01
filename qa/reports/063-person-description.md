# QA: 063 Person description layout

Verdict: **PASS** (re-validated on `int/person` @ 80861189: the AC 17 bug is fixed. The first pass on 265d62bf was FAIL on AC 17 only.)
Date: 2027-01-01 · Simulator: iPhone 17 Pro / iOS 27 · Code: `int/person` @ 80861189, first pass on 265d62bf (QA branch `qa/person`)
Runs (local, ignored by git): re-validation `qa/screenshots/063-mock-r2/`, `063-e2e-r2/`; first pass `qa/screenshots/063-mock/`, `063-mock-rerun/`, `063-e2e/`, `063-web/web/<chromium|webkit>/`,
`063-web-regress/`
Commands:
- Re-validation on 80861189: `scripts/ios-ui-test.sh --split 2 063-mock-r2` with PersonDescriptionUITests (all mock tests),
  NotesUITests `personTextLayout` + `photoAnswerAndEmptyFieldSkipped`, CardFontUITests `study_light`: ✅ 6 passed, 0 failed
  (1 skipped = the live test). `scripts/e2e.sh 063-e2e-r2` with `testPersonDescription_studyKeepsRaw_liveAPI`: ✅ 1/1.
- `scripts/ios-ui-test.sh --split 2 063-mock` with PersonDescriptionUITests, NotesUITests `personTextLayout` +
  `photoAnswerAndEmptyFieldSkipped`, CardFontUITests `study_light`: ❌ only on the AC 17 checks (bug 1). CardFont
  passed on its own rerun (see "Regressions").
- `scripts/e2e.sh 063-e2e` with the new `testPersonDescription_studyKeepsRaw_liveAPI` + Notes `unreachablePhoto_liveAPI`:
  ❌ only on the AC 17 checks. The stored description is still the raw string after study and rating.
- `scripts/web-e2e.sh 063-web person-description person-lines`: ✅ 16/16 (Chromium + WebKit).
- `scripts/web-e2e.sh 063-web-regress` with long-answer, card-font, large-screen, screens, study, tap-edit,
  cards-screens, line-breaking: ✅ after the fixture update below (176 passed, 44 skipped. Before the update
  long-answer failed 8, all on the fixture).
- Unit tests: web vitest `cardText`, `PersonDescription`, `LongAnswer` ✅ 49/49. api pytest MCP wording ✅. iOS
  `PersonDescriptionTests` cases exist for every row 1–11 fixture (same inputs as web). I did not rerun them; the
  engineer's run and code review cover them.

## New / changed tests
- `ios/LaCarteUITests/PersonDescriptionUITests.swift` (new, CI shard `study-logo`, skipped in `rest`; estimated
  ≈ 2 min): `testPersonDescription_shapes` (every QA state, light + dark, measured on pixels: line blocks, centring,
  ≤ 288 pt details, headline larger, gaps, hint gap, ink / recededInk), `_typewriter`, `_editorRawString`,
  `_studyKeepsRaw_liveAPI` (added to `scripts/e2e.sh`).
- `web/e2e/person-description.spec.ts` (new): the web subset, light + dark, Chromium + WebKit. It checks lines, sizes
  (22/17 prompt, 17/15 answer), weights, centring, 16 px gaps, the 40 px hint gap, recede on reveal, the aria
  snapshot (raw string once, no shaped line exposed), one `sr-only`, one `aria-hidden`, the unshaped / en dash
  fallback, and that no request body carries a shaped line.
- `web/e2e/person-lines.spec.ts`, `web/e2e/long-answer.spec.ts`: their "042 paragraph" fixtures had " — " or
  several sentences, so 063 now shapes them, as the spec intends. Each is rewritten as one sentence so both specs
  keep testing the 042 fallback. The shaped path is covered by person-description.spec.ts.

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1–11 | PASS | Unit: web `cardText.test.ts` (run, 49/49) and iOS `PersonDescriptionTests` (same fixtures). Probed on web: an em-dash headline over 80 chars gives no shape; "Head of Sales 2019 – 2024, Oslo — …" splits only at the em dash; a spaced hyphen or en dash never splits. |
| 12 | PASS | iOS `063-mock/study-063-{dash,list}-desc-q-{light,dark}.png`. Measured: headline ink taller than the details, every line centred ±3 pt, details ≤ 288 pt, block gaps consistent with `m`, `ink`. Web `063-web/web/*/study-063-{dash,list}-desc-q-*.png`: 22 px/500 headline, 17 px details, centred, 16 px gaps. |
| 13 | PASS | iOS: hint 40 ± 3 pt under shaped, 16 ± 3 under unshaped/short/range (`study-063-list-desc-q-light.png` vs `study-063-range-desc-q-dark.png`). Web: 40 px / under 24 px. |
| 14 | PASS | iOS `study-063-{short,dash,list,unshaped}-name-rev-*`, `study-063-{dash,list}-nophoto-rev-*`: name above, body headline over smaller details, `ink`, centred, details ≤ 288 pt also without a photo. Web: 17/15 px, same screens. |
| 15 | PASS | iOS `study-063-list-desc-rev-{light,dark}.png`: every line `recededInk` (#8A8A88 measured), caption style. Web `study-063-list-desc-rev-*`: all lines one receded colour. |
| 16 | PASS | `study-063-unshaped-desc-q-*`, `study-063-range-desc-q-*` (iOS + web): left-aligned even block, centred as a block. Web person-lines + long-answer (042 checks) green. |
| 17 | PASS | iOS (80861189): `assertReadOnce` passes on every shaped state (desc-q, desc-rev, name-rev, nophoto-rev), light + dark (`063-mock-r2/`) and live (`063-e2e-r2/study-063-list-desc-q-live-light.png`): one static text labelled with the raw string inside `study.front` / `study.back`, no shaped line as its own element. Screens unchanged from the first pass. Web: the aria snapshot of `study.front` / `study.back` has the raw string exactly once and no shaped line; one `sr-only`, one `aria-hidden` column. |
| 18 | PASS | `063-mock-rerun/cards-063-editor-list-{light,dark}.png`: `editor.description` value = the raw string, and the card list shows no shaped line. No stub request carried a shaped line (iOS) or browser request (web). Live: `GET /notes/{id}` description unchanged after study + rating. |
| 19 | PASS | Light + dark on all iOS/web screens. `study-063-list-desc-q-typewriter-light.png`: the headline is visibly larger than the details (measured ink heights). |
| 20 | PASS | Web screens match the iOS line breakdown and layout. Note A. |
| 21 | PASS | `mcp_server.py` INSTRUCTIONS (l. 59–62) and ADD_PEOPLE (l. 195–198) hold the wording. The pytest passes (3 selected). No other API change in the diff. |

## Visual review (docs/design-system.md checklist)
- [x] background edge to edge, light + dark
- [x] nothing competes with the centred text, no default blue tint
- [x] circle buttons aligned, 44 pt (unchanged)
- [x] long text wraps, no truncation. No dangling dash; the headline wraps balanced (dash fixture).
- [ ] Dynamic Type XL: deferred (no text-size checks for now)

Reviewed the full screens. Shaped cards read as a role line with separate items, and the hint sits clearly apart.
The en dash range stays the 042 block.

## Regressions
- NotesUITests `personTextLayout` / `photoAnswerAndEmptyFieldSkipped`: ✅.
- CardFontUITests `study_light`: ✅ (`063-cardfont/`, 59 s). Two earlier runs failed on the host, not the app: a
  launch under load ("study.front missing", with e2e running alongside) and `kAXErrorServerNotFound` (the simulator's
  accessibility server). The same test passes on `main` (58 s) and then on this branch. Its person fixture is one
  sentence, so 063 leaves it unshaped.
- Re-validation (80861189): NotesUITests `personTextLayout` / `photoAnswerAndEmptyFieldSkipped` and CardFontUITests
  `study_light` ✅ (`063-mock-r2/`). The fix only adds an accessibility representation, so the layout doesn't change.
- Full UI suite not run locally (UI test scope rule: CI runs it).

## Bugs
None open. Fixed:
1. **Fixed in 80861189, re-validated PASS.** **iOS: VoiceOver can reach the shaped lines (AC 17).** Steps: a person whose description is "Staff Engineer,
   Payments, Oslo. — Works on the ledger: refunds, payouts and reconciliation; runs the on-call rota; also mentors
   two new hires." → study the description → name card (or reveal a name card).
   Expected: the description is one accessibility element with the raw string, exposed as `staticTexts[raw]` inside
   `study.front` / `study.back` (spec row 17), and no per-line elements.
   Actual (XCUITest hierarchy, `063-mock` "App UI hierarchy" attachment): `study.front` is an `Other` labelled with
   the raw string, but it still has 4 `StaticText` children with the *displayed* text: "Staff Engineer, Payments,
   Oslo.", "Works on the ledger: refunds, payouts and reconciliation.", "Runs the on-call rota.", "Also mentors two
   new hires." So `staticTexts[raw]` doesn't exist, and VoiceOver can move line by line through the modified text
   (capitals and added full stops). This happens on every shaped state: desc-q, desc-rev, name-rev, nophoto-rev,
   light + dark, and live. `.accessibilityElement(children: .ignore)` in `PersonDescriptionText` does not hide the
   `EvenText` lines at runtime. Failing checks: `PersonDescriptionUITests.assertReadOnce` ("no single static text
   labelled with the raw string", "a shaped line is its own element"). Not checked by hand with VoiceOver (left for
   the user). The XCUI tree is what VoiceOver walks.

## Notes (not blocking)
- A. Web parity: a revealed shaped description prompt keeps the question sizes on web (22 px medium headline, 17 px
  details, receded). On iOS it cross-fades to the caption style (17/15). Web did the same for unshaped prompts before
  063 ("as today"), so this isn't a regression. Worth a design-lead look if the platforms should match.
- B. An em-dash headline over 80 characters has no unit case (only the sentence path does). The web probe shows it
  works. Adding one case on each platform would be cheap.
