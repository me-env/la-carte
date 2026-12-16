// Cards' markup and keys (spec 034 ACs 25–27): rows and their ids, the meta line, the search field and `/`, the row
// menu, Delete on a focused row, the messages.
import { cleanup, fireEvent, render, screen } from "@testing-library/svelte";
import { describe, expect, it, vi } from "vitest";
import Deck from "../src/components/Deck.svelte";
import { ApiError } from "../src/lib/api";
import type { Note, NoteType } from "../src/lib/types";
import { DeckStore } from "../src/state/deck.svelte";
import { note, settle } from "./fakes";

const ada = note(
  "ada",
  {
    type: "person",
    fields: { photo: "https://example.com/ada.jpg", name: "Ada Lovelace", description: "Mathematician" },
  },
  [[["photo"], ["name", "description"]]],
);

async function shown(notes: (query?: string, type?: NoteType) => Promise<Note[]> = async () => [note("n1"), ada]) {
  const api = { notes: vi.fn(notes), deleteNote: vi.fn(async (id: string) => void id) };
  const store = new DeckStore(api, { onSignedOut: vi.fn(), onChanged: vi.fn() });
  const props = { store, open: true, onClose: vi.fn(), onOpenNote: vi.fn(), onAdd: vi.fn(), onSettings: vi.fn() };
  render(Deck, props);
  store.load();
  await settle();
  return { ...props, api };
}

const text = (id: string) => screen.getByTestId(id).textContent?.replace(/\s+/g, " ").trim();

