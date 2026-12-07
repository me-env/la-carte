// The desktop shell from 1024 px (spec 034 phase 4, ACs 46-58; web-app.md §14): the `wide` flag, the sidebar's routes,
// selection as the route, leaving a dirty editor, Save keeping the note open, and the desktop keys.
import { fireEvent, render, screen } from "@testing-library/svelte";
import { afterEach, describe, expect, it, vi } from "vitest";
import App from "../src/App.svelte";
import Shortcuts from "../src/components/Shortcuts.svelte";
import type { Api } from "../src/lib/api";
import type { Session } from "../src/lib/session";
import type { Note } from "../src/lib/types";
import { searchDelay } from "../src/state/deck.svelte";
import { basicCard, fakeWidth, note, settle, stats } from "./fakes";

afterEach(() => {
  history.replaceState(null, "", "/app/");
  vi.unstubAllGlobals();
});

async function start(path: string, wide = true) {
  const width = fakeWidth(wide);
  history.replaceState(null, "", path);
  const notes = [note("n1"), note("n2"), note("n3")];
  const api = {
    dueCards: vi.fn(async () => [basicCard("c1")]),
    stats: vi.fn(async () => stats({ total: 3, due: 1 })),
    review: vi.fn(async () => basicCard("c1")),
    notes: vi.fn(async () => notes),
    note: vi.fn(async (id: string) => notes.find((n) => n.id === id)!),
    addNote: vi.fn(async () => note("n9")),
    updateNote: vi.fn(async (id: string): Promise<Note> =>
      note(id, { fields: { front: "edited", back: `back ${id}` } }),
    ),
    deleteNote: vi.fn(
      async (id: string) =>
        void notes.splice(
          notes.findIndex((n) => n.id === id),
          1,
        ),
    ),
    me: vi.fn(async () => ({ id: "u", email: "ada@example.com", provider: "google", created_at: "" })),
  };
  const session = { refresh: async () => "ok", signOut: vi.fn(async () => {}) };
  render(App, { session: session as unknown as Session, api: api as unknown as Api });
  for (let i = 0; i < 4; i++) await settle();
  return Object.assign(api, { width });
}

const current = () => document.querySelector("[aria-current='page']")?.getAttribute("data-testid");
const key = (key: string, init: KeyboardEventInit = {}) =>
  fireEvent.keyDown(document.activeElement ?? window, { key, bubbles: true, ...init });

