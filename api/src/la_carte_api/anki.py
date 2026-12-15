"""Reading Anki exports (spec 053): `.apkg` / `.colpkg` -> plain Python data. No FastAPI, no
la-carte models: `deck.import_anki` decides what comes over.

Formats (docs/research/anki-migration.md section 1): a zip holding `collection.anki21b` (zstd
SQLite, schema 18, current Anki's default), else `collection.anki21`, else `collection.anki2`
(plain SQLite, schema 11). Every modern export also holds a dummy `collection.anki2`, so the
order matters. The `anki` PyPI package (AGPL) is not used.

The uploaded file is personal data: nothing here logs or keeps any of its content.
"""

import html
import json
import math
import re
import sqlite3
import zipfile
import zlib
from collections.abc import Sequence
from dataclasses import dataclass, field
from pathlib import Path
from typing import BinaryIO

import zstandard

FORMATS = ("anki21b", "anki21", "anki2")  # read order
NOT_ANKI = "This is not an Anki export (.apkg or .colpkg)."
UNREADABLE = "This Anki export could not be read. Export it again from Anki."
NEEDS_NEWER = (
    "This file needs a newer reader. In Anki, export again with “Support older Anki versions” "
    "ticked."
)
# The one note of the dummy `collection.anki2` every modern export holds (exporting.ftl).
_DUMMY_NOTE = "please update to the latest anki version"
_CHUNK = 1 << 20

# Card `type` and `queue` values (docs/research/anki-migration.md, "Card states").
NEW, LEARNING, REVIEW, RELEARNING = 0, 1, 2, 3
SUSPENDED = -1


class NotAnkiExport(ValueError):
    """The file can't be imported; the message is for the user (422)."""


class TooLarge(ValueError):
    """The unpacked collection is over the limit (413)."""


@dataclass(frozen=True, slots=True)
class NoteType:
    id: int
    name: str
    cloze: bool
    fields: tuple[str, ...]  # by `ord`
    templates: tuple[tuple[int, str, str], ...]  # (ord, question format, answer format)


@dataclass(frozen=True, slots=True)
class Note:
    id: int  # creation time, epoch ms
    mid: int  # note type
    tags: str
    fields: tuple[str, ...]  # HTML


@dataclass(frozen=True, slots=True)
class Card:
    id: int
    nid: int
    did: int
    ord: int
    type: int
    queue: int
    due: int
    ivl: int
    factor: int
    odue: int
    odid: int
    data: dict


@dataclass(frozen=True, slots=True)
class Review:
    at_ms: int  # revlog id
    ease: int  # 1-4; 0 = manual / rescheduled entry


@dataclass(slots=True)
class Collection:
    format: str  # one of FORMATS
    crt: int | None  # collection creation, epoch seconds: review `due` days count from it
    note_types: dict[int, NoteType]
    notes: list[Note]
    cards: list[Card]
    revlog: dict[int, list[Review]] = field(default_factory=dict)  # card id -> oldest first


# --- Package --------------------------------------------------------------------------------------


def read(package: Path, workdir: Path, max_bytes: int) -> Collection:
    """The collection inside an export. `workdir` receives the unpacked SQLite file (the caller
    deletes it); over `max_bytes` unpacked -> `TooLarge`; not an export -> `NotAnkiExport`."""
    try:
        archive = zipfile.ZipFile(package)
    except (zipfile.BadZipFile, OSError):
        raise NotAnkiExport(NOT_ANKI) from None
    with archive:
        names = set(archive.namelist())
        fmt = next((f for f in FORMATS if f"collection.{f}" in names), None)
        if fmt is None:
            raise NotAnkiExport(NOT_ANKI)
        target = workdir / "collection.sqlite"
        try:
            with archive.open(f"collection.{fmt}") as source, target.open("wb") as sink:
                if fmt == "anki21b":
                    # A stream reader: Anki may write frames without a content size.
                    dctx = zstandard.ZstdDecompressor()
                    with dctx.stream_reader(source, read_across_frames=True) as unpacked:
                        _copy(unpacked, sink, max_bytes)
                else:
                    _copy(source, sink, max_bytes)
        except (
            zipfile.BadZipFile,
            zstandard.ZstdError,
            OSError,
            EOFError,
            zlib.error,  # a corrupt deflate member
            RuntimeError,  # an encrypted member
            NotImplementedError,  # an unsupported compression method
        ):
            raise NotAnkiExport(UNREADABLE) from None
    collection = _read_sqlite(target, fmt)
    if fmt == "anki2" and _is_dummy(collection):
        raise NotAnkiExport(NEEDS_NEWER)
    return collection


