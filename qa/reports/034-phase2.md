# QA: 034 Web app, phase 2 (Cards, search, note editor)

Verdict: **PASS** (re-check after the fixes; the first pass FAILed on 2 bugs, both fixed, see "Re-check")
Date: 2026-11-30 · Branch `web-app-2` at fabafd6 (81a129f: malformed id → not found, own search clear button;
fabafd6: design §12 items 7–10) · Playwright 1.65.1, Chromium (new headless) and WebKit, macOS
Final runs: `qa/screenshots/034-phase2-final/` and `qa/screenshots/034-phase2-final-2/` (`web/{chromium,webkit}/`, 2×
device scale; logs in `logs/`). First pass (FAIL, at 4d450f9): `qa/screenshots/034-phase2/`.
Commands: `scripts/web-e2e.sh 034-phase2-final` ✅ 132 passed, 12 skipped by design (WebKit screenshot combos the spec
doesn't ask for, phase 1's Chromium-only clipboard test); run again as `034-phase2-final-2` ✅ 132 passed, 0 flaky;
`scripts/web-test.sh` ✅ (format, eslint, svelte-check, 212 vitest, build, lint:design).
Tests: `web/e2e/cards.spec.ts` (functional, ACs 25–35, plus `deck_searchClear` and `sheets_focusOnOpen` for the
fixes), `web/e2e/cards-screens.spec.ts` (screenshots). Phase 1's `study_phase1Keys` became `study_keys`. iOS suites not
run (no iOS code touched).

## Re-check (fixes 81a129f, fabafd6)
- Bug 1 fixed: `deepLinks_malformedId` passes in both engines: `/app/cards/not-a-note` shows "Couldn't load this card",
  no Retry.
- Bug 2 fixed: `deck_searchClear` (both engines): no clear control while the query is empty; with a query exactly one
  `deck.search.clear`, coloured `text-ink-secondary`; the field's own right side is one flat colour (no engine cancel
  button), with a positive control in the same test (re-enabling the native button makes the check fail, so it can
  see one). Click empties the query, keeps focus in `deck.search` and brings every row back; Esc with a query empties
  it and stays in Cards (focus kept), a second Esc closes Cards to `/app/`. Screens: `chromium/web-deck-search-768-dark.png`
  and `webkit/web-deck-search-390-light.png`: one grey ⊗ at the field's right, no blue.
- §12 item 9: `sheets_focusOnOpen` (both engines): `document.activeElement` is `#deck-title` ("Cards") on opening Cards,
  `#editor-title` ("Edit card") on opening a note, and on not-found for both an unknown UUID and a malformed id (never
  `editor.close`); a new card (`deck.add` and N from Study) focuses `editor.front`. `web-editor-notfound-1440-dark.png`:
  no focus ring on Close.
- §12 items 7–8 (dark, 390/768/1440, all opened): segment thumb `#535352` on track `#272726` (1.9:1, measured on
  `web-editor-new-person-390-dark.png`; was barely distinct) and the selected segment reads at a glance
  (`web-editor-discard-768-dark.png`, `web-editor-new-person-*-dark.png`). Action sheet groups `#303030` over dimmed
  rows `#1C1C1C` and a shadow under the Cancel group (`#191919` below it vs `#1C1C1C` rows, `web-deck-menu-1440-dark.png`;
  unclipped); the alert in `web-editor-discard-768-dark.png` lifts the same way; at 390 the action sheet sits at the
  bottom, clearly lighter than the rows (`web-deck-menu-390-dark.png`).
