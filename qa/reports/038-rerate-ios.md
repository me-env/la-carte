# QA: 038 Re-rate a past card — iOS (038b)

Verdict: **FAIL** (re-run after 217be45: bugs 1–3 fixed, new bug 4; see "Re-run" at the end)
Date: 2026-12-02 · Simulator: iPhone 17 Pro / iOS 27 · branch `rerate` @ 9eab142 (base for comparison: 241945f, before the iOS merge)
Runs (gitignored): `qa/screenshots/038-ios-mock/` (final mock run, recordings), `qa/screenshots/038-mock2/`
(`study-revisit-dark`), `qa/screenshots/038-mock3/` (edge-drag recordings), `qa/screenshots/038-ios-e2e/` (live),
base: a temporary base worktree on the external SSD (`qa/screenshots/038-base/`, not kept)
Commands:
- `scripts/ios-ui-test.sh --split --record 038-ios-mock -only-testing:…/RerateUITests …/RatingsUITests/testRatings_releaseTiming …/RatingsUITests/testRatings_realDragsAnyDirection …/StudyUITests` ❌ 9 passed, 7 failed, 3 skipped (live variants)
- `scripts/e2e.sh 038-ios-e2e` ❌ 13 passed, 1 failed (`testStudy_revealRateToCaughtUp_liveAPI`, bug 1); the new `testRerate_rateBackRerate_liveAPI` passes
- Same Study/Ratings tests on the base commit: ✅ 8 passed, 0 failed (so every Study failure above is a 038b regression)
- Full UI suite: not run locally (manager rule: affected classes only; CI runs the full suite)

New tests: `ios/LaCarteUITests/RerateUITests.swift`; `scripts/e2e.sh` runs `testRerate_rateBackRerate_liveAPI` on the
EMPTY API (it adds one card and deletes it afterwards, so the deck ends as it started).

