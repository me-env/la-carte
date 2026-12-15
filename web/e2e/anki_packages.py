"""Synthetic Anki exports for the web import E2E (spec 053c), built at test time with the API's
fixture builder (api/tests/anki_fixture.py); no binary is committed. Synthetic English content.

    uv run --project api python web/e2e/anki_packages.py <out_dir>

Writes:
  sample.apkg       the spec's sample deck as a modern export (zstd `collection.anki21b` + dummy)
  clean.apkg        two Basic review notes, nothing skipped (re-import: "Everything … already …")
  all-new.apkg      exported without scheduling information (`scheduling_included: false`)
  dummy-only.apkg   only the legacy dummy `collection.anki2` (the newer-reader 422)
  notes.zip         a zip with no collection (the not-an-export 422)
"""

import json
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "api" / "tests"))

from anki_fixture import (  # noqa: E402
    BASIC,
    DUE_DAY,
    NOTE_MS,
    REVIEWED_MS,
    CardRow,
    Deck,
    NoteRow,
    ReviewRow,
    all_new_deck,
    dummy_deck,
    package,
    sample_deck,
)


def clean_deck() -> Deck:
    notes = [
        NoteRow(NOTE_MS + 1, BASIC, ["sky", "ciel"]),
        NoteRow(NOTE_MS + 2, BASIC, ["sea", "mer"]),
    ]
    cards = [
        CardRow(201, NOTE_MS + 1, type=2, queue=2, due=DUE_DAY, ivl=12, factor=2500,
                data=json.dumps({"s": 12.0, "d": 5.0})),
        CardRow(202, NOTE_MS + 2, type=2, queue=2, due=DUE_DAY, ivl=7, factor=2500),
    ]  # fmt: skip
    revlog = [ReviewRow(REVIEWED_MS, 201, 3, type=0), ReviewRow(REVIEWED_MS + 1000, 202, 3, type=0)]
    return Deck([BASIC], notes, cards, revlog)


def main(out: Path) -> None:
    out.mkdir(parents=True, exist_ok=True)
    package(out / "sample.apkg", sample_deck(), "anki21b")
    package(out / "clean.apkg", clean_deck(), "anki21b")
    package(out / "all-new.apkg", all_new_deck())
    package(out / "dummy-only.apkg", dummy_deck())
    with zipfile.ZipFile(out / "notes.zip", "w") as archive:
        archive.writestr("notes.txt", "sky\tciel\n")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
