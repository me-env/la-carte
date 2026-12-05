# QA: 046 Long press opens the Study menu (+ Settings, Connect an AI App, Send Feedback)

## iOS (046b)

Verdict (iOS): **PASS** (re-validation after the design note "reasons in a native menu"; bug 1 fixed)
Date: 2026-12-05 · Simulator: iPhone 17 Pro / iOS 27 · Branch `longpress-ios` (app at 8b324bf, main merged in)
Runs (local, gitignored): `qa/screenshots/046-menu3/` (re-validation), `qa/screenshots/046-menu3-stress{1,2,3}/`
(flake check). Earlier runs: `046-mock/`, `046-fix/`, `046-menu/`, `046-menu2/`, `046-e2e/`.
Commands:
- `scripts/ios-ui-test.sh --split 046-menu3 -only-testing:…/ReportUITests …/StudyMenuUITests
  …/MarketingUITests/testMarketing_1_videoSession …/DeckUITests …/TapEditUITests …/StudyEditUITests …/RatingsUITests`:
  ✅ 78 passed, 0 failed, 5 skipped (the `_liveAPI` tests, mock run), 12.2 min over 3 shards. Light and dark are
  inside each test. `testMarketing_5_appStore` does not exist; the report step the engineer changed is in
  `testMarketing_1_videoSession`, so that one ran.
- Flake check: `--split 046-menu3-stress{1,2,3}` with StudyMenu + Report + TapEdit (3 shards in parallel, each run):
  ✅ 28 passed, 0 failed, 3 times. `testStudyMenu_settingsAndConnect` passed in all 4 split runs (16 Settings closes
  per run).
- `scripts/e2e.sh`: not re-run. The change is view-only (no reducer, API or contract change); the live tests
  passed in `046-e2e` and the reasons step they use is the same one the mock tests cover.