Edge pans are real synthesized drags: back from x = 0, forward from the last point (x = 401 of 402), at mid-height.
"Slow" means `.slow` velocity (250 pt/s) with a 0.4 s hold before release, so there's no flick.

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 7–12 | n/a (unit) | the engineer's TestStore/APIClient tests; not re-run here |
| 13 | PASS | `testRerate_backSwipeShowsRatedCard`: after rating serendipity Got it, an edge swipe from x = 0 to 70 % shows `study.pastCard` with front + back, `study.rated` "Rated Got it", no counter. `038-ios-mock/study-revisit-light.png`, `038-mock2/study-revisit-dark.png`. Semibold echo: "Got it" in the row has 1996 ink px / 41.7 pt wide versus 1546 px / 40 pt on the plain revealed row (`screen-sample.py bbox … 201,770,300,830` on `study-revisit-light` vs `study-card-revealed-light`) |
| 14 | **FAIL** | Slow 20 % left-edge drag on an **unrevealed** live card springs back ✅ (recording `038-mock/…edgeDragThresholds.mp4` 5.8–6.9 s). A drag that starts 40 pt inside the card rates ✅ (step 3: it rated la carte Easy and didn't go back). But the same slow 20 % left-edge drag on a **revealed** live card rates the card (bug 2) |
| 15 | PASS | `testRerate_keepThenRerateForgot`: on the past card, `study.rate.again` → live la carte; a back swipe then reads "Rated Forgot" (`038-ios-mock/study-revisit-rerated-light.png`) |
| 16 | **FAIL** | Keep ✅ (tapping `study.rate.good` on a card rated Got it → live, counter "2 new", a back swipe still reads "Rated Got it"). The right-edge swipe returns to the live card, but **re-rates** the past card Forgot instead of leaving it unchanged (bug 3) |
| 17 | PASS | `testRerate_fromCaughtUp` (light + dark): All caught up → edge swipe → ephemeral "Rated Got it" (`study-revisit-caughtup-{light,dark}.png`) → Forgot → "All caught up" again with a different `study.nextDue` (`study-caughtup-after-rerate-*.png`); a back swipe then reads "Rated Forgot" |
| 18 | deferred | VoiceOver actions: no VoiceOver tests until release (docs/testing.md; manager, this run) |
| 19 | PASS | `testRerate_rateBackRerate_liveAPI` (real API): `GET /activity` for the card lists `rated {rating: good, input: button}` then `rerated {rating: again, previous_rating: good, input: button}`. MCP `review_history(card_id)` (stateless `tools/call` on `/mcp`) returns exactly 1 entry, `again`, `reviewed_at` 19:41:20.90 (= the original rating time, 19:41:20.898 in the activity log). `038-ios-e2e/study-revisit-live-light.png`, `study-rerated-live-light.png` |
| 21 | **FAIL** | Existing Study tests that pass on base now fail: `testStudy_frontRevealRateNext`, `testStudy_rateAllToCaughtUp`, `testStudy_revealRateToCaughtUp_liveAPI` ("study.rate.again exists before reveal"), and `testRatings_realDragsAnyDirection` ("rating buttons not hittable (after drag upleft)") (bug 1) |

Also checked from the review list:
- **Failure notice** (`-rerateFails 1`, `testRerate_failureNoticeThenRetry`, light + dark) ✅: Forgot on the past card →
  "Couldn't change the rating" in the centre slot, the past card stays (front + answer); after the notice, Forgot
  again re-rates → live; a back swipe reads "Rated Forgot". `study-rerate-failed-{light,dark}.png`.
- **Several steps back** ❌: from the live card, the first back swipe works; a second back swipe *on the past card*
  re-rates that card Easy and returns to live instead of showing the older card (`testRerate_stepsBackAndForward`,
  bug 3).
- **Slow right-edge forward drag past half** ❌: it commits to live, but by re-rating (step 5: la carte became
  "Rated Forgot"), not by going forward (bug 3).
- **Rating-drag latency** ✅: `testRatings_releaseTiming` median next-card delays are good 0.03 / easy 0.03 / again
  0.02 s (base 0.02 / 0.02 / 0.02); drag-call durations are the same within ±0.04 s. No added latency is measurable.
- **Midway preview** (`-backSwipePreview 0.4`) ✅: the live layer's left edge is at 160.7 pt (0.4 × 402 = 160.8), the
  past card is shifted −72.5 pt (−18 % = −72.4), with the dim and the shadow showing in light (past layer #EAEBE6
  over the #F9FAF5 background; shadow down to #DDDEDA at the edge). In dark, the dim is #181818 over #1A1A1A, almost
  invisible; that is expected on a near-black background, but design-critic should see it.
  `study-backswipe-midway-{light,dark}.png`.
- **No regression on screens** ✅: `study-card`, `study-card-revealed`, `study-caughtup` (light + dark) are
  pixel-identical to base from y = 57 pt to 850 pt (PIL diff > 8/255: none). The only difference is the
  auto-hiding home indicator (y 861–866), present in base light and absent here, which is system state.
  `screen-sample.py compare … 0,60,402,850`: max offset 0 pt on all six.

## Visual review (docs/design-system.md checklist)
- [x] background edge to edge, light + dark (revisit, revisit-caughtup, rerate-failed, midway)
- [x] nothing competes with the centered text, no default blue tint; "Rated Got it" in secondary ink in the centre slot
- [x] circle buttons aligned, 44 pt (unchanged top bar)
- [x] text wraps, no truncation (mock deck)
- [ ] Dynamic Type XL: deferred (no text-size tests)

## Bugs
1. **The hidden layer stays in the accessibility tree; existing Study tests regress.** Spec: "at rest only the
   visible layer is in the accessibility tree".
   Steps: mock deck, reveal serendipity, tap Got it, wait 2 s on la carte (unrevealed).
   Expected: no `study.pastCard`, no `study.rate.*`.
   Actual (app.debugDescription): `ScrollView identifier 'study.pastCard'` at the card's frame {16,122,370,642}, plus
   `Button 'study.rate.again' 'Forgot'` at {133,780} and `Button 'study.rate.good' 'Got it'` at {225.7,780}, next to
   `study.reveal`.
   The reverse also happens: on a past card at rest, the live `study.card` and `study.reveal` ("Show answer") are in
   the tree.
   Breaks `testStudy_frontRevealRateNext`, `testStudy_rateAllToCaughtUp`, `testStudy_revealRateToCaughtUp_liveAPI` and
   likely `testRatings_realDragsAnyDirection` (buttons not hittable); all pass on base 241945f. VoiceOver users would
   reach the hidden past card's Forgot / Got it on an unrevealed live card.
   Test: `RerateUITests/testRerate_onlyVisibleLayerInTree`.
2. **A left-edge drag on a revealed live card rates it instead of going back.**
   Steps: rate serendipity Got it, reveal la carte, then drag from x = 0 to 20 % slowly and hold (step 2) or swipe
   from x = 0 to 70 % (any speed).
   Expected: an edge pan (springs back at 20 %, goes back at 70 %), no rating.
   Actual: the rating dial appears at the left edge, the row echoes "Got it", and on release la carte is rated and
   ephemeral shows. Recording: `038-mock3/recordings/testRerate_edgeDragThresholds.mp4` 7.85–9.4 s.
   On an unrevealed card the same drag correctly goes back, so the edge pan loses whenever the rating pan can
   begin. Test: `testRerate_edgeDragThresholds` step 2.
3. **On a past card, both edge pans are taken by the rating drag and re-rate the card.**
   a) Right edge, forward (AC 16): rate serendipity Got it, swipe back, then swipe from x = 401 to 30 %. The dial
      shows (pink Forgot dots) and the card is re-rated **Forgot** before returning to live; a back swipe reads
      "Rated Forgot". Recording: `038-mock2/recordings/testRerate_backSwipeShowsRatedCard.mp4` 10.4–11.1 s.
      Slow 20 % right-edge drag: re-rated **Hard** (should spring back). Slow 60 % drag: re-rated **Forgot** (should
      go forward unchanged).
   b) Left edge, further back (decision 1, "one per swipe"): rate serendipity Got it and la carte Forgot, swipe back
      (shows la carte), swipe back again from x = 0. The dial shows and la carte is re-rated **Easy**, then live
      ephemeral shows. Expected: serendipity "Rated Got it". Recording:
      `038-mock3/recordings/testRerate_stepsBackAndForward.mp4` 7.8–9.2 s.
   Tests: `testRerate_backSwipeShowsRatedCard`, `testRerate_edgeDragThresholds` steps 4–5,
   `testRerate_stepsBackAndForward`.

