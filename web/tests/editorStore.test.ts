// The note editor's logic (spec 034 ACs 28–32, specs 014c, 027): defaults, validity, the bodies it sends, dirty.
import { describe, expect, it, vi } from "vitest";
import { ApiError, type Api } from "../src/lib/api";
import type { Note } from "../src/lib/types";
import { EditorStore } from "../src/state/editor.svelte";
import { note, settle } from "./fakes";
import noteStation from "./fixtures/note-station.json";

const station = noteStation as Note;

const ada = note(
  "ada",
  { type: "person", fields: { photo: "https://example.com/ada.jpg", name: "Ada Lovelace", description: "" } },
  [[["photo"], ["name"]]],
);

function setup(noteId: string | null = null, known?: Note, fetched: () => Promise<Note> = async () => ada) {
  const api = {
    note: vi.fn(fetched),
    addNote: vi.fn(async () => note("new")),
    updateNote: vi.fn<Api["updateNote"]>(async () => note("upd")),
    deleteNote: vi.fn(async (id: string) => void id),
  };
  const env = { onSignedOut: vi.fn(), onSaved: vi.fn(), onDeleted: vi.fn() };
  return { store: new EditorStore(api, env, noteId, known, "http://127.0.0.1:8000"), api, env };
}

const ids = (store: EditorStore) => store.catalog.map((row) => row.id);

describe("EditorStore: a new note", () => {
  it("starts as Basic with both directions on (027), not valid, not dirty", () => {
    const { store } = setup();
    expect([store.title, store.type, store.phase]).toEqual(["New card", "basic", "editing"]);
    expect(ids(store)).toEqual(["front-back", "back-front"]);
    expect(store.on).toEqual(["front-back", "back-front"]);
    expect(store.isValid).toBe(false);
    expect(store.isDirty).toBe(false);
  });

  it("Person: photo, name, description; the three iOS directions, none on (014c)", () => {
    const { store } = setup();
    store.setType("person");
    expect(store.title).toBe("New person");
    expect(store.fields).toEqual({ photo: "", name: "", description: "" });
    expect(ids(store)).toEqual(["photo-name+description", "name-photo+description", "description-name+photo"]);
    expect(store.catalog.map((row) => row.label)).toEqual([
      "Photo → Name + Description",
      "Name → Photo + Description",
      "Description → Name + Photo",
    ]);
    expect(store.on).toEqual([]);
    expect(store.isDirty).toBe(false);
  });

  it("is valid with front and back and a direction; none on is invalid (the hint's case)", () => {
    const { store } = setup();
    store.setField("front", " la carte ");
    expect(store.isValid).toBe(false);
    store.setField("back", "the menu");
    expect(store.isValid).toBe(true);
    for (const row of store.catalog) store.toggle(row);
    expect(store.on).toEqual([]);
    expect(store.isValid).toBe(false);
  });

  it("a person needs a name and a direction whose fields are filled; off ones that can't work stay off", () => {
    const { store } = setup();
    store.setType("person");
    store.setField("name", "Ada");
    const [photoRow, nameRow] = store.catalog;
    expect(store.isUnavailable(photoRow!)).toBe(true); // no photo
    store.toggle(photoRow!);
    expect(store.on).toEqual([]);
    expect(store.isUnavailable(nameRow!)).toBe(true); // nothing to answer yet
    store.setField("description", "first programmer");
    store.toggle(nameRow!);
    expect(store.isValid).toBe(true);
    expect(store.directions).toEqual([{ prompt: ["name"], answer: ["description"] }]);
  });

  it("a photo must be an http(s) URL; only a loadable one gets a preview", () => {
    const { store } = setup();
    store.setType("person");
    store.setField("name", "Ada");
    store.setField("description", "x");
    store.toggle(store.catalog[1]!);
    store.setField("photo", "ftp://example.com/a.jpg");
    expect([store.isValid, store.photoPreview]).toEqual([false, null]);
    store.setField("photo", "http://example.com/a.jpg");
    expect([store.isValid, store.photoPreview]).toEqual([true, null]);
    store.setField("photo", "https://example.com/a.jpg");
    expect(store.photoPreview).toBe("https://example.com/a.jpg");
  });

  it("posts the whole note, trimmed, with its directions, and reports the saved note", async () => {
    const { store, api, env } = setup();
    store.setField("front", " la carte ");
    store.setField("back", "the menu");
    store.save();
    expect(store.canSave).toBe(false); // saving
    await settle();
    expect(api.addNote).toHaveBeenCalledWith({
      type: "basic",
      fields: { front: "la carte", back: "the menu" },
      directions: [
        { prompt: ["front"], answer: ["back"] },
        { prompt: ["back"], answer: ["front"] },
      ],
    });
    expect(env.onSaved).toHaveBeenCalledWith(note("new"));
  });

  it("a 422 shows its detail; other failures the iOS message", async () => {
    const { store, api } = setup();
    store.setField("front", "a");
    store.setField("back", "b");
    api.addNote.mockImplementationOnce(async () => Promise.reject(new ApiError("invalid", "Field 'photo' must be…")));
    store.save();
    await settle();
    expect(store.error).toBe("Field 'photo' must be…");
    api.addNote.mockImplementationOnce(async () => Promise.reject(new ApiError("offline")));
    store.save();
    await settle();
    expect(store.error).toBe("Couldn't save. Check your connection.");
    expect(store.canSave).toBe(true);
  });

  it("is dirty once a field or a direction changes; switching type alone isn't", () => {
    const { store } = setup();
    store.setType("person");
    expect(store.isDirty).toBe(false);
    store.setField("name", "  ");
    expect(store.isDirty).toBe(false); // whitespace only
    store.setField("name", "Ada");
    expect(store.isDirty).toBe(true);
    expect(store.requestClose()).toBe(false);
    expect(store.isDiscardShown).toBe(true);
  });

  it("a clean editor may close at once", () => {
    const { store } = setup();
    expect(store.requestClose()).toBe(true);
    expect(store.isDiscardShown).toBe(false);
  });
});

