"""Synthetic Anki exports for the import tests (spec 053), built at test time: no binary is
committed. Standard library only, plus `zstandard` for `collection.anki21b`.

Schema 11 (`collection.anki2` / `.anki21`): DDL from Anki's
https://github.com/ankitects/anki/blob/main/rslib/src/storage/schema11.sql
Schema 18 (`collection.anki21b`): the same `col` / `notes` / `cards` / `revlog` tables plus
`notetypes` / `fields` / `templates` / `decks` (rslib/src/storage/upgrades/schema15_upgrade.sql),
whose config blobs are hand-encoded protobuf (proto/anki/notetypes.proto).
"""

import json
import sqlite3
import zipfile
from dataclasses import dataclass, field
from pathlib import Path

import zstandard

CRT = 1704081600  # the collection's creation: 2024-01-01 04:00 UTC (Anki day 0)
DAY = 86400
DUE_DAY = 1100  # 2027-01-05 04:00 UTC: Anki's due day of the review cards
REVIEWED_MS = 1767225600000  # 2026-01-01 00:00 UTC: the review history happens from here

SCHEMA_11 = """
CREATE TABLE col (
  id integer PRIMARY KEY, crt integer NOT NULL, mod integer NOT NULL, scm integer NOT NULL,
  ver integer NOT NULL, dty integer NOT NULL, usn integer NOT NULL, ls integer NOT NULL,
  conf text NOT NULL, models text NOT NULL, decks text NOT NULL, dconf text NOT NULL,
  tags text NOT NULL
);
CREATE TABLE notes (
  id integer PRIMARY KEY, guid text NOT NULL, mid integer NOT NULL, mod integer NOT NULL,
  usn integer NOT NULL, tags text NOT NULL, flds text NOT NULL, sfld integer NOT NULL,
  csum integer NOT NULL, flags integer NOT NULL, data text NOT NULL
);
CREATE TABLE cards (
  id integer PRIMARY KEY, nid integer NOT NULL, did integer NOT NULL, ord integer NOT NULL,
  mod integer NOT NULL, usn integer NOT NULL, type integer NOT NULL, queue integer NOT NULL,
  due integer NOT NULL, ivl integer NOT NULL, factor integer NOT NULL, reps integer NOT NULL,
  lapses integer NOT NULL, left integer NOT NULL, odue integer NOT NULL, odid integer NOT NULL,
  flags integer NOT NULL, data text NOT NULL
);
CREATE TABLE revlog (
  id integer PRIMARY KEY, cid integer NOT NULL, usn integer NOT NULL, ease integer NOT NULL,
  ivl integer NOT NULL, lastIvl integer NOT NULL, factor integer NOT NULL, time integer NOT NULL,
  type integer NOT NULL
);
CREATE TABLE graves (usn integer NOT NULL, oid integer NOT NULL, type integer NOT NULL);
"""

SCHEMA_18 = """
CREATE TABLE notetypes (
  id integer NOT NULL PRIMARY KEY, name text NOT NULL COLLATE unicase,
  mtime_secs integer NOT NULL, usn integer NOT NULL, config blob NOT NULL
);
CREATE UNIQUE INDEX idx_notetypes_name ON notetypes (name);
CREATE TABLE fields (
  ntid integer NOT NULL, ord integer NOT NULL, name text NOT NULL COLLATE unicase,
  config blob NOT NULL, PRIMARY KEY (ntid, ord)
) without rowid;
CREATE TABLE templates (
  ntid integer NOT NULL, ord integer NOT NULL, name text NOT NULL COLLATE unicase,
  mtime_secs integer NOT NULL, usn integer NOT NULL, config blob NOT NULL,
  PRIMARY KEY (ntid, ord)
) without rowid;
CREATE TABLE decks (
  id integer PRIMARY KEY NOT NULL, name text NOT NULL COLLATE unicase,
  mtime_secs integer NOT NULL, usn integer NOT NULL, common blob NOT NULL, kind blob NOT NULL
);
"""


