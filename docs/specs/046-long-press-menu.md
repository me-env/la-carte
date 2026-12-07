# 046 — Long press opens the Study menu (+ Settings, Connect an AI App, Send Feedback)

Status: ready
Owners: 046a api-engineer ∥ (after 044 merges) 046b ios-engineer ∥ 046c web-engineer → code-reviewer → qa-validator
Amends: 015 / 016 (the menu gains an app section; since 2026-12-06 the long press is its only gesture on iOS), 025 decision 1 (feedback gets one REST endpoint).
Depends on: 044 (tap to edit; same gesture code in `StudyCardView.swift` and `CardFace.svelte`), 015, 016, 033,
034, 038.
Design reference: docs/design/reference/02-editor-light.jpg, 01-editor-dark.jpg (nothing new on screen at rest;
the menu is the existing 015 sheet with one more inset-grouped section).

> **Amended by [050](050-study-gestures.md) (owner, 2026-12-07).** The long press still opens this menu everywhere 046 says,
> except on the revealed card's editable text, where it now **starts the edit** (#10). A **double tap** outside the text
> on the revealed card opens a second, shorter sheet: the quick report (Ask + the five reasons, no app section); #13 is
> replaced by 050 #1/#4. Web (decision 8 settled): double-click and R = quick report, right-click = this menu, right-click
> on editable text = edit; #25 is replaced by 050 #16.

> **Amended 2026-12-06 (owner, iOS).** The Study menu opens **only** on a long press held still for 0.5 s that isn't a drag (046 decision 4). It opens on the question side and on the answer side, while the finger is still down. A double tap on the card never opens it. The VoiceOver "Report" action on the revealed card still opens it (action `reportActionTapped`, was `cardDoubleTapped`).
> Web is pending: the owner hasn't ruled yet, so the web double-click menu (044 #18, 046 #25) stays as written.
> In this spec that changes decision 1, decision 3's last sentence, decision 4, decision 5, #6 (wording), #13, the
> TCA shape (`cardDoubleTapped` → `reportActionTapped`) and the View note.

## Goal
Holding a finger still anywhere on the Study screen that has no gesture of its own opens the Study menu, the
same sheet 015 opened on a revealed-card double-tap (since 2026-12-06 the long press is its only gesture on iOS). The menu gains a second group of app actions:
Settings, Connect an AI App and Send Feedback, so these are one gesture away instead of behind the deck sheet.

## User stories
- As the user, I hold my finger on the card (or on "All caught up") and pick Settings to change the theme.
- As the user, I hold, pick Connect an AI App, and land on the connector URL and client guides.
- As the user, I hold, pick Send Feedback, type "the widget shows yesterday's count", and send it to the developer.
- On the revealed card, the same menu still lets me report the card or ask about it.

## Decisions
1. **One menu, one gesture** (*amended 2026-12-06; was "two triggers": long press + the 015 card double-tap*). On
   iOS only the long press opens the sheet (`isReportMenuShown`), plus the VoiceOver "Report" action (decision 9);
   a double tap never does. Web keeps its double-click for now (pending, decision 8). Its sections, top to bottom:
   - "Ask about this card" (016), unchanged;
   - the five report reasons (015), in a native menu behind "Report a problem…" (see the design note below);
   - **new**: Settings, Connect an AI App, Send Feedback.
   The first two sections show only when `canReport` holds (revealed live card, as today). Otherwise the menu holds
   only the app section. No section headers (as today): inset-grouped sections are the grouping. Text rows only,
   no icons, same `menuItem` style. The app section is last so the card actions stay nearest the card.
2. **Where the long press works: wherever the Study screen shows** and nothing else is happening: a hidden card,
   a revealed card, a past card (038), loading, caught up, empty deck, offline. Not while editing (010/044),
   while a rating drag is held, or while the menu is already open. Not-set-up / signed-out never show Study (the
   sign-in cover is over it). A hidden card stays hidden: the long press never reveals.
