// A Cards row's pointer and photo behaviour (spec 034 AC 27): a touch long press opens the menu instead of the editor;
// a photo that fails to load is the placeholder until the note's photo changes.
import { fireEvent, render, screen } from "@testing-library/svelte";
import { afterEach, describe, expect, it, vi } from "vitest";
import NoteRow from "../src/components/NoteRow.svelte";
import type { Note } from "../src/lib/types";
import { note } from "./fakes";
import noteLocation from "./fixtures/geo/note-location.json";
import noteStation from "./fixtures/note-station.json";

afterEach(() => vi.useRealTimers());

function shown(photo = "https://example.com/ada.jpg") {
  const props = {
    note: note("ada", { type: "person", fields: { photo, name: "Ada Lovelace", description: "x" } }),
    onOpen: vi.fn(),
    onMenu: vi.fn(),
    onDelete: vi.fn(),
  };
  const view = render(NoteRow, props);
  return { ...props, view, row: screen.getByTestId("deck.row.ada") };
}

describe("NoteRow", () => {
  it("a touch held 500 ms opens the menu, and the click that ends it doesn't open the editor", async () => {
    vi.useFakeTimers();
    const { row, onMenu, onOpen } = shown();
    await fireEvent.pointerDown(row, { pointerType: "touch" });
    vi.advanceTimersByTime(499);
    expect(onMenu).not.toHaveBeenCalled();
    vi.advanceTimersByTime(1);
    expect(onMenu).toHaveBeenCalledOnce();
    await fireEvent.pointerUp(row, { pointerType: "touch" });
    await fireEvent.click(row);
    expect(onOpen).not.toHaveBeenCalled();
    await fireEvent.click(row); // the next click opens it again
    expect(onOpen).toHaveBeenCalledOnce();
  });

  it("a touch released before 500 ms is a plain tap", async () => {
    vi.useFakeTimers();
    const { row, onMenu, onOpen } = shown();
    await fireEvent.pointerDown(row, { pointerType: "touch" });
    vi.advanceTimersByTime(300);
    await fireEvent.pointerUp(row, { pointerType: "touch" });
    vi.advanceTimersByTime(1000);
    await fireEvent.click(row);
    expect(onMenu).not.toHaveBeenCalled();
    expect(onOpen).toHaveBeenCalledOnce();
  });

  it("a mouse held down never opens the menu", async () => {
    vi.useFakeTimers();
    const { row, onMenu } = shown();
    await fireEvent.pointerDown(row, { pointerType: "mouse" });
    vi.advanceTimersByTime(1000);
    expect(onMenu).not.toHaveBeenCalled();
  });

  it("a photo that fails is the placeholder until the note's photo changes", async () => {
    const { view } = shown();
    await fireEvent.error(screen.getByTestId("deck.row.ada.photo"));
    expect(screen.getByTestId("deck.row.ada.photo").tagName).toBe("SPAN");
    const fixed = note("ada", {
      type: "person",
      fields: { photo: "https://example.com/ada2.jpg", name: "Ada Lovelace", description: "x" },
    });
    await view.rerender({ note: fixed });
    expect(screen.getByTestId("deck.row.ada.photo").tagName).toBe("IMG");
  });

  it("a station row: its name, then its network; its cards counted as cards (spec 039 AC 24)", () => {
    const props = { onOpen: vi.fn(), onMenu: vi.fn(), onDelete: vi.fn() };
    render(NoteRow, { ...props, note: noteStation as Note });
    const row = screen.getByTestId(`deck.row.${noteStation.id}`);
    expect([...row.querySelectorAll(":scope > span.block")].map((el) => el.textContent)).toEqual([
      "Châtelet",
      "Paris metro",
    ]);
    expect(screen.getByTestId(`deck.row.${noteStation.id}.state`).textContent).toBe("2 cards");
  });

  it("a location row: its name, then its map's display name (spec 056 AC 27)", () => {
    const props = { onOpen: vi.fn(), onMenu: vi.fn(), onDelete: vi.fn() };
    render(NoteRow, { ...props, note: noteLocation as Note });
    const row = screen.getByTestId(`deck.row.${noteLocation.id}`);
    expect([...row.querySelectorAll(":scope > span.block")].map((el) => el.textContent)).toEqual(["Lyon", "France"]);
  });
});