@dataclass
class Model:
    id: int
    name: str
    fields: list[str]
    templates: list[tuple[str, str, str]]  # (name, question format, answer format)
    cloze: bool = False


def _answer(field_name: str) -> str:
    return "{{FrontSide}}<hr id=answer>{{" + field_name + "}}"


BASIC = Model(1, "Basic", ["Front", "Back"], [("Card 1", "{{Front}}", _answer("Back"))])
REVERSED = Model(
    2,
    "Basic (and reversed card)",
    ["Front", "Back"],
    [("Card 1", "{{Front}}", _answer("Back")), ("Card 2", "{{Back}}", _answer("Front"))],
)
VOCAB = Model(  # a custom type: asks Meaning, answers Word; Example is dropped
    3, "Vocab", ["Word", "Meaning", "Example"], [("Recall", "{{Meaning}}", _answer("Word"))]
)
TRIPLE = Model(  # answers two fields: not two-sided
    4,
    "Word and example",
    ["Word", "Meaning", "Example"],
    [("Card 1", "{{Word}}", "{{FrontSide}}<hr id=answer>{{Meaning}}<br>{{Example}}")],
)
CLOZE = Model(
    5,
    "Cloze",
    ["Text", "Back Extra"],
    [("Cloze", "{{cloze:Text}}", "{{cloze:Text}}<br>{{Back Extra}}")],
    cloze=True,
)


@dataclass
class NoteRow:
    id: int  # creation, epoch ms
    model: Model
    fields: list[str]
    tags: str = ""


@dataclass
class CardRow:
    id: int
    nid: int
    ord: int = 0
    type: int = 0  # 0 new, 1 learning, 2 review, 3 relearning
    queue: int = 0  # -1 suspended
    due: int = 0
    ivl: int = 0
    factor: int = 0
    did: int = 1
    data: str = ""
    odue: int = 0
    odid: int = 0


@dataclass
class ReviewRow:
    id: int  # epoch ms
    cid: int
    ease: int  # 1-4; 0 manual
    type: int = 1


@dataclass
class Deck:
    models: list[Model]
    notes: list[NoteRow] = field(default_factory=list)
    cards: list[CardRow] = field(default_factory=list)
    revlog: list[ReviewRow] = field(default_factory=list)


NOTE_MS = 1704200000000  # notes are created from 2024-01-02


def sample_deck() -> Deck:
    """The spec's content. Expected report: `SAMPLE_REPORT` in test_anki.py."""
    notes = [
        NoteRow(NOTE_MS + 1, BASIC, ["cat", "<b>chat</b>&nbsp;<br>cat [sound:cat.mp3]"], "animals"),
        NoteRow(NOTE_MS + 2, BASIC, ["dog", "chien"]),
        NoteRow(NOTE_MS + 3, REVERSED, ["red", "rouge"]),
        NoteRow(NOTE_MS + 4, VOCAB, ["courir", "to run", "I run every day."]),
        NoteRow(NOTE_MS + 5, TRIPLE, ["house", "maison", "A big house."]),
        NoteRow(NOTE_MS + 6, CLOZE, ["The {{c1::sun}} is a star.", ""]),
        NoteRow(NOTE_MS + 7, BASIC, ['<img src="apple.png">', "apple"]),
        NoteRow(NOTE_MS + 8, BASIC, ["moon", "lune"]),
        NoteRow(NOTE_MS + 9, BASIC, ["star", "<div><br></div>"]),
    ]
    learning_due = REVIEWED_MS // 1000 + 600
    cards = [
        CardRow(  # Anki FSRS state
            101, NOTE_MS + 1, type=2, queue=2, due=DUE_DAY, ivl=20, factor=2500,
            data=json.dumps({"s": 30.5, "d": 4.2, "dr": 0.9}),
        ),
        CardRow(102, NOTE_MS + 2, type=2, queue=2, due=DUE_DAY, ivl=9, factor=2500, did=2),
        CardRow(103, NOTE_MS + 3, ord=0, type=2, queue=2, due=DUE_DAY, ivl=40, factor=2300),
        CardRow(104, NOTE_MS + 3, ord=1, due=1),  # new
        CardRow(105, NOTE_MS + 4, type=1, queue=1, due=learning_due),  # learning
        CardRow(106, NOTE_MS + 5),
        CardRow(107, NOTE_MS + 6),
        CardRow(108, NOTE_MS + 7),
        CardRow(109, NOTE_MS + 8, type=2, queue=-1, due=DUE_DAY, ivl=5, factor=2500),  # suspended
        CardRow(110, NOTE_MS + 9),
    ]  # fmt: skip
    revlog = [
        ReviewRow(REVIEWED_MS, 101, 3, type=0),
        ReviewRow(REVIEWED_MS + 20 * DAY * 1000, 101, 3),
        ReviewRow(REVIEWED_MS + 1000, 102, 1, type=0),
        ReviewRow(REVIEWED_MS + DAY * 1000, 102, 3, type=0),
        ReviewRow(REVIEWED_MS + 4 * DAY * 1000, 102, 3),
        ReviewRow(REVIEWED_MS + 5 * DAY * 1000, 102, 0, type=4),  # manual: left out
        ReviewRow(REVIEWED_MS + 2000, 105, 1, type=0),
    ]
    return Deck([BASIC, REVERSED, VOCAB, TRIPLE, CLOZE], notes, cards, revlog)