def _copy(source: BinaryIO, sink: BinaryIO, max_bytes: int) -> None:
    size = 0
    while chunk := source.read(_CHUNK):
        size += len(chunk)
        if size > max_bytes:
            raise TooLarge(max_bytes)
        sink.write(chunk)


def _is_dummy(collection: Collection) -> bool:
    """The "Please update to the latest Anki version" collection: its package held no newer one."""
    notes = collection.notes
    return len(notes) == 1 and _DUMMY_NOTE in "\n".join(notes[0].fields).casefold()


# --- SQLite ---------------------------------------------------------------------------------------


def _unicase(a: str, b: str) -> int:
    a, b = a.casefold(), b.casefold()
    return (a > b) - (a < b)


def _read_sqlite(path: Path, fmt: str) -> Collection:
    try:
        db = sqlite3.connect(path)
    except sqlite3.Error:
        raise NotAnkiExport(UNREADABLE) from None
    try:
        # The file is untrusted: no schema-embedded SQL functions, no writes, no defensive-mode
        # escapes (writable_schema, corrupting the file through PRAGMAs).
        db.setconfig(sqlite3.SQLITE_DBCONFIG_DEFENSIVE, True)
        db.execute("PRAGMA trusted_schema=OFF")
        db.execute("PRAGMA query_only=ON")
        # Schema-18 name columns declare `COLLATE unicase` (research doc: unverified that a query
        # needs it; registering it is harmless).
        db.create_collation("unicase", _unicase)
        tables = {row[0] for row in db.execute("SELECT name FROM sqlite_master WHERE type='table'")}
        if not {"notes", "cards"} <= tables:
            raise NotAnkiExport(NOT_ANKI)
        note_types = _note_types_18(db) if "notetypes" in tables else _note_types_11(db)
        return Collection(
            format=fmt,
            crt=_crt(db) if "col" in tables else None,
            note_types=note_types,
            notes=_notes(db),
            cards=_cards(db),
            revlog=_revlog(db) if "revlog" in tables else {},
        )
    except (sqlite3.Error, ValueError, TypeError, KeyError, IndexError, AttributeError) as error:
        if isinstance(error, NotAnkiExport):
            raise
        raise NotAnkiExport(UNREADABLE) from None
    finally:
        db.close()


def _crt(db: sqlite3.Connection) -> int | None:
    row = db.execute("SELECT crt FROM col LIMIT 1").fetchone()
    return int(row[0]) if row and row[0] else None


def _note_types_11(db: sqlite3.Connection) -> dict[int, NoteType]:
    """Schema 11: note types are JSON in `col.models`."""
    row = db.execute("SELECT models FROM col LIMIT 1").fetchone()
    models = json.loads(row[0]) if row and row[0] else {}
    types: dict[int, NoteType] = {}
    for model in models.values():
        fields = sorted(model.get("flds") or [], key=lambda f: f.get("ord", 0))
        templates = sorted(model.get("tmpls") or [], key=lambda t: t.get("ord", 0))
        nt = NoteType(
            id=int(model["id"]),
            name=str(model.get("name", "")),
            cloze=model.get("type") == 1,
            fields=tuple(str(f.get("name", "")) for f in fields),
            templates=tuple(
                (int(t.get("ord", i)), str(t.get("qfmt", "")), str(t.get("afmt", "")))
                for i, t in enumerate(templates)
            ),
        )
        types[nt.id] = nt
    return types


def _note_types_18(db: sqlite3.Connection) -> dict[int, NoteType]:
    """Schema 18: `notetypes` / `fields` / `templates` tables; the note type kind and template
    formats sit in protobuf config blobs (notetypes.proto: `Notetype.Config.kind` = 1,
    `Template.Config.q_format` = 1, `a_format` = 2)."""
    fields: dict[int, list[str]] = {}
    for ntid, name in db.execute("SELECT ntid, name FROM fields ORDER BY ntid, ord"):
        fields.setdefault(ntid, []).append(str(name))
    templates: dict[int, list[tuple[int, str, str]]] = {}
    for ntid, ord_, config in db.execute(
        "SELECT ntid, ord, config FROM templates ORDER BY ntid, ord"
    ):
        values = protobuf_fields(config or b"")
        templates.setdefault(ntid, []).append((ord_, _text(values, 1), _text(values, 2)))
    types: dict[int, NoteType] = {}
    for ntid, name, config in db.execute("SELECT id, name, config FROM notetypes"):
        kind = protobuf_fields(config or b"").get(1, [0])[0]
        types[ntid] = NoteType(
            id=ntid,
            name=str(name),
            cloze=kind == 1,
            fields=tuple(fields.get(ntid, [])),
            templates=tuple(templates.get(ntid, [])),
        )
    return types


