# QA: 040 Instant first frame

Verdict: PASS
Date: 2026-12-03 · Simulator: iPhone 17 Pro / iOS 27 · Branch `instant-frame` (7ca2a22 + QA tests)
Runs: `qa/screenshots/040-mock/` (dueWhileOpen + coldLaunchRestored, recorded), `qa/screenshots/040-mock-warm/`
(warmResume, recorded), `qa/screenshots/040-regress/` (Study, StudyMilestones, Ratings, Rerate, Launch, InstantFrame),
`qa/screenshots/040-e2e/`
Commands:
- `scripts/ios-ui-test.sh --split 3 --record 040-mock -only-testing:…/InstantFrameUITests/{warmResume,dueWhileOpen,coldLaunchRestored}`:
  2 passed, 1 failed (warmResume, a test bug: an `app.state` assert after Home; fixed, see below)
- `scripts/ios-ui-test.sh --record 040-mock-warm -only-testing:…/testInstantFrame_warmResume` (final test): ✅ 1 passed
- `scripts/ios-ui-test.sh --split 3 040-regress -only-testing:` StudyUITests, StudyMilestonesUITests, RatingsUITests,
  RerateUITests, LaunchUITests, InstantFrameUITests: ✅ 39 passed, 0 failed, 5 skipped (the `_liveAPI` ones)
- `scripts/e2e.sh 040-e2e`: ✅ 15 passed, 0 failed (incl. the new `testInstantFrame_resume_liveAPI`)
- `scripts/api-test.sh`: ✅ 983 passed · `scripts/ios-test.sh`: ✅ 570 passed, 0 failed, 17 skipped
- Full UI suite: not run locally (team rule: affected classes locally, full suite on CI).

