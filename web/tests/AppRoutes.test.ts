// The sheets' routes over Study (spec 034 decision 7; ACs 25, 27, 29, 32, 33): deep links opened cold, closing to the
// parent, Back closing a sheet, Back on a dirty editor asking first, and Study reloading after a change.
import { fireEvent, render, screen } from "@testing-library/svelte";
import { afterEach, describe, expect, it, vi } from "vitest";
import App from "../src/App.svelte";
import { ApiError, type Api } from "../src/lib/api";
import type { Session } from "../src/lib/session";
import type { Note } from "../src/lib/types";
import { note, settle, stats } from "./fakes";

afterEach(() => history.replaceState(null, "", "/app/"));

async function start(path: string, notes: Note[] = [note("n1"), note("n2")]) {
  history.replaceState(null, "", path);
  const api = {
    dueCards: vi.fn(async () => []),
    stats: vi.fn(async () => stats({ total: 0 })),
    notes: vi.fn(async () => notes),
    note: vi.fn(async (id: string) => notes.find((n) => n.id === id) ?? Promise.reject(new ApiError("notFound"))),
    addNote: vi.fn(async () => note("new")),
    updateNote: vi.fn(async (id: string) => note(id)),
    deleteNote: vi.fn(async () => {}),
  };
  const session = { refresh: async () => "ok" } as unknown as Session;
  render(App, { session, api: api as unknown as Api });
  await settle();
  await settle();
  return api;
}

const isOpen = (testid: string) => (screen.getByTestId(testid).closest("dialog") as HTMLDialogElement).open;
/** Resolves once the next popstate (async in jsdom) has been handled. */
const popstate = () =>
  new Promise<void>((resolve) => window.addEventListener("popstate", () => setTimeout(resolve), { once: true }));
/** The browser's Back. */
const back = () => {
  const done = popstate();
  history.back();
  return done;
};

describe("App routes", () => {
  it("a cold /app/cards opens Cards over Study; closing goes to /app/, still in the app (ACs 25, 33)", async () => {
    await start("/app/cards");
    expect(screen.getByTestId("study.deck")).toBeTruthy();
    expect(isOpen("deck.search")).toBe(true);
    expect(screen.getByTestId("deck.row.n1")).toBeTruthy();
    await fireEvent.click(screen.getByTestId("deck.close"));
    expect(location.pathname).toBe("/app/");
    expect(screen.queryByTestId("deck.search")).toBeNull();
  });

  it("a cold /app/cards/<unknown> says Couldn't load this card.; closing goes to Cards (AC 33)", async () => {
    await start("/app/cards/nope");
    expect(screen.getByTestId("editor.message").textContent?.trim()).toBe("Couldn't load this card.");
    await fireEvent.click(screen.getByTestId("editor.close"));
    expect(location.pathname).toBe("/app/cards");
    expect(isOpen("deck.search")).toBe(true);
  });

  it("Deck, a row, then Back twice: the editor, Cards, then Study (ACs 25, 27)", async () => {
    await start("/app/");
    await fireEvent.click(screen.getByTestId("study.deck"));
    await settle();
    expect(location.pathname).toBe("/app/cards");
    await fireEvent.click(screen.getByTestId("deck.row.n2"));
    expect(location.pathname).toBe("/app/cards/n2");
    expect((screen.getByTestId("editor.front") as HTMLTextAreaElement).value).toBe("front n2");
    expect(isOpen("deck.search")).toBe(false); // Cards waits under the editor
    await back();
    expect(location.pathname).toBe("/app/cards");
    expect(screen.queryByTestId("editor.front")).toBeNull();
    expect(isOpen("deck.search")).toBe(true);
    await back();
    expect(location.pathname).toBe("/app/");
    expect(screen.queryByTestId("deck.search")).toBeNull();
  });

  it("Back on a dirty editor stays and asks Discard changes?; Discard then leaves (AC 32)", async () => {
    await start("/app/");
    await fireEvent.click(screen.getByTestId("study.add"));
    expect(location.pathname).toBe("/app/cards/new");
    await fireEvent.input(screen.getByTestId("editor.front"), { target: { value: "la carte" } });
    await back();
    expect(location.pathname).toBe("/app/cards/new");
    expect(isOpen("editor.discard")).toBe(true);
    expect((screen.getByTestId("editor.front") as HTMLTextAreaElement).value).toBe("la carte");
    const left = popstate();
    await fireEvent.click(screen.getByTestId("editor.discard"));
    await left;
    expect(location.pathname).toBe("/app/");
    expect(screen.queryByTestId("editor.front")).toBeNull();
  });

  it("saving closes the editor and Study reloads its queue (AC 29)", async () => {
    const api = await start("/app/cards/new");
    const loads = api.dueCards.mock.calls.length;
    await fireEvent.input(screen.getByTestId("editor.front"), { target: { value: "la carte" } });
    await fireEvent.input(screen.getByTestId("editor.back"), { target: { value: "the menu" } });
    await fireEvent.click(screen.getByTestId("editor.save"));
    await settle();
    expect(api.addNote).toHaveBeenCalledOnce();
    expect(location.pathname).toBe("/app/cards");
    expect(api.notes).toHaveBeenCalledOnce(); // Cards opens fresh
    expect(api.dueCards.mock.calls.length).toBe(loads + 1);
  });

  it("an unknown /app/* path becomes /app/", async () => {
    await start("/app/nowhere");
    expect(location.pathname).toBe("/app/");
  });
});
