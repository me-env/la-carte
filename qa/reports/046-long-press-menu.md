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

## Web (046c)

Verdict: **PASS** (re-validation 2: design note layout)
Date: 2026-12-05 · Branch `longpress-web` at 15a82c8 + main merged (229ef71) · Chromium + WebKit
Run: `qa/screenshots/046-web-reasons/web/{chromium,webkit}/` (whole web suite), logs in `qa/screenshots/046-web-reasons/logs/`
Command: `scripts/web-e2e.sh 046-web-reasons`: 494 passed, 42 skipped (the same skips as before), 0 failed.

### Re-validation 2: "Report a problem…" step (design note 2026-12-05, commit 15a82c8)
The tests were updated to the new layout. `cardRows` is now `study.report.ask`, `study.report.reasons`. The rows that
used to be at the top level are now reached through `study.report.reasons`: `study_doubleClickBeforeReveal`,
`study_report`, `desktop_study`, the `study-report` capture in screens.spec.ts (now taken after the click; the first
step is captured as `study-menu`), and tap-edit's `menu` helper (keyed on `study.report.reasons`).

| Check | Result | Evidence |
|---|---|---|
| First step (AC 22/25 as amended) | PASS | `menu_contextmenuRevealed_{390,1280}_{light,dark}`, `menu_doubleClick`, `menu_personPhoto`, `menu_browserMenuKept`, both browsers. Rows in order: Ask about this card, Report a problem…, then Settings, Connect an AI App, Send Feedback, then Cancel. `web-study-menu-contextmenu-{390,1280}-{light,dark}.png`. |
| Reasons step | PASS | Same tests. Clicking `study.report.reasons` shows the five 015 titles in 015 order with ids `study.report.<reason>`, then `study.report.back` ("Back"), then Cancel. Groups: [five reasons], [Back], [Cancel]. Back returns to the first step with the sheet still open. `web-study-menu-reasons-{390,1280}-{light,dark}.png`. |
| A reason still reports | PASS | `menu_reasonsReport` checks that Drop from the second step sends `POST …/report` 201, shows "Reported", closes the sheet and moves to the next card. `study_report` checks the "Other…" comment path. |
| Esc on the reasons goes back | PASS | `menu_reasonsEscGoesBack`, Chromium and WebKit, with the sheet opened by right-click and by R. Esc on the reasons step shows the first step and the sheet stays open. A second Esc closes it, and the card stays revealed. |
| Reopens on the first step | PASS | `menu_reasonsReopenFirstStep`: after closing on the reasons step with Cancel, or with a backdrop click, the menu reopens (right-click, R) on the first step. |
| Focus, keyboard | PASS | `menu_reasonsFocusKeyboard`, both browsers. R puts the ring on Ask. Tab (Option+Tab in WebKit) moves to Report a problem…. Enter moves the focus, with a ring, to "This is wrong" (`web-study-menu-reasons-key-focus-390-light.png`, ring visible). Esc puts the focus, with a ring, back on Report a problem…. Back pressed by key (Space) does the same. |
| Focus, pointer | PASS | `menu_reasonsFocusPointer`, both browsers. Clicking Report a problem… and clicking Back leave the focus on the dialog with no row `:focus-visible` (`web-study-menu-reasons-pointer-focus-390-light.png`, no ring). WebKit marks the focused dialog itself `:focus-visible`, but the dialog is `outline-none`, so the test asserts that its computed outline is `none`. Tab from there reaches a row. |

Layout, measured in the test logs (`[layout]`, CSS px): at 390×844 the answer's maxY is 448, the first step's first
row starts at y 519 and the reasons step at y 472, so the answer stays visible on both steps. At 1280 the sheet is a
centred alert (since 034, "the report menu stays centred"): it starts at y 250 (first step) or 226 (reasons) and covers
the question, as it did before this change. The design note's "card stays visible" rule is measured for iOS; on the web
the centred desktop sheet is unchanged behaviour, so I note it here and don't count it as a failure.

Back in its own group: it looks right. It reads like iOS action-sheet grouping: the choices, then a separate
navigation row, then the separate bold Cancel. It looks the same in light and dark, at 390 and 1280, in both browsers.
"Back" uses regular weight and Cancel bold, so the two stacked single-row groups stay distinct. A possible
refinement for design-lead, not a bug: two single-row pills in a row look slightly heavy at 1280. Merging Back into the
reasons group as its last row, or using a leading "‹ Back" row at the top (Mac submenu style), would shorten the sheet
by one gap. At 390 the 8 px gaps between groups show the rating labels behind the scrim ("Forgot" / "Got it" between
Back and Cancel). The first step looked like this before this change too.

### Earlier re-validation (30daa76, PASS)
Runs: `qa/screenshots/046-web-r2/web/{chromium,webkit}/`, full suite `qa/screenshots/046-web-r2-full/`: 484 passed,
42 skipped, 0 failed.