New tests: `ios/LaCarteUITests/InstantFrameUITests.swift` (`testInstantFrame_warmResume`, `_dueWhileOpen`,
`_coldLaunchRestored`, `_resume_liveAPI`); `scripts/e2e.sh` runs the live one (and no longer lists
`SettingsUITests/testSettings_setupOnDevice_liveAPI`, a test that no longer exists, so it silently ran nothing).

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1–2 | PASS (pytest) | `api/tests/test_due_at.py`; `scripts/api-test.sh` 983 passed |
| 3–14, 19 | PASS (unit, engineer's) | `StudyInstantFrameTests.swift` (one test per AC 4–14), `LiveAPIClientTests`, `InMemoryAPIClientTests`, `AppFeatureTests`; `scripts/ios-test.sh` run by QA: 570 passed, 0 failed |
| 15 | PASS (interpretation below) | `040-mock-warm/study-resumed-{light,dark}.png`, `study-resumed-reconciled-*`; activity notes: `AC 15 light/dark: study.card after 0.14 s, study.message last seen 0.14 s` |
| 16 | PASS | `040-mock/study-launch-restored-{light,dark}.png` ("la carte", "2 to review"), `study-launch-reconciled-*` (still "la carte", "3 to review"); `AC 16 light/dark: study.card after 0.03 s`; `study-launch-fresh-loading-*` (no KEEP_QUEUE: blank at 2 s) |
| 17 | PASS | recordings + frames below |
| 18 | PASS | `040-regress/study-caughtup-*`, `study-card-*` vs `038-ios-mock5` (rerate worktree): `screen-sample.py compare … 0,60,402,840` max offset 0 pt for card, card-revealed, caught-up, light + dark (only the system home indicator differs below 840 pt). Subtitle never "ago": AC 14 unit + `nextDue` label asserted in warmResume |
| 20 | PASS | `040-e2e/study-live-caughtup-before-resume-light.png` → `study-live-resumed-light.png` → `study-live-resumed-reconciled-light.png` ("beacon", "1 to review"); `AC 20: study.card after 0.16 s` |

### AC 15 interpretation (recorded as asked)
The spec's flow "rate every card, then wait" can't coexist with `LA_CARTE_DUE_IN` (it makes every card a future
review, so there's nothing to rate). Used instead: launch `DUE_IN=20`, `LATENCY_MS=5000` → "All caught up, Next card in
15 seconds" (first load 5 s); wait 8 s from caught-up (the upcoming fetch answers at +5 s), Home, wait until 4 s
past the due time, `activate()`.
Second deviation: "study.message not in the tree at the first query after `activate()`" can't be asserted.
`activate()` returns ~0.06 s before iOS even starts the zoom-in (recording `040-mock-warm`: Activate at 27.165 s, first
zoom frame 27.30 s), before the app gets any scene-phase change, so the first query always reads the backgrounded
tree (first run: `study.message at first query = true` in every run, also live). The test instead samples the tree
every ~0.05 s: `study.card` must exist ≤ 2 s after `activate()` (measured 0.14 s light, 0.14 s dark, 0.16 s live;
a network-gated path needs ≥ 5 s), and `study.message` must be gone ≤ 0.5 s after the card came (it left together
with it: the cross-fade). The first-query value is logged. A network-gated path would fail this the same way.

### AC 17 frames inspected (all full-screen frames, `scripts/image-ops.py strip/track`)
- `040-mock/recordings/testInstantFrame_dueWhileOpen.mp4` (app open, the 018 timer promotes at the due time):
  - light, chart closed: 19.503 → 19.735 s (frames 19.535, .570, .602, .652, .670, .703): "All caught up" + logo fade
    out while "serendipity", "Show answer" and the "3 to review" capsule fade in together; no frame without logo or
    card text; 10–90 % 133 ms, whole change ≈ 0.23 s.
  - light, chart open: 44.258 → 44.540 s: the curves, axis labels and "All caught up" fade with the screen (never
    cut); ≈ 0.25 s.
  - dark, chart closed: 68.723 → 68.970 s; dark, chart open: 93.403 → 93.672 s (≈ 0.27 s). Same single cross-fade.
  - after the card: no frame changes until the terminate (light 19.77 → 25.23 s): the reconciliation 5 s later
    changes nothing visible.
- `040-mock-warm/recordings/testInstantFrame_warmResume.mp4` (AC 15 flow): light 27.30 → 27.70 s: the cross-fade
  starts during the system zoom-in and is over ≈ 0.3 s later (27.37 → 27.65 s); dark at 64.3 s, same. Capsule fades in.
- `040-mock/recordings/testInstantFrame_coldLaunchRestored.mp4`: restored launch light 10.56 → 10.80 s (the system's
  launch fade straight onto "la carte", counter "2 to review"; reconciliation at 15.85 s only changes the counter to
  "3 to review" via its numeric transition); dark 40.79 → 41.11 s. First-ever load (no snapshot): blank (spec: out of
  scope), then the card fades in once, 29.312 → 29.575 s light, 59.65 → 59.84 s dark; capsule fades in with it.

## Visual review (docs/design-system.md checklist)
- [x] background edge to edge, light + dark (all `040-*` screenshots)
- [x] nothing competes with the centered text, no default blue tint
- [x] circle buttons aligned, 44 pt (unchanged: LaunchUITests corner-button tests pass; compare offsets 0)
- [x] long text wraps, no truncation (no new text)
- [ ] Dynamic Type XL: deferred (no accessibility tests until release)

## Observations (not blocking, for the manager)
1. **The caught-up subtitle doesn't tick.** In `testInstantFrame_dueWhileOpen.mp4` the screen reads "Next card in 10
   seconds" from 9.9 s to the promotion at 19.5 s (no frame in between): the relative text only re-renders on a
   state change, so the outgoing screen of the cross-fade says "in 10 seconds" while the card arrives. Never "ago"
   (AC 14/18 hold); likely as before 040. If unwanted: a `TimelineView` or a coarser "in less than a minute".
2. **System zoom-in ghost** (decision 11, out of scope): during the zoom (`040-mock-warm` 27.37–27.54 s) iOS's
   app-switcher snapshot ("All caught up", stale "Next card in 6 seconds") overlaps the live view, so "All caught up"
   briefly shows doubled while the live view is already fading to the card.

## Bugs
None.

Tooling request: XCUITest has no "app has become active" signal (`activate()` returns before the zoom starts, and
`app.state` still read `runningForeground` 3 s after Home in run 040-mock). A tiny DEBUG hook (e.g. an accessibility
value carrying the last scene phase) would let a test assert "first query after the app is active" as AC 15 meant.
