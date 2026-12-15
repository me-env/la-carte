// Import from Anki's store (spec 053b): dry run → preview → import → done, the errors in place, and the report's copy.
import { describe, expect, it, vi } from "vitest";
import { ApiError } from "../src/lib/api";
import type { AnkiImportReport } from "../src/lib/types";
import {
  AnkiImportStore,
  confirmLabel,
  doneText,
  fileSize,
  leftOutRows,
  notImportedRows,
  willImportNote,
} from "../src/state/ankiImport.svelte";
import { settle } from "./fakes";
import done from "./fixtures/anki/import-done.json";
import preview from "./fixtures/anki/import-preview.json";

const previewReport = preview as AnkiImportReport;
const doneReport = done as AnkiImportReport;
const file = new File(["PK"], "French.apkg");

type Answer = AnkiImportReport | ApiError | Error;

function setup(...answers: Answer[]) {
  const api = {
    importAnki: vi.fn(async (sent: Blob, dryRun: boolean) => {
      void [sent, dryRun];
      const answer = answers.shift()!;
      if (answer instanceof Error) throw answer;
      return answer;
    }),
  };
  const env = { onSignedOut: vi.fn(), onImported: vi.fn() };
  return { store: new AnkiImportStore(api, env), api, env };
}

/** A report with some counts changed. */
function report(change: (r: AnkiImportReport) => void): AnkiImportReport {
  const copy = structuredClone(previewReport);
  change(copy);
  return copy;
}

describe("AnkiImportStore", () => {
  it("reads the file with a dry run, then imports the same file (ACs 16, 17)", async () => {
    const { store, api, env } = setup(previewReport, doneReport);
    expect(store.phase).toBe("empty");
    void store.choose(file);
    expect([store.phase, store.file]).toEqual(["reading", file]);
    expect(store.canChoose).toBe(false);
    await settle();
    expect([store.phase, store.report]).toEqual(["preview", previewReport]);
    void store.confirm();
    expect(store.phase).toBe("importing");
    expect(store.canChoose).toBe(false);
    await settle();
    expect([store.phase, store.report]).toEqual(["done", doneReport]);
    expect(api.importAnki.mock.calls).toEqual([
      [file, true],
      [file, false],
    ]);
    expect(env.onImported).toHaveBeenCalledOnce();
    store.reset();
    expect([store.phase, store.file, store.report]).toEqual(["empty", null, null]);
  });

  it("shows the API's 413 and 422 detail in place, and the picker again (AC 18)", async () => {
    const cases: [ApiError, string][] = [
      [
        new ApiError("tooLarge", "This file is over 100 MB. Export again with “Include media” unticked."),
        "This file is over 100 MB. Export again with “Include media” unticked.",
      ],
      [
        new ApiError("invalid", "This is not an Anki export (.apkg or .colpkg)."),
        "This is not an Anki export (.apkg or .colpkg).",
      ],
      [
        new ApiError(
          "invalid",
          "This file needs a newer reader. In Anki, export again with “Support older Anki versions” ticked.",
        ),
        "This file needs a newer reader. In Anki, export again with “Support older Anki versions” ticked.",
      ],
      // No detail (a proxy's 413, say): the design's copy.
      [new ApiError("tooLarge"), "This file is over 100 MB. Export again with “Include media” unticked."],
      [new ApiError("invalid"), "This is not an Anki export (.apkg or .colpkg)."],
      [new ApiError("offline"), "Couldn't read the file. Try again."],
      [new ApiError("failed"), "Couldn't read the file. Try again."],
    ];
    for (const [error, message] of cases) {
      const { store } = setup(error);
      await store.choose(file);
      expect([store.phase, store.file, store.error]).toEqual(["empty", null, message]);
    }
  });

  it("a new file clears the last error", async () => {
    const { store } = setup(new ApiError("invalid"), previewReport);
    await store.choose(file);
    void store.choose(file);
    expect(store.error).toBeNull();
    await settle();
    expect(store.phase).toBe("preview");
  });

  it("a failed import keeps the report and lets the button try again", async () => {
    const { store, env } = setup(previewReport, new ApiError("failed"), doneReport);
    await store.choose(file);
    await store.confirm();
    expect([store.phase, store.report, store.importError]).toEqual([
      "preview",
      previewReport,
      "Couldn't import. Nothing was added. Try again.",
    ]);
    expect(env.onImported).not.toHaveBeenCalled();
    await store.confirm();
    expect([store.phase, store.importError]).toEqual(["done", null]);
  });

  it("signs out on a 401, dry run or import", async () => {
    const first = setup(new ApiError("unauthorized"));
    await first.store.choose(file);
    expect(first.env.onSignedOut).toHaveBeenCalledOnce();
    const second = setup(previewReport, new ApiError("unauthorized"));
    await second.store.choose(file);
    await second.store.confirm();
    expect(second.env.onSignedOut).toHaveBeenCalledOnce();
  });

  it("takes no file while a request is in flight, and imports nothing from an empty report", async () => {
    const { store, api } = setup(previewReport);
    void store.choose(file);
    void store.choose(new File(["x"], "other.apkg"));
    store.reset();
    expect([store.phase, store.file]).toEqual(["reading", file]);
    await settle();
    expect(api.importAnki).toHaveBeenCalledOnce();

    const empty = setup(report((r) => (r.notes.imported = 0)));
    await empty.store.choose(file);
    await empty.store.confirm();
    expect(empty.api.importAnki).toHaveBeenCalledOnce();
  });
});

