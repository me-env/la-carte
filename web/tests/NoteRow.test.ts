// A Cards row's pointer and photo behaviour (spec 034 AC 27): a touch long press opens the menu instead of the editor;
// a photo that fails to load is the placeholder until the note's photo changes.
import { fireEvent, render, screen } from "@testing-library/svelte";
import { afterEach, describe, expect, it, vi } from "vitest";
import NoteRow from "../src/components/NoteRow.svelte";
import { note } from "./fakes";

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
});