### Re-validation of the first run's bugs
1. **Fixed: WebKit right-click on Study text.** `menu_contextmenuHiddenQuestion`, `menu_contextmenuCaughtUpText` and
   `menu_contextmenuEmpty` now pass in WebKit: a right-click on "All caught up", "No cards yet" or the hidden question
   opens the three `study.menu.*` rows. AC 23 PASS.
2. **Fixed: right-click beside an open edit.** In `menu_browserMenuKept` (both browsers), a right-click on the card
   beside the open `study.backField` opens no sheet, and the field stays open with the typed text. The test now
   also asserts that the field stays open. Screenshot: `web-study-rightclick-beside-edit-390-light.png`; the field is
   still open, and its text is selected from the earlier right-click inside it. Selected text, buttons, links and the
   field itself still keep the browser menu, and the engineer's Chromium whitespace-selection case passes in the same
   test. AC 24 PASS.
3. **Fixed: focus ring after a pointer open.** New `menu_focusRing_{390,1280}_{light,dark}`, both browsers. After a
   right-click, and after a double-click, "Ask about this card" is not `:focus-visible`, and the dialog holds the focus
   (`web-study-menu-pointer-focus-*.png`: no ring at either width or in either scheme). Pressing R still puts the ring
   on the first row (`web-study-menu-key-focus-*.png`, a real-browser screenshot with a clear ring in light and dark,
   at 390 and 1280). Tab (Option+Tab in WebKit) from a pointer-opened sheet reaches a row. The narrow Cards row sheet
   uses the same ActionSheet, and `menu_focusRing_cardsSheet_390` shows no ring after a right-click
   (`web-cards-row-sheet-pointer-focus-390-light.png`).

Note (not counted against 046): Deck's wide row-menu popover (`Deck.svelte:83`, `note_deckPopoverFocusRing_1280`)
focuses "Edit" after a right-click. That element is not `:focus-visible` in either browser, and no ring shows
(`web-cards-row-popover-pointer-focus-1280-light.png`). No issue to report.

### First run (5a68e21, FAIL; kept for history)

Verdict then: **FAIL** (bugs 1 and 2; bug 3 is a minor visual item)
Date: 2026-12-05 · Branch `longpress-web` at 5a68e21 (main + 046a `POST /feedback` + 046c) · Chromium + WebKit
Runs: `qa/screenshots/046-web/web/{chromium,webkit}/`, full suite `qa/screenshots/046-web-full/`
Commands:
- `scripts/web-e2e.sh 046-web long-press-menu.spec.ts study.spec.ts tap-edit.spec.ts`: 108 passed, 1 skipped
  (study_ask, Chromium only by design), 5 failed. All 5 failures are the new 046 tests that catch bugs 1 and 2.
- `scripts/web-e2e.sh 046-web-full` (whole web suite): 467 passed, 42 skipped, 5 failed. The 5 failures are the same 046 tests as above; nothing else regressed.

Tests: `web/e2e/long-press-menu.spec.ts` (new). `web/e2e/study.spec.ts:518` now selects `dialog[aria-label='Menu']`
(the review renamed the sheet's label from "Report"). Each `contextmenu` is checked after the app's own handlers, by
reading `defaultPrevented` in a window listener: `true` means the browser menu was replaced by the sheet, `false` means
the browser menu was kept. The feedback test reads the stored item back through MCP `list_feedback` as that user. No
test opens a real app. Before the Connect click, every non-loopback request is answered with an empty page.

### Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 22 | PASS | `menu_contextmenuRevealed_{390,1280}_{light,dark}`, both browsers. A right-click inside the card, below the text, opens the sheet. Rows top to bottom: `study.report.ask`, wrong, drop, doubt, rephrase, other, then `study.menu.settings`, `study.menu.connect`, `study.menu.feedback`, then Cancel. `defaultPrevented` is true, no field opens and the answer stays. Screenshots: `web-study-menu-contextmenu-{390,1280}-{light,dark}.png`. The vitest store tests are the engineer's. |
| 23 | **FAIL** (WebKit), bug 1 | Outside the text, PASS in both browsers. The hidden card shows only the three `study.menu.*` rows and Cancel, and stays hidden after Escape (`study.back` count 0, `web-study-menu-hidden-390-light.png`). Beside "All caught up": `web-study-menu-caughtup-390-light.png`. Beside "No cards yet": also the three rows. On the words, FAIL in WebKit: a right-click on "All caught up", on "No cards yet" or on the hidden question opens no sheet. Chromium passes. |
| 24 | **FAIL**, bug 2 | No sheet opens and the browser menu is kept for: a right-click with text selected (beside the text and on it), `study.deck`, `study.add`, `study.rate.good`, `study.rate.again`, `study.retry` (offline), a link in the card, and inside the open `study.backField`. Study renders no links today, so the link test injects one into `study.card`. The failure: a right-click on the card beside the open edit field saves the edit and opens the sheet in the same click (`web-study-rightclick-beside-edit-390-light.png`). |
| 25 | PASS | `menu_doubleClick`, both browsers. A double-click on the revealed card outside the text gives the same rows as #22 (`web-study-menu-dblclick.png`). A double-click on a hidden card only reveals the answer, with no sheet. 044's `tapEdit_doubleClickRevealed` passes too. |
| 26 | PASS | `menu_settingsAndConnect_{390,1280}`, both browsers. Settings closes the sheet, the URL is `/app/settings` and `settings.connect` shows (`web-settings-from-menu-{390,1280}-light.png`). Connect an AI App goes to `/connect` in the same tab, with no new page. |
| 27 | PASS | `menu_feedbackSent_{390,1280}_{light,dark}` and `menu_feedbackFails`, both browsers. The dialog shows the title "Send Feedback", the detail "What's wrong or missing? It goes to the developer.", the field `study.feedback.message` with `maxlength` 2000, and `study.feedback.send`, which is disabled when the field is empty or only spaces (`web-study-feedback-dialog-{390,1280}-{light,dark}.png`). Send makes a real `POST /feedback` that returns 204 with body `{"message": <trimmed>}`. "Feedback sent" then shows in `study.reportNotice`, the dialog and sheet close, and the card is unchanged (`web-study-feedback-sent-*.png`). MCP `list_feedback` then returns exactly one item with that message, kind `other` and status `open`. When the server answers 500, "Couldn't send the feedback" shows (`web-study-feedback-failed.png`). Reopening the dialog shows the typed text, and a retry returns 204 and shows "Feedback sent". |

Also checked:
- 044 click-to-edit still works. `menu_tapEditStillWorks` passes: a click on the answer opens the focused field with
  no sheet, and Enter sends a PATCH and saves. All of `tap-edit.spec.ts` passes in both browsers.
- Decision 3: a right-click on a revealed person's `study.photo` opens the full menu.
- Decision 2: offline ("Can't reach your deck"), a right-click beside the message shows the three app rows.

### Visual review (docs/design-system.md checklist; full screens)
- [x] The sheet is the existing action sheet. The app section is a separate inset group between the card rows and
  Cancel, with text rows only, no icons and no headers. It matches 015's sheet at 390 (bottom) and at 1280 (centred,
  300 px), in light and dark.