describe("Deck", () => {
  it("shows the title, the search field and one row per note with its meta line (AC 25)", async () => {
    await shown();
    expect(screen.getByRole("heading", { name: "Cards" })).toBe(document.activeElement); // the title, not Close (§12 item 9)
    expect(screen.getByTestId("deck.search").getAttribute("type")).toBe("search");
    expect(text("deck.row.n1")).toBe("New 2 directions front n1 back n1");
    expect(text("deck.row.n1.due")).toBe("New");
    expect(text("deck.row.n1.state")).toBe("2 directions");
    expect(screen.queryByTestId("deck.row.ada.state")).toBeNull(); // one card: nothing
    const photo = screen.getByTestId("deck.row.ada.photo") as HTMLImageElement;
    expect([photo.tagName, photo.src, photo.className]).toEqual([
      "IMG",
      "https://example.com/ada.jpg",
      expect.stringContaining("size-11"),
    ]);
    expect(text("deck.row.ada")).toContain("Ada Lovelace Mathematician");
    expect(text("deck.count")).toBe("2 notes · 3 cards");
    for (const name of ["front n1", "back n1"]) expect(screen.getByText(name).className).toContain("truncate");
  });

  it("a photo the CSP would block (plain http) is the placeholder, never an <img>", async () => {
    await shown(async () => [{ ...ada, fields: { ...ada.fields, photo: "http://example.com/a.jpg" } }]);
    expect(screen.getByTestId("deck.row.ada.photo").tagName).toBe("SPAN");
  });

  it("card text is text: markup in a field is shown, never parsed", async () => {
    await shown(async () => [note("x", { fields: { front: "<img src=x onerror=alert(1)>", back: "<b>b</b>" } })]);
    expect(document.querySelector("[data-testid='deck.row.x'] img")).toBeNull();
    expect(text("deck.row.x")).toContain("<img src=x onerror=alert(1)>");
  });

  it("Close, Settings, Add and a row's click call up (AC 25, 27, 36)", async () => {
    const { onClose, onAdd, onSettings, onOpenNote } = await shown();
    await fireEvent.click(screen.getByTestId("deck.close"));
    await fireEvent.click(screen.getByTestId("deck.settings"));
    await fireEvent.click(screen.getByTestId("deck.add"));
    await fireEvent.click(screen.getByTestId("deck.row.ada"));
    expect([onClose.mock.calls.length, onSettings.mock.calls.length, onAdd.mock.calls.length]).toEqual([1, 1, 1]);
    expect(onOpenNote).toHaveBeenCalledWith("ada");
  });

  it("/ focuses the search; N adds; typing searches after the pause (AC 26)", async () => {
    const { onAdd, api } = await shown();
    await fireEvent.keyDown(window, { key: "/" });
    const search = screen.getByTestId("deck.search") as HTMLInputElement;
    expect(document.activeElement).toBe(search);
    await fireEvent.keyDown(window, { key: "n" });
    expect(onAdd).toHaveBeenCalledOnce();
    vi.useFakeTimers();
    await fireEvent.input(search, { target: { value: "ada" } });
    await vi.advanceTimersByTimeAsync(300);
    vi.useRealTimers();
    expect(api.notes).toHaveBeenLastCalledWith("ada", undefined);
  });

  it("the / key cap shows only while the query is empty", async () => {
    await shown();
    const search = screen.getByTestId("deck.search");
    const keyCap = () => search.parentElement?.querySelector("kbd");
    expect(keyCap()?.textContent?.trim()).toBe("/");
    await fireEvent.input(search, { target: { value: "ada" } });
    expect(keyCap()).toBeNull();
  });

  it("a non-empty search shows Clear in the key cap's place; it and Esc empty the field, not close (AC 26)", async () => {
    const { onClose, api } = await shown();
    const search = screen.getByTestId("deck.search") as HTMLInputElement;
    expect(screen.queryByTestId("deck.search.clear")).toBeNull();

    vi.useFakeTimers();
    await fireEvent.input(search, { target: { value: "ada" } });
    await fireEvent.click(screen.getByTestId("deck.search.clear"));
    expect([search.value, document.activeElement]).toEqual(["", search]);
    expect(screen.queryByTestId("deck.search.clear")).toBeNull();
    expect(api.notes).toHaveBeenLastCalledWith(undefined, undefined); // at once: no pause for an empty search

    await fireEvent.input(search, { target: { value: "ada" } });
    const escape = new KeyboardEvent("keydown", { key: "Escape", bubbles: true, cancelable: true });
    search.dispatchEvent(escape);
    await settle();
    vi.useRealTimers();
    expect([search.value, escape.defaultPrevented]).toEqual(["", true]); // the dialog doesn't see a close request
    expect(onClose).not.toHaveBeenCalled();

    const second = new KeyboardEvent("keydown", { key: "Escape", bubbles: true, cancelable: true });
    search.dispatchEvent(second);
    expect(second.defaultPrevented).toBe(false); // an empty search lets Esc close the sheet
  });

  it("right-click opens the row's menu: Edit opens it, Delete deletes it (AC 27)", async () => {
    const { onOpenNote, api } = await shown();
    await fireEvent.contextMenu(screen.getByTestId("deck.row.n1"));
    await fireEvent.click(screen.getByTestId("deck.row.n1.edit"));
    expect(onOpenNote).toHaveBeenCalledWith("n1");
    await fireEvent.contextMenu(screen.getByTestId("deck.row.n1"));
    expect(screen.getByTestId("deck.row.n1.delete").className).toContain("text-destructive");
    await fireEvent.click(screen.getByTestId("deck.row.n1.delete"));
    expect(api.deleteNote).toHaveBeenCalledWith("n1");
    expect(screen.queryByTestId("deck.row.n1")).toBeNull();
  });

  it("wide: the row menu is a manual popover that the opening click's pointerup doesn't close; Esc and an outside pointerdown do (AC 53)", async () => {
    const shown = vi.fn();
    const proto = HTMLElement.prototype as Partial<HTMLElement>;
    proto.showPopover = shown;
    proto.hidePopover = vi.fn();
    try {
      const api = { notes: vi.fn(async () => [note("n1")]), deleteNote: vi.fn(async () => {}) };
      const store = new DeckStore(api, { onSignedOut: vi.fn(), onChanged: vi.fn() });
      render(Deck, { store, open: true, wide: true, onOpenNote: vi.fn(), onAdd: vi.fn() });
      store.load();
      await settle();
      const row = screen.getByTestId("deck.row.n1");
      const popover = document.querySelector("[popover]")!;
      expect(popover.getAttribute("popover")).toBe("manual");

      const focus = vi.spyOn(HTMLElement.prototype, "focus");
      // Safari and macOS Chrome: pointerdown, contextmenu (opens), then pointerup outside the menu.
      await fireEvent.pointerDown(row);
      await fireEvent.contextMenu(row, { clientX: 120, clientY: 40 });
      await settle();
      await fireEvent.pointerUp(row);
      await settle();
      expect(shown).toHaveBeenCalledOnce();
      // jsdom can't focus inside a popover: the call is what counts.
      expect(focus.mock.contexts).toContain(screen.getByTestId("deck.row.n1.edit"));

      await fireEvent.pointerDown(screen.getByTestId("deck.row.n1.delete")); // inside: stays open
      expect(screen.getByTestId("deck.row.n1.delete")).toBeTruthy();
      await fireEvent.keyDown(screen.getByTestId("deck.row.n1.edit"), { key: "Escape" });
      expect(screen.queryByTestId("deck.row.n1.edit")).toBeNull();
      expect(document.activeElement).toBe(row); // focus back on its row

      await fireEvent.contextMenu(row, { clientX: 120, clientY: 40 });
      await settle();
      await fireEvent.pointerDown(document.body);
      expect(screen.queryByTestId("deck.row.n1.edit")).toBeNull();
    } finally {
      delete proto.showPopover;
      delete proto.hidePopover;
      vi.restoreAllMocks();
    }
  });

  it("Delete or Backspace on a focused row deletes it; a failure brings it back and says so (AC 27)", async () => {
    const { api } = await shown();
    await fireEvent.keyDown(screen.getByTestId("deck.row.ada"), { key: "Backspace" });
    expect(api.deleteNote).toHaveBeenCalledWith("ada");
    api.deleteNote.mockImplementation(async () => Promise.reject(new ApiError("offline")));
    await fireEvent.keyDown(screen.getByTestId("deck.row.n1"), { key: "Delete" });
    await settle();
    expect(screen.getByTestId("deck.row.n1")).toBeTruthy();
    expect(text("deck.error")).toBe("Couldn't delete the card. Try again.");
  });

  it("says No cards yet, No matches, or Can't reach your deck with a retry (AC 26)", async () => {
    await shown(async () => []);
    expect(text("deck.message")).toBe("No cards yet");
    expect(screen.getByText("Ask your agent to add some")).toBeTruthy();
    expect(screen.queryByTestId("deck.count")).toBeNull();
    cleanup();
    const { api } = await shown(async () => Promise.reject(new ApiError("offline")));
    expect(text("deck.message")).toBe("Can't reach your deck");
    api.notes.mockImplementation(async () => []);
    await fireEvent.click(screen.getByTestId("deck.retry"));
    await settle();
    expect(text("deck.message")).toBe("No cards yet");
  });

  it("No matches for a search with no rows", async () => {
    const { api } = await shown();
    api.notes.mockImplementation(async () => []);
    vi.useFakeTimers();
    await fireEvent.input(screen.getByTestId("deck.search"), { target: { value: "zzz" } });
    await vi.advanceTimersByTimeAsync(300);
    vi.useRealTimers();
    await settle();
    expect(text("deck.message")).toBe("No matches");
  });
});