def _notes(db: sqlite3.Connection) -> list[Note]:
    rows = db.execute("SELECT id, mid, tags, flds FROM notes ORDER BY id")
    return [
        Note(nid, mid, tags or "", tuple((flds or "").split("\x1f")))
        for nid, mid, tags, flds in rows
    ]


def _cards(db: sqlite3.Connection) -> list[Card]:
    rows = db.execute(
        "SELECT id, nid, did, ord, type, queue, due, ivl, factor, odue, odid, data FROM cards "
        "ORDER BY nid, ord"
    )
    return [Card(*row[:11], data=_card_data(row[11])) for row in rows]


def _card_data(raw: object) -> dict:
    """`cards.data` JSON (FSRS `s`, `d`, `lrt`, ...); anything unreadable is no data."""
    try:
        data = json.loads(raw) if isinstance(raw, str | bytes) and raw else {}
    except ValueError:
        return {}
    return data if isinstance(data, dict) else {}


def _revlog(db: sqlite3.Connection) -> dict[int, list[Review]]:
    revlog: dict[int, list[Review]] = {}
    for cid, rid, ease in db.execute("SELECT cid, id, ease FROM revlog ORDER BY cid, id"):
        revlog.setdefault(cid, []).append(Review(rid, ease))
    return revlog


# --- Protobuf (the few config values we need; no protobuf dependency) ----------------------------


def protobuf_fields(blob: bytes) -> dict[int, list[int | bytes]]:
    """A message's fields by number: varints as int, length-delimited as bytes; fixed-size ones
    are skipped over. Truncated input raises IndexError / ValueError."""
    values: dict[int, list[int | bytes]] = {}
    i = 0
    while i < len(blob):
        key, i = _varint(blob, i)
        number, wire = key >> 3, key & 7
        value: int | bytes
        if wire == 0:
            value, i = _varint(blob, i)
        elif wire == 2:
            size, i = _varint(blob, i)
            value, i = blob[i : i + size], i + size
            if i > len(blob):
                raise ValueError("truncated protobuf")
        elif wire in (1, 5):
            i += 8 if wire == 1 else 4
            continue
        else:
            raise ValueError(f"unsupported protobuf wire type {wire}")
        values.setdefault(number, []).append(value)
    return values


def _varint(blob: bytes, i: int) -> tuple[int, int]:
    result = shift = 0
    while True:
        byte = blob[i]
        i += 1
        result |= (byte & 0x7F) << shift
        if byte < 0x80:
            return result, i
        shift += 7


def _text(values: dict[int, list[int | bytes]], number: int) -> str:
    value = values.get(number, [b""])[0]
    return value.decode("utf-8", "replace") if isinstance(value, bytes) else ""


# --- Note types: which ones are two-sided ---------------------------------------------------------

_REF = re.compile(r"\{\{([^{}]*)\}\}")


@dataclass(frozen=True, slots=True)
class TwoSided:
    """A note type that asks one field and answers one other (spec 053 decision 4)."""

    front: int  # field index: the field the lowest template asks
    back: int
    asks_front: dict[int, bool]  # template ord -> asks `front` (else asks `back`)


def _refs(template: str, fields: Sequence[str]) -> list[tuple[tuple[str, ...], str]]:
    """(filters, field) of every field replacement; sections `{{#F}}` `{{^F}}` `{{/F}}`, comments
    and special names (`FrontSide`, `Tags`, ...) are left out."""
    refs = []
    for inner in _REF.findall(template):
        inner = inner.strip()
        if not inner or inner[0] in "#^/!":
            continue
        *filters, name = (part.strip() for part in inner.split(":"))
        if name in fields:
            refs.append((tuple(f.split(" ")[0] for f in filters), name))
    return refs


def is_cloze(note_type: NoteType) -> bool:
    return note_type.cloze or any(
        "cloze" in filters
        for _, question, answer in note_type.templates
        for filters, _ in _refs(question + answer, note_type.fields)
    )


