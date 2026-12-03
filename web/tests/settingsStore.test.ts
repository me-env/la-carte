// Settings' logic (spec 034 ACs 36, 38–41): the account line, the theme and AI app preferences, sign out, and delete
// account (DELETE /me, then the session ends; a failure changes nothing).
import { describe, expect, it, vi } from "vitest";
import { ApiError } from "../src/lib/api";
import { storedAIApp } from "../src/lib/askAI";
import { storedTheme } from "../src/lib/theme";
import type { Me } from "../src/lib/types";
import { CardStyle } from "../src/state/cardStyle.svelte";
import { SettingsStore } from "../src/state/settings.svelte";
import { settle } from "./fakes";

const me = (provider: Me["provider"]): Me => ({ id: "u1", email: "ada@example.com", provider, created_at: "" });

function memoryStorage(initial: Record<string, string> = {}) {
  const values = new Map(Object.entries(initial));
  return {
    getItem: (key: string) => values.get(key) ?? null,
    setItem: (key: string, value: string) => void values.set(key, value),
  };
}

function setup(answers: { me?: () => Promise<Me>; deleteMe?: () => Promise<void> } = {}, stored = {}) {
  const api = {
    me: vi.fn(answers.me ?? (async () => me("google"))),
    deleteMe: vi.fn(answers.deleteMe ?? (async () => {})),
  };
  const storage = memoryStorage(stored);
  const root = document.createElement("html");
  const env = {
    storage,
    root,
    cardStyle: new CardStyle(storage, root),
    signOut: vi.fn(async () => {}),
    onSignedOut: vi.fn(),
  };
  return { store: new SettingsStore(api, env), api, env };
}

describe("SettingsStore", () => {
  it("shows the account from GET /me with its provider (AC 36)", async () => {
    const { store } = setup();
    expect([store.accountTitle, store.accountDetail]).toEqual(["Signed in", null]);
    store.load();
    await settle();
    expect([store.accountTitle, store.accountDetail]).toEqual(["ada@example.com", "Signed in with Google"]);
  });

  it("says Apple for Apple accounts and just Signed in for others", async () => {
    const apple = setup({ me: async () => me("apple") }).store;
    const fake = setup({ me: async () => me("fake") }).store;
    apple.load();
    fake.load();
    await settle();
    expect([apple.accountDetail, fake.accountDetail]).toEqual(["Signed in with Apple", "Signed in"]);
  });

  it("a 401 on /me signs out; another failure keeps Signed in", async () => {
    const signedOut = setup({ me: async () => Promise.reject(new ApiError("unauthorized")) });
    const offline = setup({ me: async () => Promise.reject(new ApiError("offline")) });
    signedOut.store.load();
    offline.store.load();
    await settle();
    expect(signedOut.env.onSignedOut).toHaveBeenCalledOnce();
    expect(offline.env.onSignedOut).not.toHaveBeenCalled();
    expect(offline.store.accountTitle).toBe("Signed in");
  });

  it("starts from the stored theme and AI app; System and Vibe without any", () => {
    expect([setup().store.theme, setup().store.aiApp]).toEqual(["system", "vibe"]);
    const { store } = setup({}, { theme: "forest", aiApp: "claude" });
    expect([store.theme, store.aiApp]).toEqual(["forest", "claude"]);
  });

  it("applies a theme at once and stores it; System removes data-theme (AC 38)", () => {
    const { store, env } = setup();
    store.setTheme("forest");
    expect(env.root.dataset.theme).toBe("forest");
    expect(storedTheme(env.storage)).toBe("forest");
    store.setTheme("system");
    expect(env.root.hasAttribute("data-theme")).toBe(false);
    expect(env.storage.getItem("theme")).toBe("system");
    expect(store.theme).toBe("system");
  });

  it("starts from the stored card font options; System and off without any or an unknown value (041 ACs 1, 12)", () => {
    expect([setup().store.cardTypeface, setup().store.firstLetter]).toEqual(["system", false]);
    const unknown = setup({}, { cardFont: "comicSans", cardFirstLetter: "YES" }).store;
    expect([unknown.cardTypeface, unknown.firstLetter]).toEqual(["system", false]);
    const { store } = setup({}, { cardFont: "americanTypewriter", cardFirstLetter: "true" });
    expect([store.cardTypeface, store.firstLetter]).toEqual(["americanTypewriter", true]);
  });

  it("stores the card font options under the iOS keys and applies the font at once (041 ACs 5, 12)", () => {
    const { store, env } = setup();
    store.setCardTypeface("americanTypewriter");
    store.setFirstLetter(true);
    expect([env.root.dataset.cardFont, env.storage.getItem("cardFont")]).toEqual(["typewriter", "americanTypewriter"]);
    expect([store.firstLetter, env.cardStyle.firstLetter, env.storage.getItem("cardFirstLetter")]).toEqual([
      true,
      true,
      "true",
    ]);
    store.setCardTypeface("system");
    store.setFirstLetter(false);
    expect([env.root.hasAttribute("data-card-font"), env.storage.getItem("cardFont")]).toEqual([false, "system"]);
    expect(env.storage.getItem("cardFirstLetter")).toBe("false");
  });

  it("stores the AI app where Ask about this card reads it (AC 39)", () => {
    const { store, env } = setup();
    store.setAIApp("perplexity");
    expect(store.aiApp).toBe("perplexity");
    expect(storedAIApp(env.storage)).toBe("perplexity");
  });

  it("signs out once, without confirmation (AC 40)", async () => {
    const { store, env } = setup();
    void store.signOut();
    void store.signOut();
    await settle();
    expect(env.signOut).toHaveBeenCalledOnce();
  });

  it("delete asks first; Cancel changes nothing (AC 41)", () => {
    const { store, api } = setup();
    store.requestDelete();
    expect(store.isDeleteShown).toBe(true);
    store.cancelDelete();
    expect(store.isDeleteShown).toBe(false);
    expect(api.deleteMe).not.toHaveBeenCalled();
  });

  it("confirm deletes the account, then ends the session (AC 41)", async () => {
    const order: string[] = [];
    const { store, env } = setup({ deleteMe: async () => void order.push("DELETE /me") });
    env.signOut.mockImplementation(async () => void order.push("DELETE /oauth/session"));
    store.requestDelete();
    await store.deleteAccount();
    expect(order).toEqual(["DELETE /me", "DELETE /oauth/session"]);
    expect(store.isDeleteShown).toBe(false);
  });

  it("a failed delete says so and keeps the session (AC 41)", async () => {
    const { store, env } = setup({ deleteMe: async () => Promise.reject(new ApiError("offline")) });
    store.requestDelete();
    await store.deleteAccount();
    expect([store.deleteFailed, store.isDeleting]).toEqual([true, false]);
    expect(env.signOut).not.toHaveBeenCalled();
    store.requestDelete(); // the next try clears the message
    expect(store.deleteFailed).toBe(false);
  });

  it("a 401 on delete is a sign-out, not a failure", async () => {
    const { store, env } = setup({ deleteMe: async () => Promise.reject(new ApiError("unauthorized")) });
    await store.deleteAccount();
    expect(env.onSignedOut).toHaveBeenCalledOnce();
    expect(store.deleteFailed).toBe(false);
  });
});
