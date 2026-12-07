# 050 — Study gestures: double tap reports, long press menus, the text edits on double tap or long press

Status: ready
Owners: 050a ios-engineer ∥ 050b web-engineer → code-reviewer → qa-validator (050c)
Amends: 044 (tap to edit: the single tap on the text no longer edits), 046 (decision 1 "one gesture", decision 3 on
editable text, decision 8 web double-click, #10, #13, #25), 015 decision 1 (the double tap comes back, as "quick
report"), 034 #16 / `docs/design/web-app.md` (R and double-click).
Depends on: 010, 015, 016, 019, 038, 044, 046 (all merged).
Design reference: docs/design/reference/02-editor-light.jpg, 01-editor-dark.jpg (nothing new at rest; the quick
report is 015/016's sheet: "Ask about this card" + the five reasons, in 046's sheet style).

## Goal
Owner rule (2026-12-07): **no single-tap behaviour on the card's text.** On Study a **long press** opens the Study
menu, the same on the question and the answer side. A **double tap** on the revealed card opens the **quick
report** options (wrong, drop, doubt, rephrase, other), as 015 did before 2026-12-06. On the revealed card's
editable text, a **double tap or a long press** starts the inline edit. Every other single tap keeps its meaning.

## User stories
- As the user, I see a wrong answer, double-tap the card beside it, tap "This is wrong", and the next card shows.
- As the user, I see a typo, double-tap (or hold) the answer, fix it, tap Done.
- As the user, I hold anywhere else on the card, on either side, and get the Study menu (Settings, feedback…).
- On the web, I double-click the revealed card to report it, double-click the text to edit it, right-click for the menu.

## Gesture table (the whole contract)
"Outside the text" = anywhere a gesture lands on `study.card` that is not **editable text**. Editable text =
`study.front` / `study.back` of the live, revealed card when `canEditInline` holds (basic card; 044 decision 1).
Photo, person name/description, station strip and map are *not* editable text: for them "outside the text" applies.

| Where | Single tap / click | Double tap / double-click | Long press / right-click |
|---|---|---|---|
| Hidden card (anywhere, incl. text) | reveals (unchanged) | reveals only (2nd tap does nothing) | Study menu, app section only (046 #7, unchanged) |
| Revealed card, outside editable text | nothing (unchanged) | **quick report** (new) | Study menu, full (046 #6, unchanged) |
| Revealed editable text | **nothing** (was: edit, 044) | **edit** that side | **edit** that side (was: nothing, 046 #10) |
| Past card (038) | nothing (unchanged) | nothing | Study menu, app section only (046 #2, unchanged) |
| Caught up / empty / offline | unchanged | nothing | Study menu (046 #8, unchanged) |
| `study.reveal`, `study.rate.*`, top bar, `study.retry`, caught-up logo | unchanged | unchanged | unchanged (no menu) |

Nothing else loses a single tap: 044's text tap was the only single-tap edit target (person and station text were
never editable, 044 decision 1, so there is nothing to carry over). Reveal (card tap, `study.reveal`, Space/Enter),
the rating buttons, the rating drag (019), the edge swipes (038), `TapAway` ending an edit, the caught-up logo
toggle (035) and the keyboard `E` are unchanged.

## Decisions
1. **Quick report = 015/016's sheet.** Rows, top to bottom: "Ask about this card" (`study.report.ask`), then the
   five reasons as plain rows with 015's titles, order and ids (`study.report.wrong`, `.drop`, `.doubt`,
   `.rephrase`, `.other`). No "Report a problem…" row, no map credit row, no app section. It is the existing menu
   sheet (`isReportMenuShown`) showing another set of rows, so presentation, sizing (`reportMenuHeight`), the
   "What's wrong?" alert for Other…, the notices, the haptics and the report flow are all reused unchanged. The
   long-press menu keeps 046's layout (Ask, "Report a problem…", map credit, app section).
2. **Double tap only when the card can be reported** (`canReport`: studying, revealed, live, not editing, nothing
   in flight). On a hidden card the double-tap recognizer is off, so the reveal tap is never delayed (as in 015).
   A double tap ending **within 0.5 s of the reveal** does nothing (044 decision 5's rule, reused for the card):
   a nervous triple tap on a hidden card only reveals it.
3. **Editable text: double tap or long press edits, single tap does nothing.** The text's single `TapGesture` is
   replaced by `TapGesture(count: 2)`; its `LongPressClaim` (which today only stops the menu) gains an action and
   starts the edit on `.began` (system defaults 0.5 s / 10 pt, while the finger is down; the field appears under
   it). Both send the same action, `editRequested(Field)`, which is a no-op once an edit is open, so a tap-then-hold
   that both recognizers see edits once. The 0.5 s-after-reveal guard stays on the action.
4. **Conflicts.**
   - Text double tap vs card double tap: the child (text) wins, so a double tap on editable text never opens the
     quick report. If both fire in practice, make the card's a `UITapGestureRecognizer` (2 taps) through
     `UIGestureRecognizerRepresentable` that requires the text's to fail; no custom timers.
   - Long press vs double tap: tap-then-hold is one or the other, never both: `cardDoubleTapped` and `longPressed`
     each do nothing while `isReportMenuShown`, whichever lands first wins.
   - Double tap vs reveal / rating: a double tap has no movement, so `RatingPan` and the edge pans never begin; the
     card's single tap on a revealed card is already a no-op (`cardTapped` guards `!isRevealed`); the rating
     buttons sit outside `study.card`. A double tap therefore never rates and never reveals twice.
   - Long press on text vs the menu: unchanged mechanism: `MenuLongPress` doesn't begin on a touch a
     `LongPressClaim` receives (046), so a long press on editable text edits and opens no menu.
5. **No haptic on the double tap** (015 had none; system double-tap actions are silent). The long press keeps
   046's light impact; the long press that starts an edit plays none (focus + keyboard are the feedback).
6. **VoiceOver unchanged** (owner): "Edit" on `study.front` / `study.back` sends `editRequested`; "Report" on the
   card (`reportActionTapped`) still opens the full long-press menu. No new action. No VoiceOver or text-size
   tests until release (owner rule).
7. **Web parity** (settles 046 decision 8 / owner decision pending since 2026-12-06):
   - double-click on the revealed card outside editable text → quick report (`store.openReportMenu()`, which the
     **R** key also calls: R = quick report, matching its help text "Report or ask about the card");
   - double-click on revealed editable text → edit that side (caret at the end, as today), no sheet;
   - single click on the text → nothing beyond the card's click (reveal when hidden); text selection by drag works
     as for any text; `cursor: text` stays (the text is selectable and double-click edits);
   - right-click (and Android Chrome's long press, which fires `contextmenu`) → Study menu, as 046, **except on
     revealed editable text, where it starts the edit** (`preventDefault`). 046's browser-menu exceptions still
     come first: a selection at pointer-down, a link/button/field, an open edit → browser menu, no edit;
   - a double-click whose sequence began on the hidden card only reveals (`revealedBefore`, unchanged); `E`
     unchanged.
8. **Everything else in 010 / 044 / 046 holds**: commit on Done / focus loss, error line, Escape on web, the menu's
   content and routes, `POST /feedback`, the 2026-12-06 long-press mechanics.

## Acceptance criteria
Mock deck = `LA_CARTE_API=mock` (first card `serendipity`, basic), `mock-notes` for person cards. "Double tap" =
`element.doubleTap()` or `coordinate.doubleTap()`; "long press" = `press(forDuration: 1.0)`; "outside the text" =
`study.card` at normalized (0.08, 0.08) or below the answer, away from buttons. Wait 0.6 s after a reveal before a
double tap or long press meant to act (decision 2). Web = `scripts/web-e2e.sh`.

### iOS (050a)
| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | Revealed basic card: a double tap outside the text opens the quick report with exactly `study.report.ask`, `.wrong`, `.drop`, `.doubt`, `.rephrase`, `.other` in that order; `study.report.reasons`, `study.menu.*` and `study.menu.mapCredit` do not exist; the first row's minY > `study.back`'s maxY | unit + UI (light, dark) |
| 2 | From the quick report, `study.report.wrong` sends the report (stub/mock records `wrong`), the next card shows, `study.reportNotice` reads "Reported"; `study.report.other` opens "What's wrong?" (`study.report.comment`, `study.report.send`) as 015 #7 | UI (+ existing unit) |
| 3 | Revealed person card (`mock-notes`): a double tap on `study.photo` and on the name text opens the quick report of #1 (not editable text) | UI |
| 4 | Hidden card: a double tap on empty card area or on `study.front` reveals it and opens no sheet and no field. Unit: `cardDoubleTapped` with `isRevealed == false`, or 0.4 s after the reveal, changes nothing; 0.6 s after, it opens the quick report | unit + UI |
| 5 | Revealed basic card: one tap on `study.back` (or `study.front`) opens no field, no sheet, and changes nothing; the rating buttons stay | UI |
| 6 | Revealed basic card: a double tap on `study.back` shows `study.backField`, focused, with the back; no sheet opens. Same for `study.front` → `study.frontField` | unit + UI (light, dark for back) |
| 7 | Revealed basic card: a long press on `study.back` shows `study.backField` while the finger is held (field exists after a `press(forDuration: 1.0)`); no menu opens. Same for `study.front` | UI |
| 8 | Revealed card: a long press outside the text opens the full 046 menu (`study.report.ask`, `study.report.reasons`, `study.menu.settings` …) on the answer side; on the hidden card the app-section menu (046 #6, #7 unchanged) | UI (regression) |
| 9 | `editRequested` 0.4 s after the reveal changes nothing; while an edit is open or a save is in flight it changes nothing; on a station or person card (`canEditInline` false) it changes nothing (044 #4, #11, #13 with the renamed action) | unit |
| 10 | `cardDoubleTapped` changes nothing while editing, while a review/report is in flight, on a past card (`revisiting != nil`), or while the menu is open; `longPressed` while the quick report is open changes nothing | unit |
| 11 | `longPressed` and `reportActionTapped` open the full menu (`isQuickReport == false`) even after a quick report was shown; `cardDoubleTapped` sets `isQuickReport == true` | unit |
| 12 | A double tap never rates: after a double tap outside the text and dismissing the sheet (swipe down), the same card is still shown, revealed, and no review was sent (mock records none) | UI |
| 13 | Regressions: a drag starting on `study.back` and released in Got it rates with no field (044 #5); the left-edge swipe shows the past card with no field (044 #7); a tap on the hidden card and on `study.reveal` reveals at once (044 #3) | UI (regression) |
| 14 | Past card (038): a double tap on it opens nothing; a long press on its text opens the app-section menu, no field | UI |
| 15 | Live API (`scripts/e2e.sh`, replaces 044 #20): reveal `bonjour`, **double-tap** the back, append "!", Done → `GET /cards` shows the new back; the test restores it | UI (`_liveAPI`) |

### Web (050b)
| # | Criterion (observable) | Validated by |
|---|---|---|
| 16 | Double-click on the revealed card outside the text opens the action sheet with `study.report.ask` then the five `study.report.<reason>` buttons and Cancel; no `study.report.reasons`, no `study.menu.*`. **R** opens the same sheet | vitest (store) + Playwright (390, 1280) |
| 17 | A reason from that sheet posts the report and shows "Reported"; Other… opens "What's wrong?" (034 #16 flow) | Playwright |
| 18 | A single click on the revealed `study.back` / `study.front` opens no field and no sheet | Playwright |
| 19 | Double-click on the revealed `study.back` shows `study.backField`, focused, caret at the end, no sheet; Enter saves (`PATCH` sent). Same for `study.front` | vitest (helper) + Playwright |
| 20 | Right-click on the revealed `study.back` (no selection) shows `study.backField` and no sheet, and the browser menu is prevented; with text selected at pointer-down the browser menu shows and no field opens | Playwright |
| 21 | Right-click outside the text on the revealed card opens the full 046 menu (`study.report.reasons`, `study.menu.*`); on the hidden card the app section only (046 #22, #23 unchanged) | Playwright (regression) |
| 22 | Double-click on the hidden card (on the text or not) reveals it and opens neither field nor sheet; double-click on a person or station card's text when revealed opens the quick report | Playwright |
| 23 | `E` still edits (front when hidden, back when revealed); a drag-selection over the revealed answer keeps the selection and opens nothing | Playwright (regression) |

## Screens & states
One new state: the **quick report** sheet (the 046 sheet with 015/016's rows). Editing looks as in 010.
Screenshots (iOS light + dark; web 390 + 1280 light):
- `study-quickreport-revealed` (#1, #16), `study-quickreport-person` (#3, iOS light only)
- `study-doubletap-editing-back` (#6, iOS light + dark), `study-longpress-editing-back` (#7, iOS light only)
- `web-study-quickreport` (#16), `web-study-dblclick-editing-back` (#19)

## Design notes
- No new component, token or copy: rows use `menuItem` / `menuRowStyle` (iOS) and `actionItem` (web) with 015's
  titles. Sentence-case rows, no icons, no destructive role (all reports are reversible, 015).
- Six rows in one section (Ask + five reasons) were 015/016's sheet; 046's design note measured five rows over two
  sections starting at y 591 on iPhone 17 Pro, so six rows in one section start near y 565, still below the mock
  answer (maxY 481). #1 asserts it; if it fails, design-lead decides (no workaround in code).
- The double tap is the fast path for the common job (flag this card); the long press is the general menu. Same
  verbs as Mail/Photos: double tap acts on the item, hold shows everything.

## TCA shape (iOS, 050a)
No new module. `StudyFeature`, `StudyCardView`, `StudyView`, `DesignSystem/LongPressClaim`.
- **State**: `isQuickReport = false`: which rows the menu sheet shows. Set by the action that opens the sheet;
  read only while `isReportMenuShown`.
- **Actions**:
  - `cardDoubleTapped` (new; the name 015 used): `guard canReport, !isReportMenuShown, let revealedAt,
    date.now ≥ revealedAt + 0.5 s` → `isQuickReport = true`, `isReportMenuShown = true`.
  - `longPressed`, `reportActionTapped`: unchanged plus `isQuickReport = false`.
  - `textTapped(Field)` → renamed **`editRequested(Field)`** (double tap, long press, VoiceOver "Edit"); logic
    unchanged (044's guards incl. 0.5 s).
- **Dependencies**: none new (`date` already used).
- **Delegate actions**: none new.
- **View**:
  - `StudyCardView` card: add `.gesture(TapGesture(count: 2).onEnded { store.send(.cardDoubleTapped) },
    isEnabled: canReport)` next to the single tap; the single tap stays exactly as is (its reveal must not wait:
    the double tap is off while hidden).
  - `StudyCardView.side(...)` text: `TapGesture()` → `TapGesture(count: 2)` sending `.editRequested(field)`;
    `LongPressClaim(isEnabled: canEdit) { store.send(.editRequested(field)) }`.
  - `LongPressClaim`: optional `onBegan: (() -> Void)? = nil`, called on `.began` (the Curves logo keeps passing
    none). It stays the class `MenuLongPress` checks.
  - `StudyView.reportMenu`: `if store.isQuickReport { Section { Ask; ForEach(reportReasons) menuItem(title,
    id: "study.report.\(reason)") } } else { today's content }`. The alerts stay attached as today.
  - Update the comments that say "tap" for the text (`StudyCardView` near the text gesture, `MenuLongPress`
    doc if it mentions it).
- **Tests** (`StudyFeatureTests`, `StudyMenuTests`, `StudyReportTests`): rename `textTapped` tests to
  `editRequested`; add #4 (controlled `date`), #10, #11.

## Web shape (050b)
- `components/CardFace.svelte`: remove the `<p>`s' `onclick={editText…}`; `ondblclick`: if not past, revealed
  before the sequence, not editing → on editable text `store.startEdit(side)`, else `store.openReportMenu()`.
  Mark editable text with `data-edit-side="front|back"` (only when `textEditable`).
- `components/Study.svelte` `oncontextmenu`: after the existing browser-default returns, if the target is inside
  `[data-edit-side]` → `preventDefault()`, clear the selection, `store.startEdit(side)`; else `store.openMenu()`.
- `state/study.svelte.ts`: `isQuickReport = $state(false)`; `openReportMenu()` (double-click, R) sets it true;
  `openMenu()` sets it false.
- `components/ReportMenu.svelte`: step `"quick"` when `store.isQuickReport && store.canReport`: Ask + the five
  reasons (same buttons and ids as the reasons step, no Back), Cancel as today.
- `lib/textTap.ts`: `clickEditsText` goes (no click edits); keep a pure helper only if the double-click rule
  needs one for vitest (`dblclickEdits({ editable, revealedBefore })`). Update the component comments.
- Docs updated in this change: `docs/design/web-app.md` (E / R rows, Pointer line).

## API / MCP changes
None.

## Accessibility identifiers
No new id. Reused: `study.card`, `study.pastCard`, `study.front`, `study.back`, `study.frontField`,
`study.backField`, `study.photo`, `study.reveal`, `study.rate.*`, `study.report.ask`, `study.report.wrong`,
`study.report.drop`, `study.report.doubt`, `study.report.rephrase`, `study.report.other`, `study.report.reasons`,
`study.report.comment`, `study.report.send`, `study.report.cancel` (web), `study.reportNotice`, `study.menu.*`
(web: same `data-testid`s).

## Test plan
- **Unit (iOS)**: `scripts/ios-test.sh`: #4, #9, #10, #11 plus the renamed 044 tests.
- **Unit (web)**: `scripts/web-test.sh`: store (`openReportMenu` → quick, `openMenu` → full, R key routes to
  `openReportMenu`), the double-click helper if any.
- **UI (iOS)**, only the affected classes locally (`scripts/ios-ui-test.sh --split`, `-only-testing:`):
  `TapEditUITests` (rewrite to the new table: #5–#7, #13), `ReportUITests` (#1, #2, #4, #12; its
  `testReport_doubleTapTextStillEdits` now matches #6), `StudyMenuUITests` (#8, #14, 046 #10 becomes #7),
  `StudyEditUITests` (entering an edit: `tap()` → `doubleTap()`), and every class that taps `study.front` /
  `study.back` to edit: `RatingsUITests`, `CardFontUITests`, `MarketingUITests`, `StudyAnswerAlignUITests`,
  `StudyLengthsUITests`, `StationMapUITests`, `TransitUITests` (grep `backField|frontField`). #3 in
  `ReportUITests` or `NotesUITests` (QA's choice). #15 via `scripts/e2e.sh`.
- **E2E (web)**, `scripts/web-e2e.sh`: `tap-edit.spec.ts` (#18–#20, #23), `long-press-menu.spec.ts` (#16, #21,
  046 #25 replaced by #16), `study.spec.ts`, `card-font.spec.ts` (`click` → `dblclick` where it edits), plus any
  spec found by grep `backField|frontField|dblclick`.
- No VoiceOver or text-size tests (owner rule until release).

## Out of scope
- Any change to the long-press menu's rows, the reasons, the report API or the feedback flow.
- Editing person or station text in Study (backlog #126).
- A touch long-press timer on iOS Safari web (046 out of scope stands).
- Haptics on the double tap; new VoiceOver actions.
