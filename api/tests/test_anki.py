"""Spec 053a: importing an Anki export (AC numbers in comments). Fixtures are built at test time
by `anki_fixture.py`; every text is synthetic."""

import logging
import tempfile
import time
import zipfile
from datetime import UTC, datetime, timedelta

import fsrs
import pytest
from anki_fixture import (
    CRT,
    DAY,
    DUE_DAY,
    NOTE_MS,
    REVIEWED_MS,
    CardRow,
    all_new_deck,
    big_deck,
    dummy_deck,
    package,
    sample_deck,
    write_collection,
)
from conftest import USER, add_user, bearer, token_for
from fastapi.testclient import TestClient
from sqlmodel import select

from la_carte_api import anki, deck
from la_carte_api.app import create_app
from la_carte_api.config import Settings
from la_carte_api.models import Card, Note, NoteCreate, NoteType

NOW = datetime(2026, 12, 1, 12, tzinfo=UTC)
OCTET = {"Content-Type": "application/octet-stream"}
ANKI_DUE = datetime.fromtimestamp(CRT + DUE_DAY * DAY, UTC)


def _ms(ms: int) -> datetime:
    return datetime.fromtimestamp(ms / 1000, UTC)


SAMPLE_REPORT = {
    "scheduling_included": True,
    "notes": {"found": 9, "imported": 4, "duplicates": 0, "skipped": 5},
    "cards": {"found": 10, "imported": 5, "duplicates": 0, "skipped": 5},
    "skipped": [
        {"reason": "cloze", "notes": 1, "cards": 1},
        {"reason": "unsupported_note_type", "notes": 1, "cards": 1},
        {"reason": "media_only", "notes": 1, "cards": 1},
        {"reason": "empty_field", "notes": 1, "cards": 1},
        {"reason": "suspended", "notes": 1, "cards": 1},
    ],
    "note_types": [
        {"name": "Basic", "notes": 5, "imported": True, "front": "Front", "back": "Back",
         "dropped_fields": []},
        {"name": "Basic (and reversed card)", "notes": 1, "imported": True, "front": "Front",
         "back": "Back", "dropped_fields": []},
        {"name": "Cloze", "notes": 1, "imported": False, "front": None, "back": None,
         "dropped_fields": []},
        {"name": "Vocab", "notes": 1, "imported": True, "front": "Meaning", "back": "Word",
         "dropped_fields": ["Example"]},
        {"name": "Word and example", "notes": 1, "imported": False, "front": None, "back": None,
         "dropped_fields": []},
    ],
    "dropped": {"images": 0, "audio": 1, "math": 0, "formatting": 1, "fields": 1, "tags": 1,
                "decks": 2},
    "scheduling": {"fsrs": 1, "replayed": 2, "sm2": 1, "new": 1},
    "samples": [
        {"front": "cat", "back": "chat\ncat", "directions": ["front -> back"]},
        {"front": "dog", "back": "chien", "directions": ["front -> back"]},
        {"front": "red", "back": "rouge", "directions": ["front -> back", "back -> front"]},
        {"front": "to run", "back": "courir", "directions": ["front -> back"]},
    ],
}  # fmt: skip


@pytest.fixture
def make(tmp_path):
    """Builds a package of a deck: make(deck, fmt) -> its bytes."""

    def build(anki_deck=None, fmt: str = "anki2") -> bytes:
        path = tmp_path / f"deck-{fmt}-{len(list(tmp_path.iterdir()))}.apkg"
        return package(path, anki_deck or sample_deck(), fmt).read_bytes()

    return build


def _read(tmp_path, data: bytes) -> anki.Collection:
    upload = tmp_path / "upload.apkg"
    upload.write_bytes(data)
    work = tmp_path / "work"
    work.mkdir(exist_ok=True)
    return anki.read(upload, work, 50 * 1024 * 1024)


def _report(session, tmp_path, data: bytes, dry_run: bool = True) -> dict:
    collection = _read(tmp_path, data)
    return deck.import_anki(session, USER, collection, dry_run, NOW).model_dump(mode="json")


def _without(report: dict, *keys: str) -> dict:
    return {key: value for key, value in report.items() if key not in keys}


def _cards(session) -> dict[tuple[str, str], Card]:
    """Imported cards by (front, direction)."""
    rows = session.exec(select(Card, Note).where(Card.note_id == Note.id)).all()
    return {(note.fields["front"], deck._show(deck._way_of(card))): card for card, note in rows}