describe("the report's copy", () => {
  it("Not Imported: the reasons with a count, notes and cards; suspended in cards", () => {
    expect(notImportedRows(previewReport)).toEqual([
      { label: "Cloze notes", value: "40 notes · 95 cards" },
      { label: "Other note types", value: "5 notes · 5 cards" },
      { label: "Only an image or audio", value: "3 notes · 6 cards" },
      { label: "Suspended cards", value: "14 cards" },
    ]);
    const one = report((r) => (r.skipped = [{ reason: "empty_field", notes: 1, cards: 1 }]));
    expect(notImportedRows(one)).toEqual([{ label: "Empty front or back", value: "1 note · 1 card" }]);
    expect(notImportedRows(report((r) => r.skipped.forEach((s) => (s.notes = s.cards = 0))))).toEqual([]);
  });

  it("Left Out: the non-zero rows with their unit", () => {
    expect(leftOutRows(report((r) => (r.dropped.math = 2)))).toEqual([
      { label: "Images", value: "3" },
      { label: "Audio", value: "210" },
      { label: "Formatting", value: "340 fields" },
      { label: "Extra fields", value: "120" },
      { label: "Tags", value: "85 notes" },
      { label: "Decks, merged into one", value: "4" },
      { label: "Math, kept as plain text", value: "2" },
    ]);
    const none = report(
      (r) => (r.dropped = { images: 0, audio: 0, math: 0, formatting: 0, fields: 0, tags: 0, decks: 0 }),
    );
    expect(leftOutRows(none)).toEqual([]);
  });

  it("Will Import's footnote: schedule kept, no history, all duplicates, nothing importable", () => {
    expect(willImportNote(previewReport)).toBe(
      "Cards keep their schedule from Anki. New cards come in steps, as they do now.",
    );
    expect(willImportNote(report((r) => (r.scheduling_included = false)))).toBe(
      "This file has no review history, so every card starts as new. To keep your progress, export again with “Include scheduling information” ticked.",
    );
    const duplicates = report((r) => (r.notes = { found: 12, imported: 0, duplicates: 12, skipped: 0 }));
    expect(willImportNote(duplicates)).toBe("Everything in this file is already in your deck.");
    const nothing = report((r) => (r.notes = { found: 40, imported: 0, duplicates: 0, skipped: 40 }));
    expect(willImportNote(nothing)).toBe("Nothing in this file can be imported.");
  });

  it("the button and the done text count with separators and singulars", () => {
    expect(confirmLabel(previewReport)).toBe("Import 1,180 Notes");
    expect(confirmLabel(report((r) => (r.notes.imported = 1)))).toBe("Import 1 Note");
    expect(doneText(doneReport)).toEqual({
      title: "1,180 notes imported",
      detail: "2,290 cards, with their schedule from Anki.",
    });
    const allNew = report((r) => {
      r.notes.imported = 1;
      r.cards.imported = 2;
      r.scheduling = { fsrs: 0, replayed: 0, sm2: 0, new: 2 };
    });
    expect(doneText(allNew)).toEqual({ title: "1 note imported", detail: "2 cards, all new." });
  });

  it("file sizes in KB under a megabyte, MB with one decimal above", () => {
    expect([fileSize(10), fileSize(4_300), fileSize(48_200_000)]).toEqual(["1 KB", "4 KB", "48.2 MB"]);
  });
});
