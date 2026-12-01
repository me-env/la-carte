// Cards (specs 002, 009a, 014c, 028), the web port of iOS `DeckFeature`: the notes, newest first, the search field
// (0.3 s debounce, the latest request's answer wins) and delete (at once, as iOS's swipe).

import { ApiError, type Api } from "../lib/api";
import type { Note } from "../lib/types";

export type DeckPhase = "loading" | "loaded" | "offline";

export interface DeckEnvironment {
  /** No credential left: the app shows sign-in with "You were signed out." */
  onSignedOut(): void;
  /** A note was deleted: Study reloads its queue (iOS `deckChanged`). */
  onChanged(): void;
}

/** How long the search waits after the last keystroke (iOS: 0.3 s). */
export const searchDelay = 300;

export class DeckStore {
  notes = $state<Note[]>([]);
  query = $state("");
  phase = $state<DeckPhase>("loading");
  /** "Couldn't delete the card. Try again." after a failed delete, until the next one or a new search. */
  deleteFailed = $state(false);
  /** Every note in the deck, whatever the search (the sidebar's count, §14.5): set by a load without a query, then
   *  kept by new notes and deletes; null until then. */
  total = $state<number | null>(null);

  /** Each load gets a number; an answer whose number isn't the latest is dropped. */
  private loadId = 0;
  /** A load's answer hasn't come back yet. */
  private loadPending = false;
  private searchTimer: ReturnType<typeof setTimeout> | undefined;

  constructor(
    private readonly api: Pick<Api, "notes" | "deleteNote">,
    private readonly env: DeckEnvironment,
  ) {}

  /** What to say instead of rows, if anything. */
  get message(): { title: string; detail?: string } | null {
    if (this.phase === "offline") return { title: "Can't reach your deck" };
    if (this.phase !== "loaded" || this.notes.length > 0) return null;
    return this.query.trim()
      ? { title: "No matches" }
      : { title: "No cards yet", detail: "Ask your agent to add some" };
  }

  /** The footnote under the list: "9 notes · 14 cards". */
  get countText(): string {
    const cards = this.notes.reduce((sum, note) => sum + note.cards.length, 0);
    const plural = (count: number, word: string) => `${count} ${word}${count === 1 ? "" : "s"}`;
    return `${plural(this.notes.length, "note")} · ${plural(cards, "card")}`;
  }

  /** The sheet opened (or the editor saved): the notes for the current search, now. */
  load() {
    clearTimeout(this.searchTimer);
    const id = ++this.loadId;
    const query = this.query.trim();
    this.loadPending = true;
    this.api.notes(query || undefined).then(
      (notes) => {
        if (id !== this.loadId) return;
        this.loadPending = false;
        this.notes = notes;
        if (!query) this.total = notes.length;
        this.phase = "loaded";
      },
      (error) => {
        if (id !== this.loadId) return;
        this.loadPending = false;
        this.notes = [];
        if (error instanceof ApiError && error.kind === "unauthorized") return this.env.onSignedOut();
        this.phase = "offline";
      },
    );
  }

  /** The search field changed: one request once typing pauses for 0.3 s. */
  search(query: string) {
    this.query = query;
    this.deleteFailed = false;
    clearTimeout(this.searchTimer);
    this.searchTimer = setTimeout(() => this.load(), searchDelay);
  }

  /** The clear button or Esc: every note comes back at once, no pause (web-app.md §12 item 10). */
  clearSearch() {
    this.query = "";
    this.deleteFailed = false;
    this.load();
  }

  retry() {
    this.phase = "loading";
    this.load();
  }

  /** Deletes at once; a failure puts the row back where it was and says so. */
  delete(id: string) {
    const index = this.notes.findIndex((note) => note.id === id);
    const note = this.notes[index];
    if (!note) return;
    this.notes = this.notes.filter((other) => other.id !== id);
    this.deleteFailed = false;
    this.count(-1);
    // A load in flight may predate the delete and would bring the row back: drop its answer, and load again once the
    // delete is done (it may be the search the user is waiting for).
    const reload = this.loadPending;
    this.loadPending = false;
    this.loadId++;
    this.api.deleteNote(id).then(
      () => {
        this.env.onChanged();
        if (reload) this.load();
      },
      (error) => {
        if (error instanceof ApiError && error.kind === "unauthorized") return this.env.onSignedOut();
        if (error instanceof ApiError && error.kind === "notFound")
          this.env.onChanged(); // already gone
        else {
          const notes = [...this.notes];
          notes.splice(Math.min(index, notes.length), 0, note);
          this.notes = notes;
          this.count(+1);
          this.deleteFailed = true;
        }
        if (reload) this.load();
      },
    );
  }

  /** The editor saved `note` (`isNew`: it was just added): an edited row changes in place, a new one comes first
   *  (iOS `updateOrInsert(at: 0)`). */
  saved(note: Note, isNew: boolean) {
    if (isNew) this.count(+1);
    const known = this.notes.some((other) => other.id === note.id);
    this.notes = known ? this.notes.map((other) => (other.id === note.id ? note : other)) : [note, ...this.notes];
  }

  /** The editor deleted the note. */
  removed(id: string) {
    this.notes = this.notes.filter((note) => note.id !== id);
    this.count(-1);
  }

  private count(change: number) {
    if (this.total !== null) this.total += change;
  }
}