# --- Field text, note types, protobuf, SM-2 -------------------------------------------------------


@pytest.mark.parametrize(
    "field, text",
    [
        ("<b>chat</b>&nbsp;<br>cat [sound:cat.mp3]", "chat\ncat"),  # AC 5
        ("<div>one</div><div>two</div>", "one\ntwo"),
        ("<div>one</div><div><br></div><div>two</div>", "one\n\ntwo"),
        ("a<br><br><br><br>b", "a\n\nb"),
        ("<ul><li>x</li><li>y</li></ul>", "x\ny"),
        ("&lt;tag&gt; &amp; more", "<tag> & more"),
        ("\\(x^2\\) and [latex]y[/latex]", "\\(x^2\\) and [latex]y[/latex]"),
        ("<style>p{}</style>kept<!-- hidden -->", "kept"),
    ],
)
def test_plain_text(field, text):
    assert anki.plain_text(field).text == text


def test_plain_text_counts_what_it_drops():
    plain = anki.plain_text('<i>x</i> <img src="a.png"> [sound:a.mp3][sound:b.mp3] \\(y\\)')
    assert (plain.images, plain.audio, plain.math, plain.formatting) == (1, 2, True, True)
    assert not anki.plain_text("<div>a</div><br>b").formatting  # line breaks only


def _type(templates, fields=("Front", "Back"), cloze=False) -> anki.NoteType:
    return anki.NoteType(
        1, "t", cloze, tuple(fields), tuple((i, q, a) for i, (q, a) in enumerate(templates))
    )


def test_two_sided_note_types():
    basic = anki.two_sided(_type([("{{Front}}", "{{FrontSide}}<hr id=answer>{{Back}}")]))
    assert basic == anki.TwoSided(front=0, back=1, asks_front={0: True})
    reversed_ = _type(
        [("{{Front}}", "{{FrontSide}}<hr>{{Back}}"), ("{{Back}}", "{{FrontSide}}<hr>{{Front}}")]
    )
    assert anki.two_sided(reversed_) == anki.TwoSided(0, 1, {0: True, 1: False})
    optional = _type(  # "Basic (optional reversed card)": the section field isn't asked
        [
            ("{{Front}}", "{{FrontSide}}<hr>{{Back}}"),
            ("{{#Add Reverse}}{{Back}}{{/Add Reverse}}", "{{FrontSide}}<hr>{{Front}}"),
        ],
        fields=("Front", "Back", "Add Reverse"),
    )
    assert anki.two_sided(optional) == anki.TwoSided(0, 1, {0: True, 1: False})
    typed = _type([("{{Front}}\n\n{{type:Back}}", "{{Front}}<hr id=answer>{{type:Back}}")])
    assert anki.two_sided(typed) == anki.TwoSided(0, 1, {0: True})
    asks_second = _type([("{{ Back }}", "{{FrontSide}}<hr>{{Front}}")])
    assert anki.two_sided(asks_second) == anki.TwoSided(1, 0, {0: True})

    two_answers = _type([("{{A}}", "{{B}}<br>{{C}}")], fields=("A", "B", "C"))
    other_pair = _type([("{{A}}", "{{B}}"), ("{{A}}", "{{C}}")], fields=("A", "B", "C"))
    cloze_filter = _type([("{{cloze:Front}}", "{{cloze:Front}}{{Back}}")])
    for note_type in (two_answers, other_pair, cloze_filter, _type([]), _type([], cloze=True)):
        assert anki.two_sided(note_type) is None
    assert anki.is_cloze(cloze_filter)


def test_protobuf_fields():
    blob = b"\x08\x01" + b"\x12\x03abc" + b"\x1d\x00\x00\x00\x00" + b"\x20\xac\x02"
    assert anki.protobuf_fields(blob) == {1: [1], 2: [b"abc"], 4: [300]}
    with pytest.raises((IndexError, ValueError)):
        anki.protobuf_fields(b"\x12\x05ab")


# fsrs-rs v6 DEFAULT_PARAMETERS (also py-fsrs 6's defaults, which the scheduler uses).
FSRS6_DEFAULTS = (
    0.212, 1.2931, 2.3065, 8.2956, 6.4133, 0.8334, 3.0194, 0.001, 1.8722, 0.1666, 0.796,
    1.4835, 0.0614, 0.2629, 1.6483, 0.6014, 1.8729, 0.5425, 0.0912, 0.0658, 0.1542,
)  # fmt: skip


