# QA: study-perf: BalancedLines layout cache

Verdict: PASS
Date: 2026-12-02 · Simulator: iPhone 17 Pro / iOS 27 · Branch `study-perf` @ 7b02666
Run: `qa/screenshots/study-perf-mock/` (458 files)
Command: `scripts/ios-ui-test.sh --split study-perf-mock` with `-only-testing` for StudyLineBreakUITests, StudyUITests,
StudyLengthsUITests, StudyAnswerAlignUITests, StudyEditUITests, RatingsUITests and CurvesUITests:
**54 passed, 0 failed, 4 skipped** (`_liveAPI` variants skipped in a mock run), 3 shards, 10.5 min.

The change only caches `BalancedLines`' result per proposed width. Expected outcome: pixel-identical text layout.

## Checks
| # | Check | Result | Evidence |
|---|---|---|---|
| 1 | Affected classes green, light + dark (and forest where the tests cover it) | PASS | run summary above; per-test logs in `study-perf-mock/logs/` |
| 2 | Line breaks identical to main | PASS | pixel diff vs `typography-mock` (below) |
| 3 | Full screens look right | PASS | branch shots and contact sheets opened by eye |

### 2. Line-break comparison (pixel diff, status bar excluded, channel threshold 8/255)
Baseline: `.claude/worktrees/typography/qa/screenshots/typography-mock/`. Its card layout code matches main. It
differs from main only in the caught-up screen, where main hosts CurvesView.
- All 16 `study-wrap-{phrase,question,wide,compound}-{front,back}-{light,dark}` shots: **identical** (0 pixels over
  the threshold). The measured values in `typography-ios-line-breaking.md` therefore still hold: balanced
  question 312/250 pt, hyphenated compound inside the margins, answer under the widest line.
- `study-wrap-empty-*`: identical. `study-wrap-caught-up-*`: "All caught up" / "Next card in 1 day" identical. The
  only difference is the animated mark's stroke phase (CurvesView on main vs a static mark on the typography branch).
- Of 200 shots shared with the baseline: 145 identical, 8 differ below the threshold. The rest differ only in
  the home-indicator band (y 2397–2412 px), a blinking caret (6 px wide), the keyboard caught mid-slide
  (`study-doubletap-edit-*`, wraps identical), the QuickType suggestions, or a crossfade frame
  (`study-long-45deg-rated`, `study-release-good-overlay`). I checked each of the larger ones side by side. None
  shows a changed line break, a truncation, or stale text after a rating or an edit.
- Against main-era `memory-curves/035b-mock3` (35 shared shots, mostly curves): all match except the
  home-indicator band, and `study-curves-threshold-toAll-t0063-dark`, which differs only in the clock-relative start
  label (Nov 16 vs Nov 17) and the crossfade frame.

### Stale-cache risk
The cache is keyed only by width, so a text or environment change must reset it. The tests that change the text in
the same view all pass: rate → next card (StudyUITests, RatingsUITests), inline edit of the front/back and long text
(StudyEditUITests, StudyLengthsUITests inlineEdit*), and switching themes. In their screenshots, the next card and
the edited text wrap the same as the baseline.

## Visual review (docs/design-system.md checklist)
- [x] background edge to edge, light + dark + forest
- [x] nothing competes with the centred text, no default blue tint
- [x] circle buttons aligned
- [x] long text wraps, no truncation
- [ ] Dynamic Type XL: deferred (no accessibility checks for now)

## Not covered
- On-device latency after rating (the user's 1.0.3 report). This run proves the look is unchanged, not the speed-up.
  Timing needs an Instruments/signpost measurement or a device check, left for the user/engineer.

## Bugs
None.
