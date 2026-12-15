# QA: 053 Import from Anki (MVP)

Verdict: PASS
Date: 2026-12-15 · Web only (Chromium + WebKit, Playwright); no iOS in this spec
Runs: `qa/screenshots/053-web/web/{chromium,webkit}/`, full suite `qa/screenshots/053-web-full/`
Commands: `scripts/web-e2e.sh 053-web anki-import.spec.ts` (PASS, 18 passed, 2 skipped by design),
full suite `scripts/web-e2e.sh 053-web-full` (690 passed, 2 failed, 76 skipped; the 2 failures were `settings_groups` in Chromium and WebKit, an old test that did not know about 053's new Import group. QA updated `web/e2e/settings.spec.ts` and the rerun of `settings.spec.ts` passed: 29 passed, 1 skipped)

Tests: `web/e2e/anki-import.spec.ts`. The packages are built at test time by `web/e2e/anki_packages.py` with the
API's fixture builder (`api/tests/anki_fixture.py`), so no binary is committed. All content is synthetic English:
- `sample.apkg`: the spec's sample deck as a modern export (zstd `collection.anki21b` plus the dummy `collection.anki2`)
- `clean.apkg`: two Basic review notes, nothing skipped
- `all-new.apkg`: exported without scheduling information
- `dummy-only.apkg`: only the legacy dummy collection
- `notes.zip`: a zip with no collection

Each test signs in a fresh fake user on a fresh API (`newUser`). Every test also runs the automatic AC 4 check
(no CSP violations, no unexpected console errors). The only console errors allowed are the browser's own
"Failed to load resource" lines for the uploads that are meant to fail (413/422/500/aborted).

## Acceptance criteria
AC 1–14, 19 and 20's byte-level reading are `unit` (API pytest, 053a; code review approved). Here they are covered
end to end where a UI shows them.

| # | Result | Evidence |
|---|---|---|
| 1–14, 19 | unit (053a pytest). Cross-checked live below | — |
| 3, 6, 7, 8 (live) | PASS | `ankiImport_previewImportCards`, checked through `GET /cards` after the UI import. The imported cards are exactly `cat→chat\ncat`, `dog→chien`, `red→rouge`, `rouge→red`, `to run→courir` (the custom Vocab type asks Meaning, so front = "to run"). The FSRS-state card, the replayed card and the SM-2 card are all `review` with due = Anki's day (2027-01-05T04:00Z). Their `last_review` values are 2026-01-21 (latest revlog), 2026-01-05 (latest graded revlog; the manual row is left out) and 2026-11-26T04:00Z (due − 40 d). The new reversed card is `new`, with no `last_review` and due now. The learning card is `learning`, due now. `created_at` = the Anki note id (decision 9) |
| 5 (live) | PASS | `cat`'s back arrives as `chat\ncat`. The report counts Audio 1, and the media-only note appears under "Only an image or audio" (`web-import-preview-*`) |
| 9, 10 (live) | PASS | "Suspended 1 card" is in Not Imported. Importing the same sample again adds nothing (`/cards` stays at 5) and shows "Already in your deck 4 notes" |
| 15 | PASS | Settings › `settings.import` opens `/app/settings/import` at 390 (pushed sheet) and 1280 (pane). `import.file` accepts `.apkg,.colpkg`. The "Untick Include media" hint is step 3. `web-import-empty-light-390.png`, `web-import-empty-light-1280.png` |
| 16 | PASS | The preview shows the file name and size, Will Import (Notes 4, Cards 5), Not Imported (each reason with its count, Suspended in cards only), Left Out (Audio, Formatting, Extra fields, Tags, Decks) and 4 `import.sample` rows ("red / rouge" shows "2 cards"). Zero rows (Images, Math, "Already in your deck") are left out. The API was not written to during the dry run. `web-import-preview-light-390.png`, `web-import-preview-end-light-390.png`, `web-import-preview-light-1280.png` |
| 17 | PASS | "Import 4 Notes" leads to `import.done` "4 notes imported / 5 cards, with their schedule from Anki.". `import.openCards` opens Cards with `deck.count` "4 notes · 5 cards" and the cat, dog, red and to run rows. `web-import-done-*` |
| 18 | PASS | `ankiImport_errors`. A 422 `notes.zip` shows "“notes.zip”: This is not an Anki export (.apkg or .colpkg)." in `import.error`, which is focused. A 413 (routed body) shows "“sample.apkg”: This file is over 100 MB. Export again with “Include media” unticked.". A failed network dry run shows "Couldn’t read the file. Try again.". After each error the picker reads "Choose File…" again and accepts the next file, and a valid file then previews. `web-import-error-*` |
| 20 (live) | PASS | `dummy-only.apkg` shows "“dummy-only.apkg”: This file needs a newer reader. In Anki, export again with “Support older Anki versions” ticked." |
| Re-import, nothing new | PASS | `ankiImport_sameFileTwice`: `clean.apkg` imported twice. The second preview shows `import.nothing` "Everything in this file is already in your deck." (focused), with no confirm bar and "Already in your deck 2 notes". The sample deck, which has skipped notes, shows "Nothing in this file can be imported." instead, as the spec says |
| No schedule | PASS | `ankiImport_noSchedule`: `all-new.apkg` shows `import.noSchedule`. The done text is "1 card, all new." and the card is `new` |
| Import fails | PASS | `ankiImport_importFailsThenRetries`: an import that returns 500 shows "Couldn’t import. Nothing was added. Try again." under the button. The report stays, and the retry imports |
| `import-reading` | PASS | `ankiImport_reading` holds the dry run. The busy picker cell shows "sample.apkg" and "Reading… Large files can take a minute." with the spinner, and the instructions stay below. `web-import-reading-light-390.png` |
| `import-importing` | PASS | The confirm button is `aria-busy` and shows spinner + "Importing…", the footnote reads "Keep this page open.", and "Choose Another" is dimmed. `web-import-importing-light-390.png` |
| Accessibility (focus, VoiceOver) | deferred | docs/testing.md: no accessibility checks for now. Focus moves on error and nothing are still asserted |

Screens: every state (`empty`, `reading`, `preview`, `preview-end` = the report scrolled to Examples, `importing`,
`done`, `error`) in light and dark at 390 and 1280 in Chromium, and light at both widths in WebKit. Names follow
`web-import-<state>-<theme>-<width>.png` (42 files).

## Visual review (docs/design-system.md checklist, web)
- [x] Background edge to edge in light and dark. The inset groups sit on `surface` with hairline rings and the
  separators are inset. Dark mode inverts cleanly, and the Import button becomes a light fill with dark text.
- [x] Nothing competes. The page has no pink and no default blue, and the only filled control is the Import button.
- [x] Controls are 44 px or taller. The confirm bar stays pinned under the scrolling report at both widths, and the
  report scrolls beneath it (`preview` vs `preview-end`).
- [x] Text does not truncate where it shouldn't. Instructions wrap at 390. A sample's back "chat\ncat" shows on one
  line as "chat cat" because the spec makes the back `truncate`. That is acceptable.
- [x] Reading moves nothing: the picker cell keeps its two-line height (`empty` vs `reading`, 390).
- [x] The error replaces the picker's footnote in ink, not red, and the instructions stay below.
- Dynamic Type: n/a (web). Accessibility sizes are deferred.

## Bugs
None.

## Notes
- At 1280 the confirm bar's `bg-surface` spans the whole pane width, while its column stays at `max-w-measure`.
  This follows the spec's bar recipe and is not a bug. It is noted for design-lead's eye only.
- Not exercised live: a real 100 MB body (unit, AC 11; the 413 copy was checked with a routed response) and
  drag-and-drop at `wide` (Playwright can't drag OS files into the page reliably; left for the user or a manual
  check).