def test_memory_state_from_sm2():
    assert tuple(deck._scheduler.parameters) == FSRS6_DEFAULTS
    w = FSRS6_DEFAULTS
    stability, difficulty = anki.memory_state_from_sm2(2.5, 10, w, 0.9, 0.001)
    assert stability == pytest.approx(10)  # retention 0.9: recall 90% after the interval
    # By hand, fsrs-rs v6 inference.rs: growth = e^w8 * S^-w9 * (e^((1 - 0.9) * w10) - 1)
    # = 6.5022 * 10^-0.1666 (0.6816) * (e^0.0796 - 1) (0.08285) = 0.3672;
    # D = 11 - (ease - 1) / growth = 11 - 1.5 / 0.3672 = 6.914.
    assert difficulty == pytest.approx(6.914, abs=1e-3)
    easier, _ = anki.memory_state_from_sm2(2.5, 10, w, 0.8, 0.001)
    assert easier < stability
    _, harder = anki.memory_state_from_sm2(1.3, 10, w, 0.9, 0.001)
    assert harder > difficulty  # a lower ease is a harder card


# --- Report ---------------------------------------------------------------------------------------


@pytest.mark.parametrize("fmt", ["anki2", "anki21", "anki21b"])
def test_dry_run_report_is_the_same_for_every_format(session, tmp_path, make, fmt):
    """AC 1, 2: same report for a legacy and a modern package; nothing written."""
    report = _report(session, tmp_path, make(fmt=fmt))
    assert report["format"] == fmt and report["dry_run"] is True
    assert _without(report, "format", "dry_run") == SAMPLE_REPORT
    assert session.exec(select(Note)).all() == []


def test_a_card_without_its_note_is_not_counted(session, tmp_path, make):
    """A broken collection's orphan card stays out of every count: found = imported +
    duplicates + skipped still holds."""
    anki_deck = sample_deck()
    anki_deck.cards.append(CardRow(999, nid=1))  # no note 1
    report = _report(session, tmp_path, make(anki_deck))
    assert _without(report, "format", "dry_run") == SAMPLE_REPORT
    cards = report["cards"]
    assert cards["found"] == cards["imported"] + cards["duplicates"] + cards["skipped"]


def test_modern_package_never_reads_the_dummy(session, tmp_path, make):
    """AC 19: `collection.anki21b` wins over the dummy `collection.anki2`."""
    collection = _read(tmp_path, make(fmt="anki21b"))
    assert collection.format == "anki21b"
    assert len(collection.notes) == 9


def test_dummy_only_package_asks_for_an_older_format_export(tmp_path, make):
    """Coordinator AC: only the "Please update" dummy -> 422 with the design notes' message."""
    with pytest.raises(anki.NotAnkiExport, match="Support older Anki versions"):
        _read(tmp_path, make(dummy_deck()))


def test_scheduling_included(session, tmp_path, make):
    """AC 19: all new and no revlog -> false; any revlog row or non-new card -> true."""
    single = _report(session, tmp_path, make(all_new_deck()))
    assert single["scheduling_included"] is False
    assert single["dropped"]["decks"] == 0  # one deck: nothing merged
    learned = all_new_deck()
    learned.cards[0].type, learned.cards[0].ivl = 2, 3
    assert _report(session, tmp_path, make(learned))["scheduling_included"] is True


# --- Import -------------------------------------------------------------------------------------


def test_import_adds_basic_notes_with_anki_directions(session, tmp_path, make):
    """AC 3, 9: one basic note per importable note, with only the directions it had in Anki."""
    report = _report(session, tmp_path, make(fmt="anki21b"), dry_run=False)
    assert report["samples"] == [] and report["notes"]["imported"] == 4
    notes = {n.fields["front"]: n for n in session.exec(select(Note)).all()}
    assert {front: note.fields["back"] for front, note in notes.items()} == {
        "cat": "chat\ncat",
        "dog": "chien",
        "red": "rouge",
        "to run": "courir",
    }
    assert all(note.type == NoteType.basic for note in notes.values())
    assert set(_cards(session)) == {
        ("cat", "front -> back"),
        ("dog", "front -> back"),
        ("red", "front -> back"),
        ("red", "back -> front"),
        ("to run", "front -> back"),
    }
    # AC 9: "moon" (its only card suspended) is not created. Decision 9: Anki's creation order.
    assert notes["cat"].created_at == _ms(NOTE_MS + 1)
    assert notes["cat"].updated_at == NOW


