# QA: 035 Memory curves behind the caught-up logo

Verdict: **PASS** (re-validation of the 2026-12-02 FAIL at d56564f; both bugs fixed, AC 9 trait now asserted)
Date: 2026-12-02 · Simulator: iPhone 17 Pro / iOS 27 · Branch `memory-curves` @ fdf4b63 (+ this commit's tests)
Runs: `qa/screenshots/035b-mock/` (mock + stub API, light/dark/forest, recordings of every test),
`qa/screenshots/035b-e2e/` (live API), `qa/screenshots/035b-mock3/` (clean plain re-run, no recordings).
First round (still valid for the API/unit/render evidence below): `qa/screenshots/035-mock/`, `035-e2e/`, `035-renders/`.

Commands:
- `scripts/ios-ui-test.sh --split --record 035b-mock -only-testing:LaCarteUITests/CurvesUITests`: all 10 tests ✅,
  live test skipped; exit 65 only because one shard's simulator failed to install the test runner ("Failed to
  acquire termination assertion", infrastructure); its 3 tests passed in the script's retry. Same with
  `--split` again (`035b-mock2`, 4 retried, all ✅).
- `scripts/ios-ui-test.sh 035b-mock3 -only-testing:LaCarteUITests/CurvesUITests` (plain, one simulator): ✅ 10 passed, 1 skipped (the live test), exit 0, 4.6 min.
- `scripts/e2e.sh 035b-e2e`: ✅ 12 passed, incl. `testCurves_todayChart_liveAPI`.
- API, unit and render runs: not re-run (no `api/` or logic change since; first round: `api-test.sh` 940 ✅,
  `ios-test.sh` Curves/Study/APIClient 275 ✅, `StudyRenders` 7 ✅). Full UI suite: CI's job (manager brief).

New tests this round (`ios/LaCarteUITests/CurvesUITests.swift`):
- `testCurves_toggleColdRuns`: 3 cold launches in light; per launch Show all (uncached) → Show today → Show all
  (cached), 1.5 s apart, no screenshots during the animation; each tap is a `QA035 run N tap …` activity so
  `recordings/testCurves_toggleColdRuns.activities.tsv` gives its video time.
- `testCurves_startLabelAcrossThreshold` (light + dark): stub with today's cards first seen today (now at ~0 % of
  the window: no start date) and 30 older cards (Show all: now ~40 % in, start date shows), so every toggle crosses
  the 25 % threshold; frames sampled after each (cached) tap.
- `testCurves_reduceMotionToggleInstant`: turns Reduce Motion on in the Settings app (`setReduceMotion`, set back off
  in teardown), opens the chart, and asserts no frame sampled after a Show all / Show today tap sits between the
  before and after screens.
- `testCurves_noReviewsOrFailureKeepsLogo` now asserts `study.logo` is not a button (AC 9).
- Per-frame analysis tool: `qa/tools/035-toggle-consistency.py <frames dir>` (on `image-ops.py frames` output):
  per frame the Now hairline's x, the lead line's reset x (its pink vertical rise) and the lead line's right-end y.

## Acceptance criteria → evidence
| # | Result | Evidence |
|---|---|---|
| 1–5 | PASS | pytest (first round); live `GET /cards/curves` 200 in `testCurves_todayChart_liveAPI` (`035b-e2e`) |
| 6, 7 | PASS | unit `MemoryPlotTests` (first round) |
| 8 | PASS | unit; UI `testCurves_leavingCaughtUpResetsToLogo` ✅ (`035b-mock/study-curves-after-refresh-light.png`, `study-curves-back-to-logo-light.png`) |
| 9 | PASS | `testCurves_allOnly` ✅ (`study-curves-allOnly-{light,dark}.png`, no `curves.showAll`). `testCurves_noReviewsOrFailureKeepsLogo` ✅: empty and 500 → `study.logo` element type 43 (image), **not a button** (asserted), label "Alfred la Carte", a tap opens nothing and leaves the screen pixel-identical (`study-curves-noReviews-*.png`, `study-curves-failure-*.png`; log notes `QA035 study.logo with no curves`) |
| 10 | PASS | logo becomes a "Memory curves" button; tap → `curves.chart` ≤ 1.5 s; morph frames `study-curves-morph-t*-{light,dark}.png` |
| 11 | PASS | renders (first round, `035-renders/screen-study-curvesMorph-reduced-*`); on device with Reduce Motion on, no morph frames (`evidence-reduceMotion-open-grid.png`) |
| 12 | PASS | First day: "Now" whole, lead-aligned at the plot's left edge: ink box x 25.0–50.3 pt, plot edge (hairline) x 23 pt, light and dark (`screen-sample.py bbox`; `study-curves-firstDay-light.png`, `study-curves-firstDay-dark.png`). Live: `035b-e2e/study-curves-live-today-light.png`. Rest of the look unchanged (`study-curves-today-*`, `-forest-`, `-stub-*`) |
| 13 | PASS | See "AC 13 from the recordings". Lines move with the axes every frame in both directions, cached and uncached; 0/3 cold runs snap; start date fades; instant under Reduce Motion; no refetch (`testCurves_showAllOlderCards` ✅, requests `[since, no since]`) |
| 14 | PASS (render) | first round, `StudyRenders/curvesAtScale` < 500 ms |
| 15 | PASS (Dynamic Type deferred) | `curves.chart` label "Memory curves, N cards" asserted for N = 3, 2, 62, 12, live |

