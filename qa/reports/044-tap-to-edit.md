# QA: 044 Tap to edit the revealed card

Verdict: **PASS** (re-validation after the bug 1 fix, 81f3ea1 + main merged)
Date: 2026-12-05 · Simulator: iPhone 17 Pro / iOS 27 · Branch `tap-edit` (first run 1eb3805 + QA tests: FAIL, bug 1)

## Re-validation (81f3ea1, main merged in)
- `scripts/ios-ui-test.sh --split 044-mock-b` with every test in TapEdit, Report, Ratings, StudyEdit, CardFont,
  StudyAnswerAlign, StudyLengths and Marketing: 70 passed, 1 failed, 2 skipped (3 shards). The one failure is
  `StudyLengthsUITests/testStudyLengths_alignmentByLength`, which is not caused by 044. It makes no tap and is
  unchanged from main. It still asserts the pre-042 leading edge (answer minX 16), but 042's even block draws the
  long answer at 22.8: the same stale assertion that main fixed in AnswerAlign and layoutD (0a92bdd), and the same
  22.8 value seen there. A follow-up for whoever owns the 042 test cleanup, not a 044 blocker.
- Bug 1 is fixed. `TapEditUITests/testTapEdit_doubleTapAreaMenuTextEdits` (light, dark), Report
  `doubleTapTextStillEdits`, StudyEdit `tapFieldRightAfterOpen` and Ratings `tapAndDoubleTapUnchanged` pass.
  `044-mock-b/study-tap-doubletap-text-edits-{light,dark}.png` and `study-doubletap-edit-{light,dark}.png` show the
  answer field with the keyboard and no report menu.
- Ratings `tapAndDoubleTapUnchanged`: I verified the engineer's timing claim before changing the test. Unmodified
  run (`044b-ratings-pre`, log deleted after review): reveal tap at t=4.71–5.05 s, `Double tap "study.back"` sent at
  5.10–5.48 s, so both taps land within decision 5's 0.5 s window and are ignored ("double-tap no longer opens
  study.backField"). The test now waits 0.6 s after the reveal, like the other edit tests. This is test timing, not
  a product bug.
- Merge conflict in `StudyLengthsUITests` layoutD: kept main's drawn-left-edge measurement and 044's `back.tap()`.
- AC 9 is now PASS. The other ACs keep their first-run evidence (web and e2e are unaffected by the iOS-only fix; the
  iOS classes above re-pass).

## First run
Runs: `qa/screenshots/044-mock/`, `qa/screenshots/044-e2e/`, `qa/screenshots/044-timing/` (AC 3 recording),
`qa/screenshots/044-web/web/{chromium,webkit}/`
Commands:
- `scripts/ios-ui-test.sh --split 044-mock` with the affected classes and tests (TapEdit, StudyEdit, CardFont study
  light/dark, StudyAnswerAlign light/dark, StudyLengths inlineEdit×2 + layoutD, Ratings drag-while-editing +
  tapAndDoubleTap, Report doubleTapText + menu, Marketing 1): ❌ 25 passed, 7 failed (3 from bug 1, 1 caused by bug 1,
  3 pre-existing, see below)
- `scripts/ios-ui-test.sh --record 044-timing` (AC 3): ✅
- `scripts/e2e.sh 044-e2e`: ✅ 16/16
- `scripts/web-e2e.sh 044-web` on tap-edit, study and card-font specs: ✅ (study + card-font 0 failures in the first run;
  `tap-edit.spec.ts` 18/18 in Chromium + WebKit after test fixes)
- Full suite: not run locally (it's CI's job, per the UI test scope rule)