To retest after a fix: `scripts/ios-ui-test.sh --split 038-mock -only-testing:LaCarteUITests/RerateUITests
-only-testing:LaCarteUITests/StudyUITests -only-testing:LaCarteUITests/RatingsUITests`, then `scripts/e2e.sh 038-e2e`.
Note: `assertLive` can't tell a forward step from a re-rate (both end on the live card). The tests tell them apart
by swiping back afterwards and reading `study.rated`.

Tooling request: XCUITest can't tell which gesture recognizer won a drag. Here it took frame strips from the
recordings (`image-ops.py strip`) to see that the rating dial, not the pop, handled an edge pan. A DEBUG-only
accessibility value on the Study container naming the last committed gesture ("pop", "rating", "cancelled") would
make these checks direct.

## Re-run after 217be45 (2026-12-02)

Verdict: **FAIL**: bugs 1–3 are fixed, but there is a new visual bug in the re-rate return to live (bug 4).
Branch `rerate` @ 217be45 + this QA commit. Runs (gitignored): `qa/screenshots/038-ios-mock2/` (mock, recordings),
`qa/screenshots/038-ios-mock3/` (new test, recording), `qa/screenshots/038-ios-timing/` (latency alone),
`qa/screenshots/038-ios-e2e2/` (live).
- `scripts/ios-ui-test.sh --split --record 038-ios-mock2 -only-testing:LaCarteUITests/RerateUITests
  -only-testing:LaCarteUITests/StudyUITests -only-testing:LaCarteUITests/RatingsUITests` ✅ 28 passed, 0 failed,
  3 skipped (live variants), 3 shards