- Flaky test fixed: `study_inlineEdit` (WebKit) read `GET /cards/due` before the PATCH had landed; it now waits for the
  PATCH response (and checks it is OK). Green in both full runs.

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 25 | PASS | `deck_list`: `study.deck` and D open `/app/cards`; "Cards" h1, `deck.search` visible; rows match `GET /notes` newest first; `.due` "New" / "Reported" (a dropped card) / "Tomorrow"–"In N days/weeks" (an Easy-rated card); `.state` "2 directions" only on 2-card notes; front in ink (= title colour), back in secondary, each `nowrap` + `ellipsis` and one line high; person photo 44×44, radius ≥ 22; `deck.count` "6 notes · 8 cards"; Back, `deck.close` and Esc close to `/app/` with Study showing. `web-deck-list-*` |
| 26 | PASS | `deck_search`: 3 keys 100 ms apart → exactly one `GET /notes?query=gra`, sent ≥ 250 ms after the last key, none in the next 600 ms; "g" held 1.5 s by the test while "gi" answers at once: the list stays on "gi"'s 1 row after "g"'s late answer; `/` focuses the field (types nothing), its cap shows; "zzz" → "No matches" without retry; clearing brings all rows back. `deck_empty` (empty API) "No cards yet"; `deck_offline` "Can't reach your deck" + `deck.retry` recovers. `web-deck-search-*`, `web-deck-nomatch-*` |
| 27 | PASS | `deck_rowMenuAndDelete`: click → `/app/cards/<id>`; right-click → `deck.row.<id>.edit`/`.delete`; Edit opens the note; Delete, the Delete key and Backspace each send one `DELETE /notes/{id}`, the row leaves, the API answers 404 after; `deck_deleteFailure`: the row leaves before the server answers, a 500 brings it back with `deck.error` "Couldn't delete the card. Try again." (note still on the server); `deck_longPress` (390, touch): a 700 ms press opens the menu and the release doesn't open the note, a tap does. `web-deck-menu-*` |
| 28 | PASS | `editor_newBasic` (N from an empty Study), `editor_newFromCards` (`deck.add`, N in Cards): "New card", Basic `aria-pressed`, front/back, both directions checked; `editor_newPerson`: photo/name/description, "Role, or how you know them", no direction checked (the title becomes "New person"). `web-editor-new-basic-*`, `web-editor-new-person-*` |
| 29 | PASS | Save disabled with front only and with no direction (`editor.directionsHint` "Choose at least one direction"), Ctrl/⌘+Enter does nothing while invalid; Ctrl/⌘+Enter from a field posts `{type:"basic", fields:{front,back}, directions:[2]}`, closes to Study, which then shows the new card (deckChanged); from Cards the row lands on top and the count updates. Person: `POST {type:"person", fields:{photo,name,description}, directions:[name, photo]}`. 422: the API's own 422s (bad photo URL, missing field) are all held back by the client's validation, so the test answers the POST with a 422 itself: its `detail` shows in `editor.error`, the editor stays. `web-editor-invalid-*` |
| 30 | PASS | `editor_editBasic`: "Edit card", fields and both directions filled; changing the back sends `PATCH /notes/{id}` with `fields: {back:"hi"}` only; unchecking a direction sends the remaining one and the note keeps 1 card; `editor.delete` "Delete card" deletes and closes (deck then "No cards yet"). `editor_editPerson`: "Edit person", clearing the description sends `{description:""}` and the API clears it. `web-editor-edit-person-*` |
| 31 | PASS | `editor_newPerson`: no preview while the URL is empty (or ftp://); a URL shows `editor.photoPreview` 88×88, radius ≥ 44, above the photo field; emptying removes it. `editor_editPerson` shows it on open |
| 32 | PASS | `editor_discard`: a clean editor closes at once by the button, Esc and Back; dirty + `editor.close` → "Discard changes?" with focus on `editor.keepEditing`; Keep editing keeps the text; dirty + Esc asks; dirty edit + Back keeps the address and the text and asks; Discard leaves without POST/PATCH. `editor_beforeunload`: a dirty editor raises `beforeunload` on tab close, a clean one doesn't. `web-editor-discard-*` |
| 33 | PASS (bug 1 fixed) | `deepLinks_cold`: cold `/app/cards` and `/app/cards/<id>` open over Study (Study is mounted below); closing goes to the parent (`/app/cards` → `/app/`), never out of the app; cold `/app/cards/new` works; a random UUID shows "Couldn't load this card" with only a close button. `deepLinks_signedOut`: a signed-out deep link opens the note after sign-in. `deepLinks_malformedId`: `/app/cards/not-a-note` is not found too (fixed in 81a129f). `web-editor-notfound-*` |
| 34 | PASS | `sheets_geometry_*` (Cards and the editor): at 720×900, 720×700 and 1440×900 the dialog is 640 wide, min(760, height − 80) tall, centred, ≥ 40 px from every edge, radius 20 px, over a non-transparent backdrop; at 719×900 it is exactly the window, radius 0 |
| 35 | PASS | Every test runs under the automatic guard (CSP violations + console errors + page errors): zero in both browsers. Allowed per test, only the browser's own "Failed to load resource" line for a request the test makes fail (the aborted `/notes`, the 500 DELETE, the 422s, the 404 note) and phase 1's signed-out 401; screenshot tests also allow WebKit's screenshot `<style>` (phase 1 note). `testids_phase2` sees every new id; `scripts/web-test.sh` green |

## Visual review (full screens)
Opened: deck-list 1440 light and 390 dark, deck-search 768 light (Chromium) and 390 light (WebKit), deck-menu 390
light and 1440 dark, editor-edit-person 1440 light, editor-new-person 390 dark, editor-invalid 768 dark,
editor-discard 390 light, editor-notfound 1440 dark.
- [x] Sheets float on a dimmed Study from 768, fill the phone; the list reads like the iOS list (meta line, ink front,
  secondary back, single-line ellipsis), person photo a clean circle, count footnote centred.
- [x] Editor: grouped fields with inset separators, checkmark rows, destructive "Delete card" alone, hint under the
  directions; disabled Save receded; unavailable directions greyed.
- [x] Action sheet: bottom on the phone with Cancel apart, centred from 720; alert has the two iOS buttons.
- [x] (first pass: failed; fixed, see Re-check) **Chromium's native search clear button was bright blue** (`web-deck-search-768-light.png`, top right of the
  field): a system colour outside the palette, next to nothing else coloured. WebKit draws a grey one
  (`webkit/web-deck-search-390-light.png`). Bug 2.