// Spec 045: the filter button beside the search, its menu, the glyph and label, the empty states' buttons.
describe("Deck filter", () => {
  const filterButton = () => screen.getByTestId("deck.filter");
  const options = [
    "deck.filter.all",
    "deck.filter.basic",
    "deck.filter.person",
    "deck.filter.station",
    "deck.filter.location",
  ];
  /** The API's type filter over the two notes. */
  const typed = async (_query?: string, type?: NoteType) => [note("n1"), ada].filter((n) => !type || n.type === type);
  const checked = () => options.filter((id) => screen.getByTestId(id).getAttribute("aria-checked") === "true");

  it("sits right after the search field; idle it is the outline glyph labelled Filter (AC 1, 4)", async () => {
    await shown();
    const search = screen.getByTestId("deck.search");
    expect(search.closest("label")?.nextElementSibling).toBe(filterButton());
    expect(filterButton().getAttribute("aria-label")).toBe("Filter");
    expect(filterButton().querySelector("circle")?.getAttribute("fill")).toBeNull(); // outline
  });

  it("lists All, Questions, People, Stations, Places as menuitemradios, All checked; People filters, fills, renames (AC 2–4)", async () => {
    const { api } = await shown(typed);
    await fireEvent.click(filterButton());
    const sheet = screen.getByTestId("deck.filter.all").closest("dialog") as HTMLDialogElement;
    expect(sheet.open).toBe(true);
    expect(options.map((id) => text(id))).toEqual(["All", "Questions", "People", "Stations", "Places"]);
    expect(options.map((id) => screen.getByTestId(id).getAttribute("role"))).toEqual(Array(5).fill("menuitemradio"));
    expect(checked()).toEqual(["deck.filter.all"]);

    await fireEvent.click(screen.getByTestId("deck.filter.person"));
    await settle();
    expect(sheet.open).toBe(false);
    expect(api.notes).toHaveBeenLastCalledWith(undefined, "person");
    expect(screen.queryByTestId("deck.row.n1")).toBeNull();
    expect(screen.getByTestId("deck.row.ada")).toBeTruthy();
    expect(filterButton().getAttribute("aria-label")).toBe("Filter: People");
    expect(filterButton().querySelector("circle")?.getAttribute("fill")).toBe("currentColor");
    expect(checked()).toEqual(["deck.filter.person"]);
    expect(text("deck.count")).toBe("1 note · 1 card");

    await fireEvent.click(screen.getByTestId("deck.filter.all"));
    expect(filterButton().getAttribute("aria-label")).toBe("Filter");
    expect(filterButton().querySelector("circle")?.getAttribute("fill")).toBeNull();
  });

  it("Show All in the no-notes-of-type state goes back to All (AC 7)", async () => {
    const { api } = await shown(typed);
    await fireEvent.click(screen.getByTestId("deck.filter.station"));
    await settle();
    expect(text("deck.message")).toBe("No Stations");
    expect(screen.getByText("Show all cards to see the rest of your deck.")).toBeTruthy();
    expect(text("deck.filter.showAll")).toBe("Show All");
    await fireEvent.click(screen.getByTestId("deck.filter.showAll"));
    await settle();
    expect(api.notes).toHaveBeenLastCalledWith(undefined, undefined);
    expect(screen.getByTestId("deck.row.n1")).toBeTruthy();
  });

  it("Search All Cards in the filtered no-results state keeps the text (AC 8)", async () => {
    const { api } = await shown(typed);
    await fireEvent.click(screen.getByTestId("deck.filter.person"));
    await settle();
    api.notes.mockImplementation(async () => []);
    vi.useFakeTimers();
    await fireEvent.input(screen.getByTestId("deck.search"), { target: { value: "zzz" } });
    await vi.advanceTimersByTimeAsync(300);
    vi.useRealTimers();
    await settle();
    expect(text("deck.message")).toBe('No Results for "zzz"');
    expect(screen.getByText("in People")).toBeTruthy();
    await fireEvent.click(screen.getByTestId("deck.filter.searchAll"));
    expect(api.notes).toHaveBeenLastCalledWith("zzz", undefined);
    expect((screen.getByTestId("deck.search") as HTMLInputElement).value).toBe("zzz");
  });

  it("wide: a manual popover under the button; Esc, an outside pointerdown or a choice close it, focus back on the button (AC 15)", async () => {
    const shownPopover = vi.fn();
    const proto = HTMLElement.prototype as Partial<HTMLElement>;
    proto.showPopover = shownPopover;
    proto.hidePopover = vi.fn();
    try {
      const api = { notes: vi.fn(typed), deleteNote: vi.fn(async () => {}) };
      const store = new DeckStore(api, { onSignedOut: vi.fn(), onChanged: vi.fn() });
      render(Deck, { store, open: true, wide: true, onOpenNote: vi.fn(), onAdd: vi.fn() });
      store.load();
      await settle();
      const menu = document.querySelector("[role='menu'][aria-label='Filter']")!;
      expect(menu.getAttribute("popover")).toBe("manual");
      expect(screen.getByTestId("deck.search").closest("label")?.nextElementSibling).toBe(filterButton());

      const focus = vi.spyOn(HTMLElement.prototype, "focus");
      await fireEvent.click(filterButton());
      await settle();
      expect(shownPopover).toHaveBeenCalledOnce();
      expect(filterButton().getAttribute("aria-expanded")).toBe("true");
      expect(focus.mock.contexts).toContain(screen.getByTestId("deck.filter.all")); // the checked option
      focus.mockClear();

      await fireEvent.pointerDown(screen.getByTestId("deck.filter.basic")); // inside: stays open
      expect(filterButton().getAttribute("aria-expanded")).toBe("true");
      await fireEvent.keyDown(window, { key: "Escape" });
      expect(filterButton().getAttribute("aria-expanded")).toBe("false");
      expect(focus.mock.contexts).toContain(filterButton());

      await fireEvent.click(filterButton());
      await settle();
      await fireEvent.pointerDown(document.body);
      expect(filterButton().getAttribute("aria-expanded")).toBe("false");

      await fireEvent.click(filterButton());
      await settle();
      focus.mockClear();
      await fireEvent.click(screen.getByTestId("deck.filter.person"));
      await settle();
      expect(filterButton().getAttribute("aria-expanded")).toBe("false");
      expect(focus.mock.contexts).toContain(filterButton());
      expect(store.filter).toBe("person");
      expect(text("deck.count")).toBe("1 note · 1 card");
    } finally {
      delete proto.showPopover;
      delete proto.hidePopover;
      vi.restoreAllMocks();
    }
  });
});