- `scripts/ios-ui-test.sh --record 038-ios-mock3 -only-testing:…/RerateUITests/testRerate_edgeSwipesOtherSpeeds` ✅ 1 passed
- `scripts/e2e.sh 038-ios-e2e2` ✅ 14 passed, 0 failed (includes `testRerate_rateBackRerate_liveAPI` and
  `testStudy_revealRateToCaughtUp_liveAPI`)
- Full UI suite: not run locally (affected classes only; CI runs the full suite)

New test: `testRerate_edgeSwipesOtherSpeeds` covers the speeds the earlier tests didn't: a fast 70 % left-edge swipe on a
**revealed** live card (bug 2), slow 70 % left-edge drags stepping back from a past card (bug 3b) and slow 70 %
right-edge drags stepping forward (bug 3a). Each step is checked by swiping back and reading `study.rated`.

| # | Result | Evidence |
|---|---|---|
| 13 | PASS | `testRerate_backSwipeShowsRatedCard` (light + dark), `038-ios-mock2/study-revisit-{light,dark}.png` |
| 14 | PASS | `testRerate_edgeDragThresholds` steps 1–3: slow 20 % drags spring back on an unrevealed and a **revealed** live card, and an inner drag rates. Recording `038-ios-mock2/recordings/testRerate_edgeDragThresholds.mp4` 7.3–8.4 s: the live card follows the finger and springs back, with no dial and the row unchanged. Fast 70 % swipe on a revealed card goes back to serendipity "Rated Got it" with no dial (`038-ios-mock3/recordings/testRerate_edgeSwipesOtherSpeeds.mp4` 5.25–6.3 s) |
| 15 | PASS | `testRerate_keepThenRerateForgot`, `038-ios-mock2/study-revisit-rerated-light.png` (see bug 4 for the transition) |
| 16 | PASS | Keep: `testRerate_keepThenRerateForgot`. Right edge: fast (`testRerate_backSwipeShowsRatedCard`, `testRerate_stepsBackAndForward`) and slow (`edgeDragThresholds` steps 4–5, `edgeSwipesOtherSpeeds`) forward drags leave the rating unchanged; the slow 20 % drag springs back (recording 12.5–13.6 s, no dial) |
| 17 | PASS | `testRerate_fromCaughtUp` (light + dark), `study-revisit-caughtup-*`, `study-caughtup-after-rerate-*` |
| 18 | deferred | VoiceOver: out of scope (no VoiceOver tests until release) |
| 19 | PASS | `038-ios-e2e2`: `testRerate_rateBackRerate_liveAPI` (activity `rated` → `rerated {again, previous good, button}`, MCP `review_history` 1 entry `again`); `study-revisit-live-light.png`, `study-rerated-live-light.png` |
| 21 | PASS | `testStudy_frontRevealRateNext`, `testStudy_rateAllToCaughtUp`, `testStudy_revealRateToCaughtUp_liveAPI`, `testRatings_realDragsAnyDirection` and the whole `RatingsUITests` class (14 tests) pass |

Earlier bugs:
- **Bug 1 fixed**: `testRerate_onlyVisibleLayerInTree` passes (no `study.pastCard` or `study.rate.*` on an unrevealed
  live card; no `study.card` or `study.reveal` on a past card at rest), and the four regressed Study/Ratings tests pass.
- **Bug 2 fixed**: slow (20 %, held) and fast (70 %) left-edge drags on a revealed live card are edge pans. The
  recordings show no dial.
