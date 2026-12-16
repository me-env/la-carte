// The note editor's markup (spec 034 ACs 28–32): the type control, fields and hint, Save and ⌘/Ctrl+Enter, the photo
// preview, the directions, Delete card, and "Discard changes?".
import { fireEvent, render, screen } from "@testing-library/svelte";
import { describe, expect, it, vi } from "vitest";
import NoteEditor from "../src/components/NoteEditor.svelte";
import { ApiError } from "../src/lib/api";
import type { Note } from "../src/lib/types";
import { EditorStore } from "../src/state/editor.svelte";
import { note, settle } from "./fakes";
import noteLocation from "./fixtures/geo/note-location.json";
import noteStation from "./fixtures/note-station.json";
import noteStationMap from "./fixtures/station-map/note-station-map.json";

const ada = note(
  "ada",
  { type: "person", fields: { photo: "https://example.com/ada.jpg", name: "Ada Lovelace", description: "x" } },
  [[["photo"], ["name", "description"]]],
);

function shown(noteId: string | null = null, known?: Note, loadError: "notFound" | "offline" = "notFound") {
  const api = {
    note: vi.fn(async (): Promise<Note> => Promise.reject(new ApiError(loadError))),
    addNote: vi.fn(async () => note("new")),
    updateNote: vi.fn(async () => note("upd")),
    deleteNote: vi.fn(async (id: string) => void id),
  };
  const env = { onSignedOut: vi.fn(), onSaved: vi.fn(), onDeleted: vi.fn() };
  const store = new EditorStore(api, env, noteId, known, "http://127.0.0.1:8000");
  const onLeave = vi.fn();
  render(NoteEditor, { store, onLeave });
  return { store, api, env, onLeave };
}

const type = async (id: string, value: string) => fireEvent.input(screen.getByTestId(id), { target: { value } });
const save = () => screen.getByTestId("editor.save") as HTMLButtonElement;
const checked = (id: string) => screen.getByTestId(id).getAttribute("aria-checked");