- First-pass notes, since addressed by design §12 items 7–9 (see Re-check): in dark, the Basic | Person thumb barely differs from its track
  (`web-editor-new-person-390-dark.png`: only the weight tells Person is selected), and the action sheet at 1440 dark
  is close in tone to the dimmed sheet behind it (`web-deck-menu-1440-dark.png`). The not-found editor opens with the
  focus ring on Close (`web-editor-notfound-1440-dark.png`), as `showModal()` focuses the first control.
- Text size / screen readers: deferred.

## Bugs (first pass, both fixed in 81a129f; kept for the record)
1. **A malformed note id in the URL shows "Can't reach your deck" instead of "Couldn't load this card"** (AC 33).
   Repro: signed in, open `/app/cards/not-a-note` (any non-UUID, e.g. a truncated pasted link). The API answers 422
   (path validation), the editor treats it as offline: "Can't reach your deck" + a Retry that can never succeed.
   Expected: the not-found state (title, close button, no retry), as for an unknown UUID, which works. Test:
   `deepLinks_malformedId` (both browsers).
2. **Chromium shows its native blue search-cancel button in `deck.search`** (visual checklist: colour). Repro: Chromium,
   open Cards, type in Search: a blue × appears at the field's right. Expected: no browser-blue control (hide
   `::-webkit-search-cancel-button` and draw a token-coloured clear, or match WebKit's grey): blue is not in the
   palette.

## Notes for the engineer (not failures)
1. Chromium only: pressing Esc or Back within the same instant the editor finishes opening (0 ms after its field
   appears) closes the editor **and** Cards, landing on `/app/`. From 100 ms on it always lands on `/app/cards`
   (measured 0/100/200/300/450/600 ms, Esc and Back, both browsers). Not reachable by a person; the tests wait 150 ms.
2. Spec copy vs design: the spec says "Couldn't load this card." (full stop); design web-app.md §12 and the app drop
   it (a title, like "Can't reach your deck"). The tests follow the design; the architect may want to align AC 33.
3. Save stays enabled on an unchanged existing note (a PATCH with no change); not in the spec, iOS-like either way.

## Setup notes
- `web/e2e/helpers.ts`: `addNote`, `noteStatus`.
- `scripts/web-e2e.sh`: on failure, copies Playwright's traces and error contexts to `qa/screenshots/<run>/logs/test-results/`
  (they were lost with the build folder).