def all_new_deck() -> Deck:
    """Exported without "Include scheduling information": every card new, no revlog."""
    deck = Deck([BASIC], [NoteRow(NOTE_MS + 1, BASIC, ["cat", "chat"])])
    deck.cards = [CardRow(101, NOTE_MS + 1)]
    return deck


def dummy_deck() -> Deck:
    """The dummy `collection.anki2` every modern export holds (Anki's exporting.ftl)."""
    text = "Please update to the latest Anki version, then import the .colpkg/.apkg file again."
    deck = Deck([BASIC], [NoteRow(NOTE_MS, BASIC, [text, ""])])
    deck.cards = [CardRow(1, NOTE_MS)]
    return deck


def big_deck(notes: int) -> Deck:
    """`notes` notes, half "Basic", half "Basic (and reversed card)" (1.5 cards per note), every
    card in review with 10 review entries."""
    deck = Deck([BASIC, REVERSED])
    card_id = 1
    for i in range(notes):
        nid = NOTE_MS + i
        model = BASIC if i % 2 == 0 else REVERSED
        deck.notes.append(NoteRow(nid, model, [f"word {i}", f"meaning {i}"]))
        for ord_ in range(len(model.templates)):
            deck.cards.append(
                CardRow(card_id, nid, ord_, type=2, queue=2, due=DUE_DAY, ivl=30, factor=2500)
            )
            deck.revlog += [
                ReviewRow(REVIEWED_MS + card_id * 100_000 + k, card_id, 3) for k in range(10)
            ]
            card_id += 1
    return deck


# --- Writing ------------------------------------------------------------------------------------


def _unicase(a: str, b: str) -> int:
    a, b = a.casefold(), b.casefold()
    return (a > b) - (a < b)


def _varint(number: int) -> bytes:
    out = bytearray()
    while True:
        byte, number = number & 0x7F, number >> 7
        out.append(byte | (0x80 if number else 0))
        if not number:
            return bytes(out)


def _proto_text(number: int, text: str) -> bytes:
    data = text.encode()
    return _varint(number << 3 | 2) + _varint(len(data)) + data


def _model_json(model: Model) -> dict:
    return {
        "id": model.id,
        "name": model.name,
        "type": 1 if model.cloze else 0,
        "flds": [{"name": name, "ord": i} for i, name in enumerate(model.fields)],
        "tmpls": [
            {"name": name, "ord": i, "qfmt": q, "afmt": a}
            for i, (name, q, a) in enumerate(model.templates)
        ],
    }


