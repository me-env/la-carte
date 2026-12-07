# 015 — Report a card

Status: ready
Owners: **015a** api-engineer, then **015b** ios-engineer (design-lead checks the design notes first).
Depends on: 014a (notes, merged). 015b also needs 010 (inline edit) and 011 (ratings) merged (same view, same
`canRate` rule). Backlog #31, #32.
Design reference: docs/design/reference/02-editor-light.jpg, 01-editor-dark.jpg (nothing new on screen at rest);
the menu is the system `.confirmationDialog` (Apple Mail / Photos action sheets).

> **Amended by [050](050-study-gestures.md) (owner, 2026-12-07).** The double tap is back on the revealed card outside
> editable text (and on non-editable text): it opens the "quick report" sheet (Ask + the five reasons as rows), while the
> long press keeps opening 046's full menu.

## Goal
Agents write most cards. When the user meets a bad one while studying, they long-press the revealed card (046; was a double tap until 2026-12-06), pick
what's wrong, and move on. The card leaves study at once. Later an agent with MCP access works through the
reports: it fixes the note, drops the card, or asks the user first.

## Decisions to confirm with the user
1. *Superseded 2026-12-06 (owner): the menu opens only on a long press (046 decision 4); a double tap opens nothing.*
   **Gesture** (original): double-tapping the revealed card **anywhere except an editable text** opens the menu. Double-tapping
   the front or back text still edits it (010). On a card with no inline edit (person or photo cards, 014d #9),
   double-tapping the text also opens the menu. Before reveal there's no menu: a double tap reveals (010 #1). Why:
   SwiftUI gives the more specific (child) gesture priority, so there's no new gesture to learn and no timing tricks.
2. **"Drop" is reversible.** Reporting holds the card out of study at once. The card is deleted only when an agent
   handles the report (`update_report` `deleted`). Until then, `kept` brings it back.
3. **"Drop" deletes the card, not the note.** Only that direction goes; its siblings stay. If it was the note's last
   card, the note goes too (same as `delete_card`).
4. **Failure is quiet.** If the report can't be sent, the card stays on screen and a line in the counter slot says
   "Couldn't send the report", so the user can retry. The screen doesn't switch to the offline screen, because the
   card is still fine to study.
5. **Confirmation**: "Reported" shows in the counter slot for 2 s, with a `.success` haptic. No toast or banner.
6. **No REST to list or close reports** for now. Only agents need that, through MCP. There's no reports screen in
   the app.
7. A held card **still counts** in `stats.total` and still shows in the Deck. Only study and the due counts skip
   it.

## Model (shared)
- **Report** = `{id, card_id, note_id, reason, comment, status, resolution, created_at, updated_at, resolved_at}`.
  - `reason`: `wrong | drop | doubt | rephrase | other | broken_photo`. *Amended 2026-11-21 (user):* `broken_photo` is
    filed only by the app, automatically, and is never offered in the menu.
  - `comment`: required (trimmed, 1–500 chars) when the reason is `other`, otherwise optional. For `broken_photo`
    the app may send the failing URL as the comment (over 500 chars: truncate on the app side).
  - `status`: `open | waiting_user | resolved | dismissed`.
  - `resolution`: the agent's last note (its question, or what it did).
  - `card_id` and `note_id` have **no foreign keys**, like `ReviewLog`, so a report outlives its card.
- **Held**: a card with any report whose status is `open` or `waiting_user` is out of the servable queue
  (`deck._queue`). That queue backs `/cards/due`, `due_cards`, `stats.due` and `stats.next_due`. A held card
  doesn't bury its siblings. Its FSRS state is never touched.

---

## 015a — API + MCP (api-engineer)

### REST
| Method | Path | Body | Returns |
|---|---|---|---|
| POST | `/cards/{id}/report` | `{"reason": "wrong", "comment": null}` (`comment` may be omitted) | `Report` (201) |

`Report` JSON: `{id, card_id, note_id, reason, comment, status, resolution, created_at, updated_at, resolved_at,
card}`. `card` is the current `Card`, or `null` once the card is deleted. An unknown card returns 404. A bad reason
or comment returns 422 `{"detail": …}`.

### MCP tools
- `list_reports(status: "active" | "all" | <one status> = "active")` returns `[Report]`, oldest first. `active` means
  `open` + `waiting_user`.
- `update_report(report_id, outcome, note)`. `note` is required and non-blank, and is stored as `resolution`.
  | `outcome` | Status | Card |
  |---|---|---|
  | `waiting_user` | `waiting_user` | stays held (the `note` is the question asked) |
  | `fixed` | `resolved` | back in study, schedule unchanged (fix the note first with `update_note`) |
  | `kept` | `dismissed` | back in study, unchanged (the card was right, or the user withdrew the report) |
  | `deleted` | `resolved` | deleted with `delete_card` semantics. If the card is already gone, this just closes the report |

  These calls raise a `ToolError`: an unknown report, or a report that's already `resolved` / `dismissed`.
- *Amended 2026-11-21 (user):* `POST /cards/{id}/report` is **idempotent per card and reason** for `broken_photo`: if
  the card already has an active (`open` / `waiting_user`) `broken_photo` report, return it (200, no new row).
- Add this paragraph to `INSTRUCTIONS`, as written:
  ```
  Reports. While studying, the user flags cards; a reported card is out of study until its report is
  closed. Work through `list_reports`, then close each with `update_report`:
  - wrong: fix the note (`update_note`), then `fixed`.
  - drop: `deleted` (removes that card only).
  - doubt: check it, show the user your evidence and change nothing until they confirm; then `fixed`
    or `kept`.
  - rephrase: ask the user how they want it; change nothing before they answer; then `fixed`.
  - other: read `comment`; ask the user if unclear.
  - broken_photo: the app filed it because a photo failed to load (`comment` may hold the URL). Check the URL.
    Look for a working public URL only if the user gave a source; otherwise ask the user for a new photo URL,
    or remove the photo direction. Then `update_note` and close it with `fixed`.
  When you ask the user, first set `waiting_user` with your question as `note`.
  ```

### Acceptance criteria (015a, all pytest)
| # | Criterion |
|---|---|
| 1 | `POST /cards/{id}/report {"reason": "wrong"}` → 201, `status` `open`, `comment` null, `note_id` = the card's note, `card` = the card |
| 2 | `other` with a missing, empty or whitespace-only comment → 422. A comment over 500 chars → 422. An unknown reason → 422. An unknown card → 404. Comments are saved trimmed |
| 3 | After a report, the card is absent from `GET /cards/due`, MCP `due_cards` and `stats.due`, and `stats.next_due` ignores it. It's still in `GET /cards`, `GET /notes` and `stats.total`. A due sibling is still served |
| 4 | `list_reports()` returns the `open` and `waiting_user` reports, oldest first. `"all"` and a single status filter work. `card` is null when the card was deleted (`delete_note`) |
| 5 | `update_report` `waiting_user`: the status changes and `resolution` = note. The card stays held |
| 6 | `fixed` → `resolved` and `resolved_at` is set. The card is due again with its FSRS state unchanged. `kept` → `dismissed`, same for the card |
| 7 | `deleted` → the card is deleted (the note too if it was the last card). Its `ReviewLog` rows stay. The report is `resolved`. On a card that's already gone, it just closes the report |
| 8 | Unknown report id, a closed report, a blank note or an unknown outcome → `ToolError` |
| 9 | Two active reports on one card: the card stays held until both are closed |
| 10 | `INSTRUCTIONS` contains the reports paragraph. Tool docstrings say what each outcome does to the card |
| 11 | `docs/architecture.md`: the REST table row, the `report` table, the "held" rule and the two MCP tools |
| 12 | *Amended 2026-11-21 (user).* `POST /cards/{id}/report {"reason": "broken_photo"}` (comment optional, may be a URL) → 201, `status` `open`; the card is held like any report |
| 13 | *Amended.* A second `broken_photo` POST on a card with an active `broken_photo` report returns the existing report (200, same `id`), creates no row. After it's closed (`fixed`), a new POST creates a new report |
| 14 | *Amended.* `INSTRUCTIONS` contains the `broken_photo` line. `broken_photo` never needs a comment (no 422). Other reasons are not deduplicated |

---

## 015b — iOS (ios-engineer)

Mock = `LA_CARTE_API=mock`. Stub = `StubAPIServer` (records request bodies). "Open the menu" = a long press
(`press(forDuration: 1.0)`, 046) on `study.card` at normalized (0.08, 0.08), clear of the text (was a double tap
until 2026-12-06).

### Acceptance criteria (015b)
> Amended by [016](016-ask-ai.md) (built together): the dialog has no title and starts with "Ask about this card";
> `ReportNotice` / `reportNotice` become `Notice` / `notice`.
> Amended by [046](046-long-press-menu.md) (design note, 2026-12-05): the five reasons are no longer top-level rows.
> They sit in a native menu behind "Report a problem…" (`study.report.reasons`), keeping the same titles, order and
> ids, so the sheet stays below the answer. #1 means: the reasons show after that row is tapped.
> **Amended 2026-12-06 (owner, iOS).** The Study menu opens **only** on a long press held still for 0.5 s that isn't a drag (046 decision 4). It opens on the question side and on the answer side, while the finger is still down. A double tap on the card never opens it. The VoiceOver "Report" action on the revealed card still opens it (action `reportActionTapped`, was `cardDoubleTapped`).
> Web is pending: the owner hasn't ruled yet, so the web double-click menu (044 #18, 046 #25) stays as written.

| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | *Amended 2026-12-06.* On a revealed card, a long press on the card (046 #6; question or answer side, opens while the finger is down) opens a dialog; a double tap opens nothing (046 #13). The dialog was titled "Report this card" with, in this order: "This is wrong", "I don't want this card", "I doubt this is correct", "I want it phrased differently", "Other…", and Cancel | unit + UI (light, dark) |
| 2 | Double-tapping `study.back` on a revealed basic card still opens `study.backField` (010 #3) and no dialog. Double-tapping an unrevealed card reveals it and opens no dialog (010 #1) | UI (regression) |
| 3 | *Amended 2026-12-06 (renamed).* `reportActionTapped` (VoiceOver "Report") changes nothing while editing, while a review or report is in flight, or before reveal | unit |
| 4 | Cancel closes the dialog. The card stays revealed and nothing is sent | unit + UI |
| 5 | The first four choices send `POST /cards/{id}/report` with `wrong` / `drop` / `doubt` / `rephrase` and no `comment` key. The rating buttons are disabled while it's in flight | unit (all four) + UI (stub body, "This is wrong") |
| 6 | On success: the next card shows unrevealed and `study.remaining` decrements. `study.reportNotice` "Reported" takes the counter slot for 2 s, then `study.remaining` comes back | unit (`TestClock`) + UI |
| 7 | "Other…" opens an alert "What's wrong?" with the text field `study.report.comment`. `study.report.send` "Report" is disabled while the text is empty or whitespace. Typing " typo in the answer " and tapping Report sends `{"reason": "other", "comment": "typo in the answer"}`. Cancel sends nothing and leaves the card revealed | unit + UI |
| 8 | Reporting the last due card shows "All caught up", the same as rating it | unit + UI |
| 9 | When the report fails (stub 500, or offline): the card stays revealed, the buttons are enabled, `study.reportNotice` reads "Couldn't send the report", and the phase stays `.studying`. The next rating, edit or report clears it | unit + UI (stub) |
| 10 | A reported card doesn't come back on a reload (foreground; pull-to-refresh removed in 018) (`InMemoryAPIClient` holds it like the API). Refresh and foreground reloads are skipped while a report is in flight | unit + UI (mock) |
| 11 | `APIClient.reportCard` encodes the body as in #5 / #7 and accepts a 201 with the `Report` JSON (the body is ignored) | unit (`APIClientTests`) |
| 13 | *Amended 2026-11-21 (user).* Prompt-side photo fails (image error, or no load within 10 s): the app sends `POST /cards/{id}/report` with `broken_photo` (comment = the URL or omitted) silently, removes the card from the session and shows the next card. No dialog, notice or broken card is ever shown. If it was the last card: "All caught up" | unit (`TestClock`) + UI (stub, bad URL) |
| 14 | *Amended.* Answer-side only photo fails: the card shows normally with the failure placeholder and text fields, and the app sends the same `broken_photo` report once. The report holds the card (API rule), so after the user rates it the card is not served again until restored; the session is not interrupted | unit + UI (stub) |
| 15 | *Amended.* At most one `broken_photo` report per card per session is sent (a re-render or retry doesn't resend). A failed send is silent and not retried until the card shows again. The menu never lists `broken_photo` (#1 unchanged) | unit |
| 12 | Live (`scripts/e2e.sh`, runs last): the runner adds a card with `POST /cards`, the app refreshes, reveals it and reports "I don't want this card", then `GET /cards/due` from the runner doesn't include it | UI (`_liveAPI`) |

### Screens & states
Nothing new at rest. The new states:
- **Menu open**: the system confirmation dialog over the revealed card.
- **Comment alert**: an alert with one text field.
- **Notice**: `study.reportNotice` in the counter slot, styled like 010's `study.editError` (`.meta`, `secondaryInk`,
  no pink).

Screenshots: `study-report-menu` (light + dark), `study-report-other` (light), `study-reported` (light, notice
visible), `study-report-failed` (light), `study-report-live` (light, e2e).

### TCA shape
No new module. `StudyFeature` + `StudyView`, `APIClient`.
- `APIClient`: `reportCard: @Sendable (_ id: Card.ID, _ reason: ReportReason, _ comment: String?) async throws -> Void`.
  `ReportReason: String, Codable, CaseIterable` (`wrong, drop, doubt, rephrase, other, broken_photo`; the menu iterates
  the first five only) goes in `Models.swift`. The
  in-memory client keeps a set of reported ids and leaves them out of `dueCards` and `stats.due`.
- State (new):
  ```swift
  var isReportMenuShown = false       // bound to .confirmationDialog
  var isReportCommentShown = false    // bound to the "Other…" alert
  var reportComment = ""
  var reportNotice: ReportNotice?     // .reported (2 s) / .failed; shown in the counter slot
  var canReport: Bool { canRate }     // 011: studying, revealed, not editing, nothing in flight
  enum ReportNotice: Equatable { case reported, failed }
  ```
  A report in flight sets **`isReviewing`**, the same flag a rating uses. One request about the current card runs
  at a time, so the buttons, the drag and refresh are all blocked with no new guard.
- Actions (new): `cardDoubleTapped` (renamed `reportActionTapped` 2026-12-06: VoiceOver only), `reportReasonTapped(ReportReason)`, `reportCommentSubmitted`,
  `reportResponse(Result<Void, any Error>, cardID: Card.ID)`, `reportNoticeExpired`. Bindings come through 010's
  `BindableAction`.
- Logic:
  - `cardDoubleTapped` (now `reportActionTapped`): `guard canReport`, then `isReportMenuShown = true`.
  - `reportReasonTapped(.other)`: `reportComment = ""` and `isReportCommentShown = true`. Any other reason goes
    straight to the private helper `report(reason, comment: nil)`.
  - `reportCommentSubmitted`: trim. If the result is empty, do nothing. Otherwise hide the alert and call
    `report(.other, trimmed)`.
  - The `report` helper: `guard canReport` and `let card = cards.first`. Set `isReviewing = true`, clear
    `reportNotice` and `editFailed`, cancel the load (as `ratingTapped` does), then call `reportCard`.
  - `reportResponse` success: `isReviewing = false`, remove the card, `isRevealed = false`,
    `reportNotice = .reported`, and run a 2 s `continuousClock` sleep that sends `reportNoticeExpired`
    (`CancelID.notice`). If `cards` is now empty, fetch the due cards. Failure: `isReviewing = false` and
    `reportNotice = .failed`.
  - `reportNoticeExpired`: if the notice is `.reported`, set it to nil. A rating or an edit start sets
    `reportNotice = nil`.
- View (*superseded 2026-12-06*: no double-tap gesture; the menu's only gesture is 046's long press): on `study.card`, `.gesture(TapGesture(count: 2).onEnded { store.send(.cardDoubleTapped) }, isEnabled:
  store.canReport)`. The text's own 010 double-tap stays on the child, so it wins there. This gesture is only on
  when revealed (where a single tap does nothing), so the single tap that reveals isn't delayed.
  - The menu: `.confirmationDialog("Report this card", isPresented: $store.isReportMenuShown, titleVisibility:
    .visible)` with five `Button`s that send `reportReasonTapped`.
  - The comment: `.alert("What's wrong?", isPresented: $store.isReportCommentShown)` with a `TextField` bound to
    `$store.reportComment`, Report (disabled when the text is blank) and Cancel.
  - Haptic: `.sensoryFeedback(.success, trigger: store.reportNotice) { _, new in new == .reported }`.
  - Add `.accessibilityAction(named: "Report")` on `study.card` when `canReport`. It's checked in review only (VoiceOver
    tests are deferred).
  - Vanilla SwiftUI presentation, not `ConfirmationDialogState`, so the buttons can carry ids and the alert can hold
    a text field.

*Amended 2026-11-21 (user), broken photo.* Decision: answer-side reports **hold the card too**, since siblings share
the note's photo field and one rule is simpler. Siblings are each reported only when reached (no fan-out). The photo
view reports a load failure (error or 10 s timeout) to `StudyFeature` as `photoLoadFailed(cardID:, url:, side:)`.
- Prompt side: if `canReport`-style guards allow (card still current), send `report(.broken_photo, url)` without
  setting `isReportMenuShown` or `reportNotice`, then remove the card as in `reportResponse` success, with no notice.
  The report runs outside `isReviewing` guards for the prompt case since the card isn't revealed.
- Answer side: send the report in the background, keep the card, no notice, no state change.
- Dedup: `reportedBrokenPhotos: Set<Card.ID>` in state; skip if present. The API is idempotent too.

### Accessibility identifiers
New: `study.report.wrong`, `study.report.drop`, `study.report.doubt`, `study.report.rephrase`, `study.report.other`
(the dialog buttons; if the system drops ids inside a dialog, QA queries by label), `study.report.comment`,
`study.report.send`, `study.reportNotice`. Kept: `study.card`, `study.front`, `study.back`, `study.remaining`.

### Design notes (design-lead to confirm)
The system dialog and alert as they are: no custom sheet, no icons, no pink. None of the reasons uses
`role: .destructive`, because all are reversible. The notice is the counter-slot text from 010 and fades with
`Theme.Motion.standard`.

---

## Out of scope
- A reports screen in the app, and REST endpoints to list or close reports (backlog #33).
- An MCP prompt `review_reports` (backlog #34).
- Reporting an unrevealed card, or from the Deck.
- Undoing a report from the app.
- Accessibility (VoiceOver) tests: deferred. Logo work.
