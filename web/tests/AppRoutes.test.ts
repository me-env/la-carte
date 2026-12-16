// The sheets' routes over Study (spec 034 decision 7; ACs 25, 27, 29, 32, 33): deep links opened cold, closing to the
// parent, Back closing a sheet, Back on a dirty editor asking first, and Study reloading after a change.
import { fireEvent, render, screen } from "@testing-library/svelte";
import { afterEach, describe, expect, it, vi } from "vitest";
import App from "../src/App.svelte";
import { ApiError, type Api } from "../src/lib/api";
import { aiAppStorageKey } from "../src/lib/askAI";
import type { Session } from "../src/lib/session";
import { themeStorageKey } from "../src/lib/theme";
import { searchDelay } from "../src/state/deck.svelte";
import { autoRefreshInterval } from "../src/state/study.svelte";
import type { AnkiImportReport, Note, PersonalToken } from "../src/lib/types";
import { note, settle, stats } from "./fakes";
import ankiDone from "./fixtures/anki/import-done.json";
import ankiPreview from "./fixtures/anki/import-preview.json";
import tokenCreated from "./fixtures/token-created.json";

afterEach(() => {
  vi.useRealTimers();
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
    createToken: vi.fn(async () => tokenCreated as PersonalToken),
    importAnki: vi.fn(async (file: Blob, dryRun: boolean) => {
      void file;
      return (dryRun ? ankiPreview : ankiDone) as AnkiImportReport;
    }),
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

  it("the filter starts at All each time Cards opens; Settings over Cards keeps it (spec 045 AC 10)", async () => {
    const api = await start("/app/cards");
    const filter = () => screen.getByTestId("deck.filter").getAttribute("aria-label");
    await fireEvent.click(screen.getByTestId("deck.filter.person"));
    await settle();
    expect([filter(), api.notes.mock.calls.at(-1)]).toEqual(["Filter: People", [undefined, "person"]]);
    await fireEvent.click(screen.getByTestId("deck.settings"));
    await settle();
    await back();
    expect(filter()).toBe("Filter: People");

    await fireEvent.click(screen.getByTestId("deck.close"));
    await fireEvent.click(screen.getByTestId("study.deck"));
    await settle();
    expect([filter(), api.notes.mock.calls.at(-1)]).toEqual(["Filter", [undefined, undefined]]);
  });

  it("Study straight to the editor with a search and a filter on: the filter is All and the search reloads (AC 10)", async () => {
    vi.useFakeTimers({ toFake: ["setTimeout", "clearTimeout"] });
    const api = await start("/app/cards");
    await fireEvent.input(screen.getByTestId("deck.search"), { target: { value: "n" } });
    vi.advanceTimersByTime(searchDelay);
    await fireEvent.click(screen.getByTestId("deck.filter.person"));
    await settle();
    expect(api.notes.mock.calls.at(-1)).toEqual(["n", "person"]);
    await fireEvent.click(screen.getByTestId("deck.close"));
    await fireEvent.click(screen.getByTestId("study.add"));
    await settle();
    expect(location.pathname).toBe("/app/cards/new");
    const filter = screen.getByTestId("deck.filter").getAttribute("aria-label");
    expect([filter, api.notes.mock.calls.at(-1)]).toEqual(["Filter", ["n", undefined]]);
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

  it("Import from Anki pushes /app/settings/import; Back returns to Settings (spec 053 AC 15)", async () => {
    await start("/app/settings");
    await fireEvent.click(screen.getByTestId("settings.import"));
    await settle();
    expect(location.pathname).toBe("/app/settings/import");
    expect(isOpen("import.file")).toBe(true);
    expect(isOpen("settings.signOut")).toBe(false);
    const closed = popstate();
    await fireEvent.click(screen.getByTestId("import.back"));
    await closed;
    expect(location.pathname).toBe("/app/settings");
    expect(isOpen("settings.signOut")).toBe(true);
    expect(screen.queryByTestId("import.file")).toBeNull();
  });

  it("after an import, Open Cards shows Cards with the list and the queue reloaded (spec 053 AC 17)", async () => {
    const api = await start("/app/settings/import");
    await fireEvent.change(screen.getByTestId("import.file"), {
      target: { files: [new File(["PK"], "French.apkg")] },
    });
    await settle();
    const [notesBefore, statsBefore] = [api.notes.mock.calls.length, api.stats.mock.calls.length];
    await fireEvent.click(screen.getByTestId("import.confirm"));
    await settle();
    expect(screen.getByTestId("import.done")).toBeTruthy();
    expect(api.notes.mock.calls.length).toBeGreaterThan(notesBefore);
    expect(api.stats.mock.calls.length).toBeGreaterThan(statsBefore);
    await fireEvent.click(screen.getByTestId("import.openCards"));
    await settle();
    expect(location.pathname).toBe("/app/cards");
    expect(isOpen("deck.search")).toBe(true);
    expect(screen.queryByTestId("import.done")).toBeNull();
  });

  it("the theme applies to <html> at once (AC 38)", async () => {
    await start("/app/settings");
    await fireEvent.click(screen.getByTestId("settings.theme.dark"));
    expect(document.documentElement.dataset.theme).toBe("dark");
    await fireEvent.click(screen.getByTestId("settings.theme.system"));
    expect(document.documentElement.hasAttribute("data-theme")).toBe(false);
  });

  it("Sign Out revokes the session and shows sign-in with no message, at /app/; preferences stay (ACs 40, 38, 39)", async () => {
    const api = await start("/app/settings");
    await fireEvent.click(screen.getByTestId("settings.theme.dark"));
    localStorage.setItem(aiAppStorageKey, "claude");
    await fireEvent.click(screen.getByTestId("settings.signOut"));
    await settle();
    expect(api.session.signOut).toHaveBeenCalledOnce();
    expect(screen.getByTestId("signIn.google")).toBeTruthy();
    expect(screen.queryByTestId("study.deck")).toBeNull();
    expect(screen.getByTestId("signIn.error").textContent?.trim()).toBe("");
    expect(location.pathname).toBe("/app/");
    expect(localStorage.getItem(themeStorageKey)).toBe("dark");
    expect(localStorage.getItem(aiAppStorageKey)).toBe("claude");
  });

  it("Delete Account: DELETE /me, then the session is revoked and sign-in shows; preferences stay (AC 41)", async () => {
    const api = await start("/app/settings");
    await fireEvent.click(screen.getByTestId("settings.theme.dark"));
    localStorage.setItem(aiAppStorageKey, "claude");
    await fireEvent.click(screen.getByTestId("settings.deleteAccount"));
    await fireEvent.click(screen.getByTestId("settings.deleteAccount.confirm"));
    await settle();
    expect(api.deleteMe).toHaveBeenCalledOnce();
    expect(api.session.signOut).toHaveBeenCalledOnce();
    expect(screen.getByTestId("signIn.google")).toBeTruthy();
    expect(localStorage.getItem(themeStorageKey)).toBe("dark");
    expect(localStorage.getItem(aiAppStorageKey)).toBe("claude");
  });

  it("signed out, Study never loads again: not on visibility, not on its timer, not after the DELETE", async () => {
    vi.useFakeTimers();
    try {
      const api = await start("/app/settings");
      let revoked = () => {};
      api.session.signOut.mockImplementation(() => new Promise<void>((resolve) => (revoked = resolve)));
      const loads = api.dueCards.mock.calls.length;
      await fireEvent.click(screen.getByTestId("settings.signOut"));
      expect(screen.getByTestId("signIn.google")).toBeTruthy(); // at once, before the DELETE answers
      document.dispatchEvent(new Event("visibilitychange"));
      vi.advanceTimersByTime(autoRefreshInterval * 3);
      revoked();
      await settle();
      vi.advanceTimersByTime(autoRefreshInterval * 3);
      await settle();
      expect(api.dueCards.mock.calls.length).toBe(loads);
    } finally {
      vi.useRealTimers();
    }
  });

  it("Back while a new token is shown keeps it; Done then closes it (030d)", async () => {
    await start("/app/settings");
    await fireEvent.click(screen.getByTestId("settings.tokens"));
    await settle();
    await fireEvent.click(screen.getByTestId("tokens.add"));
    await fireEvent.input(screen.getByTestId("tokens.name"), { target: { value: "Laptop" } });
    await fireEvent.click(screen.getByTestId("tokens.create"));
    await settle();
    expect(screen.getByTestId("tokens.value").textContent).toBe(tokenCreated.token);
    await back();
    expect(location.pathname).toBe("/app/settings/tokens");
    expect(screen.getByTestId("tokens.value").textContent).toBe(tokenCreated.token);
    await fireEvent.click(screen.getByTestId("tokens.done"));
    expect(screen.queryByTestId("tokens.value")).toBeNull();
    await back();
    expect(location.pathname).toBe("/app/settings");
    expect(isOpen("settings.signOut")).toBe(true);
  });
});
