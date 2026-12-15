// The Import from Anki page (spec 053 ACs 15–18 and "Design notes"): each state's content, ids and focus.
import { fireEvent, render, screen } from "@testing-library/svelte";
import { describe, expect, it, vi } from "vitest";
import AnkiImport from "../src/components/AnkiImport.svelte";
import { ApiError } from "../src/lib/api";
import type { AnkiImportReport } from "../src/lib/types";
import { AnkiImportStore } from "../src/state/ankiImport.svelte";
import { settle } from "./fakes";
import done from "./fixtures/anki/import-done.json";
import preview from "./fixtures/anki/import-preview.json";

const file = new File([new Uint8Array(4_300)], "French vocabulary.apkg");

/** `answers`: the API's answers in order; a function holds its answer until the test resolves it. */
function shown(answers: (AnkiImportReport | ApiError | (() => Promise<AnkiImportReport>))[], wide = false) {
  const api = {
    importAnki: vi.fn(async (sent: Blob, dryRun: boolean) => {
      void [sent, dryRun];
      const answer = answers.shift()!;
      if (typeof answer === "function") return answer();
      if (answer instanceof ApiError) throw answer;
      return answer;
    }),
  };
  const store = new AnkiImportStore(api, { onSignedOut: vi.fn(), onImported: vi.fn() });
  const props = { store, wide, onBack: vi.fn(), onOpenCards: vi.fn() };
  render(AnkiImport, props);
  return { ...props, api };
}

/** A promise the test resolves: the request in flight. */
function pending<T>() {
  let resolve!: (value: T) => void;
  const promise = new Promise<T>((r) => (resolve = r));
  return { promise, resolve };
}

const text = (id: string) => screen.getByTestId(id).textContent?.replace(/\s+/g, " ").trim();
const body = () => document.body.textContent!.replace(/\s+/g, " ");
const choose = async (chosen = file) => {
  await fireEvent.change(screen.getByTestId("import.file"), { target: { files: [chosen] } });
  await settle();
};
/** The rows of the group under a title, "label|value". */
const rows = (title: string) => {
  const heading = [...document.querySelectorAll("h3")].find((h) => h.textContent === title)!;
  return [...heading.nextElementSibling!.children].map((row) =>
    [...row.childNodes]
      .map((node) => node.textContent!.trim())
      .filter(Boolean)
      .join("|"),
  );
};
const report = (change: (r: AnkiImportReport) => void) => {
  const copy = structuredClone(preview as AnkiImportReport);
  change(copy);
  return copy;
};

