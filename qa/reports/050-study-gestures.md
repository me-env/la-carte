# QA: 050 Study gestures (double tap = quick report, long press = menu, text edits on double tap or long press)

Verdict: PASS
Date: 2026-12-07 · Simulator: iPhone 17 Pro / iOS 27 · Branch `feat/050` at f30f542 (iOS 2d63eaa + fix e847183, web 8cc8499)
Runs: `qa/screenshots/050-mock/`, `050-mock-rerun/`, `050-mock-rerun2/`, `050-e2e/`, `050-web/web/{chromium,webkit}/`
Commands:
- `scripts/ios-ui-test.sh --split 050-mock` over the affected classes (TapEdit, Report, StudyMenu, StudyEdit, Ratings,
  CardFont, StudyAnswerAlign, StudyLengths, StationMap, Transit, `MarketingUITests/testMarketing_1_videoSession`):
  92 passed, 2 failed, 5 skipped (live tests). Both failures were test bugs, fixed, then re-run green:
  - `testStudyMenu_holdOnTextThenDragEdits` asserted the counter while editing; the counter is hidden during an edit
    (010). Rerun `050-mock-rerun`: passed.
  - `testStudyEdit_tapFieldRightAfterOpen` double-tapped 0.4 s after the reveal (decision 2 guard), and on the next run
    a fresh simulator's keyboard tip ("Speed up your typing…", Continue) covered the Done key (recording,
    `050-mock-rerun/recordings/`). Rerun `050-mock-rerun2`: passed.
