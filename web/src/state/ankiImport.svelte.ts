// Import from Anki (spec 053b): choose an export, read the API's dry-run report, then import it with the same file.
// The file is only ever sent to the API (`POST /import/anki`); nothing here reads or keeps its contents.

import { ApiError, type Api } from "../lib/api";
import type { AnkiImportReport, AnkiSkipReason } from "../lib/types";

export interface AnkiImportEnvironment {
  /** No credential left: the app shows sign-in with "You were signed out." */
  onSignedOut(): void;
  /** Notes were added: the deck and the study queue reload. */
  onImported(): void;
}

/** `empty` also covers an error on the dry run: the picker shows again, with `error` under it. */
export type AnkiImportPhase = "empty" | "reading" | "preview" | "importing" | "done";

export class AnkiImportStore {
  phase = $state<AnkiImportPhase>("empty");
  file = $state<File | null>(null);
  /** The dry run's report in `preview` and `importing`, the import's in `done`. */
  report = $state<AnkiImportReport | null>(null);
  /** The dry run failed: shown under the picker. */
  error = $state<string | null>(null);
  /** The import failed: shown under the Import button; the report stays. */
  importError = $state<string | null>(null);

  constructor(
    private readonly api: Pick<Api, "importAnki">,
    private readonly env: AnkiImportEnvironment,
  ) {}

  /** A file can be chosen (or dropped) unless a request is in flight. */
  get canChoose(): boolean {
    return this.phase !== "reading" && this.phase !== "importing";
  }

  /** A file chosen or dropped: the dry run. */
  async choose(file: File) {
    if (!this.canChoose) return;
    this.file = file;
    this.report = null;
    this.error = null;
    this.importError = null;
    this.phase = "reading";
    try {
      const report = await this.api.importAnki(file, true);
      this.report = report;
      this.phase = "preview";
    } catch (error) {
      if (error instanceof ApiError && error.kind === "unauthorized") return this.env.onSignedOut();
      this.file = null;
      this.error = readError(error, file.name);
      this.phase = "empty";
    }
  }

  /** "Import N Notes": the same file again, for real. */
  async confirm() {
    const file = this.file;
    if (this.phase !== "preview" || !file || !this.report || this.report.notes.imported === 0) return;
    this.importError = null;
    this.phase = "importing";
    try {
      const report = await this.api.importAnki(file, false);
      this.report = report;
      this.phase = "done";
      this.env.onImported();
    } catch (error) {
      if (error instanceof ApiError && error.kind === "unauthorized") return this.env.onSignedOut();
      this.importError = "Couldn’t import. Nothing was added. Try again.";
      this.phase = "preview";
    }
  }

  /** "Import Another File": back to the picker. */
  reset() {
    if (!this.canChoose) return;
    this.file = null;
    this.report = null;
    this.error = null;
    this.importError = null;
    this.phase = "empty";
  }
}

/** A file the API turned down (413, 422): its name, then the API's own message. Anything else: try again. */
function readError(error: unknown, name: string): string {
  if (error instanceof ApiError && error.kind === "tooLarge") {
    return `“${name}”: ${error.detail ?? "This file is over 100 MB. Export again with “Include media” unticked."}`;
  }
  if (error instanceof ApiError && error.kind === "invalid") {
    return `“${name}”: ${error.detail ?? "This is not an Anki export (.apkg or .colpkg)."}`;
  }
  return "Couldn’t read the file. Try again.";
}

// ---------- The report's copy (spec 053 "Design notes") ----------

/** 1,180 */
export const count = (n: number) => n.toLocaleString("en");
const plural = (n: number, word: string) => `${count(n)} ${word}${n === 1 ? "" : "s"}`;

/** "French vocabulary.apkg" → ["French vocabulary", ".apkg"]: the name truncates in the middle, the extension stays. */
export function splitExtension(name: string): [stem: string, extension: string] {
  const dot = name.lastIndexOf(".");
  return dot > 0 ? [name.slice(0, dot), name.slice(dot)] : [name, ""];
}

/** The name cut in the middle as Finder does, to the longest that `fits`: "French voca…ry.apkg". The extension and the
 *  stem's last 2 characters stay, right after the ellipsis. When even "…ry.apkg" is too long, that is what is shown. */