describe("Import from Anki", () => {
  it("idle: the picker for .apkg / .colpkg, its footnote and the export steps (AC 15)", () => {
    const { onBack } = shown([]);
    const input = screen.getByTestId("import.file") as HTMLInputElement;
    expect([input.type, input.accept, input.className]).toEqual(["file", ".apkg,.colpkg", "sr-only"]);
    expect(input.closest("label")!.textContent!.trim()).toBe("Choose File…");
    expect(body()).toContain("An .apkg or .colpkg file exported from Anki.");
    const steps = [...document.querySelectorAll("ol li")].map((li) => li.textContent!.replace(/\s+/g, " ").trim());
    expect(steps).toEqual([
      "Choose File › Export.",
      "Pick Anki Deck Package (one deck) or Anki Collection Package (everything).",
      "Tick Include scheduling information. Untick Include media.",
      "Export, then choose the file here.",
    ]);
    expect(body()).toContain("Cloze notes, images, audio and tags don't come over yet. The report shows what will.");
    expect(document.getElementById("import-title")!.textContent).toBe("Import from Anki");
    void fireEvent.click(screen.getByTestId("import.back"));
    expect(onBack).toHaveBeenCalledOnce();
  });

  it("reading: the file name, the spinner, busy and not clickable", async () => {
    const dryRun = pending<AnkiImportReport>();
    const { api } = shown([() => dryRun.promise]);
    await choose();
    expect(api.importAnki).toHaveBeenCalledWith(file, true);
    const input = screen.getByTestId("import.file") as HTMLInputElement;
    const label = input.closest("label")!;
    expect(label.getAttribute("aria-busy")).toBe("true");
    expect(input.disabled).toBe(true);
    expect(label.textContent).toContain("French vocabulary.apkg");
    expect(label.textContent).toContain("Reading… Large files can take a minute.");
    expect(label.querySelector(".animate-spin")).toBeTruthy();
    expect(body()).toContain("Choose File › Export."); // the steps stay, nothing jumps
    dryRun.resolve(preview as AnkiImportReport);
    await settle();
    expect(screen.getByTestId("import.report")).toBeTruthy();
  });

  it("preview: the file, Will Import, Not Imported, Left Out, five examples and the button (AC 16)", async () => {
    shown([preview as AnkiImportReport]);
    await choose();
    const report = screen.getByTestId("import.report");
    expect(report.textContent).toContain("French vocabulary.apkg");
    expect(report.textContent).toContain("4 KB");
    expect(text("import.change")).toBe("Choose Another");
    expect([...report.querySelectorAll("h3")].map((h) => h.textContent)).toEqual([
      "Will Import",
      "Not Imported",
      "Left Out",
      "Examples",
    ]);
    // Focus moves to the report's first title.
    expect(document.activeElement).toBe(report.querySelector("h3"));
    const flat = report.textContent!.replace(/\s+/g, " ");
    expect(rows("Will Import")).toEqual(["Notes|1,180", "Cards|2,290", "Already in your deck|12"]);
    expect(flat).toContain("Cards keep their schedule from Anki. New cards come in steps, as they do now.");
    expect(rows("Not Imported")).toEqual([
      "Cloze notes|40 notes · 95 cards",
      "Other note types|5 notes · 5 cards",
      "Only an image or audio|3 notes · 6 cards",
      "Suspended cards|14 cards",
    ]);
    expect(rows("Left Out")).toEqual([
      "Images|3",
      "Audio|210",
      "Formatting|340 fields",
      "Extra fields|120",
      "Tags|85 notes",
      "Decks, merged into one|4",
    ]);
    const samples = screen.getAllByTestId("import.sample").map((s) => s.textContent!.replace(/\s+/g, " ").trim());
    expect(samples).toEqual(["chat cat 2 cards", "chien dog", "rouge red 2 cards", "courir to run", "maison house"]);
    expect(text("import.confirm")).toBe("Import 1,180 Notes");
    expect(flat).toContain("Nothing changes in your deck until you import.");
    expect(screen.queryByTestId("import.noSchedule")).toBeNull();
  });

  it("preview: no history warns in ink; no duplicates, no skips, nothing left out, no samples leave their rows out", async () => {
    const bare = report((r) => {
      r.scheduling_included = false;
      r.notes.duplicates = 0;
      r.skipped.forEach((s) => (s.notes = s.cards = 0));
      r.dropped = { images: 0, audio: 0, math: 0, formatting: 0, fields: 0, tags: 0, decks: 0 };
      r.samples = [];
    });
    shown([bare]);
    await choose();
    expect(text("import.noSchedule")).toBe(
      "This file has no review history, so every card starts as new. To keep your progress, export again with “Include scheduling information” ticked.",
    );
    expect(screen.getByTestId("import.noSchedule").classList.contains("text-ink")).toBe(true);
    expect([...screen.getByTestId("import.report").querySelectorAll("h3")].map((h) => h.textContent)).toEqual([
      "Will Import",
    ]);
    expect(body()).not.toContain("Already in your deck");
  });

  it("preview: nothing to import has no button", async () => {
    shown([report((r) => (r.notes = { found: 12, imported: 0, duplicates: 12, skipped: 0 }))]);
    await choose();
    expect(screen.queryByTestId("import.confirm")).toBeNull();
    expect(body()).toContain("Everything in this file is already in your deck.");
    expect(body()).not.toContain("Nothing changes in your deck until you import.");
  });

  it("importing: the button keeps its place, busy; Choose Another is off; then done (AC 17)", async () => {
    const importing = pending<AnkiImportReport>();
    const { api, onOpenCards, store } = shown([preview as AnkiImportReport, () => importing.promise]);
    await choose();
    await fireEvent.click(screen.getByTestId("import.confirm"));
    expect(api.importAnki).toHaveBeenLastCalledWith(file, false);
    const button = screen.getByTestId("import.confirm") as HTMLButtonElement;
    expect([button.disabled, button.getAttribute("aria-busy"), text("import.confirm")]).toEqual([
      true,
      "true",
      "Importing…",
    ]);
    expect(button.querySelector(".animate-spin")).toBeTruthy();
    expect((screen.getByTestId("import.change") as HTMLButtonElement).disabled).toBe(true);
    expect((screen.getByTestId("import.back") as HTMLButtonElement).disabled).toBe(false);
    importing.resolve(done as AnkiImportReport);
    await settle();
    expect(screen.queryByTestId("import.report")).toBeNull();
    expect(text("import.done")).toBe("1,180 notes imported 2,290 cards, with their schedule from Anki.");
    expect(document.activeElement).toBe(screen.getByTestId("import.done").querySelector("h3"));
    await fireEvent.click(screen.getByTestId("import.openCards"));
    expect(onOpenCards).toHaveBeenCalledOnce();
    await fireEvent.click(screen.getByTestId("import.again"));
    expect(store.phase).toBe("empty");
    expect(screen.getByTestId("import.file").closest("label")!.textContent!.trim()).toBe("Choose File…");
  });

  it("an error replaces the picker's footnote, takes focus, and the picker still works (AC 18)", async () => {
    const detail = "This is not an Anki export (.apkg or .colpkg).";
    shown([new ApiError("invalid", detail), preview as AnkiImportReport]);
    await choose();
    const alert = screen.getByTestId("import.error");
    expect([alert.textContent!.trim(), alert.getAttribute("role")]).toEqual([detail, "alert"]);
    expect(alert.classList.contains("text-ink")).toBe(true);
    expect(document.activeElement).toBe(alert);
    expect(body()).not.toContain("An .apkg or .colpkg file exported from Anki.");
    const input = screen.getByTestId("import.file") as HTMLInputElement;
    expect([input.disabled, input.closest("label")!.textContent!.trim()]).toEqual([false, "Choose File…"]);
    expect(body()).toContain("Choose File › Export.");
    await choose();
    expect(screen.queryByTestId("import.error")).toBeNull();
    expect(screen.getByTestId("import.report")).toBeTruthy();
  });

  it("a failed import shows under the button; the report stays and the button works again", async () => {
    shown([preview as AnkiImportReport, new ApiError("failed"), done as AnkiImportReport]);
    await choose();
    await fireEvent.click(screen.getByTestId("import.confirm"));
    await settle();
    expect(text("import.error")).toBe("Couldn't import. Nothing was added. Try again.");
    expect(document.activeElement).toBe(screen.getByTestId("import.error"));
    expect(body()).not.toContain("Nothing changes in your deck until you import.");
    expect((screen.getByTestId("import.confirm") as HTMLButtonElement).disabled).toBe(false);
    await fireEvent.click(screen.getByTestId("import.confirm"));
    await settle();
    expect(screen.getByTestId("import.done")).toBeTruthy();
  });

  it("Choose Another opens the picker; a new file is read again", async () => {
    const { api } = shown([preview as AnkiImportReport, preview as AnkiImportReport]);
    await choose();
    const input = screen.getByTestId("import.file") as HTMLInputElement;
    const click = vi.spyOn(input, "click");
    await fireEvent.click(screen.getByTestId("import.change"));
    expect(click).toHaveBeenCalledOnce();
    await choose(new File(["x"], "Spanish.colpkg"));
    expect(api.importAnki).toHaveBeenCalledTimes(2);
    expect(screen.getByTestId("import.report").textContent).toContain("Spanish.colpkg");
  });

  it("wide: the toolbar's Settings button, and a dropped file is read (one file only)", async () => {
    const { api, onBack } = shown([preview as AnkiImportReport], true);
    expect(text("import.back")).toBe("Settings");
    await fireEvent.click(screen.getByTestId("import.back"));
    expect(onBack).toHaveBeenCalledOnce();
    const pane = screen.getByTestId("import.file").closest("[role=presentation]")!;
    const dataTransfer = { types: ["Files"], files: [file, new File(["y"], "other.apkg")] };
    await fireEvent.dragOver(pane, { dataTransfer });
    expect(screen.getByTestId("import.file").closest("label")!.parentElement!.className).toContain("ring-2");
    await fireEvent.drop(pane, { dataTransfer });
    await settle();
    expect(api.importAnki.mock.calls).toEqual([[file, true]]);
    expect(screen.getByTestId("import.report")).toBeTruthy();
  });

  it("narrow: a drop does nothing", async () => {
    const { api } = shown([preview as AnkiImportReport]);
    const pane = screen.getByTestId("import.file").closest("[role=presentation]")!;
    await fireEvent.drop(pane, { dataTransfer: { types: ["Files"], files: [file] } });
    expect(api.importAnki).not.toHaveBeenCalled();
  });
});