3. **What is excluded (has its own gesture or its own long press):** the top bar (`study.deck`, the counter
   capsule, `study.add`), the rating buttons `study.rate.*`, `study.retry`, the caught-up logo / curves toggle
   (035), and editable revealed text (`study.front` / `study.back` where 044 edits). A long press there opens no
   menu. Lifting after a long press on editable text is 044's business and isn't asserted here. Photo, person and
   station text are not editable, so a long press on them opens the menu (044 #10).
4. **Duration and conflicts: system defaults** (*amended 2026-12-06*). A `UILongPressGestureRecognizer` through
   `UIGestureRecognizerRepresentable` with its defaults (0.5 s, 10 pt), acting on `.began`: the menu opens while
   the finger is still down, on the question side and on the answer side, as a system context menu does. Once it
   begins, the card's tap and rating pan fail, so lifting doesn't reveal and moving doesn't rate. A touch that
   moves beyond that before 0.5 s is a rating drag (019), a scroll or the 038 edge swipe, and the long press fails.
   A finger held still for 0.5 s opens the menu; the drag that might follow is not a rating (the menu sheet owns
   the screen). The tap that reveals is not delayed: a quick tap ends long before 0.5 s. (Original text, kept for history:) The long press needs
   no `count: 2` interaction with the double-tap. If the SwiftUI gesture lets the card's tap (reveal) fire on lift
   after a successful long press, use a `UILongPressGestureRecognizer` through `UIGestureRecognizerRepresentable`
   (as `RatingPan` / `EdgePan`) and make the card's tap require it to fail. No custom durations.
5. **Haptic.** The long press that opens the menu plays `.sensoryFeedback(.impact(weight: .light))` (view-local
   trigger), as system long-press menus do. (The double-tap that stayed silent is gone, 2026-12-06.)
6. **Settings and Connect reuse the existing screens.** Settings is `SettingsFeature` (today reached from the deck
   sheet toolbar, `deck.settings`). `AppFeature` already has a `.settings` destination sheet (spec 008) that
   nothing presents any more: the menu uses it. Connect an AI App is `ConnectAIFeature`, pushed inside
   Settings' `NavigationStack`: from the menu, Settings opens with Connect already pushed (Back → Settings, swipe
   down closes). Picking either closes the menu first.
7. **Feedback reuses spec 025's `feedback` table** through one new REST endpoint, `POST /feedback` (no REST route
   exists today; 025 decision 1 said agents only). The app sends only the message; `kind` defaults to `other`.
   Not for one card's content: that stays the report (the alert says "the app", the reasons say "this card").
   Flow mirrors the report "Other…" alert: "Send Feedback" shows an alert with one text field over the menu. On success the counter slot shows "Feedback sent" (success haptic, as "Reported"); on failure
   "Couldn't send the feedback" and the typed text is kept for the next try.
