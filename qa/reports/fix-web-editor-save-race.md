# QA: fix/web-editor-save-race

**Verdict: PASS**. Validated on **2083ec7** (on top of 0e123ae and the desktop_keys test fix e81b067, which the branch contains).

## Bugs under test

| # | Bug | Result | Proof |
|---|---|---|---|
| 1 | Text typed during an in-flight save is wiped (existing note, and a new note in the wide pane) | PASS | `saveRace_existingNote`, `saveRace_newNote` (new, `web/e2e/editor-save-race.spec.ts`) |
| 2 | ⌘S/Ctrl+S pressed during a save is dropped; it should queue one follow-up save | PASS | `saveRace_queuedSaveKey` (new) |
| 3 | A held "3" is dropped when a deck reload returns the same card (WebKit flake, `desktop.spec.ts:872`) | PASS | `desktop_keys` 30/30 on WebKit and 30/30 on Chromium |

How the new tests work: `page.route` holds the first PATCH (or POST) until the test has typed. That way, typing provably lands between the request leaving and its response.
- existing note: back "first" is saved, " more" is typed while the save is held. After the response, the field reads "first more", Revert is shown and the server has "first". ⌘S then saves "first more" and the editor is clean.
- new note: the POST is held and " there" is typed. After the response, the URL is `/app/cards/<id>`, the title is "Edit card" and the field reads "hello there", still dirty. The server has "hello". The next ⌘S is a PATCH, and there is still only one note.
- queued key: while the PATCH is held, back is changed to "second" and ⌘S is pressed twice. Nothing more is sent before the first PATCH lands. After it lands, exactly one more PATCH goes out, carrying "second", and the editor ends clean.

## Runs (`scripts/web-e2e.sh`, 2083ec7)

| Run | Result |
|---|---|
| Full suite `save-race-web` | 513 passed, 0 failed, 49 skipped (6.3 min), exit 0 |
| `-g "desktop_keys\|saveRace_" --repeat-each=30` (`save-race-repeat`) | 240/240 passed. desktop_keys: 30/30 WebKit, 30/30 Chromium; each saveRace test: 30/30 per browser |

One test-side note: the first full run had 2 WebKit failures, both in the new spec. They were not app bugs. Playwright's screenshot injects a `<style>` that the app's CSP refuses, and the AC 4 console guard tripped on it. The spec now allows those two lines, the same way `desktop-screens.spec.ts` does.

## Screenshots

`qa/screenshots/save-race-web/web/{chromium,webkit}/saveRace-existing-typedDuringSave.png` and `saveRace-new-typedDuringSave.png`. They were taken at 1440 px after the held save landed. The list row shows the saved value ("first" / "hello"). The editor keeps the text typed during the save ("first more" / "hello there"), with Revert and Save active. No visual issues.

## Bugs

None.
