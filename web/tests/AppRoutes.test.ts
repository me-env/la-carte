// The sheets' routes over Study (spec 034 decision 7; ACs 25, 27, 29, 32, 33): deep links opened cold, closing to the
// parent, Back closing a sheet, Back on a dirty editor asking first, and Study reloading after a change.
import { fireEvent, render, screen } from "@testing-library/svelte";
import { afterEach, describe, expect, it, vi } from "vitest";
import App from "../src/App.svelte";
import { ApiError, type Api } from "../src/lib/api";
import type { Session } from "../src/lib/session";
import type { Note } from "../src/lib/types";
import { note, settle, stats } from "./fakes";

afterEach(() => {
  history.replaceState(null, "", "/app/");
  delete document.documentElement.dataset.theme;
  localStorage.clear();
});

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
    me: vi.fn(async () => ({ id: "u", email: "ada@example.com", provider: "google", created_at: "" })),
    deleteMe: vi.fn(async () => {}),
    listTokens: vi.fn(async () => []),
  };
  const session = { refresh: async () => "ok", signOut: vi.fn(async () => {}) };
  render(App, { session: session as unknown as Session, api: api as unknown as Api });
  await settle();
  await settle();
  return Object.assign(api, { session });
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

  it("a cold /app/cards/<unknown> says Couldn't load this card; closing goes to Cards (AC 33)", async () => {
    await start("/app/cards/nope");
    expect(screen.getByTestId("editor.message").textContent?.trim()).toBe("Couldn't load this card");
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

  it("the gear opens Settings over Cards; Back returns to Cards (AC 36)", async () => {
    await start("/app/cards");
    await fireEvent.click(screen.getByTestId("deck.settings"));
    await settle();
    expect(location.pathname).toBe("/app/settings");
    expect(isOpen("settings.signOut")).toBe(true);
    expect(isOpen("deck.search")).toBe(false); // Cards waits under Settings
    expect(screen.getByTestId("settings.account.email").textContent).toBe("ada@example.com");
    await back();
    expect(location.pathname).toBe("/app/cards");
    expect(screen.queryByTestId("settings.signOut")).toBeNull();
    expect(isOpen("deck.search")).toBe(true);
  });

  it("a cold /app/settings closes to /app/cards; a cold /app/settings/tokens closes to Settings (ACs 36, 42)", async () => {
    const api = await start("/app/settings/tokens");
    expect(isOpen("tokens.add")).toBe(true);
    expect(api.listTokens).toHaveBeenCalledOnce();
    await fireEvent.click(screen.getByTestId("tokens.back"));
    expect(location.pathname).toBe("/app/settings");
    expect(isOpen("settings.signOut")).toBe(true);
    expect(screen.queryByTestId("tokens.add")).toBeNull();
    await fireEvent.click(screen.getByTestId("settings.back"));
    expect(location.pathname).toBe("/app/cards");
    expect(isOpen("deck.search")).toBe(true);
  });

  it("Access Tokens pushes /app/settings/tokens; Back returns to Settings (AC 42)", async () => {
    await start("/app/settings");
    await fireEvent.click(screen.getByTestId("settings.tokens"));
    await settle();
    expect(location.pathname).toBe("/app/settings/tokens");
    expect(isOpen("settings.signOut")).toBe(false);
    await back();
    expect(location.pathname).toBe("/app/settings");
    expect(isOpen("settings.signOut")).toBe(true);
  });

  it("the theme applies to <html> at once (AC 38)", async () => {
    await start("/app/settings");
    await fireEvent.click(screen.getByTestId("settings.theme.dark"));
    expect(document.documentElement.dataset.theme).toBe("dark");
    await fireEvent.click(screen.getByTestId("settings.theme.system"));
    expect(document.documentElement.hasAttribute("data-theme")).toBe(false);
  });

  it("Sign Out revokes the session and shows sign-in with no message, at /app/ (AC 40)", async () => {
    const api = await start("/app/settings");
    await fireEvent.click(screen.getByTestId("settings.signOut"));
    await settle();
    expect(api.session.signOut).toHaveBeenCalledOnce();
    expect(screen.getByTestId("signIn.google")).toBeTruthy();
    expect(screen.queryByTestId("study.deck")).toBeNull();
    expect(screen.getByTestId("signIn.error").textContent?.trim()).toBe("");
    expect(location.pathname).toBe("/app/");
  });

  it("Delete Account: DELETE /me, then the session is revoked and sign-in shows (AC 41)", async () => {
    const api = await start("/app/settings");
    await fireEvent.click(screen.getByTestId("settings.deleteAccount"));
    await fireEvent.click(screen.getByTestId("settings.deleteAccount.confirm"));
    await settle();
    expect(api.deleteMe).toHaveBeenCalledOnce();
    expect(api.session.signOut).toHaveBeenCalledOnce();
    expect(screen.getByTestId("signIn.google")).toBeTruthy();
  });
});
