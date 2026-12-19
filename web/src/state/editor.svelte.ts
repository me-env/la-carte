// The note editor (specs 002, 014c, 027, 009b), the web port of iOS `NoteEditorFeature`: a new note or an existing
// one, its type's fields and the directions to study. A catalog direction shows one field and asks for every other
// non-empty one; directions an agent added outside the catalog are listed too.

import { ApiError, type Api } from "../lib/api";
import { displayablePhoto } from "../lib/photo";
import { noteFields, type Direction, type Note, type NoteType } from "../lib/types";

export type EditorPhase = "loading" | "editing" | "notFound" | "offline";

export interface EditorEnvironment {
  onSignedOut(): void;
  onSaved(note: Note): void;
  onDeleted(id: string): void;
}

/** One row of the Directions group. `answer` is null for a catalog direction (its answer follows the fields). */
export interface DirectionRow {
  id: string;
  label: string;
  prompt: string[];
  answer: string[] | null;
}

/** A note id is a UUID (with or without hyphens, as the API reads it): anything else, e.g. a truncated link, is no note. */
const uuid = /^[0-9a-f]{8}-?[0-9a-f]{4}-?[0-9a-f]{4}-?[0-9a-f]{4}-?[0-9a-f]{12}$/i;

/** The order of a catalog direction's answer fields in its label and id (spec 014c): name before photo. */
const answerOrder: Record<NoteType, string[]> = {
  basic: ["front", "back"],
  person: ["name", "photo", "description"],
  station: [],
  location: [],
};

/** Basic starts with both directions (spec 027); person with none, to be picked deliberately (014c). */
const defaultDirections: Record<NoteType, string[]> = {
  basic: ["front-back", "back-front"],
  person: [],
  station: [],
  location: [],
};

/** A station or a location is never saved from here (spec 039 decision 7, spec 056 decision 13): nothing to require. */
const requiredFields: Record<NoteType, string[]> = {
  basic: ["front", "back"],
  person: ["name"],
  station: [],
  location: [],
};

export const fieldLabels: Record<string, string> = {
  front: "Front",
  back: "Back",
  photo: "Photo URL",
  name: "Name",
  description: "Description",
  network: "Network",
  position: "Position",
  map: "Map",
};

export const fieldPlaceholders: Record<string, string> = {
  front: "Word or question",
  back: "Answer",
  photo: "https://…",
  name: "Name",
  description: "Role, or how you know them",
};

const capitalized = (name: string) => name.charAt(0).toUpperCase() + name.slice(1);

function isCatalogPrompt(type: NoteType, prompt: string[]): boolean {
  return prompt.length === 1 && noteFields[type].includes(prompt[0]!);
}

/** `<prompt>-<answer>`, fields joined by `+` (the iOS id): `front-back`, `photo-name+description`. */
export function directionId(type: NoteType, direction: Direction): string {
  const answer = isCatalogPrompt(type, direction.prompt)
    ? answerOrder[type].filter((name) => name !== direction.prompt[0])
    : (direction.answer ?? []);
  return `${direction.prompt.join("+")}-${answer.join("+")}`;
}

function emptyFields(type: NoteType): Record<string, string> {
  return Object.fromEntries(noteFields[type].map((name) => [name, ""]));
}

/** A URL the API accepts for a photo: http(s) with a host. */
function isWebURL(text: string): boolean {
  try {
    const url = new URL(text);
    return (url.protocol === "http:" || url.protocol === "https:") && url.hostname !== "";
  } catch {
    return false;
  }
}

export class EditorStore {
  phase = $state<EditorPhase>("loading");
  /** The note being edited; null for a new one. */
  note = $state.raw<Note | null>(null);
  type = $state<NoteType>("basic");
  fields = $state<Record<string, string>>(emptyFields("basic"));
  /** The ids of the directions that are on. */
  on = $state<string[]>(defaultDirections.basic);
  isSaving = $state(false);
  /** What the save in flight sent, to tell the edits made while it ran (rebase keeps them). */
  private sent: { fields: Record<string, string>; on: string[] } | null = null;
  /** A save was asked while one was in flight: one more runs once it lands. */
  private saveAgain = false;
  error = $state<string | null>(null);
  /** "Discard changes?" is on screen. */
  isDiscardShown = $state(false);

  constructor(
    private readonly api: Pick<Api, "note" | "addNote" | "updateNote" | "deleteNote">,
    private readonly env: EditorEnvironment,
    /** The note's id, null for a new note. */
    private readonly noteId: string | null,
    /** The note as the list already has it: no fetch. */
    known?: Note,
    /** The page's origin, for the photo preview. */
    private readonly origin = location.origin,
  ) {
    if (noteId === null) this.phase = "editing";
    else if (known) this.edit(known);
    else this.load();
  }