8. **Web parity: right-click (`contextmenu`).** The smallest match: on `/app` Study, a `contextmenu` event on the
   study area (card or centred message) opens the same `ReportMenu` action sheet with the same app section, and
   the double-click menu gains it too (web double-click: pending the owner's call, 2026-12-06). Chrome on Android fires `contextmenu` on a long press, so touch gets it
   there for free; iOS Safari doesn't, and that's accepted (iPhone users have the app). The browser's own menu
   stays where it is useful: on links, buttons, inputs, the open edit field, and whenever text is selected
   (Copy). No custom touch timer on web.
9. **VoiceOver.** The card's "Report" accessibility action keeps opening the menu (now with the app section). No
   new accessibility action (AX tests wait for release).

## Acceptance criteria
Mock deck = `LA_CARTE_API=mock` (first card `serendipity`), `mock-notes` for person cards. "Long press" =
`press(forDuration: 1.0)` on a point; "empty card area" = inside `study.card`, below the text, away from buttons.
Web = `scripts/web-e2e.sh` against the fresh API.

### API (046a)
| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | `POST /feedback` `{"message": "  The widget is late  "}` with a deck token → 204; `list_feedback` (MCP) then shows one open item, `kind` `other`, message trimmed, owned by that user | pytest |
| 2 | `{"message": "x", "kind": "bug"}` stores `kind` `bug`; an unknown `kind` → 422 | pytest |
| 3 | Blank message → 422 `{"detail": "`message` is required: what went wrong, or what's missing."}`; 2001 chars → 422 `{"detail": "`message` is at most 2000 characters."}` | pytest |
| 4 | No token → 401; a `stats`-scope (widget) token → 403, as other deck routes | pytest |
| 5 | `GET /feedback` stays 404/405 (no REST listing; triage stays MCP) | pytest |

### iOS (046b)
| # | Criterion (observable) | Validated by |
|---|---|---|
| 6 | *Amended 2026-12-06.* Revealed card: a long press on empty card area (or on non-editable text) opens the menu while the finger is still down (`.began`; QA asserts it with a long press, review checks `.began`) with `study.report.ask`, the five `study.report.<reason>` rows, then `study.menu.settings`, `study.menu.connect`, `study.menu.feedback`, in that order | unit + UI (light, dark) |
| 7 | Hidden card: a long press on empty card area opens the menu with only the three `study.menu.*` rows; no `study.report.*` row exists; after Cancel (swipe down) `study.back` does not exist (card not revealed) | unit + UI |
| 8 | Caught up (`study.message` "All caught up"): a long press on empty space opens the menu with only the three `study.menu.*` rows. Same for the empty deck and offline (`study.retry` shown) screens | unit + UI (caught up), unit (empty, offline) |
| 9 | A long press on `study.deck`, `study.add`, `study.rate.good` (revealed) or `study.retry` opens no menu | UI |
| 10 | Revealed basic card: a long press on `study.back` opens no menu (044 owns the text) | UI |
| 11 | Revealed person card (`mock-notes`): a long press on `study.photo` opens the menu with the report rows (not editable, decision 3) | UI |
| 12 | A rating drag that starts on empty card area and moves at once is unchanged: released in Got it, the card is rated and no menu appears (019) | UI (regression) |
| 13 | *Amended 2026-12-06 (owner).* A double-tap never opens the menu: on empty revealed card area and on `study.photo` (`mock-notes`) it opens no menu and changes nothing; on a hidden card it only reveals. The VoiceOver "Report" action (`reportActionTapped`) on the revealed card opens the menu of #6 | unit (`reportActionTapped`) + UI (regression) |
| 14 | While editing (`study.backField` shown), `longPressed` changes no state; while a drag is held (`swipeEase != nil`) too | unit |
| 15 | `study.menu.settings` closes the menu and shows Settings (`settings.close` exists); Close returns to Study with the same card | unit (AppFeature) + UI |
| 16 | `study.menu.connect` closes the menu and shows `settings.connect.url`; the back button shows the Settings list (`settings.connect` exists) | unit (AppFeature) + UI |
| 17 | `study.menu.feedback` shows the "Send Feedback" alert with `study.feedback.message` and `study.feedback.send`, disabled while the text is blank | UI |
| 18 | Typing "Widget is late" and tapping `study.feedback.send` closes the alert and the menu, calls `apiClient.sendFeedback("Widget is late")` (trimmed) once, and shows "Feedback sent" in `study.reportNotice` for 2 s | unit + UI (mock records the call) |
| 19 | `sendFeedback` failing shows "Couldn't send the feedback" in `study.reportNotice`; reopening Send Feedback shows the text typed before | unit |
| 20 | Theme changed in Settings opened from the menu applies to Study at once (same `@Shared(.theme)`) | UI |
| 21 | Live API (`scripts/e2e.sh`): long press, Send Feedback "e2e feedback 046", Send → "Feedback sent" shows (the server answered 204) | UI (`_liveAPI`) |

### Web (046c)
| # | Criterion (observable) | Validated by |
|---|---|---|
| 22 | Right-click on the revealed card outside text opens the action sheet with `study.report.ask`, the reasons, then `study.menu.settings`, `study.menu.connect`, `study.menu.feedback`; the browser menu is prevented | vitest (store) + Playwright |
| 23 | Right-click on the hidden card, on "All caught up" and on the empty deck message opens the sheet with only the three `study.menu.*` buttons; the hidden card stays hidden | Playwright |
| 24 | Right-click while text is selected, on a button or link, or in the open edit field opens no sheet (browser default kept) | Playwright |
| 25 | *Web pending (2026-12-06): iOS dropped the double-tap menu; the owner hasn't ruled on web, so this stands.* Double-click on the revealed card outside text opens the sheet of #22 (044 #18 + app section) | Playwright (regression) |
| 26 | `study.menu.settings` closes the sheet and navigates to `/app/settings`; `study.menu.connect` goes to `/connect` (same tab, as the Settings row) | Playwright |
| 27 | `study.menu.feedback` opens the "Send Feedback" dialog (`study.feedback.message`, `maxlength` 2000; `study.feedback.send` disabled while blank); Send posts `POST /feedback` `{"message": …}` and shows "Feedback sent"; a failed post shows "Couldn't send the feedback" and keeps the text | vitest + Playwright |

## Screens & states
No new screen. The sheet's height still follows its rows (`presentationDetents([.height(reportMenuHeight)])`).

### Design note (design-lead, 2026-12-05): five rows, reasons in a native menu
*Supersedes decision 1's "five report reasons, unchanged" and the old design check.* QA found that the 9-row sheet
starts at y 411 of 874 pt and hides the whole revealed card (question and answer, `study.back` maxY 481), which
breaks 015 #1. Fix: the five reasons move behind one row, **"Report a problem…"**, a SwiftUI `Menu` whose
items are the five reasons. Measured on a prototype (mock deck, iPhone 17 Pro): the first row starts at **y 591**,
about 110 pt below the answer. That is more room than 015 had alone.

Layout, top to bottom, when `canReport` holds:
1. **Section "this card"**: `Ask about this card` (`study.report.ask`), then `Report a problem…`
   (`study.report.reasons`, new id). The latter is a `Menu { ForEach(reportReasons) { Button(title) … } }` whose
   label is the same row (body font, `Theme.ink`, leading, full-width `contentShape`, same insets and
   `Theme.surface` background as `menuItem`). Its five buttons keep the existing titles, order and ids
   `study.report.<reason>`, and send `reportReasonTapped` as before. "Other…" still opens the "What's wrong?" alert.
2. **Section "the app"**: `Settings`, `Connect an AI App`, `Send Feedback` (`study.menu.*`), unchanged.

Without `canReport` (hidden card, caught up, empty, offline), only section 2 shows, as today. There are no
headers and no icons. Rows stay 44 pt (`defaultMinListRowHeight`) with `.listSectionSpacing(.compact)`.
`Report a problem…` uses sentence case to match its section ("Ask about this card"). The app rows keep their
title-case screen names.

Why: the card stays visible, which is 015's reason for using a sheet. A native `Menu` is Apple's "Report a
Concern" pattern. Settings stays one tap away (046's goal), and reporting costs one extra tap. Reporting is rare and
deliberate, so that trade is fair. The reasons menu pops up over the card while you pick a reason; that is
transient and native.
Rejected:
- a "More" row for the app actions: Settings would take three taps, worse than the deck sheet;
- a compact three-button row: the sheet would start at y ~473, still on the answer;
- `.contextMenu`: a double-tap can't open it, and it clashes with the rating drag and the 044 text gestures;
- a sheet detent: it scrolls the rows out of sight.

Blind A/B (design-critic): this layout scored 8/10 and the 9-row sheet 3/10 ("covers the card completely").

Acceptance changes (iOS):
- **#6 and #13**: the menu shows `study.report.ask`, `study.report.reasons`, `study.menu.settings`,
  `study.menu.connect` and `study.menu.feedback` in that order. Tapping `study.report.reasons` shows the five
  `study.report.<reason>` buttons in the 015 order. The first row's minY is greater than `study.back`'s maxY.
- **#11**: same rows on the person card.

QA: reporting in `ReportUITests` / `StudyMenuUITests` now taps `study.report.reasons` first.
`testReport_menuOpensAndCancels`' "menu below the answer" assertion stays as it is. Screenshots: also
`study-menu-reasons` (light, dark), which shows the reasons menu open.

Web (046c) matches the structure: "Ask about this card" and "Report a problem…" in the first group, then the app
group. "Report a problem…" swaps the action sheet's content for the five reasons plus a Back button (the web has no
native menu), with the same ids.