def write_collection(path: Path, deck: Deck, schema: int = 11) -> Path:
    db = sqlite3.connect(path)
    db.create_collation("unicase", _unicase)
    db.executescript(SCHEMA_11)
    models = {} if schema == 18 else {str(m.id): _model_json(m) for m in deck.models}
    decks = (
        {}
        if schema == 18
        else {"1": {"id": 1, "name": "Default"}, "2": {"id": 2, "name": "French"}}
    )
    db.execute(
        "INSERT INTO col VALUES (1, ?, 0, 0, ?, 0, 0, 0, '{}', ?, ?, '{}', '{}')",
        (CRT, schema, json.dumps(models) if models else "", json.dumps(decks) if decks else ""),
    )
    if schema == 18:
        db.executescript(SCHEMA_18)
        for m in deck.models:
            kind = _varint(1 << 3 | 0) + _varint(1) if m.cloze else b""
            db.execute("INSERT INTO notetypes VALUES (?, ?, 0, 0, ?)", (m.id, m.name, kind))
            for i, name in enumerate(m.fields):
                db.execute("INSERT INTO fields VALUES (?, ?, ?, ?)", (m.id, i, name, b""))
            for i, (name, q, a) in enumerate(m.templates):
                config = _proto_text(1, q) + _proto_text(2, a) + b"\x18\x00"  # + a varint field 3
                db.execute(
                    "INSERT INTO templates VALUES (?, ?, ?, 0, 0, ?)", (m.id, i, name, config)
                )
        db.execute("INSERT INTO decks VALUES (1, 'Default', 0, 0, x'', x'')")
        db.execute("INSERT INTO decks VALUES (2, 'French', 0, 0, x'', x'')")
    db.executemany(
        "INSERT INTO notes VALUES (?, ?, ?, 0, 0, ?, ?, ?, 0, 0, '')",
        [
            (n.id, f"guid{n.id}", n.model.id, n.tags, "\x1f".join(n.fields), n.fields[0])
            for n in deck.notes
        ],
    )
    db.executemany(
        "INSERT INTO cards VALUES (?, ?, ?, ?, 0, 0, ?, ?, ?, ?, ?, 0, 0, 0, ?, ?, 0, ?)",
        [
            (
                c.id,
                c.nid,
                c.did,
                c.ord,
                c.type,
                c.queue,
                c.due,
                c.ivl,
                c.factor,
                c.odue,
                c.odid,
                c.data,
            )
            for c in deck.cards
        ],  # fmt: skip
    )
    db.executemany(
        "INSERT INTO revlog VALUES (?, ?, 0, ?, 0, 0, 0, 1000, ?)",
        [(r.id, r.cid, r.ease, r.type) for r in deck.revlog],
    )
    db.commit()
    db.close()
    return path


def package(path: Path, deck: Deck, fmt: str = "anki2") -> Path:
    """An `.apkg` of `deck` as `collection.<fmt>`. `anki21b` is a modern export: zstd schema-18
    collection, `meta` (version 3), a zstd empty media map, and the dummy `collection.anki2`."""
    work = path.parent / f"{path.stem}-work"
    work.mkdir(exist_ok=True)
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as archive:
        if fmt == "anki21b":
            sqlite_file = write_collection(work / "anki21b.sqlite", deck, schema=18)
            stream = zstandard.ZstdCompressor().compressobj()  # no content size in the frame
            compressed = stream.compress(sqlite_file.read_bytes()) + stream.flush()
            archive.writestr("collection.anki21b", compressed)
            dummy = write_collection(work / "dummy.sqlite", dummy_deck())
            archive.write(dummy, "collection.anki2")
            archive.writestr("meta", b"\x08\x03")
            archive.writestr("media", zstandard.ZstdCompressor().compress(b""))
        else:
            archive.write(write_collection(work / f"{fmt}.sqlite", deck), f"collection.{fmt}")
            archive.writestr("media", "{}")
    return path