  load() {
    if (this.noteId === null) return;
    if (!uuid.test(this.noteId)) {
      this.phase = "notFound";
      return;
    }
    this.phase = "loading";
    this.api.note(this.noteId).then(
      (note) => this.edit(note),
      (error) => {
        const kind = error instanceof ApiError ? error.kind : "offline";
        if (kind === "unauthorized") return this.env.onSignedOut();
        // 422: the API rejected the id itself; like 404, retrying can't help.
        this.phase = kind === "notFound" || kind === "invalid" ? "notFound" : "offline";
      },
    );
  }

  private edit(note: Note) {
    this.note = note;
    this.type = note.type;
    this.fields = this.originalFields;
    this.on = this.originalOn;
    this.phase = "editing";
  }

  /** A station comes from its network: shown, deletable, never edited (spec 039 decision 7). A location too: agents
   *  add them, the app has no map picker (spec 056 decision 13). */
  get isReadOnly(): boolean {
    return this.note?.type === "station" || this.note?.type === "location";
  }

  /** Saved in the pane (wide): the saved note becomes the one loaded and the editor stays mounted. It is clean,
   *  unless something was typed or toggled while the save ran: those edits stay on screen, dirty. */
  rebase(note: Note) {
    const fields = this.fields;
    const on = this.on;
    const sent = this.sent;
    this.edit(note);
    if (sent && (JSON.stringify(fields) !== JSON.stringify(sent.fields) || on.join() !== sent.on.join())) {
      this.fields = fields;
      this.on = on;
    }
  }

  get title(): string {
    // An existing note keeps "Edit" while it loads or can't be loaded ("Edit card": its type is unknown then).
    if (this.note?.type === "station") return "Station";
    if (this.note?.type === "location") return "Place";
    return `${this.noteId === null && !this.note ? "New" : "Edit"} ${this.type === "person" ? "person" : "card"}`;
  }

  /** One direction per field of the type, then any other direction the note already has (e.g. from an agent). */
  get catalog(): DirectionRow[] {
    const type = this.type;
    const rows: DirectionRow[] = noteFields[type].map((name) => {
      const answer = answerOrder[type].filter((other) => other !== name);
      return {
        id: directionId(type, { prompt: [name] }),
        label: `${capitalized(name)} → ${answer.map(capitalized).join(" + ")}`,
        prompt: [name],
        answer: null,
      };
    });
    for (const card of this.note?.cards ?? []) {
      if (isCatalogPrompt(type, card.prompt)) continue;
      rows.push({
        id: directionId(type, card),
        label: `${card.prompt.map(capitalized).join(" + ")} → ${card.answer.map(capitalized).join(" + ")}`,
        prompt: card.prompt,
        answer: card.answer,
      });
    }
    return rows;
  }

  /** What the direction asks for now: a catalog direction asks for every other non-empty field. */
  private answerOf(row: DirectionRow): string[] {
    return row.answer ?? noteFields[this.type].filter((name) => name !== row.prompt[0] && this.filled(name));
  }

  private filled(name: string): boolean {
    return (this.fields[name] ?? "").trim() !== "";
  }

  private isComplete(row: DirectionRow): boolean {
    const answer = this.answerOf(row);
    return answer.length > 0 && [...row.prompt, ...answer].every((name) => this.filled(name));
  }

  /** An off direction that would show or ask for an empty field can't be turned on. */
  isUnavailable(row: DirectionRow): boolean {
    return !this.on.includes(row.id) && !this.isComplete(row);
  }

  /** The directions to save, in catalog order. */
  get directions(): Direction[] {
    return this.catalog
      .filter((row) => this.on.includes(row.id))
      .map((row) => ({ prompt: row.prompt, answer: this.answerOf(row) }));
  }

  /** The photo field once it's a URL the API accepts; a photo the note already has stays valid. */
  private get isPhotoValid(): boolean {
    const photo = (this.fields.photo ?? "").trim();
    return photo === "" || photo === this.note?.fields.photo || isWebURL(photo);
  }

  /** What the 88 px preview shows: a valid photo URL the page may load (`displayablePhoto`). */
  get photoPreview(): string | null {
    return this.isPhotoValid ? displayablePhoto(this.fields.photo, this.origin) : null;
  }