- Full suite: not run locally (CI's job, per the affected-classes rule)

New test class `ios/LaCarteUITests/StudyMenuUITests.swift` (CI shard `widget`). `StubDeck` now records `POST /feedback`.
"Empty card area" = inside `study.card`, 15 % from its left edge, halfway between the text's bottom and the rating
buttons. "Long press" = `press(forDuration: 1.0)`.

### Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 6 | PASS | `testStudyMenu_revealedLongPress` (light, dark): `study.report.ask`, `study.report.reasons`, `study.menu.settings`, `study.menu.connect`, `study.menu.feedback` in order, equal row heights. First row minY **591.4** > `study.back` maxY **481.3** (asserted; 110 pt gap). Tapping `study.report.reasons` shows the five `study.report.*` reasons in the 015 order (asserted by midY). `046-menu3/study-menu-revealed-{light,dark}.png`, `046-menu3/study-menu-reasons-{light,dark}.png` |
| 7 | PASS | `testStudyMenu_hiddenLongPress` (light, dark): only the 3 `study.menu.*` rows, no `study.report.*`. After the swipe down + 1 s, `study.back` is absent and `study.reveal` is still there. `046-mock/study-menu-hidden-{light,dark}.png` |
| 8 | PASS | Caught up: long press 80 pt below the message and on `study.message` → 3 app rows (`study-menu-caughtup-light.png`). Offline (`Can't reach your deck`) and empty deck (`No cards yet`) also pass in UI on top of the unit test (`study-menu-offline-light.png`, `study-menu-empty-light.png`) |
| 9 | PASS | `testStudyMenu_excludedTargets`: `study.deck`, `study.add`, `study.rate.good` → no menu. `testStudyMenu_offlineAndEmpty`: `study.retry` → no menu. `testStudyMenu_caughtUp`: `study.logo` → no menu (`study-menu-logo-none-light.png`) |
| 10 | PASS | Long press on `study.back` (and on `study.front`) → no menu (`study-menu-longpress-back-light.png`) |
| 11 | PASS | `mock-notes` person card: long press on `study.photo` → the same 5 rows (`046-menu3/study-menu-photo-light.png`). See Notes: the sheet still covers the name/description on this card |
| 12 | PASS | A drag from the empty area (0.05 s press, then 0.3 w to the right) rates Got it: the next card shows hidden, the counter reads "2 new", no menu |
| 13 | PASS | A double-tap on the empty revealed area → the same 5 rows (light, dark). A double-tap on a hidden card only reveals |
| 14 | PASS (unit) | `StudyMenuTests.aLongPressDoesNothingWhileEditingDraggingOrInTheMenu` |
| 15 | PASS | `testStudyMenu_settingsAndConnect`: 4 rounds in light + 4 in dark. Close → the same card, still revealed, counter "3 new". One failure in `046-menu2` was the test tapping Close while the sheet was still sliding in (see Notes); fixed in the test, then 4 split runs green. `046-menu3/settings-from-menu-{light,dark}.png` |
| 16 | PASS | Same test, 4 + 4 rounds: `settings.connect.url` within 3 s, menu gone. Back → `settings.connect` and `settings.close` shown. `settings-from-menu-connect-light.png` (plus dark, `-back-` variants) |
| 17 | PASS | "Send Feedback" alert: the message text, `study.feedback.message` and `study.feedback.send`. Send is disabled when empty and when blank (spaces only). `046-fix/study-feedback-alert-{light,dark}.png` |
| 18 | PASS | " Widget is late " (typed with leading and trailing spaces) → alert and menu gone within 1.5 s, the stub got exactly `["Widget is late"]`, "Feedback sent" in `study.reportNotice` for about 2 s (asserted < 3.5 s; ≈ 2.0 s in the log). `046-fix/study-feedback-sent-{light,dark}.png` |
| 19 | PASS (unit + UI) | Stub returns 500 → "Couldn't send the feedback". Reopening Send Feedback shows "second try". Cancel sends nothing. `046-menu/study-feedback-failed-light.png` |
| 20 | PASS | Settings from the menu → Dark: the Study background at (3, 0.2 h) is within 6 of `Palette.dark.background` right after Close (light appearance) |
| 21 | PASS | `testStudyMenu_sendFeedback_liveAPI` (EMPTY API): long press on "No cards yet" → Send Feedback "e2e feedback 046" → "Feedback sent". MCP `list_feedback` then holds the item with `kind` `other`, and the test closes it again. `046-e2e/study-feedback-sent-live-light.png` |
| 015b #1 (amended by 046) | PASS | `ReportUITests/testReport_menuOpensAndCancels` (light, dark, forest): Ask then "Report a problem…", no title, equal heights, menu below the answer (`study.back` maxY ≤ first row minY, asserted); "Report a problem…" shows the five reasons in order with their `study.report.*` ids and titles, no broken_photo; a tap outside closes the reasons, then the sheet; the card stays revealed, ratings enabled. `testReport_eachReasonSent` sends each reason through the new menu. `046-menu3/study-report-menu-{light,dark,forest-light}.png` |

Haptic (decision 5): can't be checked in a UI test; left for the user on the device. Accessibility (decision 9): deferred.

### Visual review (docs/design-system.md checklist)
- [x] Background edge to edge, light, dark and forest; the sheet dims Study the same way as the 015 menu
- [x] Rows: one style and height (asserted), body font, ink colour, no icons, no headers, no blue tint. "Report a
  problem…" looks like the other rows; no chevron, as the design note asks
- [x] **Nothing competes with the card** (basic card): question and answer fully visible above the sheet, 110 pt gap
  (`study-menu-revealed-light.png`, `study-report-menu-forest-light.png`)
- [x] Reasons menu: native iOS 27 menu, reasons in 015 order, readable in light and dark; it covers the card while
  open, which the design note accepts as transient (`study-menu-reasons-{light,dark}.png`)
- [x] Alert copy matches the spec. "Feedback sent" uses the counter slot like "Reported"
- Hidden card, caught up, offline and empty deck (3 rows): the card or message stays fully visible above the sheet

### Bugs
None open. Bug 1 of the first pass (the 9-row menu hid the revealed card) is fixed by 8b324bf: the first row moved
from y 410.9 to y 591.4 and `ReportUITests/testReport_menuOpensAndCancels` passes again.

### Notes
- **`testStudyMenu_settingsAndConnect` flake: test timing, not an app bug.** In `046-menu2` (dark, round 3) Close
  was tapped 0.44 s after `settings.close` first existed, while the sheet was still sliding in. Settings then stayed
  open for 5 s (the last frame of that recording shows Settings fully presented). UIKit drops touches during a
  presentation; the other Close taps of that run landed after the sheet had settled. A person can't tap a button
  that fast after it appears. Fix (test only): `closeSettings` waits until `settings.close` is hittable and its
  frame is stable, then taps. If Settings is still there 5 s later, it taps once more and the failure says which
  case it was ("first tap lost" or "stuck"; the second would be an app bug). Green in 4 split runs since (64
  Settings closes plus the `setTheme` ones). The 59 MB recording of the failure was deleted as asked.
- **Engineer's test step changes (reviewed):** correct and minimal. Report: `reasonButton` opens "Report a problem…"
  only when the reason isn't already shown; the "no dialog" checks now probe `study.report.ask` (always in the
  menu), which is the right probe. StudyMenu: `reportRows` / `reasonRows` split, the no-extra-rows check includes
  the reasons, plus the new "first row below the answer" assert. Deck, Marketing: tap `study.report.reasons` before
  the reason. TapEdit: the "no menu" probes moved from "This is wrong" to "Ask about this card".
- **Person card (photo prompt):** the 5-row sheet (top ≈ y 566) covers the revealed name and description
  (≈ y 565–610 under a 290 pt photo); the photo stays visible. #11 only asks for the rows, and the 6-row 015 dialog
  covered more, so this is not a regression. Worth a look from design-lead if "the card stays visible" should hold
  for tall photo cards too.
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
  noted in `docs/ci-cd.md` so cicd-lead can rebalance after the first CI timings. Merging main also put
  `DeckFilterUITests` (045) in `widget`; both stay there (merge resolved in ci.yml and docs/ci-cd.md), widget is now ≈ 28 min.