def test_import_keeps_the_schedule(session, tmp_path, make):
    """AC 6, 7, 8: FSRS state, replay, SM-2, new, learning."""
    _report(session, tmp_path, make(), dry_run=False)
    cards = _cards(session)

    fsrs_card = cards[("cat", "front -> back")]  # AC 6
    assert fsrs_card.state == "review"
    assert (fsrs_card.stability, fsrs_card.difficulty) == (30.5, 4.2)
    assert fsrs_card.due == ANKI_DUE
    assert fsrs_card.last_review == _ms(REVIEWED_MS + 20 * DAY * 1000)

    replayed = cards[("dog", "front -> back")]  # AC 7: the manual (ease 0) row is left out
    logs = [
        fsrs.ReviewLog(0, fsrs.Rating(ease), _ms(REVIEWED_MS + offset), None)
        for ease, offset in ((1, 1000), (3, DAY * 1000), (3, 4 * DAY * 1000))
    ]
    expected = deck._scheduler.reschedule_card(fsrs.Card(card_id=0), logs)
    assert replayed.state == "review" and replayed.due == ANKI_DUE
    assert (replayed.stability, replayed.difficulty) == (expected.stability, expected.difficulty)
    assert replayed.last_review == _ms(REVIEWED_MS + 4 * DAY * 1000)

    sm2 = cards[("red", "front -> back")]  # AC 7: no s/d, no history
    stability, difficulty = anki.memory_state_from_sm2(
        2.3, 40, deck._scheduler.parameters, 0.9, fsrs.scheduler.STABILITY_MIN
    )
    assert (sm2.stability, sm2.difficulty) == (stability, difficulty)
    assert sm2.due == ANKI_DUE and sm2.last_review == ANKI_DUE - timedelta(days=40)
    assert sm2.step is None

    new = cards[("red", "back -> front")]  # AC 8
    assert new.state == "new" and new.last_review is None and new.due == NOW

    learning = cards[("to run", "front -> back")]  # AC 8
    assert learning.state == "learning" and learning.step == 0 and learning.due == NOW
    assert learning.last_review == _ms(REVIEWED_MS + 2000)
    assert learning.stability is not None


def test_duplicates_are_skipped_and_reimport_adds_nothing(session, tmp_path, make):
    """AC 10."""
    deck.add_notes(
        session, USER, [NoteCreate(type="basic", fields={"front": " CAT ", "back": "x"})]
    )
    data = make()
    first = _report(session, tmp_path, data, dry_run=False)
    assert first["notes"]["duplicates"] == 1 and first["cards"]["duplicates"] == 1
    assert first["notes"]["imported"] == 3
    cats = [n for n in session.exec(select(Note)).all() if n.fields["front"].casefold() == "cat"]
    assert [note.fields for note in cats] == [{"front": "CAT", "back": "x"}]  # unchanged
    count = len(session.exec(select(Note)).all())
    second = _report(session, tmp_path, data, dry_run=False)
    assert second["notes"]["imported"] == 0 and second["notes"]["duplicates"] == 4
    assert len(session.exec(select(Note)).all()) == count


def test_another_users_notes_are_not_duplicates(session, tmp_path, make):
    """Spec 030a: duplicates are matched in the importing user's deck only."""
    other = add_user(session.get_bind(), "other@example.com")
    deck.add_notes(session, other, [NoteCreate(type="basic", fields={"front": "cat", "back": "x"})])
    report = _report(session, tmp_path, make(), dry_run=False)
    assert report["notes"]["duplicates"] == 0 and report["notes"]["imported"] == 4


def test_duplicates_within_the_file(session, tmp_path, make):
    twice = sample_deck()
    twice.notes[1].fields = ["Cat ", "second"]
    report = _report(session, tmp_path, make(twice), dry_run=False)
    assert report["notes"]["duplicates"] == 1
    assert [
        n.fields["back"] for n in session.exec(select(Note)).all() if n.fields["front"] == "cat"
    ] == ["chat\ncat"]


