# QA: 046 Long press opens the Study menu (+ Settings, Connect an AI App, Send Feedback)

## Web (046c)

Verdict: **PASS** (re-validation)
Date: 2026-12-05 · Branch `longpress-web` at 30daa76 (fixes for bugs 1-3) · Chromium + WebKit
Runs: `qa/screenshots/046-web-r2/web/{chromium,webkit}/`, full suite `qa/screenshots/046-web-r2-full/`
Commands:
- `scripts/web-e2e.sh 046-web-r2 long-press-menu.spec.ts`: 54 passed, 0 failed (both browsers).
- `scripts/web-e2e.sh 046-web-r2-full` (whole web suite, since ActionSheet is shared): 484 passed, 42 skipped,
  0 failed.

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

## iOS (046b)
Not validated yet (comes later).