describe("EditorStore: an existing note", () => {
  it("fills the fields and checks its directions; no fetch when the list has it", () => {
    const { store, api } = setup("ada", ada);
    expect(api.note).not.toHaveBeenCalled();
    expect(store.title).toBe("Edit person");
    expect(store.fields).toEqual({ photo: "https://example.com/ada.jpg", name: "Ada Lovelace", description: "" });
    expect(store.on).toEqual(["photo-name+description"]);
    expect(store.isDirty).toBe(false);
    store.setType("basic");
    expect(store.type).toBe("person"); // the type is fixed once created
  });

  it('patches only the changed fields ("" clears one) and the full set of directions', async () => {
    const basic = note("n1", { fields: { front: "la carte", back: "the map" } });
    const { store, api, env } = setup("n1", basic);
    expect(store.title).toBe("Edit card");
    store.setField("back", "the menu ");
    store.toggle(store.catalog[1]!);
    expect(store.isDirty).toBe(true);
    store.save();
    await settle();
    expect(api.updateNote).toHaveBeenCalledWith("n1", {
      fields: { back: "the menu" },
      directions: [{ prompt: ["front"], answer: ["back"] }],
    });
    expect(env.onSaved).toHaveBeenCalledWith(note("upd"));
  });

  it('clears a field with ""', async () => {
    const { store, api } = setup("ada", { ...ada, fields: { ...ada.fields, description: "Mathematician" } });
    store.setField("description", "");
    store.save();
    await settle();
    expect(api.updateNote.mock.calls[0]![1]).toEqual({
      fields: { description: "" },
      directions: [{ prompt: ["photo"], answer: ["name"] }],
    });
  });

  it("keeps a direction an agent added outside the catalog", () => {
    const odd = note("o", { type: "person", fields: { photo: "", name: "Ada", description: "x" } }, [
      [["name", "description"], ["photo"]],
    ]);
    const { store } = setup("o", odd);
    expect(ids(store)).toContain("name+description-photo");
    expect(store.on).toEqual(["name+description-photo"]);
  });

  it("loads a deep-linked note; an unknown id says so", async () => {
    const id = "72a21122-280c-4a46-a2d0-417af93c7d91";
    const found = setup(id);
    expect(found.store.phase).toBe("loading");
    await settle();
    expect([found.store.phase, found.store.fields.name]).toEqual(["editing", "Ada Lovelace"]);

    const missing = setup(id, undefined, async () => Promise.reject(new ApiError("notFound")));
    await settle();
    expect(missing.store.phase).toBe("notFound");
    expect(missing.store.isDirty).toBe(false);

    const offline = setup(id, undefined, async () => Promise.reject(new ApiError("offline")));
    await settle();
    expect(offline.store.phase).toBe("offline");
  });

  it("a malformed id is not found: a 422 is, and a non-UUID never reaches the API (AC 33)", async () => {
    const rejected = setup("72a21122280c4a46a2d0417af93c7d91", undefined, async () =>
      Promise.reject(new ApiError("invalid", "value is not a valid uuid")),
    );
    await settle();
    expect(rejected.api.note).toHaveBeenCalledOnce();
    expect(rejected.store.phase).toBe("notFound");

    const malformed = setup("not-a-note");
    expect(malformed.store.phase).toBe("notFound");
    await settle();
    expect(malformed.api.note).not.toHaveBeenCalled();
    expect(malformed.store.phase).toBe("notFound");
  });

  it("Delete card deletes the note; a failure says so", async () => {
    const { store, api, env } = setup("ada", ada);
    store.delete();
    await settle();
    expect(api.deleteNote).toHaveBeenCalledWith("ada");
    expect(env.onDeleted).toHaveBeenCalledWith("ada");

    const failing = setup("ada", ada);
    failing.api.deleteNote.mockImplementation(async () => Promise.reject(new ApiError("failed")));
    failing.store.delete();
    await settle();
    expect(failing.store.error).toBe("Couldn't delete the card. Try again.");
    expect(failing.env.onDeleted).not.toHaveBeenCalled();
  });

  it("an unauthorized save signs out", async () => {
    const { store, api, env } = setup("ada", ada);
    api.updateNote.mockImplementation(async () => Promise.reject(new ApiError("unauthorized")));
    store.save();
    await settle();
    expect(env.onSignedOut).toHaveBeenCalledOnce();
  });
});

