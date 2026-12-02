# QA: 038 Re-rate a past card — iOS (038b)

Verdict: **FAIL**
Date: 2026-12-02 · Simulator: iPhone 17 Pro / iOS 27 · branch `rerate` @ 9eab142 (base for comparison: 241945f, before the iOS merge)
Runs (gitignored): `qa/screenshots/038-ios-mock/` (final mock run, recordings), `qa/screenshots/038-mock2/`
(`study-revisit-dark`), `qa/screenshots/038-mock3/` (edge-drag recordings), `qa/screenshots/038-ios-e2e/` (live),
base: `/Volumes/cyprienricque_ssd/la-carte/qa-038-base/qa/screenshots/038-base/`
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