- **Bug 3 fixed**: (a) fast and slow right-edge drags from a past card go forward without re-rating, and a slow 20 %
  drag springs back. (b) Fast (`stepsBackAndForward`) and slow (`edgeSwipesOtherSpeeds`, recording 10.4–12.3 s)
  left-edge drags on a past card show the older card. Swiping back afterwards reads the original ratings.

Other checks:
- **Rating-drag latency** ✅: `testRatings_releaseTiming` run on its own (`038-ios-timing/release-timing.txt`): median
  next-card delay good 0.02 / easy 0.02 / again 0.03 s (first run 0.03 / 0.03 / 0.02, base 0.02 / 0.02 / 0.02); drag-call
  durations 0.48–0.73 s, as before. In the 3-shard run it was 0.04 / 0.06 / 0.05 s, which is load noise (the drag
  calls were slower too). No added latency.
- **No regression on screens** ✅: `study-card`, `study-card-revealed`, `study-caughtup` (light + dark), plus
  `study-revisit-light`, `study-revisit-caughtup-*`, `study-rerate-failed-*`, `study-backswipe-midway-*` and
  `study-caughtup-after-rerate-*`, are pixel-identical (y 57–850 pt, PIL diff > 8/255: none) to the first run
  `038-ios-mock/`. That run was measured identical to base 241945f; the base renders are no longer on the SSD, so the
  comparison is transitive.
- **Keep pop (review question: one-frame flash?)** ✅: `testRerate_keepThenRerateForgot.mp4` 6.92–7.40 s, frame by
  frame. The live card slides in from the right over the dimmed past card. There is no blank, duplicated or skipped
  frame, and the luma over the card area moves smoothly (244.9 → 239.7 → 245.9) with no single-frame spike.
- **Re-rate pop** ❌: bug 4.
- Visual checklist (light + dark: revisit, revisit-caughtup, rerate-failed, midway, edge-steps-end): background edge to
  edge, no default tint, "Rated Got it" in secondary ink, circle buttons aligned, no truncation ✅. Dynamic Type deferred.

### Bugs (re-run)
4. **On a successful re-rate, the outgoing past card shows two overlapping rating rows during the forward transition.**
   Steps: mock deck, rate serendipity Got it, swipe back from the left edge, tap Forgot (`study.rate.again`).
   Expected: the live screen slides in over the past card (spec 038 §4, "the forward transition") with one clean
   rating row, as in the keep pop.
   Actual: from about 0.1 s after the request settles, the past layer's row shows a second row on top of itself. A
   copy with the new echo ("**Forgot**" semibold, then "Forgot · Got it") fades in about 120 pt to the left of the
   real row and stays put, while the original row ("Forgot · **Got it**") slides away. For about 170 ms the labels
   overlap ("For~~got~~Got it", "Forgot Forgot Got it Got it"). The stationary "**Forgot**" stays visible at the left
   edge until the live layer covers it (about 0.35 s in all). The card text is not duplicated. This fits the
   reviewer's hypothesis: a pop not driven by a finger starts after the store moved, and the source layer is removed and
   re-added. The keep pop doesn't show it, because the row content doesn't change.
   Evidence: `038-ios-mock2/recordings/testRerate_keepThenRerateForgot.mp4` 8.95–9.30 s (full frames 8.953 s and
   9.038 s). The same happens on the re-rate from All caught up in light (`testRerate_fromCaughtUp.mp4` 8.5–8.75 s) and
   dark (20.3–20.55 s). Extract with `uv run scripts/image-ops.py frames <mp4> --from 8.8 --to 9.4`.
   A live button tap swaps cleanly in the same recording (5.25 s), so this is specific to the re-rate path.

Tooling request (still open): a DEBUG-only accessibility value naming the last committed gesture (pop / rating /
cancelled) would replace the frame-strip reading. A `track` mode that flags "text present in two places at once"
would also have caught bug 4 without looking at frames.

## Re-run after 9326712 (2026-12-02)