  get isValid(): boolean {
    const rows = this.catalog.filter((row) => this.on.includes(row.id));
    return (
      requiredFields[this.type].every((name) => this.filled(name)) &&
      rows.length > 0 &&
      rows.every((row) => this.isComplete(row)) &&
      this.isPhotoValid
    );
  }

  get canSave(): boolean {
    return this.phase === "editing" && !this.isReadOnly && this.isValid && !this.isSaving;
  }

  /** Save from 1024 px (web-app.md §14.8): only once something changed. */
  get canSaveChanges(): boolean {
    return this.isDirty && this.canSave;
  }

  private get originalFields(): Record<string, string> {
    return { ...emptyFields(this.type), ...this.note?.fields };
  }

  private get originalOn(): string[] {
    return this.note ? this.note.cards.map((card) => directionId(this.type, card)) : defaultDirections[this.type];
  }

  /** For a new note, the current type's empty fields and default directions count as unchanged. */
  get isDirty(): boolean {
    if (this.phase !== "editing") return false;
    const original = this.originalFields;
    const fieldsChanged = noteFields[this.type].some((name) => (this.fields[name] ?? "").trim() !== original[name]);
    const originalOn = this.originalOn;
    const directionsChanged = this.on.length !== originalOn.length || this.on.some((id) => !originalOn.includes(id));
    return fieldsChanged || directionsChanged;
  }

  /** Closing was asked (close button, Esc, Back): true when it may close now; a dirty editor asks first. */
  requestClose(): boolean {
    if (!this.isDirty) return true;
    this.isDiscardShown = true;
    return false;
  }

  /** Revert (from 1024 px): the fields and directions as loaded; a new note's are its type's empty ones again. */
  revert() {
    this.fields = this.originalFields;
    this.on = this.originalOn;
    this.error = null;
  }

  /** Basic | Person, new notes only: the type's empty fields and default directions. Not while the note saves: the
   *  saved note's type is the one sent. */
  setType(type: NoteType) {
    if (this.note || this.isSaving || type === this.type) return;
    this.type = type;
    this.fields = emptyFields(type);
    this.on = defaultDirections[type];
  }

  setField(name: string, value: string) {
    this.fields[name] = value;
  }

  toggle(row: DirectionRow) {
    if (this.on.includes(row.id)) this.on = this.on.filter((id) => id !== row.id);
    else if (!this.isUnavailable(row)) this.on = [...this.on, row.id];
  }

  /** `POST /notes` for a new note; `PATCH /notes/{id}` with only the changed fields (`""` clears one). */
  save() {
    if (this.sent) {
      this.saveAgain = true;
      return;
    }
    if (!this.canSave) return;
    this.isSaving = true;
    this.error = null;
    this.sent = { fields: { ...this.fields }, on: this.on };
    const trimmed = Object.fromEntries(noteFields[this.type].map((name) => [name, (this.fields[name] ?? "").trim()]));
    const note = this.note;
    let request: Promise<Note>;
    if (note) {
      const original = this.originalFields;
      const changed = Object.fromEntries(Object.entries(trimmed).filter(([name, value]) => value !== original[name]));
      request = this.api.updateNote(note.id, { fields: changed, directions: this.directions });
    } else {
      request = this.api.addNote({ type: this.type, fields: trimmed, directions: this.directions });
    }
    request.then(
      (saved) => {
        this.isSaving = false;
        this.env.onSaved(saved);
        this.sent = null;
        // The queued save runs only in an editor that stayed open on the saved note (rebase), with edits left to save.
        const again = this.saveAgain && this.note === saved && this.isDirty;
        this.saveAgain = false;
        if (again) this.save();
      },
      (error) => {
        this.isSaving = false;
        this.sent = null;
        this.saveAgain = false;
        if (error instanceof ApiError && error.kind === "unauthorized") return this.env.onSignedOut();
        this.error =
          error instanceof ApiError && error.kind === "invalid" && error.detail
            ? error.detail
            : "Couldn't save. Check your connection.";
      },
    );
  }

  /** "Delete card": the note and all its cards (an already deleted note counts as deleted). */
  delete() {
    const note = this.note;
    if (!note || this.isSaving) return;
    this.isSaving = true;
    this.error = null;
    this.api.deleteNote(note.id).then(
      () => this.env.onDeleted(note.id),
      (error) => {
        this.isSaving = false;
        if (error instanceof ApiError && error.kind === "unauthorized") return this.env.onSignedOut();
        if (error instanceof ApiError && error.kind === "notFound") return this.env.onDeleted(note.id);
        this.error = "Couldn't delete the card. Try again.";
      },
    );
  }
}
