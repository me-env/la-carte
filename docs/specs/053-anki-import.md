# 053 — Import from Anki (MVP): basic and reversed notes, plain text, schedule kept

Status: ready
Owners: api-engineer (053a: reader + endpoint) → web-engineer (053b: the import page) → code-reviewer →
qa-validator (053c). design-lead writes the design notes for the import page before 053b starts.
Touches: new `api/src/la_carte_api/anki.py` (reader, no FastAPI), `deck.py` (`import_anki`), `rest.py`, `models.py`,
`analytics.py`, `site/privacy.html`, `api/tests/` (+ the fixture builder below); `web/src/{lib/api.ts,lib/types.ts,
components/Settings.svelte, components/AnkiImport.svelte}`, `web/tests/decoding.test.ts`; `docs/architecture.md`
(053a, REST table + "Anki import" section).
Depends on: nothing in flight. Background and the full gap analysis: `docs/research/anki-migration.md`.
Design reference: the web Settings sheet and its Access Tokens sub-page (spec 034, `docs/design/web-app.md`); nothing new
is designed beyond one sub-page with a file picker, a report and one button.

## Goal
Someone leaving Anki exports a deck (`.apkg`) or their collection (`.colpkg`), uploads it on the web app, sees exactly
what will come over and what won't, and imports it: their basic and reversed cards arrive as la-carte `basic` notes
with their memory state, so cards they know well stay far in the future and nothing restarts from zero.

## Decisions (confirmed by the owner 2026-12-15)
1. **Server-side import, one REST endpoint.** The API parses the file; the clients only upload it and show the report.
   The API stays the single source of truth for scheduling: the device never interprets Anki data.
2. **Web first.** Anki lives on a computer, so the file does too. iOS (Files / share sheet) and an MCP tool come later
   (research doc, phase 2).
3. **Two steps: preview, then import.** The same request with `dry_run=true` returns the report without writing; the
   page shows it, then sends the file again with `dry_run=false`. No server-side upload state.
4. **What is imported**: notes whose note type is *two-sided*: not cloze, and every template asks one field and
   answers one other field, the same two fields for all its templates (Anki's "Basic", "Basic (and reversed card)",
   "Basic (optional reversed card)", "Basic (type in the answer)" and most custom vocabulary types). The asked field of
   the lowest template becomes `front`, the other `back`. Each Anki card becomes the matching direction (`front → back`
   or `back → front`); a note gets only the directions it had in Anki (no default second direction). Other fields of
   the note type are dropped and counted.
5. **Plain text.** Fields are reduced to plain text: `<br>`, `<div>`, `<p>`, `<li>` become line breaks, every other tag
   is removed, entities decoded (`html.unescape`), `[sound:…]` and `<img>` removed and counted, whitespace trimmed and
   runs of blank lines collapsed. Math (`\(…\)`, `\[…\]`, `[latex]…[/latex]`, `[$]…[/$]`) is kept as its source text
   and counted. A note whose `front` or `back` is empty after cleaning is skipped (`media_only` when it held media,
   else `empty_field`).