Screenshots (iOS light + dark; web 390 + 1280 light):
- `study-menu-revealed` (#6, full menu), `study-menu-hidden` (#7), `study-menu-caughtup` (#8, light only)
- `study-feedback-alert` (#17, text typed), `study-feedback-sent` (#18, notice)
- `settings-from-menu-connect` (#16, light only)
- `web-study-menu-contextmenu` (#22), `web-study-feedback-dialog` (#27)

## TCA shape (iOS)
No new module. `StudyFeature` + `StudyView` + `StudyCardView`, `AppFeature`, `SettingsFeature.State` init.
- **StudyFeature.State**: `isFeedbackShown = false`, `feedbackMessage = ""`. Notice gains `.feedbackSent`,
  `.feedbackFailed` ("Feedback sent", "Couldn't send the feedback"; `.feedbackSent` joins `.reported` in the success
  haptic). `isReportMenuShown` keeps its name (it now names "the Study menu"; a rename would churn 044's tests).
- **Actions**: `longPressed` (guard `editing == nil`, `swipeEase == nil`, `!isReportMenuShown`,
  phase is not `.notSetUp` / `.unauthorized` → `isReportMenuShown = true`); `settingsTapped`, `connectTapped`
  (close the menu, send the delegate); `feedbackTapped` (`isFeedbackShown = true`); `feedbackSubmitted` (trim;
  blank → no-op; close alert and menu; call `apiClient.sendFeedback`); `feedbackResponse(Result<Void, any Error>)`.
  `binding(\.isFeedbackShown)` → false closes the menu, as `isReportCommentShown` does. `cardDoubleTapped`
  unchanged (still needs `canReport`); *renamed `reportActionTapped` 2026-12-06, sent only by VoiceOver "Report"*.
- **Delegate**: `.settingsRequested`, `.connectRequested`.
- **Dependencies**: `apiClient.sendFeedback: @Sendable (_ message: String) async throws -> Void` (new; live:
  `POST feedback` body `{"message"}`, 204; mock: records the message, succeeds; `LA_CARTE_LATENCY_MS` not needed).
  No new model, so no `DecodingTests` change.
- **AppFeature**: `.study(.delegate(.settingsRequested))` → `destination = .settings(SettingsFeature.State())`;
  `.connectRequested` → `destination = .settings(SettingsFeature.State(connectingTo: baseURL))` when
  `apiClient.baseURL()` is non-nil, else plain Settings. The existing `.settings(.delegate(.signedOut))` handling
  stays.
- **SettingsFeature.State**: new `public init(connectingTo baseURL: URL)` setting `showsConnect = true` and
  `connect = ConnectAIFeature.State(baseURL:)`, so the stack opens with Connect pushed.
- **View**: the long press is attached to the card's scroll content (`StudyCardView`, `MenuLongPress`, the card's
  only menu gesture since 2026-12-06, `isEnabled` per decision 2) and to the centred-message container (`centeredMessage` in `StudyView`),
  never to the top bar. The menu (`reportMenu`) wraps the two card sections in `if store.canReport` and appends the
  app section with `menuItem(_, id:)` using ids `study.menu.*` (pass the full id, the report rows keep
  `study.report.*`). The feedback alert hangs on the menu sheet like "What's wrong?"; title "Send Feedback",
  message "What's wrong or missing? It goes to the developer.", buttons Send / Cancel; text field id set with
  `identifyAlertTextField("study.feedback.message")`.
- **Tests**: `StudyFeatureTests` for #7, #8, #14, #18, #19 and the two delegates; `AppFeatureTests` for #15, #16.

## Web shape (046c)
- `lib/api.ts`: `sendFeedback: (message: string) => empty("POST", "/feedback", { message })` (the `empty` helper
  may need a body parameter). No `types.ts` / `decoding.test.ts` change (no response body).
- `state/study.svelte.ts`: `openMenu()` (no `canReport` guard; the double-click keeps `openReportMenu()`),
  `isFeedbackShown`, `feedbackMessage`, `submitFeedback()`; notice kinds `feedbackSent`, `feedbackFailed`.
- `components/Study.svelte`: `oncontextmenu` on the study area: return (browser default) when
  `window.getSelection()?.toString()` is non-empty, the target is inside `a, button, input, textarea`, or an edit is
  open; else `preventDefault()` and `store.openMenu()`. New prop `onSettings` (App.svelte passes
  `navigate("/app/settings")`).
- `components/ReportMenu.svelte`: card rows inside `{#if store.canReport}`; then the three `study.menu.*` buttons
  (Settings → `onSettings`, Connect an AI App → `location.assign("/connect")`, Send Feedback → dialog). The
  "Send Feedback" dialog copies the "What's wrong?" one (`maxlength="2000"`).
- `components/CardFace.svelte`: untouched beyond what 044 changes (the `contextmenu` listener is on Study's area).

## API / MCP changes (046a)
- **REST** `POST /feedback`, body `{"message": str, "kind"?: "bug" | "confusing" | "missing" | "friction" | "other"}`
  → **204 No Content**. Calls `deck.send_feedback(session, user_id, message, kind)`; `InvalidFeedback` → 422
  `{"detail": <its message>}`; bad `kind` → FastAPI's 422. Deck scope required (like `/cards`). No `GET`.
- **MCP**: no new tool. `list_feedback` docstring: "Feedback agents sent to the developer" → "Feedback agents or
  the user (from the app) sent to the developer". `INSTRUCTIONS` unchanged.
- `api/tests/test_feedback.py`: the assertion that `POST /feedback` is 404 becomes #1–#5.
- Docs updated in this change: `docs/architecture.md` (REST table row; "Feedback (spec 025, MCP only)" paragraph).

## Accessibility identifiers
- `study.menu.settings`, `study.menu.connect`, `study.menu.feedback`: the app rows (web: same `data-testid`s)
- `study.feedback.message`: the alert / dialog text field; `study.feedback.send`: its Send button
- Unchanged and reused: `study.card`, `study.message`, `study.report.*`, `study.reportNotice` (all counter-slot
  notices), `settings.close`, `settings.connect`, `settings.connect.url`

## Notes for QA
- iOS long press: `element.press(forDuration: 1.0)` on a coordinate inside `study.card` below the text, or on
  `study.message`'s container away from the logo.
- #12 needs a drag that moves within the first 0.1 s (`press(forDuration: 0.05, thenDragTo:)`).
- Run only the affected classes locally (ReportUITests, the new class, StudyEditUITests for #10).

## Out of scope
- A long press on the deck list, editor or Settings (they have their own menus).
- Feedback `kind` picker, attachments, screenshots, or a link to the current card.
- A `GET /feedback` REST route or an in-app feedback history.
- A touch long-press timer on web (iOS Safari), a keyboard shortcut for the app section.
- Renaming `isReportMenuShown` / the `study.report.*` ids.