export function middleTruncate(name: string, fits: (text: string) => boolean): string {
  if (fits(name)) return name;
  const [stem, extension] = splitExtension(name);
  const end = stem.slice(-2) + extension;
  const cut = (keep: number) => `${stem.slice(0, keep).trimEnd()}…${end}`;
  // The longest head that fits: binary search over 0 ..< stem.length - 2 characters (a longer text never fits better).
  let [low, high] = [0, Math.max(0, stem.length - 3)];
  while (low < high) {
    const mid = Math.ceil((low + high) / 2);
    if (fits(cut(mid))) low = mid;
    else high = mid - 1;
  }
  return cut(low);
}

/** "48.2 MB", or "3 KB" under a megabyte (decimal units, as Finder). */
export function fileSize(bytes: number): string {
  if (bytes < 1_000_000) return `${Math.max(1, Math.round(bytes / 1000))} KB`;
  return `${(bytes / 1_000_000).toFixed(1)} MB`;
}

export interface ReportRow {
  label: string;
  value: string;
}

const skipLabels: Record<AnkiSkipReason, string> = {
  cloze: "Cloze notes",
  unsupported_note_type: "Other note types",
  media_only: "Only an image or audio",
  empty_field: "Empty front or back",
  suspended: "Suspended",
};

/** Not Imported: notes already in the deck, then the skip reasons with a count, in the design's order. */
export function notImportedRows(report: AnkiImportReport): ReportRow[] {
  const duplicates = report.notes.duplicates;
  const already = duplicates > 0 ? [{ label: "Already in your deck", value: plural(duplicates, "note") }] : [];
  const skipped = (Object.keys(skipLabels) as AnkiSkipReason[]).flatMap((reason) => {
    const skip = report.skipped.find((s) => s.reason === reason);
    if (!skip || (skip.notes === 0 && skip.cards === 0)) return [];
    const value =
      reason === "suspended"
        ? plural(skip.cards, "card")
        : `${plural(skip.notes, "note")} · ${plural(skip.cards, "card")}`;
    return [{ label: skipLabels[reason], value }];
  });
  return [...already, ...skipped];
}

/** Left Out: what the imported notes lose, the rows with a count. */
export function leftOutRows(report: AnkiImportReport): ReportRow[] {
  const d = report.dropped;
  const rows: [number, string, string][] = [
    [d.images, "Images", count(d.images)],
    [d.audio, "Audio", count(d.audio)],
    [d.formatting, "Formatting", plural(d.formatting, "field")],
    [d.fields, "Extra fields", count(d.fields)],
    [d.tags, "Tags", plural(d.tags, "note")],
    [d.decks, "Decks, merged into one", count(d.decks)],
    [d.math, "Math, kept as plain text", count(d.math)],
  ];
  return rows.filter(([n]) => n > 0).map(([, label, value]) => ({ label, value }));
}

/** Will Import's footnote; with nothing to import, the only line in its place. */
export function willImportNote(report: AnkiImportReport): string {
  if (report.notes.imported === 0) {
    const { found, duplicates } = report.notes;
    return found > 0 && duplicates === found
      ? "Everything in this file is already in your deck."
      : "Nothing in this file can be imported.";
  }
  if (!report.scheduling_included) {
    return "This file has no review history, so every card starts as new. To keep your progress, export again with “Include scheduling information” ticked.";
  }
  return "Cards keep their schedule from Anki. New cards come in steps, as they do now.";
}

/** "Import 1,180 Notes", "Import 1 Note". */
export const confirmLabel = (report: AnkiImportReport) =>
  `Import ${count(report.notes.imported)} ${report.notes.imported === 1 ? "Note" : "Notes"}`;

/** Done: "1,180 notes imported" over "2,290 cards, with their schedule from Anki." */
export function doneText(report: AnkiImportReport): { title: string; detail: string } {
  const cards = plural(report.cards.imported, "card");
  return {
    title: `${plural(report.notes.imported, "note")} imported`,
    detail:
      report.scheduling.new === report.cards.imported
        ? `${cards}, all new.`
        : `${cards}, with their schedule from Anki.`,
  };
}