def test_an_error_while_writing_rolls_back(session, tmp_path, make, monkeypatch):
    """AC 12."""
    collection = _read(tmp_path, make())

    def fail():
        raise RuntimeError("disk full")

    monkeypatch.setattr(session, "commit", fail)
    with pytest.raises(RuntimeError):
        deck.import_anki(session, USER, collection, False, NOW)
    monkeypatch.undo()
    assert session.exec(select(Note)).all() == [] and session.exec(select(Card)).all() == []


def test_large_collection_imports_in_time(session, tmp_path, make):
    """AC 14: 10,000 notes, 15,000 cards, 150,000 review entries, under 30 s."""
    data = make(big_deck(10_000))
    start = time.perf_counter()
    report = _report(session, tmp_path, data, dry_run=False)
    elapsed = time.perf_counter() - start
    print(f"\nAnki import of 10,000 notes / 15,000 cards / 150,000 reviews: {elapsed:.1f} s")
    assert report["notes"]["imported"] == 10_000 and report["cards"]["imported"] == 15_000
    assert report["scheduling"]["replayed"] == 15_000
    assert elapsed < 30


# --- REST ---------------------------------------------------------------------------------------


@pytest.fixture
def temp_root(tmp_path, monkeypatch):
    """Where the endpoint's temporary folder goes, to check it is gone after each request."""
    root = tmp_path / "tmp"
    root.mkdir()
    monkeypatch.setattr(tempfile, "tempdir", str(root))
    return root


def test_rest_dry_run_then_import(client, make, temp_root):
    """AC 1, 3 over REST: the dry run changes nothing; the import adds the notes."""
    data = make(fmt="anki21b")
    total = client.get("/stats").json()["total"]
    preview = client.post("/import/anki", content=data, headers=OCTET)
    assert preview.status_code == 200, preview.text
    assert _without(preview.json(), "format", "dry_run") == SAMPLE_REPORT
    assert client.get("/stats").json()["total"] == total
    assert list(temp_root.iterdir()) == []

    done = client.post("/import/anki?dry_run=false", content=data, headers=OCTET)
    assert done.status_code == 200 and done.json()["dry_run"] is False
    assert client.get("/stats").json()["total"] == total + 5
    fronts = {note["fields"]["front"] for note in client.get("/notes").json()}
    assert fronts == {"cat", "dog", "red", "to run"}
    assert list(temp_root.iterdir()) == []


def test_rest_needs_a_token(client, make):
    response = client.post("/import/anki", content=make(), headers={"Authorization": ""} | OCTET)
    assert response.status_code == 401


def _limited_client(max_mb: int, **settings) -> TestClient:
    app = create_app(
        Settings(database_url="sqlite://", import_max_mb=max_mb, _env_file=None, **settings)
    )
    return TestClient(app)


def test_rest_refuses_a_file_over_the_limit(make, temp_root):
    """AC 11: 413 with the design notes' message, nothing written, no temporary file left."""
    with _limited_client(1) as client:
        add_user(client.app.state.engine, "user@example.com", USER)
        client.headers.update(bearer(token_for(client.app.state.engine, USER)))
        big = b"\0" * (1024 * 1024 + 1)
        response = client.post("/import/anki?dry_run=false", content=big, headers=OCTET)
        assert response.status_code == 413
        assert response.json() == {
            "detail": "This file is over 1 MB. Export again with “Include media” unticked."
        }

        def chunks():  # no Content-Length: the streamed count catches it
            yield b"\0" * (1024 * 1024)
            yield b"\0\0"

        streamed = client.post("/import/anki", content=chunks(), headers=OCTET)
        assert streamed.status_code == 413
        assert client.get("/stats").json()["total"] == 0
    assert list(temp_root.iterdir()) == []


def _corrupt_member(kind: str, path) -> bytes:
    """A zip whose `collection.anki21` member can't be unpacked: its deflate stream broken,
    flagged encrypted, or with an unknown compression method (both headers patched)."""
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("collection.anki21", b"SQLite format 3\0" * 200)
    data = bytearray(path.read_bytes())
    local, central = 0, data.index(b"PK\x01\x02")
    if kind == "corrupt deflate":
        start = 30 + int.from_bytes(data[26:28], "little") + int.from_bytes(data[28:30], "little")
        data[start : start + 8] = b"\xff" * 8  # reserved block type 3: invalid
    elif kind == "encrypted member":
        data[local + 6] |= 1  # general purpose flag bit 0
        data[central + 8] |= 1
    else:  # unsupported compression
        data[local + 8 : local + 10] = (99).to_bytes(2, "little")
        data[central + 10 : central + 12] = (99).to_bytes(2, "little")
    return bytes(data)