- `scripts/e2e.sh 050-e2e` (all live tests, incl. #15): 18 passed, 0 failed ✅
- `scripts/web-e2e.sh 050-web` (full): chromium 284 passed; webkit 235 passed, 49 skipped (self-skips by design) ✅
- Full iOS UI suite: not run locally (owner rule: affected classes only; the full suite is CI's job).

The first mock run was started on 2d63eaa (before e847183) and stopped; all iOS results above are on f30f542.

## Acceptance criteria — iOS
| # | Result | Evidence |
|---|---|---|
| 1 | PASS | `ReportUITests/testReport_quickReportRows` (light, dark): exactly Ask, wrong, drop, doubt, rephrase, other in order; no `study.report.reasons`, `study.menu.*`, `study.menu.mapCredit`. **Spec risk**: first row minY 560.7 > `study.back` maxY 481.3 (log note `QA050 #1`). `050-mock/study-quickreport-revealed-{light,dark}.png` |
| 2 | PASS | `testReport_quickReportSends` (stub): wrong posted with no comment key, next card shown, "Reported"; Other… → "What's wrong?" with `study.report.comment` / `.send`, trimmed comment sent. `study-quickreport-reported-light.png`, `study-quickreport-other-light.png` |
| 3 | PASS | `testReport_quickReportPerson` (mock-notes): double tap on `study.photo` and on the name opens the #1 rows, no field. `study-quickreport-person-light.png`. Also station strip (`TransitUITests`, `study-strip-quickreport-light.png`) and map card (`StationMapUITests`, `study-map-quickreport-light.png`, no map credit row) |
| 4 | PASS | `testReport_doubleTapHiddenOnlyReveals` (light, dark; area and `study.front`): reveals, no sheet, no field. `study-quickreport-hidden-doubletap-{light,dark}.png`. Unit part: engineer's TestStore tests |
| 5 | PASS | `TapEditUITests/testTapEdit_singleTapOnTextDoesNothing` (light, dark). `study-tap-text-nothing-{light,dark}.png` |
| 6 | PASS | `testTapEdit_doubleTapEditsBackAndFront` (back light + dark, front light), field focused with its text, no sheet. `study-doubletap-editing-back-{light,dark}.png`, `study-doubletap-editing-front-light.png` |
| 7 | PASS | `testTapEdit_longPressEditsBackAndFront`: `press(1.0)` on back and front → field, no menu; during a 3 s hold `study.backField` was first seen at 0.59 s (finger still down). `study-longpress-editing-back-light.png`, `study-longpress-editing-back-held-light.png`. Also `StudyMenuUITests/testStudyMenu_holdOnTextThenDragEdits`, `holdOnLongTextThenDragEdits`, `holdThenLiftNoMenu` |
| 8 | PASS | `testStudyMenu_revealedLongPress`, `hiddenLongPress`, `holdOpensWhileDown`; after a quick report the long press opens the full menu again (`testReport_quickReportRows`) |
| 9–11 | PASS (unit) | Pure logic: the engineer's TestStore tests (`editRequested`, `cardDoubleTapped`, `isQuickReport`); not re-run here |
| 12 | PASS | `testReport_doubleTapNeverRates` (stub): quick report swiped down → same card, revealed, 0 review POSTs, 0 reports. `study-quickreport-dismissed-light.png` |
| 13 | PASS | `testTapEdit_dragOnTextRates`, `testTapEdit_edgeSwipeAcrossTextGoesBack`, `testTapEdit_frontTapBeforeRevealOnlyRevealsAtOnce` |
| 14 | PASS | `testStudyMenu_pastCardGestures` (light, dark): double tap on the past card area, back and front opens nothing; long press on its text → app section only, no field. `study-menu-pastcard-{doubletap,longpress}-{light,dark}.png` |
| 15 | PASS | `testStudyEdit_appendToBack_liveAPI` (`050-e2e`), now opened with a double tap; restored after. Note: the seed card is `greeting`/`hello`, not `bonjour` as the spec says |

## Acceptance criteria — web
| # | Result | Evidence (`050-web/web/<browser>/`) |
|---|---|---|
| 16 | PASS | `tapEdit_quickReport_*` (390, 1280 light; 390 dark), `menu_doubleClick`, `study_report` (R), `menu_focusRing_*`. `web-study-quickreport-390-light.png`, `-1280-light.png` |
| 17 | PASS | wrong posts and shows "Reported"; Other… → "What's wrong?" |
| 18 | PASS | single click (and 3 px / 8 px drift) on revealed front/back opens nothing |
| 19 | PASS | `tapEdit_dblclickEditsBack_*`: focused field, caret at end, no sheet, Enter sends the PATCH; front the same. `web-study-dblclick-editing-back-390-light.png`, `-1280-light.png` |
| 20 | PASS | `tapEdit_rightClickTextEdits`: field, browser menu prevented; with a selection, browser menu, no field |
| 21 | PASS | `menu_contextmenuRevealed_*`, `menu_contextmenuHidden*` |
| 22 | PASS | `tapEdit_hiddenOnlyReveals`; person/station text double-click → quick report (`web-study-quickreport-person-390-light.png`) |
| 23 | PASS | `tapEdit_keyAndCursor` (E), `tapEdit_selectDragNoEdit` |

## Visual review (docs/design-system.md checklist)
- [x] Background edge to edge, light + dark (`study-quickreport-revealed-*`, `study-doubletap-editing-back-dark.png`).
- [x] Quick report = 046 sheet style, one section of six sentence-case rows, no icons, equal heights; it starts below
  the basic answer (measured above). Dark sheet is legible.
- [x] Editing looks as in 010: field in place, accent caret, no layout jump (StudyLengths / AnswerAlign green).
- [x] Long text wraps (StudyLengths green).
- Deferred: Dynamic Type / VoiceOver (owner rule until release).

Observations (not 050 failures, for design-lead if wanted):
- On the person card the quick report sheet covers the bottom of the photo and the whole answer (name).
  #1's "below the answer" rule is for basic cards only; the taller long-press menu (046) covers at least as much.
- Web 1280: the quick report dialog is centred and covers the question, like 046's right-click menu there.
- Web 390: the "Forgot / Got it" labels show through the gap between the sheet and Cancel (also in 046).

## Bugs
None. The iOS blocker found in code review (the card's double tap attached after the single tap, so no quick report)
is fixed in e847183, and every quick-report test passes on the merged build.

## Tests changed
iOS: `TapEditUITests` (rewritten to the 050 table), `ReportUITests` (+#1, #2, #3, #4, #12), `StudyMenuUITests`
(`doubleTapNeverOpensFullMenu`, `holdOnText…DragEdits` as #7, `pastCardGestures` #14), `StudyEditUITests`,
`RatingsUITests`, `CardFontUITests`, `MarketingUITests`, `StudyAnswerAlignUITests`, `StudyLengthsUITests` (edit by
double tap), `StationMapUITests`, `TransitUITests` (double tap → quick report). No new class. Web: `tap-edit`,
`long-press-menu`, `study`, `card-font`, `station-map`, `screens`, `desktop` specs.
