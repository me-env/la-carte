# 044 — Tap to edit the revealed card

Status: ready
Owners: 044a ios-engineer ∥ 044b web-engineer → code-reviewer → qa-validator
Amends: 010 (inline edit: the double-tap becomes a single tap), 015 #2 (regression wording), 014d #9 / 039 #23
(unchanged: still basic cards only). Depends on: 010, 015, 019 (rating drag), 038 (edge swipes), 034 (web app).
Design reference: docs/design/reference/02-editor-light.jpg (Vyst edits its text in place on a plain tap).

> **Amended by [050](050-study-gestures.md) (owner, 2026-12-07).** A single tap on the text no longer edits: on the revealed
> card's editable text a **double tap or a long press** edits (action `textTapped` → `editRequested`); a single tap does
> nothing. A double tap outside the text on the revealed card opens the quick report (Ask + the five reasons). Web: a
> double-click or right-click on the text edits, a click does nothing. Superseded here: the Goal, decisions 2, 3, 5
> (kept as the 0.5 s guard), 6, #1, #2, #9, #15, #18, #20. The gesture table in 050 is the contract.

> **Amended 2026-12-06 (owner, iOS).** The Study menu opens **only** on a long press held still for 0.5 s that isn't a drag (046 decision 4). It opens on the question side and on the answer side, while the finger is still down. A double tap on the card never opens it. The VoiceOver "Report" action on the revealed card still opens it (action `reportActionTapped`, was `cardDoubleTapped`).
> Web is pending: the owner hasn't ruled yet, so the web double-click menu (044 #18, 046 #25) stays as written.
> In this spec that changes decision 2's last sentence, decision 3 (no card double-tap left to wait for), #9 and #10;
> the text's own double-tap gesture is gone too (two taps on text = the edit, then a tap in the field).

## Goal
On the revealed card, a plain tap (no movement) on the question or the answer makes it editable in place, as in
Vyst and Notes. The double-tap was hard to discover and felt slow; the single tap after reveal did nothing, so it is
free. Drags keep rating, the edge swipe keeps going back, and the tap that reveals is never delayed.

## User stories
- As the user, I reveal a card, see a typo in the answer, tap the answer, fix it, tap Done, and rate.
- As the user, I drag the card to rate it even when my finger lands on the text, and nothing turns into a field.
- On the web, I click the revealed answer to edit it; with the keyboard I keep pressing E.

