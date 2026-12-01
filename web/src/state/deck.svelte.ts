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
  /** The last load without a query, kept by saves and deletes: emptying the search shows it at once instead of an
   *  empty list ("No cards yet" flashing until the reload answers). Null until then, and after a failed load. */
  private deck: Note[] | null = null;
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
        if (!query) {
          this.total = notes.length;
          this.deck = notes;
        }
        this.phase = "loaded";
      },
      (error) => {
        if (id !== this.loadId) return;
        this.loadPending = false;
        this.notes = [];
        this.deck = null;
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
    if (query.trim()) this.searchTimer = setTimeout(() => this.load(), searchDelay);
    else this.showDeck();
  }

  /** The clear button or Esc: every note comes back at once, no pause (web-app.md §12 item 10). */
  clearSearch() {
    this.search("");
  }

  /** The search is empty: the last unfiltered list now (or loading, never "No cards yet"), refreshed behind it. */
  private showDeck() {
    if (this.deck) this.notes = this.deck;
    else this.phase = "loading";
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
    const deckIndex = this.deck?.findIndex((other) => other.id === id) ?? -1;
    this.notes = this.notes.filter((other) => other.id !== id);
    this.deck = this.deck?.filter((other) => other.id !== id) ?? null;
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
          this.notes = inserted(this.notes, index, note);
          if (this.deck && deckIndex >= 0) this.deck = inserted(this.deck, deckIndex, note);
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
    this.notes = updatedOrInserted(this.notes, note);
    if (this.deck) this.deck = updatedOrInserted(this.deck, note);
  }

  /** The editor deleted the note. */
  removed(id: string) {
    this.notes = this.notes.filter((note) => note.id !== id);
    this.deck = this.deck?.filter((note) => note.id !== id) ?? null;
    this.count(-1);
  }

  private count(change: number) {
    if (this.total !== null) this.total += change;
  }
}

/** `notes` with `note` back at `index` (or last, if the list got shorter); unchanged if a reload already brought it
 *  back (a duplicate id would break the keyed list). */
function inserted(notes: Note[], index: number, note: Note): Note[] {
  if (notes.some((other) => other.id === note.id)) return notes;
  const copy = [...notes];
  copy.splice(Math.min(index, copy.length), 0, note);
  return copy;
}

/** `notes` with `note` changed in place, or first if it's new. */
function updatedOrInserted(notes: Note[], note: Note): Note[] {
  const known = notes.some((other) => other.id === note.id);
  return known ? notes.map((other) => (other.id === note.id ? note : other)) : [note, ...notes];
}
