"""Writes the web's Anki import decoding fixtures (spec 053) from real `POST /import/anki`
responses: an in-process app (`TestClient`, in-memory SQLite) fed packages built by the test
fixture builder (`api/tests/anki_fixture.py`).

Run from the repo root after changing the import report's shape, then run scripts/web-test.sh
and commit the diff:

    uv run --project api python api/scripts/anki_web_fixtures.py [out_dir]

`out_dir` defaults to `web/tests/fixtures/anki/`. Never runs in CI or tests.
"""

import json
import sys
import tempfile
import zipfile
from pathlib import Path

from fastapi.testclient import TestClient
from httpx import Response

API = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(API / "tests"))

from anki_fixture import (  # noqa: E402
    BASIC,
    CLOZE,
    NOTE_MS,
    CardRow,
    Deck,
    NoteRow,
    dummy_deck,
    package,
    sample_deck,
)
from conftest import USER, USER_EMAIL, add_user, bearer, token_for  # noqa: E402

from la_carte_api.app import create_app  # noqa: E402
from la_carte_api.config import Settings  # noqa: E402

OCTET = {"Content-Type": "application/octet-stream"}


def basic_only() -> Deck:
    notes = [
        NoteRow(NOTE_MS + 1, BASIC, ["cat", "chat"]),
        NoteRow(NOTE_MS + 2, BASIC, ["dog", "chien"]),
    ]
    return Deck([BASIC], notes, [CardRow(101, NOTE_MS + 1), CardRow(102, NOTE_MS + 2)])


def cloze_only() -> Deck:
    notes = [NoteRow(NOTE_MS + 1, CLOZE, ["The {{c1::sun}} is a star.", ""])]
    return Deck([CLOZE], notes, [CardRow(101, NOTE_MS + 1)])


def capture(out: Path, scratch: Path) -> None:
    def apkg(deck: Deck, name: str, fmt: str = "anki21b") -> bytes:
        return package(scratch / name, deck, fmt).read_bytes()

    def write(name: str, response: Response, status: int = 200) -> None:
        assert response.status_code == status, (name, response.status_code, response.text)
        text = json.dumps(response.json(), indent=2, ensure_ascii=False) + "\n"
        (out / name).write_text(text)

    settings = Settings(database_url="sqlite://", import_max_mb=1, _env_file=None)
    with TestClient(create_app(settings)) as client:
        add_user(client.app.state.engine, USER_EMAIL, USER)
        client.headers.update(bearer(token_for(client.app.state.engine, USER)))

        def post(body: bytes, dry_run: bool) -> Response:
            flag = "true" if dry_run else "false"
            return client.post(f"/import/anki?dry_run={flag}", content=body, headers=OCTET)

        sample = apkg(sample_deck(), "sample.apkg")
        write("import-preview.json", post(sample, True))
        write("import-done.json", post(sample, False))
        write("import-again.json", post(sample, True))  # the same file again: already there
        write("import-unimportable.json", post(apkg(cloze_only(), "cloze.apkg"), True))
        basic = apkg(basic_only(), "basic.apkg")
        post(basic, False)
        write("import-duplicates.json", post(basic, True))  # every note already in the deck
        write("error-422.json", post(b"not a zip", True), 422)
        write("error-422-newer.json", post(apkg(dummy_deck(), "dummy.apkg", "anki2"), True), 422)
        broken = scratch / "broken.apkg"
        with zipfile.ZipFile(broken, "w") as archive:
            archive.writestr("collection.anki2", b"not sqlite" * 100)
        write("error-422-unreadable.json", post(broken.read_bytes(), True), 422)
        write("error-413.json", post(b"x" * (1024 * 1024 + 1), True), 413)


def main() -> None:
    default = API.parent / "web" / "tests" / "fixtures" / "anki"
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else default
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="anki-web-fixtures-") as scratch:
        capture(out, Path(scratch))
    print(f"wrote {len(list(out.glob('*.json')))} fixtures to {out}")


if __name__ == "__main__":
    main()