## Decisions
1. **Which texts.** Exactly the texts 010 edits today: `study.front` and `study.back` of a card where
   `canEditInline` holds (basic card, one prompt field, one answer field). Person cards (014d #9: name and
   description are not editable) and station cards (039 #23) stay as they are: a tap on their text does nothing.
   Making person fields editable is backlog, not this spec.
2. **The double-tap is dropped, not kept as an alias.** The text gets a single-tap gesture instead of
   `TapGesture(count: 2)`. A double-tap on revealed text still ends in the edit with no extra code: the first tap
   starts it, the second lands in the field (caret placement). So a double-tap on editable text still never opens
   the report menu (015 #2 holds). The card-level double-tap (report menu, 015/016) is unchanged on everything
   that isn't editable text: empty card area, photo, person and station text. *Superseded 2026-12-06: there is
   no card-level double-tap; the menu opens on a long press only (046).*
3. **No delay.** The text's tap must not wait for a double-tap recognizer (child gesture beats the card's
   `TapGesture(count: 2)`; don't add `count: 2` anywhere on the text). Before reveal the text has no gesture at all,
   so the card's single tap reveals at once, as today.
4. **The tap needs no movement.** A touch that moves beyond the system tap slop is not a tap: it is the rating
   drag (019), a scroll, or the 038 edge swipe, and none of them starts an edit, before or after the finger lifts.
   Implementation hint: SwiftUI `TapGesture` on the text, with the existing `RatingPan` / `EdgePan` on the card;
   if a UI test shows the tap still firing after a drag, replace it with a `UITapGestureRecognizer` through
   `UIGestureRecognizerRepresentable` (default `allowableMovement`) that requires `RatingPan` and the edge pans
   to fail. Don't invent a custom slop.
5. **Revealing twice-tapped is not an edit.** A quick double-tap on a hidden card (habit, impatience) would reveal
   on the first tap and edit on the second. Rule: a text tap within **0.5 s of the reveal** does nothing.
   iOS: the reducer compares `date.now` to the reveal time. Web: the second click of a sequence (`event.detail >= 2`)
   never starts an edit when the sequence began on the hidden card (the existing `revealedBefore` flag).
6. **Web = click.** On `/app` a click on revealed editable text edits it (replacing `ondblclick` on the two `<p>`s
   with `onclick`). A click whose pointer moved more than **6 CSS px** since `pointerdown` (a text selection drag,
   a touch drift) does nothing, so selecting text to copy still works. Editable revealed text shows
   `cursor: text`. A double-click on the card outside editable text still opens the report menu; a double-click on
   editable text edits and opens no menu. Pointer edits only on the revealed card; the keyboard `E` route is
   unchanged (it may still edit the front before reveal, as today).
7. **VoiceOver / accessibility.** The "Edit" accessibility action stays on `study.front` / `study.back` exactly as
   in 010 #13; it sends the renamed action.
8. Everything else in 010 (commit on Done / focus loss, trim, optimistic save, error line, haptics, no cancel on
   iOS, Escape cancels on web) is unchanged.

## Acceptance criteria
Mock deck = `LA_CARTE_API=mock` (first card `serendipity`), `mock-notes` for person cards. Web = `scripts/web-e2e.sh`
against the fresh API. "Tap" = `element.tap()`; "drag" = `press(forDuration: 0.05, thenDragTo:)` or a coordinate drag.

| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | On the revealed card, one tap on `study.back` replaces it with `study.backField`, focused, containing the back; the rating buttons `study.rate.*` do not exist (010 #3, now with one tap) | unit + UI (light, dark) |
| 2 | On the revealed card, one tap on `study.front` shows `study.frontField` containing "serendipity", focused; `study.back` stays visible (010 #2) | unit + UI |
| 3 | On an unrevealed card, one tap on `study.front` reveals the card (`study.back` appears) and `study.frontField` does not exist; the reveal is not slower than a tap on empty card area (no double-tap wait on the text before reveal) | UI + review |
| 4 | A quick double-tap on an unrevealed card's `study.front` reveals it and opens no field and no report menu. Unit: `textTapped` 0.4 s after the reveal changes no state; 0.6 s after, it starts the edit | unit + UI |
| 5 | On the revealed card, a drag that starts on `study.back` and is released in the Got it zone rates the card (next card shows; the request is sent) and `study.backField` never appears | UI |
| 6 | On the revealed card, a short drag starting on `study.back` and released in the dead zone (019) leaves the card in place, unrated, with no field | UI |
| 7 | On the revealed card (after one rating, so there is a past card), a left-edge swipe from x = 0 to 70 % of the width across the text shows the past card (038 #13) and no field exists on either card | UI |
| 8 | On the revealed card, a tap on empty card area (below the answer, away from text and buttons) does nothing: no field, no reveal change, no menu | UI |
| 9 | *Amended 2026-12-06.* On the revealed card, a double-tap on empty card area opens no menu and changes nothing (no field, no reveal change); a double-tap on `study.back` ends with `study.backField` shown and no menu (015 #2) | UI (regression) |
| 10 | *Amended 2026-12-06.* Person card (`mock-notes`), revealed: a tap or a double-tap on `study.photo` does nothing (no menu); a long press on it opens the menu (046 #11); a tap on the name or description opens no field | UI |
| 11 | Station card (039), revealed: a tap on its text opens no field | unit (`canEditInline` false → `textTapped` no-op) |
| 12 | A past card (038): a tap on its `study.front` / `study.back` opens no field | UI |
| 13 | While a save is in flight or an edit is open, `textTapped` changes nothing (010 #11) | unit |
| 14 | VoiceOver: revealed `study.front` and `study.back` each expose the "Edit" action, which starts the edit; before reveal there is none (010 #13) | UI |
| 15 | Web: a click on the revealed `study.back` shows `study.backField`, focused, caret at the end; Enter saves (`PATCH` sent), Escape cancels (as today) | vitest + Playwright |
| 16 | Web: a click on `study.front` before reveal only reveals (no `study.frontField`); a double-click on the hidden card reveals and opens neither field nor menu | Playwright |
| 17 | Web: a mouse drag over the revealed `study.back` that selects text (> 6 px) opens no field and leaves the selection | Playwright |
| 18 | *Web pending (2026-12-06): iOS dropped the double-tap menu; the owner hasn't ruled on web, so this stands.* Web: a double-click on the revealed card outside the text opens the report menu; on `study.back` it shows `study.backField` and no menu | Playwright (regression) |
| 19 | Web: pressing `E` still starts an edit exactly as before (back when revealed, front when hidden); revealed editable text has `cursor: text`, a person or station card's text does not | vitest + Playwright |
| 20 | Live API (`scripts/e2e.sh`, 010 #16 updated): reveal `bonjour`, **tap** the back, append "!", Done → `GET /cards` shows the new back; the test restores it | UI (`_liveAPI`) |

## Screens & states
No new state or look: the editing state is 010's. Screenshots (iOS light + dark, web 390 + 1280 light):
`study-tap-editing-back` (#1), `study-tap-editing-front` (#2, light only), `study-drag-on-text` (#5, mid-drag, the
dial over the text, no field), `web-study-click-editing-back` (#15).

## TCA shape (iOS)
No new module; `StudyFeature` + `StudyCardView` only.
- Action rename: `textDoubleTapped(Field)` → `textTapped(Field)` (sent by the tap and by the VoiceOver "Edit"
  action). Same guards as today plus decision 5: `guard let revealedAt, date.now ≥ revealedAt + 0.5 s`. One
  action, one guard: a VoiceOver user can't reach the Edit action within 0.5 s of revealing, so it needs no
  separate path.
- State: `revealedAt: Date?`, set by `cardTapped` / `revealTapped` when they reveal, cleared on the next card. Reuse
  `activityTrail.revealedAt` only if it is set on every reveal path; otherwise add the field.
- Dependencies: `@Dependency(\.date)` (already used by `StudyActivity`).
- View: in `side(...)`, `.gesture(TapGesture().onEnded { store.send(.textTapped(field)) }, isEnabled: canEdit)`
  replaces the `count: 2` gesture; the card-level gestures and `RatingPan` are untouched. Update the comment at the
  card's double-tap ("the text's own double tap") to "the text's own tap".
- Tests (`StudyFeatureTests`): rename the 010 tests; add #4 (TestStore with a controlled `date`), #11, #13.

## Web shape
- `CardFace.svelte`: the two `<p>`s use `onclick` → `editText(side, event)`; `editText` returns early (letting the
  card's click run) unless `revealed && !past && store.canEditInline`, the pointer moved ≤ 6 px since the card's
  `pointerdown`, and not (`event.detail >= 2 && !revealedBefore`); when it edits it calls `stopPropagation()`.
  The card's `ondblclick` opens the menu only when no edit started in that sequence (`store.editing` null and the
  target is not editable text). Remove the double-click wording from the component comment.
- `study.svelte.ts`: `startEdit` unchanged (keyboard keeps its route).
- vitest: the click/drift/second-click guards if factored into a pure helper; otherwise Playwright covers them.

## API / MCP changes
None.

## Accessibility identifiers
Unchanged: `study.front`, `study.back`, `study.frontField`, `study.backField`, `study.card`, `study.photo`,
`study.report.*` (web: same `data-testid`s).

## Notes for QA
- Existing tests that `doubleTap()` `study.front`/`study.back` to edit (StudyEditUITests, CardFontUITests,
  StudyAnswerAlignUITests, StudyLengthsUITests, MarketingUITests and others found by grep) switch to `tap()`;
  ReportUITests keeps its card double-taps (*since 2026-12-06: long presses, 046*). Web: `study.spec.ts`, `card-font.spec.ts` `dblclick` → `click` where
  they edit. Run only the affected classes locally.
- #7 needs a past card: rate the first card, then edge-swipe on the next revealed card.

## Out of scope
- Editing person names/descriptions or station cards in Study (backlog row added).
- Tap-to-edit before reveal; editing from the caught-up screen or the deck list (the deck has its own editor).
- Any change to the report menu, the rating drag thresholds or the edge swipe.