6. **Schedule kept, in this order**: (a) the card has an FSRS memory state in Anki (`cards.data` `s` / `d`): take
   stability and difficulty as they are; (b) else the card has review history (`revlog`): replay it with
   `deck._scheduler.reschedule_card(card, logs)` (py-fsrs, la-carte's FSRS parameters; rows with `ease` 0, i.e.
   manual / rescheduled entries, are left out) to get stability and difficulty; (c) else, a review card with only
   an SM-2 interval and ease: derive them as fsrs-rs `memory_state_from_sm2` does (what Anki uses when FSRS is
   turned on over an incomplete history; the formula is ported and cited in the code); (d) new cards stay new. For review cards the **due date is Anki's**
   (so the user's workload is unchanged): `col.crt` + `due` days; `last_review` = `data.lrt` (Anki ≥ 25.07), else the
   card's latest revlog entry, else due − interval.
   Learning and relearning cards come in as `learning` / `relearning`, step 0, due now. la-carte keeps its own single
   set of FSRS parameters (no per-preset parameters).
7. **Not imported in the MVP, all reported**: cloze notes, other note types, suspended cards (owner question 1),
   media, tags, deck names (every imported card goes into the one deck), review history rows (owner question 2), note
   types' styling. Buried cards are imported as normal cards (burying is a one-day state).
8. **Duplicates**: the existing `add_notes` rule (basic key `front`, trimmed, casefolded): a note matching an existing
   note, or an earlier note of the same file, is skipped and counted; the existing note and its schedule are never
   changed. So importing the same file twice adds nothing the second time.
9. **Order and dates**: a note's `created_at` = its Anki note id (creation time, epoch ms), so the new-card order and
   the Cards list follow Anki's creation order. `updated_at` = the import time.
10. **All or nothing.** One transaction; any error rolls back and nothing is added.
11. **Size**: the body is streamed to a temporary file, capped by `LA_CARTE_IMPORT_MAX_MB` (default 100). Media are
    never read in the MVP, so the page tells the user to untick "Include media" in Anki's export dialog. The
    temporary file is deleted when the request ends, success or not.
12. **Formats**: `.apkg` and `.colpkg`; inside, `collection.anki21b` (zstd-compressed SQLite, current Anki's default),
    else `collection.anki21`, else `collection.anki2` (legacy, readable with stdlib `sqlite3`). This order matters:
    every modern export also holds a dummy `collection.anki2` with one "Please update to the latest Anki version"
    note. The reader registers a `unicase` collation (schema-18 name columns declare it). Reading `anki21b`
    needs zstd: add the `zstandard` package (BSD-3-Clause) as the one new runtime dependency (or `compression.zstd`
    once the image moves to Python 3.14). Note types in `anki21b` sit in protobuf blobs: `anki.py` decodes the two
    values it needs (note type kind, template question/answer format) with a ~30-line varint reader, no protobuf
    dependency. The `anki` PyPI package (AGPL-3.0) is not used.
13. **"Include scheduling information" is required.** Without it Anki resets every card to new and drops the
    review history. When a file has no revlog row and every card is new, the report sets `scheduling_included:
    false` and the page says to export again with that box ticked (the import is still allowed).
14. **Privacy**: the file is personal data. It is never stored, logged or sent anywhere; logs and the analytics event
    hold counts only. `/privacy` gains one sentence in the same change.

## User stories
- As someone leaving Anki, I upload my exported deck and see, before anything changes, how many notes and cards will
  come over, which won't and why.
- As that user, after importing, the cards I know well are not due tomorrow: their next review is when Anki had it.
- As that user, importing the same file again by mistake adds nothing.

## Acceptance criteria
| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | `POST /import/anki?dry_run=true` with the fixture `.apkg` (legacy `collection.anki2`) returns 200 and the report below; the deck is unchanged (`/stats.total` same, no note added) | unit |
| 2 | The same with the `anki21b` fixture returns the same report (same counts, `format: "anki21b"`) | unit |
| 3 | `dry_run=false` adds one `basic` note per importable note: "Basic" → one card `front → back`; "Basic (and reversed card)" → two cards `front → back`, `back → front`; a custom type whose only template asks its second field → one card `front → back` with `front` = that asked field (decision 4; amended in 053a, the draft said `back → front`) | unit |
| 4 | Cloze notes and a three-field note type whose template answers two fields are not imported; the report lists them under `skipped` with reasons `cloze` and `unsupported_note_type`, with note and card counts | unit |
| 5 | Field text `"<b>chat</b>&nbsp;<br>cat [sound:cat.mp3]"` imports as `"chat\ncat"`; the report counts 1 audio; a note whose front is only `<img src="a.png">` is skipped as `media_only` | unit |
| 6 | A review card with `data` `{"s": 30.5, "d": 4.2}` imports with `state: review`, stability 30.5, difficulty 4.2, `due` = Anki's due day, `last_review` = its latest revlog time | unit |
| 7 | A review card with no `s` / `d` but revlog entries gets the stability and difficulty of replaying those entries with `deck._scheduler`; one with neither gets the SM-2-derived state; the report's `scheduling` counts `fsrs` / `replayed` / `sm2` / `new` add up to the imported cards | unit |
| 8 | A new Anki card imports as a new card (no `last_review`, due at import time); a learning card as `learning` due now | unit |
| 9 | Suspended cards are not imported and are counted under `skipped` `suspended`; a note whose every card is suspended is not created | unit |
| 10 | A note whose `front` matches an existing note (trimmed, casefolded) is not added, its existing note is unchanged, and it is counted in `notes.duplicates`; importing the same file twice adds nothing the second time | unit |
| 11 | A body larger than `LA_CARTE_IMPORT_MAX_MB` → 413 `{"detail": "This file is over 100 MB. Export again with “Include media” unticked."}` (the configured MB; also when the unpacked collection is over 2.5× the limit); a file that is not a zip, or a zip with no collection → 422 `{"detail": "This is not an Anki export (.apkg or .colpkg)."}`; a collection that can't be read → 422 `{"detail": "This Anki export could not be read. Export it again from Anki."}`; nothing is written in any case and the temporary file is gone | unit |
| 12 | An error while writing rolls back: no note of the file is in the deck | unit |
| 13 | No log line or analytics property holds field text, deck or note type names, or the file name; `anki_imported` carries counts and `format` only | unit |
| 14 | A 10,000-note fixture (built by the script, 15,000 cards, 150,000 revlog rows) imports in under 30 s on CI (the time is printed in the test output; queue speed at that size is backlog #151, not this spec) | unit (timed) |
| 15 | Web: Settings has "Import from Anki" (`settings.import`); it opens the import page with a file picker (`import.file`) and the hint to untick "Include media" | UI |
| 16 | Web: choosing the fixture shows the preview report (`import.report`): notes and cards to import, duplicates, each skipped reason with its count, dropped media/tags/decks, and up to 5 sample notes (`import.sample`) as front / back text | UI |
| 17 | Web: "Import N notes" (`import.confirm`) imports, then shows the result (`import.done`) with the counts added and a link back to Cards, where the imported notes are listed | UI |
| 18 | Web: a 413 or 422 shows its `detail` in place (`import.error`) and the file picker stays usable | UI |
| 19 | A file whose cards are all new with no revlog returns `scheduling_included: false`; one with any revlog row or non-new card returns `true`; a modern package is read from `collection.anki21b`, never from its dummy `collection.anki2` | unit |
| 20 | A package whose only collection is the legacy dummy (`collection.anki2` holding the single "Please update to the latest Anki version" note) → 422 `{"detail": "This file needs a newer reader. In Anki, export again with “Support older Anki versions” ticked."}` (design notes, 053) | unit |

## Screens & states (web)
`/app/settings/import`, a Settings sub-page like Access Tokens. States: `import-empty` (picker + hint),
`import-preview` (report + Import button), `import-importing` (button busy), `import-done`, `import-error`. QA captures
each in light and dark at 390 and 1280 px: `web-import-<state>-<theme>-<width>`.

## TCA shape (iOS)
None in the MVP (iOS import is phase 2 in the research doc).

## API / MCP changes (053a)
`POST /import/anki?dry_run=true|false` (default `true`), bearer auth (`CurrentUser`, `deck` scope), body = the file's
bytes, `Content-Type: application/octet-stream` (the web page sends the `File` as is; no multipart). 200 with
`AnkiImportReport` for both modes (nothing is written when `dry_run`):
```json
{
  "dry_run": true,
  "format": "anki21b",
  "scheduling_included": true,
  "notes": {"found": 1240, "imported": 1180, "duplicates": 12, "skipped": 48},
  "cards": {"found": 2410, "imported": 2290, "duplicates": 20, "skipped": 120},
  "skipped": [
    {"reason": "cloze", "notes": 40, "cards": 95},
    {"reason": "unsupported_note_type", "notes": 5, "cards": 5},
    {"reason": "media_only", "notes": 3, "cards": 6},
    {"reason": "empty_field", "notes": 0, "cards": 0},
    {"reason": "suspended", "notes": 0, "cards": 14}
  ],
  "note_types": [
    {"name": "Basic (and reversed card)", "notes": 900, "imported": true, "front": "Front", "back": "Back", "dropped_fields": []},
    {"name": "Cloze", "notes": 40, "imported": false, "front": null, "back": null, "dropped_fields": []}
  ],
  "dropped": {"images": 3, "audio": 210, "math": 0, "formatting": 340, "fields": 120, "tags": 85, "decks": 4},
  "scheduling": {"fsrs": 1500, "replayed": 300, "sm2": 10, "new": 480},
  "samples": [{"front": "chat", "back": "cat", "directions": ["front -> back", "back -> front"]}]
}
```
`skipped` lists every reason (0 when none) so clients can show a fixed list. For both `notes` and `cards`,
`found` = `imported` + `duplicates` + `skipped`, and `skipped` = the sum of `skipped[]` (`cards.duplicates`, the
cards of duplicate notes, was added in 053a to keep that sum exact). A note whose cards are all suspended counts as
one `suspended` note; suspended cards of imported notes count as `suspended` cards only. `note_types` and `samples` hold user text
and go only to the client, never to logs or analytics; `samples` is empty when `dry_run=false`. `dropped.formatting`
= fields whose HTML was simplified; `dropped.fields` = non-empty fields of imported notes that were dropped;
`dropped.tags` = notes with tags; `dropped.decks` = Anki decks of imported cards merged into the one deck, 0 when there is only one (a deck with
no imported card, e.g. an empty "Default", is not counted).
Errors: 413 / 422 `{"detail": …}` as in AC 11. Settings: `LA_CARTE_IMPORT_MAX_MB` (`config.py`).
Contract sides (CLAUDE.md rule): `models.py` + `web/src/lib/types.ts`, `api.ts`, `decoding.test.ts`. `APIClient` and
`DecodingTests` are untouched (no iOS consumer yet).
MCP: none (an agent can't upload a file through a tool argument reasonably; phase 2 considers a URL-based tool).
Analytics: `anki_imported` `{format, dry_run, notes_imported, cards_imported, notes_skipped, duplicates}`.

## Test fixtures (053a)
No binary is committed. `api/tests/anki_fixture.py` builds packages at test time with the standard library only:
- `sqlite3` writes a schema-11 collection (`col` row with `crt`, `models`, `decks`, `dconf` JSON; `notes`, `cards`,
  `revlog`, `graves` tables, DDL copied from Anki's `schema11.sql`, cited) into a temp dir;
- `zipfile` packs it as `collection.anki2` plus a `media` file `{}` (and optionally one tiny media entry `"0"`);
- the `anki21b` variant compresses the same SQLite file with `zstandard` (the dependency from decision 12) as
  `collection.anki21b`, writes the protobuf `meta` (`version` = 3, hand-encoded: 2 bytes) and an empty media map, and
  for schema 18 creates `notetypes` / `fields` / `templates` / `decks` with hand-encoded config blobs (see the
  research doc). If schema 18 proves too costly to synthesize faithfully, the api-engineer exports one tiny synthetic
  deck from desktop Anki instead and commits it (< 10 kB, content below), after secrets-guard.
Content (synthetic, English): "Basic" `cat / chat`, `dog / chien`; "Basic (and reversed card)" `red / rouge`;
a custom `Vocab` type (fields Word, Meaning, Example; template asks Meaning → Word) `to run / courir`; a Cloze
`The {{c1::sun}} is a star.`; a media-only front; one suspended card; review cards with and without `s` / `d`; a
learning card; revlog rows. The 10,000-note fixture (AC 14) is the same builder in a loop.

## Accessibility identifiers (web `data-testid`)
`settings.import`: Settings row; `import.file`: file input; `import.report`: the preview; `import.sample`: one sample
note; `import.confirm`: Import button; `import.done`: result; `import.error`: error text; `import.back`: back to
Settings.

## Out of scope
- Cloze, notes with more than two used fields, custom templates beyond "ask one field, answer one other".
- Images, audio, media hosting; HTML formatting, styling, LaTeX rendering.
- Tags, decks / subdecks, deck selection (export only the decks you want from Anki).
- Review history rows, Anki's FSRS parameters and desired retention, suspended cards (owner questions).
- iOS import, MCP tool, AnkiConnect, CSV / plain-text import, export back to Anki.
- Updating notes that already exist (no merge; duplicates are skipped).

## Owner answers (2026-12-15)
1. Suspended cards: skipped and counted in the report.
2. Review history: la-carte's history starts fresh; Anki's reviews only rebuild each card's schedule.
3. New cards: all imported, in Anki's order, released in milestone steps as today.
4. Audience: early-access friends first (unknown decks), so after the MVP: large-deck speed (backlog 151), then cloze
   (148) and media (150). Web only first.
