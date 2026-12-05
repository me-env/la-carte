# QA: 046 Long press opens the Study menu (+ Settings, Connect an AI App, Send Feedback)

## iOS (046b)

Verdict (iOS): **FAIL** (1 bug: the full 9-row menu hides the whole revealed card; everything else passes)
Date: 2026-12-05 · Simulator: iPhone 17 Pro / iOS 27 · Branch `longpress-ios` (app at b22d016)
Runs (local, gitignored): `qa/screenshots/046-mock/` (StudyMenu + StudyEdit + TapEdit + Report + Ratings),
`qa/screenshots/046-fix/` (two re-runs after test fixes), `qa/screenshots/046-menu/` (final StudyMenu run: 10 passed, live test skipped),
`qa/screenshots/046-e2e/`
Commands:
- `scripts/ios-ui-test.sh --split 046-mock -only-testing:…/StudyMenuUITests …/StudyEditUITests …/TapEditUITests …/ReportUITests …/RatingsUITests`:
  50 passed, 3 failed. Two of the failures were test issues, now fixed: the `StudyMenuUITests` counter value, and
  `RatingsUITests/testRatings_dialSweepRecording`, see Notes. Those two tests then passed in `046-fix`. The third
  failure is bug 1.
- `scripts/e2e.sh 046-e2e`: ✅ 17 passed (with the new `testStudyMenu_sendFeedback_liveAPI`)
- Full suite: not run locally (CI's job, per the affected-classes rule)

New test class `ios/LaCarteUITests/StudyMenuUITests.swift` (CI shard `widget`). `StubDeck` now records `POST /feedback`.
"Empty card area" = inside `study.card`, 15 % from its left edge, halfway between the text's bottom and the rating
buttons. "Long press" = `press(forDuration: 1.0)`.

### Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 6 | PASS (function). See bug 1 (layout) | `testStudyMenu_revealedLongPress` (light, dark): the 9 ids in order, equal row heights, Send Feedback on screen. `046-mock/study-menu-revealed-{light,dark}.png` |
| 7 | PASS | `testStudyMenu_hiddenLongPress` (light, dark): only the 3 `study.menu.*` rows, no `study.report.*`. After the swipe down + 1 s, `study.back` is absent and `study.reveal` is still there. `046-mock/study-menu-hidden-{light,dark}.png` |
| 8 | PASS | Caught up: long press 80 pt below the message and on `study.message` → 3 app rows (`study-menu-caughtup-light.png`). Offline (`Can't reach your deck`) and empty deck (`No cards yet`) also pass in UI on top of the unit test (`study-menu-offline-light.png`, `study-menu-empty-light.png`) |
| 9 | PASS | `testStudyMenu_excludedTargets`: `study.deck`, `study.add`, `study.rate.good` → no menu. `testStudyMenu_offlineAndEmpty`: `study.retry` → no menu. `testStudyMenu_caughtUp`: `study.logo` → no menu (`study-menu-logo-none-light.png`) |
| 10 | PASS | Long press on `study.back` (and on `study.front`) → no menu (`study-menu-longpress-back-light.png`) |
| 11 | PASS | `mock-notes` person card: long press on `study.photo` → all 9 rows (`study-menu-photo-light.png`) |
| 12 | PASS | A drag from the empty area (0.05 s press, then 0.3 w to the right) rates Got it: the next card shows hidden, the counter reads "2 new", no menu |
| 13 | PASS | A double-tap on the empty revealed area → the same 9 rows (light, dark). A double-tap on a hidden card only reveals |
| 14 | PASS (unit) | `StudyMenuTests.aLongPressDoesNothingWhileEditingDraggingOrInTheMenu` |
| 15 | PASS | `testStudyMenu_settingsAndConnect`: 4 rounds in light + 4 in dark. Each round: `settings.close` exists within 3 s of the tap and the menu is gone. Close → the same card, still revealed, counter "3 new". Never flaked (two full runs). `settings-from-menu-{light,dark}.png` |
| 16 | PASS | Same test, 4 + 4 rounds: `settings.connect.url` within 3 s, menu gone. Back → `settings.connect` and `settings.close` shown. `settings-from-menu-connect-light.png` (plus dark, `-back-` variants) |
| 17 | PASS | "Send Feedback" alert: the message text, `study.feedback.message` and `study.feedback.send`. Send is disabled when empty and when blank (spaces only). `046-fix/study-feedback-alert-{light,dark}.png` |
| 18 | PASS | " Widget is late " (typed with leading and trailing spaces) → alert and menu gone within 1.5 s, the stub got exactly `["Widget is late"]`, "Feedback sent" in `study.reportNotice` for about 2 s (asserted < 3.5 s; ≈ 2.0 s in the log). `046-fix/study-feedback-sent-{light,dark}.png` |
| 19 | PASS (unit + UI) | Stub returns 500 → "Couldn't send the feedback". Reopening Send Feedback shows "second try". Cancel sends nothing. `046-menu/study-feedback-failed-light.png` |
| 20 | PASS | Settings from the menu → Dark: the Study background at (3, 0.2 h) is within 6 of `Palette.dark.background` right after Close (light appearance) |
| 21 | PASS | `testStudyMenu_sendFeedback_liveAPI` (EMPTY API): long press on "No cards yet" → Send Feedback "e2e feedback 046" → "Feedback sent". MCP `list_feedback` then holds the item with `kind` `other`, and the test closes it again. `046-e2e/study-feedback-sent-live-light.png` |

Haptic (decision 5): can't be checked in a UI test; left for the user on the device. Accessibility (decision 9): deferred.

### Visual review (docs/design-system.md checklist)
- [x] Background edge to edge, light and dark; the sheet dims Study the same way as the 015 menu
- [x] App rows use the same row style and height as the report rows (equal heights asserted); no icons, no headers, no blue tint
- [x] Alert copy matches the spec. "Feedback sent" uses the counter slot like "Reported"
- [ ] **Nothing competes with the card**: on a revealed card the 9-row sheet (top at 410.9 pt of 874) covers the whole card. "serendipity" and its answer (`study.back` maxY 481.3) are both hidden, and the person card's name and most of its photo are too. See bug 1
- Hidden card, caught up, offline and empty deck (3 rows): the card or message stays fully visible above the sheet

### Bugs
1. **The full Study menu hides the revealed card it acts on.** Steps: mock deck → Show answer → long press (or
   double-tap) on the empty card area. Expected: the 015 #1 layout, with the menu below the answer so you see the
   card you report or ask about. Spec 046 accepts that it "may cover more of the answer", not the whole card.
   Actual: the sheet's first row starts at y = 410.9 pt, which covers the question ("serendipity", about y 413) and
   the answer (`study.back` maxY 481.3). On the person card the name and most of the photo are hidden. This makes
   `ReportUITests/testReport_menuOpensAndCancels` fail at ReportUITests.swift:61 ("the menu covers the answer",
   481.3 > 410.9), and it will fail CI's `theme-report` shard too. Screens: `046-mock/study-menu-revealed-light.png`,
   `-dark.png`, `046-mock/study-menu-photo-light.png`. Owner: design-critic, then design-lead (spacing or height,
   per the spec's design check), then ios-engineer. I left the ReportUITests assertion in place on purpose. If design
   decides the overlap is acceptable, tell QA the new rule (for example "the question stays visible") and I will
   change the assertion.

### Notes
- **Slow sweeps and the long press (spec decision 4, working as specified).** A finger held for 0.3 s that then
  moves at 20 pt/s is still within 10 pt at 0.5 s, so it counts as a long press and no rating is sent. When that
  happens over the card text (no menu there), the gesture does nothing visible.
  `RatingsUITests/testRatings_dialSweepRecording` used that gesture. It now presses for 0.05 s and sweeps at
  60 pt/s, which matches its own doc comment. A user who rests a finger before a slow dial sweep now gets the menu
  (on the empty area) or nothing (on text). Worth a look from design or the architect, but it is not a bug against 046.
- The feedback alert replaces the menu sheet rather than sitting on top of it (the menu isn't visible behind the
  alert). The "What's wrong?" alert from 015 behaves the same way. Not a criterion.
- CI: `StudyMenuUITests` takes about 6.1 min of tests locally (`settingsAndConnect` alone takes 143 s for its
  4 + 4 rounds). It went into `widget`, the smallest named shard, which takes it over the 22 min median rule. That is
  noted in `docs/ci-cd.md` so cicd-lead can rebalance after the first CI timings.