CORRUPT_MEMBERS = ["corrupt deflate", "encrypted member", "unsupported compression"]


@pytest.mark.parametrize(
    "kind", ["not a zip", "zip without collection", "broken collection", *CORRUPT_MEMBERS]
)
def test_rest_refuses_what_is_not_an_anki_export(client, temp_root, tmp_path, kind):
    """AC 11: 422, nothing written, no temporary file left."""
    archive = tmp_path / "x.zip"
    with zipfile.ZipFile(archive, "w") as z:
        if kind == "broken collection":
            z.writestr("collection.anki21", b"SQLite format 3\0 but not really")
        else:
            z.writestr("notes.txt", "hello")
    data = b"plain text, not a zip" if kind == "not a zip" else archive.read_bytes()
    if kind in CORRUPT_MEMBERS:
        data = _corrupt_member(kind, tmp_path / "corrupt.zip")
    response = client.post("/import/anki?dry_run=false", content=data, headers=OCTET)
    assert response.status_code == 422
    detail = response.json()["detail"]
    if kind == "broken collection" or kind in CORRUPT_MEMBERS:
        assert detail == anki.UNREADABLE
    else:
        assert detail == "This is not an Anki export (.apkg or .colpkg)."
    assert client.get("/stats").json()["total"] == 0
    assert list(temp_root.iterdir()) == []


def test_rest_dummy_only_package(client, make):
    response = client.post("/import/anki", content=make(dummy_deck()), headers=OCTET)
    assert response.status_code == 422
    assert response.json() == {
        "detail": "This file needs a newer reader. In Anki, export again with "
        "“Support older Anki versions” ticked."
    }


def test_rest_unpacked_collection_over_the_limit(tmp_path):
    """The unpacked collection is capped too (2.5x the upload limit): a zip bomb is refused."""
    archive = tmp_path / "bomb.apkg"
    with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("collection.anki2", b"\0" * (3 * 1024 * 1024))
    with _limited_client(1) as client:
        add_user(client.app.state.engine, "user@example.com", USER)
        client.headers.update(bearer(token_for(client.app.state.engine, USER)))
        response = client.post("/import/anki", content=archive.read_bytes(), headers=OCTET)
        assert response.status_code == 413


def test_nothing_personal_reaches_logs_or_analytics(make, caplog, tmp_path):
    """AC 13: `anki_imported` holds counts and the format only; no log line holds file text."""
    secret = sample_deck()
    secret.notes[0].fields = ["ZEBRA-SENTINEL-FRONT", "ZEBRA-SENTINEL-BACK"]
    secret.models[0].name = "ZEBRA-SENTINEL-TYPE"
    caplog.set_level(logging.DEBUG)
    with _limited_client(100, posthog_key="phc_test") as client:
        add_user(client.app.state.engine, "user@example.com", USER)
        client.headers.update(bearer(token_for(client.app.state.engine, USER)))
        for dry_run in ("true", "false"):
            response = client.post(
                f"/import/anki?dry_run={dry_run}", content=make(secret), headers=OCTET
            )
            assert response.status_code == 200
        events = client.app.state.analytics.client.named("anki_imported")
    assert [event["properties"]["dry_run"] for event in events] == [True, False]
    properties = {k: v for k, v in events[1]["properties"].items() if not k.startswith("$")}
    assert properties == {
        "format": "anki2",
        "dry_run": False,
        "notes_imported": 4,
        "cards_imported": 5,
        "notes_skipped": 5,
        "duplicates": 0,
        "app": properties["app"],
    }
    assert "ZEBRA" not in repr(events)
    assert "ZEBRA" not in caplog.text


def test_card_data_and_crt_edge_cases(session, tmp_path):
    """Defensive reading: unreadable `data`, an out-of-range `lrt`."""
    odd = sample_deck()
    odd.cards[0].data = "not json"
    odd.cards[1].data = '{"lrt": 99999999999999999}'
    path = write_collection(tmp_path / "odd.sqlite", odd)
    archive = tmp_path / "odd.apkg"
    with zipfile.ZipFile(archive, "w") as z:
        z.write(path, "collection.anki2")
    report = _report(session, tmp_path, archive.read_bytes(), dry_run=False)
    assert report["scheduling"] == {"fsrs": 0, "replayed": 3, "sm2": 1, "new": 1}