describe("App from 1024 px", () => {
  it("renders the shell and not the phone's bar buttons; resizing across 1024 swaps layouts (ACs 46, 47, 49)", async () => {
    const app = await start("/app/");
    expect(screen.getByTestId("nav.study")).toBeTruthy();
    expect(screen.queryByTestId("study.deck")).toBeNull();
    expect(screen.queryByTestId("study.add")).toBeNull();
    expect(screen.getByTestId("nav.cards.count").textContent).toBe("3");
    expect(screen.getByTestId("nav.account").textContent).toBe("ada@example.com");
    expect(current()).toBe("nav.study");

    app.width.set(false);
    await settle();
    expect(screen.queryByTestId("nav.study")).toBeNull();
    expect(screen.getByTestId("study.deck")).toBeTruthy();
    app.width.set(true);
    await settle();
    expect(screen.getByTestId("nav.study")).toBeTruthy();
  });

  it("the sidebar pushes its routes and marks the current one (AC 48)", async () => {
    await start("/app/");
    await fireEvent.click(screen.getByTestId("nav.cards"));
    await settle();
    expect(location.pathname).toBe("/app/cards");
    expect(current()).toBe("nav.cards");
    expect(screen.getByTestId("deck.detail.empty").textContent?.trim()).toBe("No card selected");
    expect(screen.queryByTestId("deck.close")).toBeNull();
    expect(screen.queryByTestId("deck.settings")).toBeNull();
    expect(screen.queryByTestId("deck.row.n1.state")).toBeNull();
    expect(document.querySelector("dialog[open]")).toBeNull();

    await fireEvent.click(screen.getByTestId("nav.settings"));
    await settle();
    expect(location.pathname).toBe("/app/settings");
    expect(current()).toBe("nav.settings");
    expect(screen.queryByTestId("settings.back")).toBeNull();

    await fireEvent.click(screen.getByTestId("nav.add"));
    expect(location.pathname).toBe("/app/cards/new");
    expect(current()).toBe("nav.cards");
  });

  it("selection is the route; ↓ ↑ move it without new history entries (AC 52)", async () => {
    await start("/app/cards");
    await fireEvent.click(screen.getByTestId("deck.row.n1"));
    await settle();
    expect(location.pathname).toBe("/app/cards/n1");
    expect(screen.getByTestId("deck.row.n1").getAttribute("aria-current")).toBe("true");
    expect((screen.getByTestId("editor.front") as HTMLTextAreaElement).value).toBe("front n1");
    expect(screen.queryByTestId("editor.close")).toBeNull();

    const entries = history.length;
    screen.getByTestId("deck.row.n1").focus();
    await key("ArrowDown");
    await settle();
    expect(location.pathname).toBe("/app/cards/n2");
    expect(document.activeElement).toBe(screen.getByTestId("deck.row.n2"));
    expect(screen.getByTestId("deck.row.n1").getAttribute("aria-current")).toBeNull();
    await key("ArrowUp");
    await settle();
    expect(location.pathname).toBe("/app/cards/n1");
    expect(history.length).toBe(entries);

    await key("Enter");
    await settle();
    expect(document.activeElement).toBe(screen.getByTestId("editor.front"));
    await key("Escape");
    expect(document.activeElement).toBe(screen.getByTestId("deck.row.n1"));
    await key("Escape");
    expect(location.pathname).toBe("/app/cards");
  });

  it("Revert shows only while dirty and Save is disabled until there is a valid change (AC 54)", async () => {
    await start("/app/cards");
    await fireEvent.click(screen.getByTestId("deck.row.n1"));
    await settle();
    const save = () => screen.getByTestId("editor.save") as HTMLButtonElement;
    expect(screen.queryByTestId("editor.revert")).toBeNull();
    expect(save().disabled).toBe(true);
    await fireEvent.input(screen.getByTestId("editor.front"), { target: { value: "edited" } });
    expect(save().disabled).toBe(false);
    await fireEvent.click(screen.getByTestId("editor.revert"));
    expect((screen.getByTestId("editor.front") as HTMLTextAreaElement).value).toBe("front n1");
    expect(screen.queryByTestId("editor.revert")).toBeNull();
    expect(save().disabled).toBe(true);
  });

  it("leaving a dirty editor asks; Keep editing stays, Discard goes on (AC 55)", async () => {
    await start("/app/cards");
    await fireEvent.click(screen.getByTestId("deck.row.n1"));
    await settle();
    await fireEvent.input(screen.getByTestId("editor.front"), { target: { value: "edited" } });

    await fireEvent.click(screen.getByTestId("deck.row.n2"));
    expect(location.pathname).toBe("/app/cards/n1");
    await fireEvent.click(screen.getByTestId("editor.keepEditing"));
    expect((screen.getByTestId("editor.front") as HTMLTextAreaElement).value).toBe("edited");

    await fireEvent.click(screen.getByTestId("nav.study"));
    expect(location.pathname).toBe("/app/cards/n1");
    await fireEvent.click(screen.getByTestId("editor.discard"));
    await settle();
    expect(location.pathname).toBe("/app/");
    expect(current()).toBe("nav.study");
  });

  it("a sidebar click moves focus into the content, so Study's Space reveals at once (AC 50, 57)", async () => {
    await start("/app/cards");
    const link = screen.getByTestId("nav.study");
    link.focus(); // what a click does in Chromium
    await fireEvent.click(link);
    await settle();
    expect(location.pathname).toBe("/app/");
    const content = document.activeElement as HTMLElement;
    expect(content.contains(screen.getByTestId("study.card"))).toBe(true);
    expect(content.closest("aside")).toBeNull();
    await key(" ");
    expect(screen.getByTestId("study.rate.good")).toBeTruthy();
  });

  it("a click on the sidebar item already showing moves focus into the content too (AC 50, 57)", async () => {
    await start("/app/");
    const link = screen.getByTestId("nav.study");
    link.focus(); // what a click does in Chromium
    await fireEvent.click(link);
    await settle();
    expect(location.pathname).toBe("/app/");
    expect((document.activeElement as HTMLElement).contains(screen.getByTestId("study.card"))).toBe(true);
    await key(" ");
    expect(screen.getByTestId("study.rate.good")).toBeTruthy();
  });

  it("after Discard from a sidebar click, focus is in the content too (AC 55, 57)", async () => {
    await start("/app/cards");
    await fireEvent.click(screen.getByTestId("deck.row.n1"));
    await settle();
    await fireEvent.input(screen.getByTestId("editor.front"), { target: { value: "edited" } });
    const link = screen.getByTestId("nav.study");
    link.focus();
    await fireEvent.click(link);
    link.focus(); // the dialog closing gives focus back to the link, in the same update as the route
    await fireEvent.click(screen.getByTestId("editor.discard"));
    await settle();
    expect(location.pathname).toBe("/app/");
    expect((document.activeElement as HTMLElement).contains(screen.getByTestId("study.card"))).toBe(true);
  });

  it("⌘S saves without the browser's Save; the note stays selected and open (AC 57, decision on save)", async () => {
    const app = await start("/app/cards");
    await fireEvent.click(screen.getByTestId("deck.row.n1"));
    await settle();
    await fireEvent.input(screen.getByTestId("editor.front"), { target: { value: "edited" } });
    const event = new KeyboardEvent("keydown", { key: "s", metaKey: true, bubbles: true, cancelable: true });
    screen.getByTestId("editor.front").dispatchEvent(event);
    expect(event.defaultPrevented).toBe(true);
    for (let i = 0; i < 3; i++) await settle();
    expect(app.updateNote).toHaveBeenCalledTimes(1);
    expect(location.pathname).toBe("/app/cards/n1");
    expect((screen.getByTestId("editor.front") as HTMLTextAreaElement).value).toBe("edited");
    expect((screen.getByTestId("editor.save") as HTMLButtonElement).disabled).toBe(true);
  });

  it("a new note, saved, takes its own address in the pane", async () => {
    await start("/app/cards/new");
    await fireEvent.input(screen.getByTestId("editor.front"), { target: { value: "front n9" } });
    await fireEvent.input(screen.getByTestId("editor.back"), { target: { value: "back n9" } });
    await fireEvent.click(screen.getByTestId("editor.save"));
    for (let i = 0; i < 3; i++) await settle();
    expect(location.pathname).toBe("/app/cards/n9");
    expect(screen.getByTestId("deck.row.n9").getAttribute("aria-current")).toBe("true");
  });

  it("S, D, N and / move between sections; Study's keys act only on Study (AC 57)", async () => {
    const app = await start("/app/");
    await key("d");
    await settle();
    expect(location.pathname).toBe("/app/cards");
    await key("3");
    await settle();
    expect(app.review).not.toHaveBeenCalled();
    await key("s");
    expect(location.pathname).toBe("/app/");
    await key("/");
    await settle();
    expect(location.pathname).toBe("/app/cards");
    expect(document.activeElement).toBe(screen.getByTestId("deck.search"));
    (document.activeElement as HTMLElement).blur();
    await key("n");
    await settle();
    expect(location.pathname).toBe("/app/cards/new");
  });

  it("Delete in the pane goes to Cards with nothing selected, not Back to the row selected before", async () => {
    const app = await start("/app/cards");
    await fireEvent.click(screen.getByTestId("deck.row.n1"));
    await settle();
    await fireEvent.click(screen.getByTestId("deck.row.n2"));
    await settle();
    const entries = history.length;
    await fireEvent.click(screen.getByTestId("editor.delete"));
    for (let i = 0; i < 3; i++) await settle();
    expect(app.deleteNote).toHaveBeenCalledWith("n2");
    expect(location.pathname).toBe("/app/cards");
    expect(history.length).toBe(entries);
    expect(screen.getByTestId("deck.detail.empty")).toBeTruthy();
    expect(screen.queryByTestId("deck.row.n2")).toBeNull();
    expect(screen.getByTestId("nav.cards.count").textContent).toBe("2");
  });

  it("⌘S is always kept from the browser, even when there is nothing to save", async () => {
    const app = await start("/app/cards");
    await fireEvent.click(screen.getByTestId("deck.row.n1"));
    await settle();
    const event = new KeyboardEvent("keydown", { key: "s", metaKey: true, bubbles: true, cancelable: true });
    screen.getByTestId("editor.front").dispatchEvent(event);
    expect(event.defaultPrevented).toBe(true);
    await settle();
    expect(app.updateNote).not.toHaveBeenCalled();
  });

  it("Save keeps the same editor mounted: focus stays in the field", async () => {
    await start("/app/cards");
    await fireEvent.click(screen.getByTestId("deck.row.n1"));
    await settle();
    const front = screen.getByTestId("editor.front") as HTMLTextAreaElement;
    front.focus();
    await fireEvent.input(front, { target: { value: "edited" } });
    await key("s", { ctrlKey: true });
    for (let i = 0; i < 3; i++) await settle();
    expect(screen.getByTestId("editor.front")).toBe(front);
    expect(document.activeElement).toBe(front);
  });

  it("typing and ⌘S while a save runs: the text stays and one more save follows the first", async () => {
    const app = await start("/app/cards");
    await fireEvent.click(screen.getByTestId("deck.row.n1"));
    await settle();
    const first = Promise.withResolvers<Note>();
    app.updateNote
      .mockReturnValueOnce(first.promise)
      .mockResolvedValueOnce(note("n1", { fields: { front: "edited again", back: "back n1" } }));
    const front = screen.getByTestId("editor.front") as HTMLTextAreaElement;
    await fireEvent.input(front, { target: { value: "edited" } });
    await key("s", { metaKey: true });
    await fireEvent.input(front, { target: { value: "edited again" } });
    await key("s", { metaKey: true });
    expect(app.updateNote).toHaveBeenCalledTimes(1);
    first.resolve(note("n1", { fields: { front: "edited", back: "back n1" } }));
    for (let i = 0; i < 3; i++) await settle();
    expect(screen.getByTestId("editor.front")).toBe(front);
    expect(front.value).toBe("edited again");
    expect(app.updateNote).toHaveBeenCalledTimes(2);
    expect(app.updateNote).toHaveBeenLastCalledWith(
      "n1",
      expect.objectContaining({ fields: { front: "edited again" } }),
    );
    expect((screen.getByTestId("editor.save") as HTMLButtonElement).disabled).toBe(true);
  });

  it("a save landing after the editor was left changes nothing: the route and the open editor stay", async () => {
    const app = await start("/app/cards");
    await fireEvent.click(screen.getByTestId("deck.row.n1"));
    await settle();
    const first = Promise.withResolvers<Note>();
    app.updateNote.mockReturnValueOnce(first.promise);
    await fireEvent.input(screen.getByTestId("editor.front"), { target: { value: "edited" } });
    await key("s", { metaKey: true });
    await fireEvent.click(screen.getByTestId("deck.row.n2"));
    await fireEvent.click(screen.getByTestId("editor.discard"));
    for (let i = 0; i < 3; i++) await settle();
    expect(location.pathname).toBe("/app/cards/n2");
    first.resolve(note("n1", { fields: { front: "edited", back: "back n1" } }));
    for (let i = 0; i < 3; i++) await settle();
    expect(location.pathname).toBe("/app/cards/n2");
    expect((screen.getByTestId("editor.front") as HTMLTextAreaElement).value).toBe("front n2");
    expect(screen.getByTestId("deck.row.n2").getAttribute("aria-current")).toBe("true");
  });

  it("a new note keeps its editor through its first save: text typed meanwhile stays; the count goes up once", async () => {
    const app = await start("/app/cards/new");
    const added = Promise.withResolvers<Note>();
    app.addNote.mockReturnValueOnce(added.promise);
    const front = screen.getByTestId("editor.front") as HTMLTextAreaElement;
    await fireEvent.input(front, { target: { value: "bonjour" } });
    await fireEvent.input(screen.getByTestId("editor.back"), { target: { value: "hello" } });
    await key("s", { metaKey: true });
    await fireEvent.input(front, { target: { value: "bonjour!" } });
    added.resolve(note("n9", { fields: { front: "bonjour", back: "hello" } }));
    for (let i = 0; i < 3; i++) await settle();
    expect(location.pathname).toBe("/app/cards/n9");
    expect(screen.getByTestId("editor.front")).toBe(front);
    expect(front.value).toBe("bonjour!");
    expect(screen.getByTestId("nav.cards.count").textContent).toBe("4");
    await key("s", { metaKey: true });
    for (let i = 0; i < 3; i++) await settle();
    expect(app.addNote).toHaveBeenCalledTimes(1);
    expect(app.updateNote).toHaveBeenCalledWith("n9", expect.objectContaining({ fields: { front: "bonjour!" } }));
    expect(screen.getByTestId("nav.cards.count").textContent).toBe("4");
  });

  it("↓ with a dirty editor: Keep editing leaves the selection and focus on the open note's row", async () => {
    await start("/app/cards");
    await fireEvent.click(screen.getByTestId("deck.row.n1"));
    await settle();
    await fireEvent.input(screen.getByTestId("editor.front"), { target: { value: "edited" } });
    screen.getByTestId("deck.row.n1").focus();
    await key("ArrowDown");
    await settle();
    expect(location.pathname).toBe("/app/cards/n1");
    expect(document.activeElement).not.toBe(screen.getByTestId("deck.row.n2"));
    await fireEvent.click(screen.getByTestId("editor.keepEditing"));
    await settle();
    expect(location.pathname).toBe("/app/cards/n1");
    expect(screen.getByTestId("deck.row.n1").getAttribute("aria-current")).toBe("true");
    expect(document.activeElement).toBe(screen.getByTestId("deck.row.n1"));
  });

  it("Esc in a dirty pane outside a field (a toggle, nothing focused) asks, then Discard clears the selection", async () => {
    await start("/app/cards");
    await fireEvent.click(screen.getByTestId("deck.row.n1"));
    await settle();
    await fireEvent.input(screen.getByTestId("editor.front"), { target: { value: "edited" } });
    screen.getByTestId("editor.direction.front-back").focus();
    await key("Escape");
    await settle();
    expect(location.pathname).toBe("/app/cards/n1");
    await fireEvent.click(screen.getByTestId("editor.keepEditing"));
    await settle();

    (document.activeElement as HTMLElement).blur();
    await key("Escape");
    await fireEvent.click(screen.getByTestId("editor.discard"));
    await settle();
    expect(location.pathname).toBe("/app/cards");
  });

  it("the sidebar count is the whole deck: a search doesn't change it", async () => {
    vi.useFakeTimers({ toFake: ["setTimeout", "clearTimeout"] });
    const app = await start("/app/cards");
    app.notes.mockImplementation(async (query?: string) =>
      query ? [note("n1")] : [note("n1"), note("n2"), note("n3")],
    );
    await fireEvent.input(screen.getByTestId("deck.search"), { target: { value: "n1" } });
    vi.advanceTimersByTime(searchDelay);
    await settle();
    expect(screen.queryByTestId("deck.row.n2")).toBeNull();
    expect(screen.getByTestId("nav.cards.count").textContent).toBe("3");
    vi.useRealTimers();
  });

  it("Study in the shell gets the desktop rows in its shortcuts sheet (AC 58)", async () => {
    await start("/app/");
    await key("?");
    expect(screen.getByTestId("study.shortcuts").textContent).toContain("Move in the cards list");
  });

  it("below 1024 px nothing of the shell renders (AC 49)", async () => {
    await start("/app/cards", false);
    expect(screen.queryByTestId("nav.cards")).toBeNull();
    expect(screen.getByTestId("deck.close")).toBeTruthy();
    expect(screen.getByTestId("deck.settings")).toBeTruthy();
  });
});

describe("the shortcuts sheet from 1024 px (AC 58)", () => {
  it("adds the desktop rows with this platform's modifier only", () => {
    render(Shortcuts, { open: true, wide: true, onClose() {} });
    const text = screen.getByTestId("study.shortcuts").textContent ?? "";
    expect(text).toContain("Move in the cards list");
    expect(text).toContain("Ctrl S"); // jsdom's platform is not Apple's
    expect(text).not.toContain("⌘");
  });

  it("is unchanged below 1024 px", () => {
    render(Shortcuts, { open: true, onClose() {} });
    const text = screen.getByTestId("study.shortcuts").textContent ?? "";
    expect(text).toContain("⌘ Enter");
    expect(text).not.toContain("Move in the cards list");
  });
});