Verdict: **PASS**. Bug 4 is fixed, bugs 1–3 stay fixed, rating-drag latency is unchanged and the screens at rest are
pixel-identical. Branch `rerate` @ 9326712. Runs (gitignored): `qa/screenshots/038-ios-mock4/` (mock, recordings),
`qa/screenshots/038-ios-e2e3/` (live).
- `scripts/ios-ui-test.sh --split --record 038-ios-mock4 -only-testing:LaCarteUITests/RerateUITests
  -only-testing:LaCarteUITests/StudyUITests -only-testing:LaCarteUITests/RatingsUITests` ✅ 29 passed, 0 failed,
  3 skipped (live variants), 3 shards
- `scripts/e2e.sh 038-ios-e2e3` ✅ 14 passed, 0 failed (includes `testRerate_rateBackRerate_liveAPI` and
  `testStudy_revealRateToCaughtUp_liveAPI`); `study-revisit-live-light.png`, `study-rerated-live-light.png`
- Full UI suite: not run locally (affected classes only; CI runs the full suite)

Criteria 13–17, 19 and 21 pass again with the same tests and evidence as in the previous re-run, now from `038-ios-mock4`
and `038-ios-e2e3`. Criterion 18 (VoiceOver) stays deferred.

- **Bug 4 fixed** ✅: checked frame by frame (every recorded frame, tap times from `activities.tsv`):
  - Keep → re-rate Forgot (`testRerate_keepThenRerateForgot.mp4`, tap 7.95 s, pop 8.13–8.43 s): the row switches to
    "**Forgot** · Got it" in one frame (8.138 s), before the pop starts, and then slides out with the past card as a
    single row (full frame 8.233 s). There is no second copy, no stationary "Forgot" and no overlapping labels.
  - Re-rate from All caught up, light (`testRerate_fromCaughtUp.mp4`, tap 9.34 s, pop 9.54–9.79 s) and dark (tap
    21.03 s, pop 21.21–21.47 s): same result. One row moves with the card, and "All caught up" slides in over it.
- **Bugs 1–3 still fixed** ✅: `testRerate_onlyVisibleLayerInTree`, `testRerate_edgeDragThresholds`,
  `testRerate_edgeSwipesOtherSpeeds` and `testRerate_stepsBackAndForward` pass, and so do the Study and Ratings classes.
- **Rating-drag latency** ✅: `038-ios-mock4/release-timing.txt` gives a median next-card delay of good 0.02 / easy 0.02
  / again 0.02 s, even in the 3-shard run (previous run alone: 0.02 / 0.02 / 0.03 s). Drag calls take 0.50–0.70 s, as
  before.
- **No regression on screens** ✅: all 66 screenshots shared with `038-ios-mock2` were compared (y 57–850 pt, PIL diff >
  8/255). Every screen at rest is identical, including `study-card`, `study-card-revealed`, `study-caughtup` (light +
  dark), `study-revisit-*`, `study-revisit-caughtup-*`, `study-revisit-rerated-light`, `study-rerate-failed-*`,
  `study-backswipe-midway-*`, `study-caughtup-after-rerate-*`, `study-edge-steps-end-light` and every `study-drag-*`.
  The only diffs are captures taken mid-animation, and they differ only in animation phase (viewed side by side):
  `study-release-{easy,good}-overlay-light` and `study-long-45deg-rated-light` (dial release dots),
  `study-doubletap-edit-{light,dark}` (keyboard still sliding up), `study-editing-after-drag-light` (caret blink),
  `study-caughtup-before-rerate-light` (logo idle motion), plus the contact sheets built from them.
- Observation (not a bug, same as the keep pop and earlier runs): during either pop the header pill cross-fades from
  "Rated Got it" to the live header ("2 new") over about 50 ms. On a re-rate, the header shows "Rated Got it" for
  about 0.1 s while the row already reads "**Forgot**". This is only visible frame by frame.

Tooling request (still open): a DEBUG-only accessibility value naming the last committed gesture, and a `track` mode
that flags text present in two places at once (see above).

## Re-run after d1d937c (2026-12-02)

