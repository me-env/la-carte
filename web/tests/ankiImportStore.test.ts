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
  middleTruncate,
  notImportedRows,
  splitExtension,
  willImportNote,
} from "../src/state/ankiImport.svelte";
import renderDone from "../render/anki/done.json";
import renderDuplicates from "../render/anki/duplicates.json";
import renderPreview from "../render/anki/preview.json";
import renderUnimportable from "../render/anki/unimportable.json";
import { settle } from "./fakes";
import again from "./fixtures/anki/import-again.json";
import done from "./fixtures/anki/import-done.json";
import duplicates from "./fixtures/anki/import-duplicates.json";
import preview from "./fixtures/anki/import-preview.json";
import unimportable from "./fixtures/anki/import-unimportable.json";

const previewReport = preview as AnkiImportReport;
const doneReport = done as AnkiImportReport;
const duplicatesReport = duplicates as AnkiImportReport;
const againReport = again as AnkiImportReport;
const unimportableReport = unimportable as AnkiImportReport;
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

  it("shows the API's 413 and 422 detail in place (the file named first), and the picker again (AC 18)", async () => {
    const tooLarge = "This file is over 100 MB. Export again with “Include media” unticked.";
    const notAnExport = "This is not an Anki export (.apkg or .colpkg).";
    const unreadable = "This Anki export could not be read. Export it again from Anki.";
    const newer = "This file needs a newer reader. In Anki, export again with “Support older Anki versions” ticked.";
    const named = (message: string) => `“French.apkg”: ${message}`;
    const cases: [ApiError, string][] = [
      [new ApiError("tooLarge", tooLarge), named(tooLarge)],
      [new ApiError("invalid", notAnExport), named(notAnExport)],
      [new ApiError("invalid", unreadable), named(unreadable)],
      [new ApiError("invalid", newer), named(newer)],
      // No detail (a proxy's 413, say): the design's copy.
      [new ApiError("tooLarge"), named(tooLarge)],
      [new ApiError("invalid"), named(notAnExport)],
      [new ApiError("offline"), "Couldn’t read the file. Try again."],
      [new ApiError("failed"), "Couldn’t read the file. Try again."],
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
      "Couldn’t import. Nothing was added. Try again.",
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
  it("the fixtures (and the render harness's reports) add up: found = imported + duplicates + skipped", () => {
    const rendered = [renderPreview, renderDone, renderDuplicates, renderUnimportable] as AnkiImportReport[];
    for (const r of [previewReport, doneReport, againReport, duplicatesReport, unimportableReport, ...rendered]) {
      expect(r.notes.found).toBe(r.notes.imported + r.notes.duplicates + r.notes.skipped);
      expect(r.cards.found).toBe(r.cards.imported + r.cards.duplicates + r.cards.skipped);
      expect(r.notes.skipped).toBe(r.skipped.reduce((sum, s) => sum + s.notes, 0));
      expect(r.cards.skipped).toBe(r.skipped.reduce((sum, s) => sum + s.cards, 0));
    }
    for (const r of [againReport, duplicatesReport, unimportableReport, renderDuplicates, renderUnimportable]) {
      expect([r.notes.imported, r.cards.imported]).toEqual([0, 0]);
    }
  });

  it("a file name splits before its extension, so the extension stays when the name truncates", () => {
    expect(splitExtension("French vocabulary.apkg")).toEqual(["French vocabulary", ".apkg"]);
    expect(splitExtension("deck.v2.colpkg")).toEqual(["deck.v2", ".colpkg"]);
    expect(splitExtension("notes")).toEqual(["notes", ""]);
    expect(splitExtension(".apkg")).toEqual([".apkg", ""]);
  });

  it("a long file name is cut in the middle as Finder does: the stem's last 2 characters stay by the extension", () => {
    const upTo = (n: number) => (text: string) => text.length <= n;
    expect(middleTruncate("French vocabulary.apkg", upTo(22))).toBe("French vocabulary.apkg");
    expect(middleTruncate("French vocabulary.apkg", upTo(20))).toBe("French vocab…ry.apkg");
    expect(middleTruncate("French vocabulary.apkg", upTo(16))).toBe("French v…ry.apkg");
    // No space before the ellipsis: "French …ry.apkg" is "French…ry.apkg".
    expect(middleTruncate("French vocabulary.apkg", upTo(15))).toBe("French…ry.apkg");
    expect(middleTruncate("French vocabulary.apkg", upTo(3))).toBe("…ry.apkg");
    expect(middleTruncate("Japanese kanji", upTo(10))).toBe("Japanes…ji");
  });

  it("Not Imported: notes already in the deck, then the reasons with a count; suspended in cards", () => {
    expect(notImportedRows(againReport)).toEqual([
      { label: "Already in your deck", value: "4 notes" },
      { label: "Cloze notes", value: "1 note · 1 card" },
      { label: "Other note types", value: "1 note · 1 card" },
      { label: "Only an image or audio", value: "1 note · 1 card" },
      { label: "Empty front or back", value: "1 note · 1 card" },
      { label: "Suspended", value: "1 card" },
    ]);
    const many = report((r) => (r.skipped = [{ reason: "cloze", notes: 1_240, cards: 2_410 }]));
    expect(notImportedRows(many)).toEqual([{ label: "Cloze notes", value: "1,240 notes · 2,410 cards" }]);
    const oneDuplicate = report((r) => {
      r.notes.duplicates = 1;
      r.skipped = [];
    });
    expect(notImportedRows(oneDuplicate)).toEqual([{ label: "Already in your deck", value: "1 note" }]);
    const one = report((r) => (r.skipped = [{ reason: "empty_field", notes: 1, cards: 1 }]));
    expect(notImportedRows(one)).toEqual([{ label: "Empty front or back", value: "1 note · 1 card" }]);
    const none = report((r) => {
      r.notes.duplicates = 0;
      r.skipped.forEach((s) => (s.notes = s.cards = 0));
    });
    expect(notImportedRows(none)).toEqual([]);
  });

  it("Left Out: the non-zero rows with their unit", () => {
    expect(leftOutRows(previewReport)).toEqual([
      { label: "Audio", value: "1" },
      { label: "Formatting", value: "1 field" },
      { label: "Extra fields", value: "1" },
      { label: "Tags", value: "1 note" },
      { label: "Decks, merged into one", value: "2" },
    ]);
    const all = report(
      (r) => (r.dropped = { images: 3, audio: 1_210, math: 2, formatting: 340, fields: 120, tags: 85, decks: 4 }),
    );
    expect(leftOutRows(all)).toEqual([
      { label: "Images", value: "3" },
      { label: "Audio", value: "1,210" },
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
    expect(willImportNote(duplicatesReport)).toBe("Everything in this file is already in your deck.");
    expect(willImportNote(unimportableReport)).toBe("Nothing in this file can be imported.");
    // Some notes already there, the rest skipped: not "everything", still nothing to import.
    const mixed = report((r) => (r.notes = { found: 60, imported: 0, duplicates: 12, skipped: 48 }));
    expect(willImportNote(mixed)).toBe("Nothing in this file can be imported.");
    const empty = report((r) => (r.notes = { found: 0, imported: 0, duplicates: 0, skipped: 0 }));
    expect(willImportNote(empty)).toBe("Nothing in this file can be imported.");
  });

  it("the button and the done text count with separators and singulars", () => {
    expect(confirmLabel(previewReport)).toBe("Import 4 Notes");
    expect(confirmLabel(report((r) => (r.notes.imported = 1_180)))).toBe("Import 1,180 Notes");
    expect(confirmLabel(report((r) => (r.notes.imported = 1)))).toBe("Import 1 Note");
    expect(doneText(doneReport)).toEqual({
      title: "4 notes imported",
      detail: "5 cards, with their schedule from Anki.",
    });
    const big = report((r) => {
      r.notes.imported = 1_180;
      r.cards.imported = 2_290;
    });
    expect(doneText(big)).toEqual({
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