Pre-existing failures, not caused by 044: `StudyAnswerAlignUITests/testStudyAnswerAlign_{light,dark}` ((d) long answer
at x 22.8, expected 16) and `StudyLengthsUITests/testStudyLengths_layoutD` (answer leading edge 48.7 vs 37.7). They fail
with the same values on e445cb7, the commit before the 044 code (`qa-results/.../044-base`). Probably the 042 even-text
layout changed these positions and the tests weren't updated. That needs a separate backlog item, not a 044 blocker.

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1 | PASS | `TapEditUITests/testTapEdit_tapEditsBackAndFront`: one tap → `study.backField`, focused, keyboard up, back text, no `study.rate.*`. `044-mock/study-tap-editing-back-{light,dark}.png`. Also all of StudyEditUITests (now tap) passes. |
| 2 | PASS | Same test: `study.frontField` "serendipity", focused, back visible. `044-mock/study-tap-editing-front-light.png` |
| 3 | PASS | `testTapEdit_frontTapBeforeRevealOnlyRevealsAtOnce`: reveals, no field. From the recording (`044-timing/recordings/…mp4`, luma of the answer row from each tap's "Synthesize event"), the answer appears at 0.292/0.247/0.263 s for front taps and 0.200/0.227/0.245 s for card-area taps. Medians are 0.263 and 0.227 s, so the gap is about 1–2 frames, with no double-tap wait (about 300 ms). `044-mock/study-tap-front-reveals-light.png` |
| 4 | PASS | `testTapEdit_doubleTapHiddenFrontOnlyReveals` (light, dark): revealed, no field, no keyboard, no menu. `study-tap-doubletap-hidden-{light,dark}.png`. Unit: `aTextTapRightAfterTheRevealIsTheRevealsSecondTap` (0.4 s no-op, 0.6 s edits). |
| 5 | PASS | `testTapEdit_dragOnTextRates` (stub, light, dark): the drag starts at the centre of `study.back`, +0.15 w → one review POST for card A with `"good"`, next card `gratitude`, no field for 1.5 s after release, no PATCH. Mid-drag: `044-mock/study-drag-on-text-{light,dark}.png` (dial over the text, Got it bold, no keyboard). |
| 6 | PASS | `testTapEdit_deadZoneDragOnTextDoesNothing` (stub, light, dark): ±0.04 w, +0.06 w and 0.05 w down, all starting on `study.back`. Card stays revealed, no field, no review, no PATCH. `study-tap-deadzone-on-text-{light,dark}.png` |
| 7 | PASS | `testTapEdit_edgeSwipeAcrossTextGoesBack` (light, dark): after Got it on card 1 and revealing la carte, a swipe from x = 0 to 70 % at the answer's height → `study.pastCard`, "Rated Got it", serendipity, no field or keyboard. The right-edge swipe goes back to the live card with no field. `study-tap-edge-swipe-past-{light,dark}.png` |
| 8 | PASS | `testTapEdit_tapEmptyAreaDoesNothing` (light, dark): tap at (201, 541), 60 pt below the answer → no field, no menu, still revealed. `study-tap-empty-area-{light,dark}.png` |
| 9 | PASS (re-run) | A double-tap on the empty area opens the menu (`044-mock-b/study-tap-doubletap-area-menu-{light,dark}.png`). A double-tap on the revealed `study.back` shows `study.backField` and no menu (`044-mock-b/study-tap-doubletap-text-edits-{light,dark}.png`). First run: FAIL, bug 1, now fixed. |
| 10 | PASS | `testTapEdit_personCardNotEditable` (mock-notes, light, dark): a tap on the photo does nothing; a double-tap on the photo opens the menu; taps on the name and the description add no text input. `study-tap-person-photo-menu-{light,dark}.png`, `study-tap-person-text-{light,dark}.png` |
| 11 | PASS (unit) | `StudyStationTests` sends `textTapped(.front/.back)` on a station card, with no state change. |
| 12 | PASS | Covered by the #7 test: taps on the past card's `study.front` and `study.back` → no field and still on the past card. `study-tap-past-card-tapped-{light,dark}.png` |
| 13 | PASS (unit) | `StudyFeatureTests` (`textTapped` while saving or editing is a no-op, around line 965). |
| 14 | DEFERRED | VoiceOver checks are deferred (docs/testing.md), and XCUITest can't invoke custom actions. Code read: `StudyCardView.swift:280-283` adds "Edit" only when `canEdit` and sends `.textTapped(field)`. |
| 15 | PASS | `tap-edit.spec.ts` `tapEdit_clickEditsBack_{390_light,1280_light,390_dark}` (Chromium + WebKit): click → `study.backField` focused, caret at 5/5, Escape cancels, Enter → PATCH 200 with `back: "hello!"`, and `/cards/due` shows it. `044-web/web/*/web-study-click-editing-back-*.png` |
| 16 | PASS | `tapEdit_hiddenClicksOnlyReveal`: a click on the hidden front only reveals; a double-click on the hidden front reveals with no field, no menu and no PATCH. `web-study-dblclick-hidden-front.png` (the browser's word selection stays on "gratitude": native, harmless) |
| 17 | PASS | `tapEdit_selectDragNoEdit`: a drag across the answer → no field and the text is selected (`web-study-select-drag-no-edit.png`); an 8 px drag → no field; a 3 px drift → edits. |
| 18 | PASS | `tapEdit_doubleClickRevealed`: a double-click on the card corner → menu (`web-study-dblclick-card-menu.png`); a double-click on `study.back` → field focused, no menu (`web-study-dblclick-answer-edits.png`). |
| 19 | PASS | `tapEdit_keyAndCursor`: E edits the front when hidden and the back when revealed; revealed front and back have `cursor: text`, the hidden front doesn't. `tapEdit_personNotEditable` and `tapEdit_stationNotEditable`: no text cursor and clicks open no input. |
| 20 | PASS | `e2e.sh`: `testStudyEdit_appendToBack_liveAPI` (now opens with a tap): back "hello!" via `GET /cards`, then restored. `044-e2e/study-edit-live-light.png`. (The spec says `bonjour`; the seeded card is `greeting`/`hello`, as in 010.) |

## Visual review (docs/design-system.md checklist)
- [x] background edge to edge, light + dark (all `study-tap-*` and web shots)
- [x] nothing competes with the centred text, no default blue tint (only the system keyboard's Done key is blue)
- [x] circle buttons aligned
- [x] long text wraps, no truncation (StudyEdit long-text and CardFont edit tests pass)
- [ ] Dynamic Type XL: deferred (no accessibility tests for now)
- The editing state matches 010: the field sits where the text was (StudyEdit #14 layout assertions pass).

## Tests changed / added
- New `ios/LaCarteUITests/TapEditUITests.swift` (CI shard `settings-signin`, skipped in `rest`; `docs/ci-cd.md` row updated).
- New `web/e2e/tap-edit.spec.ts`.
- Edit steps switched from double-tap to tap: StudyEditUITests, CardFontUITests, StudyAnswerAlignUITests,
  StudyLengthsUITests, MarketingUITests, RatingsUITests (drag-while-editing), `study.spec.ts`, `card-font.spec.ts`.
  Before a text tap right after a reveal, each now waits 0.6 s (decision 5's 0.5 s window).
- Still double-taps on purpose: ReportUITests `doubleTapTextStillEdits` (015 #2), RatingsUITests
  `tapAndDoubleTapUnchanged`, the card-corner and menu double-taps, and the in-field word selection.

## Bugs
None open. Bug 1 below was fixed in 81f3ea1 and verified in the re-run.

1. (FIXED) **iOS: a double-tap on revealed editable text opens the report menu instead of the editor** (spec 044 decision 2,
   AC 9; 015 #2 regression).
   Steps: mock deck → reveal serendipity → wait ≥ 1 s → double-tap `study.back`.
   Expected: `study.backField` shown and no report menu.
   Actual: no field; the report sheet ("Ask about this card", "This is wrong", …) opens.
   Evidence: `044-mock/bug1-doubletap-text-opens-menu-strip.png` (recording of
   `ReportUITests/testReport_doubleTapTextStillEdits`: the menu opens at 6.0 s right after the double-tap on the answer).
   It also fails `TapEditUITests/testTapEdit_doubleTapAreaMenuTextEdits` and `RatingsUITests/testRatings_tapAndDoubleTapUnchanged`.
   A slower variant: a tap on the text (the edit opens), then a second tap soon after → the edit ends and the menu
   opens (`044-mock/bug1-tap-then-tap-opens-menu-strip.png`, the last frame at 31 s). Because of this,
   `StudyEditUITests/testStudyEdit_tapFieldRightAfterOpen` fails: the menu covers `study.front`, so it can't be tapped.
   Code: `ios/LaCarteKit/Sources/StudyFeature/StudyCardView.swift:151` (the card's `TapGesture(count: 2)` →
   `.cardDoubleTapped`, enabled whenever `canReport`) still recognises on a double-tap whose taps land on the text.
   The text's single tap is at `StudyCardView.swift:279`. The comment at :149-150 ("The text's own tap … is on a child
   view, so it wins there") does not hold for two taps. Spec decision 4's fallback (a `UITapGestureRecognizer`
   through `UIGestureRecognizerRepresentable`) or disabling the card double-tap while a text edit is open or starting
   would satisfy decision 2. After the fix, re-run TapEdit `doubleTapAreaMenuTextEdits`, Report
   `doubleTapTextStillEdits`, Ratings `tapAndDoubleTapUnchanged` and StudyEdit `tapFieldRightAfterOpen`.