Verdict: **PASS**. The design commit (top bar as a safe-area inset, pop layers/dim/shadow into the safe areas,
"Rated …" in the counter capsule, adaptive pop dim/shadow) changes only the screens it meant to change. Every other
screen at rest is pixel-identical. Branch `rerate` @ 78281f6 (no `ios/` change after d1d937c). Runs (gitignored):
`qa/screenshots/038-ios-mock5/` (mock, recordings), `qa/screenshots/038-ios-e2e4/` (live).
- `scripts/ios-ui-test.sh --split --record 038-ios-mock5 -only-testing:` RerateUITests, StudyUITests, RatingsUITests,
  StudyLengthsUITests, LaunchUITests ✅ 41 passed, 0 failed, 3 skipped (live variants), 3 shards
- `scripts/e2e.sh 038-ios-e2e4` ✅ 14 passed, 0 failed (includes `testRerate_rateBackRerate_liveAPI`)
- Baseline for StudyLengths/Launch (not in `038-ios-mock4`): the same two classes at d1d937c^ (9326712) in a temporary
  worktree, `038-ios-base` ✅ 12 passed
- Rating-drag latency unchanged: `038-ios-mock5/release-timing.txt` median next-card delay good 0.02 / easy 0.02 /
  again 0.02 s

**Pixel comparison** (y 57–850 pt, PIL diff > 8/255; the status-bar clock and home indicator are outside the box):
63 screenshots against `038-ios-mock4`, 48 StudyLengths screenshots against `038-ios-base`, 25 live screenshots
against `038-ios-e2e3`. Every diff is explained, viewed side by side on full screens:
- Intended changes:
  - `study-revisit-{light,dark}`, `study-revisit-caughtup-{light,dark}`, `study-revisit-rerated-light`,
    `study-edge-steps-end-light`, live `study-revisit-live-light`: "Rated Got it / Forgot / Easy" now sits in the
    counter's glass capsule (x 148–254, y 61–107), the same capsule and position as "2 new". Text and buttons are
    unchanged. Readable in light and dark.
  - `study-backswipe-midway-{light,dark}`: the past layer's dim and the edge shadow now run from the top of the
    screen to the bottom. There's no seam under the top bar or above the home indicator anymore (in `038-ios-mock4`,
    light shows a band under the bar and above the home indicator). The dark dim is clearly stronger. The top bar
    stays put over both layers. Card text and the rating row are in the same place.
- Same diffs as in earlier runs, all mid-animation: `study-release-{easy,good}-overlay-light`,
  `study-long-45deg-rated-light` (dial dots), `study-doubletap-edit-{light,dark}` (keyboard sliding),
  `study-editing-after-drag-light`, `study-lengths-newline-editing-light` (caret blink),
  `study-lengths-newline-draft-light` (caret blink, QuickType suggestion case), `study-caught-up-light`,
  `study-caughtup-before-rerate-light` (logo idle motion), `study-lengths-verylong-front-light` (90 px antialias on the
  counter digit).
- Live: `latency-live-next-card-light` (dial phase), `study-live-light`, `study-person-live-done-light`,
  `latency-live-caught-up-light` (logo motion), `study-front-activity-live-launch1-light` (front text in the middle of
  its fade-in. The darkest text pixel is 46 here and also 46 in `038-ios-e2e2`, before d1d937c, so this is capture
  timing), `deck-live-after-delete-light` (16 px).
- No layout shift: `study-card`, `study-card-revealed`, `study-revealed-forest-dark`, `study-caughtup`, `study-front`,
  `study-offline`, `study-retry-recovered` (loading/retry), `study-long-scrolled-light`, every `study-drag-*`, every
  `study-lengths-*`/`study-layoutD-*` including `study-lengths-{overflow,verylong}-scrolled-light` (long card scrolled
  under the bar) and `study-scrollbar-*` are identical.

Criteria 13–17, 19 and 21 still pass with the same tests. Criterion 18 (VoiceOver) stays deferred. Bugs 1–4 stay
fixed (their tests pass).