def two_sided(note_type: NoteType) -> TwoSided | None:
    """How the type maps to `front` / `back`, or None (cloze, or a template that doesn't ask
    exactly one field and answer exactly one other, the same pair for every template).

    A `{{type:F}}` in the question is the typing box, not a shown field; in the answer it shows
    F. The answer is the fields the answer side shows that the question doesn't."""
    if is_cloze(note_type) or not note_type.templates:
        return None
    pair: set[str] | None = None
    asks: dict[int, str] = {}
    for ord_, question, answer in note_type.templates:
        asked = {
            name for filters, name in _refs(question, note_type.fields) if "type" not in filters
        }
        shown = {name for _, name in _refs(answer, note_type.fields)} - asked
        if len(asked) != 1 or len(shown) != 1 or (pair is not None and asked | shown != pair):
            return None
        pair = asked | shown
        asks[ord_] = next(iter(asked))
    front = asks[min(asks)]
    (back,) = (pair or set()) - {front}
    return TwoSided(
        front=note_type.fields.index(front),
        back=note_type.fields.index(back),
        asks_front={ord_: name == front for ord_, name in asks.items()},
    )


# --- Field text -----------------------------------------------------------------------------------

_HIDDEN = re.compile(r"<(script|style)\b.*?</\1\s*>|<!--.*?-->", re.S | re.I)
_SOUND = re.compile(r"\[sound:[^\]]*\]")
_IMG = re.compile(r"<img\b[^>]*>", re.I)
_MATH = re.compile(
    r"\\\(.*?\\\)|\\\[.*?\\\]|\[latex\].*?\[/latex\]|\[\$\$?\].*?\[/\$\$?\]", re.S | re.I
)
_BREAK = re.compile(r"<br\b[^>]*>", re.I)
_BLOCK = re.compile(r"</?(?:div|p|li)\b[^>]*>", re.I)
_FORMATTING = re.compile(r"</?(?!(?:br|div|p|img)\b)[a-z]", re.I)  # any other tag
_TAG = re.compile(r"</?[a-z][^>]*>", re.I)
_BLANK_RUNS = re.compile(r"\n{3,}")


@dataclass(frozen=True, slots=True)
class Plain:
    text: str
    images: int
    audio: int
    math: bool
    formatting: bool  # HTML other than line breaks was simplified away


def plain_text(field_html: str) -> Plain:
    """A field reduced to plain text (spec 053 decision 5): `<br>` and block tags (`div`, `p`,
    `li`) become line breaks, other tags go, entities are decoded, `[sound:…]` and `<img>` are
    removed and counted, math is kept as source; lines trimmed, blank runs collapsed."""
    text = _HIDDEN.sub("", field_html)
    audio = len(_SOUND.findall(text))
    text = _SOUND.sub("", text)
    images = len(_IMG.findall(text))
    text = _IMG.sub("", text)
    formatting = bool(_FORMATTING.search(text))
    math_found = bool(_MATH.search(text))
    text = _BREAK.sub("\n", text)
    text = re.sub("\x00+", "\n", _BLOCK.sub("\x00", text.replace("\x00", "")))  # edges merge
    text = html.unescape(_TAG.sub("", text))
    text = "\n".join(line.strip() for line in text.splitlines())
    text = _BLANK_RUNS.sub("\n\n", text).strip()
    return Plain(text, images, audio, math_found, formatting)


# --- Memory state without history ---------------------------------------------------------------


def memory_state_from_sm2(
    ease: float, interval: float, parameters: Sequence[float], retention: float, s_min: float
) -> tuple[float, float]:
    """(stability, difficulty) of an SM-2 card from its ease and interval (days), as fsrs-rs
    `FSRS::memory_state_from_sm2` derives it (what Anki uses when FSRS is turned on over an
    incomplete history):
    https://github.com/open-spaced-repetition/fsrs-rs/blob/main/src/inference.rs

    Stability: the S at which recall after `interval` days is `retention` (FSRS-6 forgetting
    curve, decay w20). Difficulty: the D whose "Good" stability increase equals the ease."""
    w = parameters
    decay = -w[20]
    factor = 0.9 ** (1 / decay) - 1
    stability = max(interval, s_min) * factor / (retention ** (1 / decay) - 1)
    growth = math.exp(w[8]) * stability ** -w[9] * math.expm1((1 - retention) * w[10])
    difficulty = 11 - (ease - 1) / growth
    return stability, min(max(difficulty, 1.0), 10.0)