describe("EditorStore: Revert and Save from 1024 px (AC 54)", () => {
  it("Revert puts back the loaded note's fields and directions; the editor is clean again", () => {
    const { store } = setup("ada", ada);
    expect(store.canSaveChanges).toBe(false);
    store.setField("description", "Mathematician");
    store.toggle(store.catalog[1]!);
    expect(store.isDirty).toBe(true);
    expect(store.canSaveChanges).toBe(true);
    store.revert();
    expect(store.fields).toEqual({ photo: "https://example.com/ada.jpg", name: "Ada Lovelace", description: "" });
    expect(ids(store).filter((id) => store.on.includes(id))).toEqual(["photo-name+description"]);
    expect([store.isDirty, store.canSaveChanges]).toEqual([false, false]);
  });

  it("Revert empties a new note and keeps its type; Save needs a change that is valid", () => {
    const { store } = setup();
    store.setType("person");
    store.setField("description", "Mathematician");
    expect([store.isDirty, store.canSaveChanges]).toEqual([true, false]); // dirty, but no name: invalid
    store.revert();
    expect(store.type).toBe("person");
    expect(store.fields).toEqual({ photo: "", name: "", description: "" });
    expect(store.isDirty).toBe(false);
  });

  it("Revert clears a save error", async () => {
    const { store, api } = setup("ada", ada);
    api.updateNote.mockRejectedValueOnce(new ApiError("offline"));
    store.setField("description", "Mathematician");
    store.save();
    await settle();
    expect(store.error).not.toBeNull();
    store.revert();
    expect(store.error).toBeNull();
  });

  it("rebase on the saved note: the same store, clean, the saved values loaded (Revert goes back to them)", () => {
    const { store } = setup("ada", ada);
    store.setField("description", "Mathematician");
    const saved = { ...ada, fields: { ...ada.fields, description: "Mathematician" } };
    store.rebase(saved);
    expect(store.note).toBe(saved);
    expect(store.fields.description).toBe("Mathematician");
    expect([store.isDirty, store.canSaveChanges]).toEqual([false, false]);
    store.setField("description", "Poet");
    store.revert();
    expect(store.fields.description).toBe("Mathematician");
  });

  it("rebase after a save keeps what was typed while it ran: the editor stays dirty", async () => {
    const { store, api, env } = setup("ada", ada);
    env.onSaved.mockImplementation((saved: Note) => store.rebase(saved));
    const response = Promise.withResolvers<Note>();
    api.updateNote.mockReturnValueOnce(response.promise);
    store.setField("description", "Mathematician");
    store.save();
    store.setField("description", "Mathematician, poet");
    const saved = { ...ada, fields: { ...ada.fields, description: "Mathematician" } };
    response.resolve(saved);
    await settle();
    expect(store.note).toBe(saved);
    expect(store.fields.description).toBe("Mathematician, poet");
    expect([store.isDirty, store.canSaveChanges]).toEqual([true, true]);
    store.revert();
    expect(store.fields.description).toBe("Mathematician");
  });

  it("rebase after a save with nothing typed while it ran loads the saved note: clean", async () => {
    const { store, api, env } = setup("ada", ada);
    env.onSaved.mockImplementation((saved: Note) => store.rebase(saved));
    api.updateNote.mockResolvedValueOnce({ ...ada, fields: { ...ada.fields, description: "Mathematician" } });
    store.setField("description", " Mathematician ");
    store.save();
    await settle();
    expect(store.fields.description).toBe("Mathematician");
    expect(store.isDirty).toBe(false);
  });

  it("a save asked while one runs queues one more, sent once the first lands with only what changed since", async () => {
    const { store, api, env } = setup("ada", ada);
    env.onSaved.mockImplementation((saved: Note) => store.rebase(saved));
    const first = Promise.withResolvers<Note>();
    api.updateNote.mockReturnValueOnce(first.promise);
    store.setField("description", "Mathematician");
    store.save();
    store.setField("name", "Ada King");
    store.save();
    store.save();
    expect(api.updateNote).toHaveBeenCalledTimes(1);
    const saved = { ...ada, fields: { ...ada.fields, description: "Mathematician" } };
    api.updateNote.mockResolvedValueOnce({ ...saved, fields: { ...saved.fields, name: "Ada King" } });
    first.resolve(saved);
    await settle();
    expect(api.updateNote).toHaveBeenCalledTimes(2);
    expect(api.updateNote.mock.calls[1]![1].fields).toEqual({ name: "Ada King" });
    await settle();
    expect([store.isSaving, store.isDirty]).toEqual([false, false]);
  });

  it("a queued save is dropped when nothing is left to save, the editor closed (no rebase) or the save failed", async () => {
    // Nothing typed after the key: the queued save has nothing to send.
    const clean = setup("ada", ada);
    clean.env.onSaved.mockImplementation((saved: Note) => clean.store.rebase(saved));
    clean.api.updateNote.mockImplementation(async () => ({
      ...ada,
      fields: { ...ada.fields, description: "Mathematician" },
    }));
    clean.store.setField("description", "Mathematician");
    clean.store.save();
    clean.store.save();
    await settle();
    expect(clean.api.updateNote).toHaveBeenCalledTimes(1);

    // Phone: the editor closes on save, never rebased; a key during the save must not save again.
    const closed = setup("ada", ada);
    closed.store.setField("description", "Mathematician");
    closed.store.save();
    closed.store.setField("description", "Poet");
    closed.store.save();
    await settle();
    expect(closed.api.updateNote).toHaveBeenCalledTimes(1);

    // A failed save drops the queue: the error shows, nothing is retried behind the user's back.
    const failed = setup("ada", ada);
    failed.env.onSaved.mockImplementation((saved: Note) => failed.store.rebase(saved));
    failed.api.updateNote.mockRejectedValueOnce(new ApiError("offline"));
    failed.store.setField("description", "Mathematician");
    failed.store.save();
    failed.store.save();
    await settle();
    expect(failed.api.updateNote).toHaveBeenCalledTimes(1);
    expect(failed.store.error).not.toBeNull();
    // The next save lands with an edit typed meanwhile: no key was pressed during it, so no third call.
    const retry = Promise.withResolvers<Note>();
    failed.api.updateNote.mockReturnValueOnce(retry.promise);
    failed.store.save();
    failed.store.setField("description", "Poet");
    retry.resolve({ ...ada, fields: { ...ada.fields, description: "Mathematician" } });
    await settle();
    expect(failed.api.updateNote).toHaveBeenCalledTimes(2);
    expect([failed.store.fields.description, failed.store.isDirty]).toEqual(["Poet", true]);
  });

  it("a new note's type can't change while it saves: the saved note's type and fields stay consistent", async () => {
    const { store, api, env } = setup();
    env.onSaved.mockImplementation((saved: Note) => store.rebase(saved));
    const added = Promise.withResolvers<Note>();
    api.addNote.mockReturnValueOnce(added.promise);
    store.setField("front", "bonjour");
    store.setField("back", "hello");
    store.save();
    store.setType("person");
    expect(store.type).toBe("basic");
    added.resolve(note("new", { fields: { front: "bonjour", back: "hello" } }));
    await settle();
    expect(store.type).toBe("basic");
    expect(store.fields).toEqual({ front: "bonjour", back: "hello" });
    expect(store.isDirty).toBe(false);
  });

  it("a new note rebased on its saved note is edited from then on: its title, and the next save is a PATCH", async () => {
    const { store, api, env } = setup();
    env.onSaved.mockImplementation((saved: Note) => store.rebase(saved));
    store.setField("front", "bonjour");
    store.setField("back", "hello");
    api.addNote.mockResolvedValueOnce(note("new", { fields: { front: "bonjour", back: "hello" } }));
    store.save();
    await settle();
    expect([store.title, store.isDirty]).toEqual(["Edit card", false]);
    store.setField("back", "hi");
    store.save();
    expect(api.addNote).toHaveBeenCalledTimes(1);
    expect(api.updateNote).toHaveBeenCalledWith("new", expect.objectContaining({ fields: { back: "hi" } }));
  });

  it("a station is read-only: its title, no Save (spec 039 AC 25)", () => {
    const { store, api } = setup(station.id, station);
    expect([store.title, store.isReadOnly, store.canSave, store.isDirty]).toEqual(["Station", true, false, false]);
    expect(store.fields).toEqual({ name: "Châtelet", network: "Paris metro" });
    store.save();
    store.setType("basic");
    expect(api.updateNote).not.toHaveBeenCalled();
    expect(store.type).toBe("station");
  });
});