## AC 13 from the recordings
`recordings/testCurves_toggleColdRuns.mp4`, frames from tap to tap + 1.4 s, `qa/tools/035-toggle-consistency.py`.
"Starts" = first frame where the hairline or the lead's end moved (the tap's on-screen instant lands 0.11–0.14 s
after the activity time, docs/testing.md).

| Run (cold launch, light) | Step | Hairline x (pt) | Lead end y (pt) | Starts after tap | Lasts | In-between states | Max \|lead reset − hairline\| |
|---|---|---|---|---|---|---|---|
| 1 | Show all, uncached | 60.7 → 149.7 | 441.7 → 369.7 | 0.221 s | 0.222 s | 11 | 0.3 pt |
| 1 | Show today | 149.7 → 60.7 | 369.7 → 441.7 | 0.205 s | 0.207 s | 9 | 0.3 pt |
| 1 | Show all, cached | 60.7 → 149.7 | 441.7 → 369.7 | 0.212 s | 0.229 s | 10 | 0.3 pt |
| 2 | Show all, uncached | same | same | 0.228 s | 0.222 s | 10 | 0.7 pt |
| 2 | Show today | same | same | 0.196 s | 0.226 s | 10 | 0.3 pt |
| 2 | Show all, cached | same | same | 0.202 s | 0.230 s | 10 | 0.7 pt |
| 3 | Show all, uncached | same | same | 0.249 s | 0.222 s | 9 | 0.7 pt |
| 3 | Show today | same | same | 0.211 s | 0.217 s | 9 | 0.3 pt |
| 3 | Show all, cached | same | same | 0.203 s | 0.232 s | 10 | 0.3 pt |

- **Snap in 0/3 cold runs** (uncached first Show all). No slow 0.5 s start: the uncached start is within 0.05 s
  of the cached one (the stub answers locally; a slow network would add its latency before the motion starts, with
  today's lines held still meanwhile, which the spec allows).
- Lines never leave the axes' scale: the lead's reset stays on the Now hairline within 0.7 pt in every frame, and
  the lead's end moves in exactly the same frames as the hairline (no lag, then jump). Before the fix the reset sat
  left of the hairline for ~0.25 s, then jumped 14 000 px at once.
- The low label counts through the eased values (68 → 66 → 64 → 61 → 59 → 55 → 53 %) and the older layer fades
  in/out with it: `035b-mock/evidence-toggle-run1-showAll-uncached-strip.png`,
  `evidence-toggle-run2-showToday-strip.png` (full screens).
- Start label across the 25 % threshold: it fades, no pop, both directions, light and dark
  (`evidence-threshold-light-toAll-strip.png`, `evidence-threshold-light-toToday-strip.png`,
  `evidence-threshold-dark-toAll-strip.png`; test frames `study-curves-threshold-to{All,Today}-t*-{light,dark}.png`).
- Reduce Motion (`testCurves_reduceMotionToggleInstant`, Reduce Motion set in the Settings app): every frame from
  61–85 ms after the tap on already equals the final screen (14 077 changed points to "before", 0 to "after"),
  both directions; no in-between frame (`study-curves-reduceMotion-today-light.png`, `-all-light.png`).

## Visual review (docs/design-system.md checklist)
- [x] background edge to edge, light + dark + forest
- [x] nothing competes with the centred text; the lead line is the only accent; no default blue tint
- [x] circle buttons unchanged, 44 pt
- [x] labels whole at rest, first day included (Bug 1 of round 1 fixed)
- [x] toggle animation consistent: every layer and both axes ease together (Bug 2 of round 1 fixed)
- [x] caught-up at rest unchanged (`study-caughtUp-light.png`, `study-caughtUp-forest-light.png`)
- Dynamic Type XL: deferred

## Bugs
None blocking.

## Notes (non-blocking)
1. **Start date touches "Now" for ~2 frames mid-toggle.** While the start label fades in (or out), it is already
   drawn at low opacity when now is still near the left edge, so for about 2 frames (~50 ms of the 0.25 s ease) the
   faint date abuts or overlaps "Now" ("Nov 25Now", "Nov 28" under "Now" at ~20–40 % opacity). Evidence: full screens 9.310 s and
   9.340 s in `evidence-threshold-light-toAll-strip.png`, 24.433/24.450 s in `evidence-threshold-dark-toAll-strip.png`,
   5.873 s in `evidence-toggle-run1-showAll-uncached-strip.png`. Hard to see at speed; a possible polish is to
   scale the start label's opacity with the eased now position (0 below 25 %) instead of with toggle progress.
2. Mock deck: the 3 cards' predictions coincide, so only the lead line is visible on `study-curves-today-*`
   (distinct lines covered by the stub screens). Unchanged from round 1.
3. `scripts/e2e.sh` still lists `SettingsUITests/testSettings_setupOnDevice_liveAPI`, which no longer exists
   (12 cases run). Pre-existing.

Tooling request: `ios-ui-test.sh --split` hit "Failed to install or launch the test runner … Failed to acquire
termination assertion" on one pool simulator in 2 of 2 runs today; the retry saves the tests but the exit code
stays 65, so a green split run needs a plain re-run (+3.5 min). Owner: dev-velocity (pool simulators).