- [x] The feedback dialog is a copy of the "What's wrong?" alert: same width, radius, field ring and Cancel/Send
  split. Send is semibold. It looks right in light and dark at both widths.
- [x] "Feedback sent" sits in the counter slot and the card doesn't move (`web-study-feedback-sent-390-light.png`).
- [ ] Focus ring on "Ask about this card" when the sheet is opened with the mouse: bug 3 (minor). Fixed in 30daa76, see above.
- Note for design-critic (spec, "Screens & states"): at 390 px the 9-row sheet covers the revealed answer entirely,
  and the rating labels ("Forgot", "Got it") show through the 8 px gap between the groups
  (`web-study-menu-contextmenu-390-light.png`). The labels showing through the gap already happens in 015's sheet.

### Bugs
1. **WebKit: a right-click on the Study text opens no menu (AC 23).** Steps (WebKit, any width): reach "All caught
   up" (or "No cards yet", or a hidden card) and right-click on the words. Expected: the sheet with the three
   `study.menu.*` rows. Actual: no sheet, and the browser menu is kept. Measured when `contextmenu` fires: WebKit has
   already selected the word under the pointer ('caught', 'cards', 'greeting'), as Safari on the Mac does on a
   secondary click. The handler's "text is selected → browser menu" rule then returns early. On these screens the
   words are most of what the user would aim at. Chrome on macOS has the same select-on-context-click behaviour,
   but headless Chromium doesn't reproduce it, so I could not measure it. Fix idea: ignore a selection the right
   mousedown itself just made, for example by recording whether a selection existed at `pointerdown` with
   button 2. Alternatively, make non-editable study text (hidden question, messages) `select-none`. Tests:
   `menu_contextmenuHiddenQuestion`, `menu_contextmenuCaughtUpText`, `menu_contextmenuEmpty` (WebKit).
2. **A right-click beside the open edit field saves the edit and opens the sheet (AC 24, decision 2 "not while
   editing").** Steps (both browsers): reveal, click the answer (field opens), type, then right-click on the card
   beside the field. Expected: the edit stays open and no sheet opens, so the browser menu is kept during an edit.
   Actual: the right mousedown ends and saves the edit (010 tap-away), and the same click's `contextmenu` then sees
   no edit and opens the full menu (`web-study-rightclick-beside-edit-390-light.png`; the answer reads
   "a fairly long  edited to select"). Fix idea: check whether an edit was open when the button went down (or ignore
   `contextmenu` right after a tap-away ended an edit). Test: `menu_browserMenuKept` (both browsers).
3. **(Minor, visual) The first row shows a focus ring when the sheet opens with the mouse.** After a right-click,
   "Ask about this card" carries the keyboard focus ring at 390 (both browsers, light and dark) and at 1280 in
   WebKit (`web-study-menu-contextmenu-390-light.png`, `webkit/web-study-menu-contextmenu-1280-light.png`). Pressing
   R (keyboard) should show the ring; a pointer opening shouldn't. This probably predates 046: 015's sheet behaves
   the same. It isn't counted against the verdict on its own.

