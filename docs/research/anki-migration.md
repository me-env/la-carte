# Migrating from Anki to la-carte: formats, gaps, plan

Status: research, 2026-12-15 (architect). The MVP spec is `docs/specs/053-anki-import.md`; backlog rows 146–151.
Facts about Anki come from its source code and manual (links inline). Items marked **unverified** could not be
confirmed from a primary source and need a check against a real export before code depends on them.

## 1. Anki's export formats

### Package layout (`.apkg` = some decks, `.colpkg` = the whole collection)
A zip holding:
- `meta`: protobuf `PackageMetadata { Version version = 1 }` (`LEGACY_1`=1, `LEGACY_2`=2, `LATEST`=3). When it is
  missing, the package is old: `collection.anki21` present means Legacy2, otherwise Legacy1.
  ([meta.rs](https://github.com/ankitects/anki/blob/main/rslib/src/import_export/package/meta.rs),
  [import_export.proto](https://github.com/ankitects/anki/blob/main/proto/anki/import_export.proto))
- the collection, an SQLite file:

  | File | Version | Schema | Compression |
  |---|---|---|---|
  | `collection.anki2` | Legacy1 | 11 | none |
  | `collection.anki21` | Legacy2 | 11 | none |
  | `collection.anki21b` | Latest | 18 | zstd |

- `media`: the map from zip entry names to media filenames:
  - legacy packages: JSON, e.g. `{"0": "cat.jpg"}`;
  - Latest: zstd-compressed protobuf `MediaEntries { repeated MediaEntry { name=1; size=2; sha1=3 } }`, where an
    entry's index is its zip name.
- the media files themselves, named `0`, `1`, …; in Latest packages they are zstd-compressed too
  ([colpkg/export.rs](https://github.com/ankitects/anki/blob/main/rslib/src/import_export/package/colpkg/export.rs)).

Anki's export dialog has a **"Support older Anki versions"** checkbox:
- unticked (the default) writes Latest (`collection.anki21b`);
- ticked writes Legacy2 (`collection.anki21`)

([manual](https://docs.ankiweb.net/exporting.html),
[apkg/export.rs](https://github.com/ankitects/anki/blob/main/rslib/src/import_export/package/apkg/export.rs)).

**Every export also writes a dummy `collection.anki2`** holding one note: "Please update to the latest Anki version,
then import the .colpkg/.apkg file again"
([exporting.ftl](https://github.com/ankitects/anki/blob/main/ftl/core/exporting.ftl)). So a reader must try
`anki21b`, then `anki21`, then `anki2`.

Exporting **without "Include scheduling information"** loses the schedule
([gather.rs](https://github.com/ankitects/anki/blob/main/rslib/src/import_export/gather.rs)):
- every card is reset to new;
- the review log is dropped;
- the FSRS parameters are cleared.

So the import must ask the user to tick that box.

What reading needs in Python:
- Legacy: stdlib `zipfile` + `sqlite3` + `json`.
- Latest, in addition:
  - zstd: `zstandard` (BSD-3-Clause). Python 3.14 adds `compression.zstd`, but as an optional module, and the API
    runs on Python 3.13.
  - a protobuf decoder for `meta`, `media` and the config blobs. A ~30-line varint/length-delimited reader is
    enough; no `protobuf` dependency is needed.
  - **unverified:** schema-18 `name` columns declare `COLLATE unicase`. Register a `unicase` collation so a query
    that sorts or compares on them doesn't fail.

### Tables
Sources: [AnkiDroid wiki](https://github.com/ankidroid/Anki-Android/wiki/Database-Structure),
[schema15_upgrade.sql](https://github.com/ankitects/anki/blob/main/rslib/src/storage/upgrades/schema15_upgrade.sql).

- **notes** `id` (creation epoch ms), `guid`, `mid` (note type), `mod`, `tags`, `flds`, `sfld`, `csum`:
  - `tags` is space-separated;
  - `flds` holds the field values joined by `0x1f`;
  - `csum` is a checksum of the first field.
- **cards** `id`, `nid`, `did` (deck), `ord` (template), `type`, `queue`, `due`, `ivl`, `factor`, `reps`, `lapses`,
  `left`, `odue`, `odid`, `flags`, `data`:
  - `factor` is the ease in permille (2500 = 2.5×);
  - `odue` / `odid` are set only while the card sits in a filtered deck.
- **revlog** `id` (epoch ms), `cid`, `ease` (1–4 = Again/Hard/Good/Easy), `ivl`, `lastIvl`, `factor`, `time` (ms),
  `type`:
  - `type`: 0 learn, 1 review, 2 relearn, 3 filtered, 4 manual, 5 rescheduled;
  - manual and rescheduled rows have `ease` 0.
- **Note types, decks, presets.** Where they live depends on the schema:
  - Schema 11: JSON in the `col` row: `models`, `decks`, `dconf`; `col.crt` is the collection creation time in
    seconds. A model has `type` (0 standard, 1 cloze), `flds[].name` and `tmpls[].qfmt/afmt`.
  - Schema 18: separate tables `notetypes`, `fields`, `templates`, `decks`, `deck_config`, `config`, `tags`.
    - Names are plain columns.
    - Note type kind and template formats sit in protobuf blobs: `Notetype.Config.kind` (0 normal, 1 cloze) and
      `Template.Config` `q_format`=1, `a_format`=2
      ([notetypes.proto](https://github.com/ankitects/anki/blob/main/proto/anki/notetypes.proto)).

### Card states
- `type`: 0 new, 1 learning, 2 review, 3 relearning.
- `queue`: -3 buried by the user, -2 buried by the scheduler, -1 suspended, 0 new, 1 learning, 2 review,
  3 day-learn, 4 preview.
- `due` depends on the type:
  - new: a position;
  - (re)learning: epoch seconds;
  - review: days since `col.crt`;
  - in a filtered deck: a position, with the real value in `odue`.
- **Unverified:** what `due` holds for queue 3 (believed to be a day number), and exactly how the day rollover is
  applied.

### Memory state: FSRS vs SM-2
- **FSRS** (Anki ≥ 23.10, opt-in per preset) stores the memory state in `cards.data` JSON
  ([data.rs](https://github.com/ankitects/anki/blob/main/rslib/src/storage/card/data.rs)):
  - `s` stability;
  - `d` difficulty;
  - `dr` desired retention;
  - `decay`;
  - `lrt` last review time, in epoch seconds (only since July 2025);
  - `pos` the original new position.

  Parameters are per preset:
  - schema 11: `dconf` keys `fsrsWeights` / `fsrsParams5` / `fsrsParams6` / `desiredRetention`;
  - schema 18: `deck_config` protobuf fields 3 / 5 / 6 / 37
    ([deck_config.proto](https://github.com/ankitects/anki/blob/main/proto/anki/deck_config.proto)).

  A legacy (schema-11) export keeps `cards.data`, since the downgrade never touches `cards`. This is from reading
  the SQL; it was not tested end to end.
- **SM-2** (most users who never turned FSRS on): only `ivl` (days) and `factor` (ease). There is no `s` / `d`.
  The state can be rebuilt in two ways:
  - from `revlog`, with py-fsrs `Scheduler.reschedule_card(card, review_logs)`
    ([scheduler.py](https://github.com/open-spaced-repetition/py-fsrs/blob/main/fsrs/scheduler.py));
  - without history, from ease + interval, as fsrs-rs `memory_state_from_sm2` does
    ([stubs](https://github.com/open-spaced-repetition/fsrs-rs-python/blob/main/fsrs_rs_python.pyi)).

  Measured here: py-fsrs replays 150,000 reviews in 0.5 s, so replaying a large collection is cheap.

### Field content
Fields are HTML ([editing](https://docs.ankiweb.net/editing.html)), and may contain:
- images `<img src="x.jpg">` and audio `[sound:x.mp3]`, with flat media names;
- cloze deletions `{{c1::answer::hint}}`;
- MathJax `\( \)` / `\[ \]`;
- LaTeX `[latex]…[/latex]`, `[$]…[/$]`, `[$$]…[/$$]` ([math](https://docs.ankiweb.net/math.html)).

**Unverified:** whether exports include the generated LaTeX images.

### Alternatives to `.apkg`
- **AnkiConnect** (add-on 2055492159, `127.0.0.1:8765`, [README](https://github.com/FooSoft/anki-connect)):
  - `cardsInfo`, `notesInfo` and `getReviewsOfCards` give records and history;
  - no action reads FSRS `s` / `d`;
  - it needs desktop Anki running with the add-on.

  It suits a local script, not an upload from the web or iOS. Not recommended.
- **Plain text / CSV** ("Notes in Plain Text": `#separator:tab`, `#html:true`, optional guid / notetype / deck / tags
  columns, [csv/export.rs](https://github.com/ankitects/anki/blob/main/rslib/src/import_export/text/csv/export.rs)):
  - loses every schedule, the review history and the media files;
  - stays a useful fallback for "start over with my words", and is a la-carte phase-3 option for other apps too
    (Quizlet, spreadsheets).

### Existing Python libraries
| Package | Licence | Verdict |
|---|---|---|
| `anki` (official, Rust `rslib` wheels) | AGPL-3.0-or-later | Reads everything, but la-carte is MIT: don't link it |
| `apyanki` | MIT, but depends on `anki` | Same problem |
| `genanki` | MIT | Writes legacy packages only. A fixture option as a dev dependency, but it has no scheduling or revlog API (unverified), so stdlib SQL is simpler |
| `ankipandas` | MIT | Reads a local collection into pandas; schema 18 support unverified; heavy |
| `anki-export` | MIT | Small reader; coverage unverified |
| `fsrs` (py-fsrs 6.x) | MIT | Already a dependency. `Card(stability=, difficulty=, state=, step=, due=, last_review=)`, `reschedule_card` |
| `zstandard` | BSD-3-Clause | The one new dependency |

**Recommendation:** write our own small reader in `api/src/la_carte_api/anki.py` from `zipfile` + `sqlite3` + `json` +
`zstandard` + a tiny protobuf decoder.

### Sizes
AnkiWeb estimates 25,000 cards with years of history at about 25 MB of collection; its limits are 100 MB compressed
and 250 MB uncompressed, media excluded ([FAQ](https://docs.ankiweb.net/faqs/are-there-limits-on-file-sizes-on-ankiweb)).
Media dominates package size: a language deck with audio easily reaches hundreds of MB.

## 2. la-carte today (what an import lands in)
- **One deck per user, no decks, no tags.** `Note {type, fields: dict[str, str]}` with fixed types in
  `deck.NOTE_TYPES`:
  - `basic`: `front` and `back`, both required, duplicate key `front`;
  - `person`: `photo` URL, `name`, `description`;
  - `station`: made only by `add_network`.
- **Cards.** One `Card` per direction (one prompt field → the rest), each with its own FSRS state: `fsrs_state`,
  `step`, `stability`, `difficulty`, `due`, `last_review` (`models.py`). The state maps 1:1 onto py-fsrs `Card`
  (`Card.to_fsrs`).
- **Scheduling.** One global `fsrs.Scheduler(enable_fuzzing=False)`: default FSRS-6 parameters, retention 0.9,
  learning steps 1 m / 10 m, relearning 10 m. There are no per-user parameters. "New" = no `last_review`. New cards
  are never held back: the app shows them in steps of M (spec 021); there is no daily new-card cap.
- **Review history.** `ReviewLog` rows (`card_id`, `rating`, `reviewed_at`, optional `*_before` state) drive streak,
  history, "reviewed today", the at-risk ladder (spec 021), memory curves (035) and `review_history`. Rows can be
  inserted with old `reviewed_at`; the `*_before` columns are nullable (rows from before specs 021 and 038 already
  have nulls).
- **Suspend.** There is no suspend. The nearest thing is a card held by an open report (spec 015), which is not
  meant for this.
- **Text** is plain on both clients: iOS `Text` / `EvenText` with `String`, so no Markdown; web `{text}` in
  `CardText.svelte`, no `{@html}`. Newlines are kept.
- **Media.**
  - Only `person.photo`, a public http(s) URL loaded by the client (iOS `CardPhoto`; web CSP `img-src 'self' https:`).
  - The server stores no files, has no blob storage and no audio playback.
- **Duplicates.** `add_notes(skip_duplicates=True)`: type + key, trimmed and casefolded, against the whole deck and
  earlier notes of the call.
- **Uploads.**
  - There is no upload endpoint yet. `python-multipart` is in the lock (via `mcp`), but a raw
    `application/octet-stream` body needs nothing.
  - Dokploy's Traefik and uvicorn set no request body limit (`docs/deploy.md`; backlog #129 asks for one, which must
    leave room for this endpoint).
  - The container has no memory limit.
- **Privacy.** SQLCipher at rest (032). Logs and analytics are types-only (036). `/privacy` must match what is
  stored.
- **Performance** (measured 2026-12-15, Mac, in-memory SQLite, all cards in review):
  - `_candidates` loads every card and computes retrievability in Python on every `/cards/due` and `/stats` call.
  - 10k cards: 218 / 273 ms. 30k cards: 859 / 1009 ms.
  - The clients cap the Cards list at 500 notes.

## 3. Gap analysis
Severity:
- **blocker**: the MVP can't ship without handling it;
- **degrade**: import what we can and report the rest;
- **ignore**: drop it silently, or with a count only.

| # | Gap | Severity | Recommended handling |
|---|---|---|---|
| 1 | **Schedule continuity** (FSRS state vs SM-2) | blocker | Use `s` / `d` when present; else replay the revlog with `reschedule_card` (la-carte parameters); else `memory_state_from_sm2`; keep Anki's due dates. Require "Include scheduling information"; detect its absence and say so. MVP |
| 2 | **Modern format** (`anki21b`: zstd + protobuf, dummy `anki2`) | blocker | Read it: `zstandard` + a tiny protobuf decoder; never trust `collection.anki2` first. MVP |
| 3 | **Cloze** notes | degrade (MVP skips them); blocker for med / law users, who are mostly cloze | Phase 3: a `cloze` note type, one card per `cN`, blanks drawn by the clients (`[...]` / hint), the answer shown in place |
| 4 | **Multi-field and custom note types** | degrade | MVP: any type whose templates ask one field and answer one other becomes `basic` (other fields dropped and counted). Phase 3: extra answer fields (e.g. "example") as an optional `basic.extra` or a generic type |
| 5 | **Images and media hosting** | degrade (blocker for image decks: anatomy, maps, art) | MVP: strip and count; media-only fields skip the note. Phase 4: server media store (per-user quota, authenticated or unguessable URLs, deleted with the account, privacy page), images on the card face |
| 6 | **Audio** | degrade | Phase 4+ (no player anywhere today). Language decks lose pronunciation: say so in the preview |
| 7 | **Large collections** (10k–50k cards) | degrade, near blocker | The queue is O(n) Python per request (1 s at 30k). Fix before encouraging big imports (#151): an indexed due query, cached retrievability, or SQL-side ordering. Also the 500-note Cards cap, and "8,000 new" shown as one pool (no daily cap; owner question 3) |
| 8 | **HTML formatting** | degrade | Convert to plain text (line breaks kept, tags stripped, entities decoded), count it. Bold / colour / lists lost; tables become flat text |
| 9 | **Reverse cards** | maps cleanly | Anki template ord → direction `front → back` / `back → front`; keep only the directions Anki had |
| 10 | **Duplicates** | maps cleanly | Existing `add_notes` key rule; skip, never merge; re-import is idempotent. (Anki `guid` is not stored; phase 2 could store it to update notes on re-import) |
| 11 | **Review history and stats** | degrade (owner question 2) | MVP: used for the replay, not stored. Phase 2: insert `ReviewLog` rows (rating = ease, `reviewed_at` = id, skip ease 0), which brings years of streak, calendar and curves |
| 12 | **Suspended cards** | degrade (owner question 1) | MVP skips and counts them. Alternative: import them as normal cards. No suspend feature unless asked |
| 13 | **Buried cards** | ignore | Import as normal; burying is a one-day state |
| 14 | **Learning / relearning cards** | maps with loss | Import at step 0, due now (Anki's steps differ from la-carte's) |
| 15 | **Multiple decks and subdecks** | degrade | Merge into the one deck; the preview lists the decks; tell users to export only the decks they want. Phase 2: a deck picker in the preview |
| 16 | **Tags** (incl. `leech`, `marked`) | ignore | Count only. No tags in la-carte by design |
| 17 | **FSRS parameters / desired retention per preset** | ignore | la-carte has one parameter set; `s` / `d` carry over, and the next reviews follow la-carte's parameters. Per-user optimisation is a separate idea |
| 18 | **LaTeX / MathJax** | degrade | Keep the source text, count it. Rendering math is out of scope until asked |
| 19 | **Flags, leeches, card `reps` / `lapses`** | ignore | Not modelled (`lapses` is implied by the replay if history is imported) |
| 20 | **Upload size on Dokploy** | degrade | Stream to a temp file with a cap (`LA_CARTE_IMPORT_MAX_MB`, default 100); ask users to untick "Include media" (media isn't used in the MVP anyway). Keep the future Traefik body limit (#129) at or above it for this route |
| 21 | **Privacy** | blocker (rule) | Never store or log the file; delete the temp file in `finally`; counts-only analytics; one sentence on `/privacy`; same per-user scoping as everything else |
| 22 | **Where import happens** | design choice | MVP: web (`/app/settings/import`), since Anki and the file live on a computer. Phase 2: iOS Files picker / "Open in la carte" for `.apkg` (UTType + share), and an MCP `import_anki(url)` for agents (tool arguments can't carry a 50 MB file) |
| 23 | **Note creation order** | maps cleanly | `created_at` = Anki note id, so the new-card order and the Cards list follow Anki |
| 24 | **Very long fields** (paragraph answers) | degrade | Already handled by adaptive text (017 / 042); the preview shows samples so the user sees what they get |

## 4. Recommended phases
1. **MVP (spec 053)**
   - Web upload of `.apkg` / `.colpkg`, with a dry-run preview, then an all-or-nothing import.
   - Two-sided note types become `basic` with Anki's directions only, as plain text.
   - FSRS state kept: `s` / `d`, else replay, else SM-2. Anki's due dates kept.
   - Duplicates skipped.
   - Cloze, other types, media, tags, decks, suspended cards and review history are counted as skipped or dropped.
   - New dependency: `zstandard`.
   - Owners: api-engineer → web-engineer → code-reviewer → qa-validator.
2. **Phase 2** (#147, #151)
   - Queue performance for 10k+ decks (do this first if the owner's or friends' collections are large).
   - Review history import (if wanted).
   - iOS file import.
   - Deck picker.
   - MCP `import_anki(url)`.
   - Store the Anki `guid` to update notes on re-import (only if users re-import).
3. **Phase 3** (#148, #149): cloze note type; multi-field notes; CSV / plain-text import as a generic path.
4. **Phase 4** (#150): media (images, then audio) with server storage. The largest change; only if the owner's
   users need it.

## 5. Open questions for the owner
1. **Suspended cards**: skip them (draft) or import them as normal cards?
2. **Review history**: bring Anki's reviews into la-carte's streak, calendar and memory curves, or start fresh (draft)?
3. **Huge new-card pools**: import every never-studied card (draft), or offer "only cards I've studied"?
4. **Who is this for?** Your own collection (how many cards? cloze? images? audio?) or friends in early access?
   This decides whether phase 2 (performance) or phase 3/4 (cloze, media) comes next.
5. **Ship to the web only first** (draft), or does it need to be in the iOS app from day one?
6. **Validation sample**: could you export one tiny synthetic deck from desktop Anki once (both checkbox settings)?
   It lets QA confirm the reader against a real file, not only our synthetic fixtures.