describe("NoteEditor", () => {
  it("New card: Basic | Person, front and back, both directions checked (AC 28)", async () => {
    shown();
    await settle();
    expect(screen.getByRole("heading", { name: "New card" })).toBeTruthy();
    expect(screen.getByTestId("editor.type.basic").getAttribute("aria-pressed")).toBe("true");
    expect(screen.getByTestId("editor.type.person").getAttribute("aria-pressed")).toBe("false");
    expect(screen.getByTestId("editor.front").tagName).toBe("TEXTAREA");
    expect(screen.getByTestId("editor.back")).toBeTruthy();
    expect([checked("editor.direction.front-back"), checked("editor.direction.back-front")]).toEqual(["true", "true"]);
    expect(document.activeElement).toBe(screen.getByTestId("editor.front"));
  });

  it("Person: photo URL, name, description with its hint, nothing checked (AC 28)", async () => {
    shown();
    await fireEvent.click(screen.getByTestId("editor.type.person"));
    expect(screen.getByRole("heading", { name: "New person" })).toBeTruthy();
    expect(screen.getByTestId("editor.photo").getAttribute("type")).toBe("url");
    expect(screen.getByTestId("editor.name")).toBeTruthy();
    expect(screen.getByTestId("editor.description").getAttribute("placeholder")).toBe("Role, or how you know them");
    for (const id of ["photo-name+description", "name-photo+description", "description-name+photo"]) {
      expect(checked(`editor.direction.${id}`)).toBe("false");
    }
    expect(screen.getByTestId("editor.directionsHint").textContent?.trim()).toBe("Choose at least one direction");
  });

  it("Save is disabled until valid, then posts and reports; ⌘/Ctrl+Enter saves too (AC 29)", async () => {
    const { api, env } = shown();
    expect(save().disabled).toBe(true);
    await type("editor.front", "la carte");
    await fireEvent.keyDown(window, { key: "Enter", metaKey: true });
    expect(api.addNote).not.toHaveBeenCalled();
    await type("editor.back", "the menu");
    expect(save().disabled).toBe(false);
    await fireEvent.keyDown(window, { key: "Enter", ctrlKey: true });
    await settle();
    expect(api.addNote).toHaveBeenCalledOnce();
    expect(env.onSaved).toHaveBeenCalledOnce();
  });

  it("no direction: the hint and Save disabled; a 422's detail shows in editor.error (AC 29)", async () => {
    const { api } = shown();
    await type("editor.front", "a");
    await type("editor.back", "b");
    await fireEvent.click(screen.getByTestId("editor.direction.front-back"));
    await fireEvent.click(screen.getByTestId("editor.direction.back-front"));
    expect(screen.getByTestId("editor.directionsHint")).toBeTruthy();
    expect(save().disabled).toBe(true);
    await fireEvent.click(screen.getByTestId("editor.direction.front-back"));
    api.addNote.mockImplementation(async () => Promise.reject(new ApiError("invalid", "A basic note needs…")));
    await fireEvent.click(save());
    await settle();
    expect(screen.getByTestId("editor.error").textContent?.trim()).toBe("A basic note needs…");
  });

  it("Edit person: filled, its directions checked, the 88 px preview, Delete card (ACs 30, 31)", async () => {
    const { env } = shown("ada", ada);
    expect(screen.getByRole("heading", { name: "Edit person" })).toBe(document.activeElement); // §12 item 9
    expect(screen.queryByTestId("editor.type")).toBeNull();
    expect((screen.getByTestId("editor.name") as HTMLTextAreaElement).value).toBe("Ada Lovelace");
    expect(checked("editor.direction.photo-name+description")).toBe("true");
    const preview = screen.getByTestId("editor.photoPreview") as HTMLImageElement;
    expect([preview.src, preview.className]).toEqual([
      "https://example.com/ada.jpg",
      expect.stringContaining("size-22"),
    ]);
    await type("editor.photo", "");
    expect(screen.queryByTestId("editor.photoPreview")).toBeNull();
    const remove = screen.getByTestId("editor.delete");
    expect([remove.textContent?.trim(), remove.className]).toEqual([
      "Delete card",
      expect.stringContaining("destructive"),
    ]);
    await fireEvent.click(remove);
    await settle();
    expect(env.onDeleted).toHaveBeenCalledWith("ada");
  });

  it("a clean editor closes at once (AC 32)", async () => {
    const { onLeave } = shown("ada", ada);
    await fireEvent.click(screen.getByTestId("editor.close"));
    expect(onLeave).toHaveBeenCalledOnce();
  });

  it("a dirty one asks Discard changes?, focus on Keep editing (AC 32)", async () => {
    const { onLeave } = shown("ada", ada);
    await type("editor.description", "Mathematician");
    await fireEvent.click(screen.getByTestId("editor.close"));
    expect(onLeave).not.toHaveBeenCalled();
    expect(screen.getByText("Discard changes?")).toBeTruthy();
    expect(document.activeElement).toBe(screen.getByTestId("editor.keepEditing"));
    await fireEvent.click(screen.getByTestId("editor.keepEditing"));
    expect((screen.getByTestId("editor.keepEditing").closest("dialog") as HTMLDialogElement).open).toBe(false);
    // Esc on the sheet asks too.
    await fireEvent(screen.getByTestId("editor.close").closest("dialog")!, new Event("cancel", { cancelable: true }));
    await fireEvent.click(screen.getByTestId("editor.discard"));
    expect(onLeave).toHaveBeenCalledOnce();
  });

  it("closing the tab with changes asks the browser to confirm (AC 32)", async () => {
    shown();
    const clean = new Event("beforeunload", { cancelable: true });
    window.dispatchEvent(clean);
    expect(clean.defaultPrevented).toBe(false);
    await type("editor.front", "x");
    const dirty = new Event("beforeunload", { cancelable: true });
    window.dispatchEvent(dirty);
    expect(dirty.defaultPrevented).toBe(true);
  });

  it("an unknown note keeps the edit title, no Save, Couldn't load this card and the close button (AC 33)", async () => {
    const { onLeave } = shown("nope");
    await settle();
    expect(screen.getByTestId("editor.message").textContent?.trim()).toBe("Couldn't load this card");
    expect(screen.getByRole("heading").textContent).toBe("Edit card");
    expect(document.activeElement?.id).toBe("editor-title"); // not Close: no ring on open (§12 item 9)
    expect(screen.queryByTestId("editor.save")).toBeNull();
    await fireEvent.click(screen.getByTestId("editor.close"));
    expect(onLeave).toHaveBeenCalledOnce();
  });

  it("offline: the edit title, no Save, Can't reach your deck and Retry", async () => {
    shown("72a21122-280c-4a46-a2d0-417af93c7d91", undefined, "offline");
    await settle();
    expect(screen.getByTestId("editor.message").textContent?.trim()).toBe("Can't reach your deck");
    expect(screen.getByRole("heading").textContent).toBe("Edit card");
    expect(screen.queryByTestId("editor.save")).toBeNull();
    expect(screen.getByTestId("editor.retry")).toBeTruthy();
  });

  it("a station: read-only name, network, lines, cards and attribution; no Save, no type picker (spec 039 AC 25)", async () => {
    shown((noteStation as Note).id, noteStation as Note);
    expect(screen.getByRole("heading", { level: 2 }).textContent).toBe("Station");
    const section = screen.getByTestId("editor.station");
    expect(section.textContent).toContain("Châtelet");
    expect(section.textContent).toContain("Paris metro");
    expect(section.querySelector("textarea, input")).toBeNull();
    const lines = screen.getByTestId("editor.station.lines").querySelectorAll("[role=img]");
    expect([...lines].map((el) => el.getAttribute("aria-label"))).toEqual(["1", "4", "7", "11", "14"]);
    const cards = screen.getByTestId("editor.station.cards").children;
    expect([...cards].map((el) => el.textContent)).toEqual(["Neighbours · 1", "Lines"]);
    expect(screen.getByTestId("editor.station.attribution").textContent?.trim()).toBe(
      "Contains data from Île-de-France Mobilités (ODbL, Licence Ouverte 2.0)",
    );
    expect(screen.queryByTestId("editor.save")).toBeNull();
    expect(screen.queryByTestId("editor.type.basic")).toBeNull();
    expect(screen.getByTestId("editor.delete").textContent?.trim()).toBe("Delete station");
  });

  it("a mapped station lists its map card as 'Map' and adds the map's credit to the footer (spec 049 AC 27)", async () => {
    shown((noteStationMap as Note).id, noteStationMap as Note);
    const cards = screen.getByTestId("editor.station.cards").children;
    expect([...cards].map((el) => el.textContent)).toEqual(["Map", "Lines"]);
    const footer = [...screen.getByTestId("editor.station.attribution").children].map((el) => el.textContent?.trim());
    expect(footer).toEqual([
      "Contains data from Île-de-France Mobilités (ODbL, Licence Ouverte 2.0)",
      "Map data © OpenStreetMap contributors (ODbL)",
    ]);
  });

  it("a location: read-only name, map, position and its two cards; no Save; Delete deletes it (spec 056 AC 26)", async () => {
    const { api, env } = shown((noteLocation as Note).id, noteLocation as Note);
    expect(screen.getByRole("heading", { level: 2 }).textContent).toBe("Place");
    const section = screen.getByTestId("editor.location");
    expect(section.textContent).toContain("Lyon");
    expect(section.querySelector("textarea, input")).toBeNull();
    expect(screen.getByTestId("editor.location.map").textContent).toContain("France");
    expect(screen.getByTestId("editor.location.position").textContent).toContain("45.7640° N, 4.8357° E");
    const cards = screen.getAllByTestId("editor.location.cards").map((el) => el.textContent?.trim());
    expect(cards).toEqual(["Place it", "Name it"]);
    expect(screen.queryByTestId("editor.save")).toBeNull();
    expect(screen.queryByTestId("editor.type.basic")).toBeNull();
    expect(screen.getByTestId("editor.delete").textContent?.trim()).toBe("Delete place");
    await fireEvent.click(screen.getByTestId("editor.delete"));
    await settle();
    expect(api.deleteNote).toHaveBeenCalledWith(noteLocation.id);
    expect(env.onDeleted).toHaveBeenCalledWith(noteLocation.id);
  });

  it("the Add sheet's type choice stays Basic | Person (no location, spec 056 AC 26)", async () => {
    shown();
    await settle();
    const types = screen
      .getByTestId("editor.type.basic")
      .parentElement!.querySelectorAll("[data-testid^='editor.type.']");
    expect([...types].map((el) => el.getAttribute("data-testid"))).toEqual(["editor.type.basic", "editor.type.person"]);
  });

  it("an unmapped station's footer has the network's credit only", async () => {
    shown((noteStation as Note).id, noteStation as Note);
    expect(screen.getByTestId("editor.station.attribution").children.length).toBe(1);
  });

  it("the new-note type picker never offers Station (spec 039 AC 25)", async () => {
    shown();
    await settle();
    const options = [...document.querySelectorAll('[data-testid^="editor.type."]')];
    expect(options.map((el) => el.getAttribute("data-testid"))).toEqual(["editor.type.basic", "editor.type.person"]);
  });
});
