// The Settings sheet (spec 034 ACs 36–41): groups and ids in web-app.md §5's order, the links, the theme segments,
// the AI app picker, sign out, and the delete-account alert with Cancel focused.
import { fireEvent, render, screen } from "@testing-library/svelte";
import { afterEach, describe, expect, it, vi } from "vitest";
import Settings from "../src/components/Settings.svelte";
import { CardStyle } from "../src/state/cardStyle.svelte";
import { SettingsStore } from "../src/state/settings.svelte";
import { settle } from "./fakes";

afterEach(() => localStorage.clear());

async function shown(deleteMe = vi.fn(async () => {})) {
  const api = {
    me: vi.fn(async () => ({ id: "u", email: "ada@example.com", provider: "google" as const, created_at: "" })),
    deleteMe,
  };
  const root = document.createElement("html");
  const env = {
    storage: localStorage,
    root,
    cardStyle: new CardStyle(localStorage, root),
    signOut: vi.fn(async () => {}),
    onSignedOut: vi.fn(),
  };
  const store = new SettingsStore(api, env);
  const props = { store, open: true, onBack: vi.fn(), onTokens: vi.fn(), onImport: vi.fn() };
  render(Settings, props);
  store.load();
  await settle();
  return { ...props, api, env };
}

const text = (id: string) => screen.getByTestId(id).textContent?.replace(/\s+/g, " ").trim();

describe("Settings", () => {
  it("shows the groups in order with their ids (AC 36)", async () => {
    await shown();
    expect([...document.querySelectorAll("h3")].map((h) => h.textContent)).toEqual([
      "Account",
      "Connect an AI App",
      "Import",
      "Appearance",
      "Ask AI",
    ]);
    const ids = [...document.querySelectorAll("[data-testid]")].map((e) => e.getAttribute("data-testid"));
    expect(ids).toEqual([
      "settings.back",
      "settings.account.email",
      "settings.tokens",
      "settings.signOut",
      "settings.connect",
      "settings.import",
      "settings.theme",
      "settings.theme.system",
      "settings.theme.light",
      "settings.theme.dark",
      "settings.theme.forest",
      "settings.cardFont",
      "settings.firstLetter",
      "settings.aiApp",
      "settings.privacy",
      "settings.deleteAccount",
      "settings.deleteAccount.cancel",
      "settings.deleteAccount.confirm",
      "settings.error",
      "settings.error.ok",
    ]);
    expect(text("settings.account.email")).toBe("ada@example.com");
    expect(document.body.textContent).toContain("Signed in with Google");
    expect(document.body.textContent).toContain("Let Claude, ChatGPT or Vibe read and add cards in your deck.");
    expect(document.body.textContent).toContain("Deletes your account and all its data from the server.");
  });

  it("Import from Anki is a row with a chevron that calls up (spec 053 AC 15)", async () => {
    const { onImport } = await shown();
    expect(text("settings.import")).toBe("Import from Anki");
    expect(screen.getByTestId("settings.import").querySelector("svg")).toBeTruthy();
    await fireEvent.click(screen.getByTestId("settings.import"));
    expect(onImport).toHaveBeenCalledOnce();
  });

  it("Back and Access Tokens call up; Connect is /connect in this tab; Privacy opens a new tab (ACs 36, 37)", async () => {
    const { onBack, onTokens } = await shown();
    await fireEvent.click(screen.getByTestId("settings.back"));
    await fireEvent.click(screen.getByTestId("settings.tokens"));
    expect([onBack.mock.calls.length, onTokens.mock.calls.length]).toEqual([1, 1]);
    const connect = screen.getByTestId("settings.connect");
    expect([connect.getAttribute("href"), connect.hasAttribute("target")]).toEqual(["/connect", false]);
    const privacy = screen.getByTestId("settings.privacy");
    expect([privacy.getAttribute("href"), privacy.getAttribute("target")]).toEqual(["/privacy", "_blank"]);
  });

  it("a theme segment applies at once and is the pressed one (AC 38)", async () => {
    const { env } = await shown();
    expect(screen.getByTestId("settings.theme.system").getAttribute("aria-pressed")).toBe("true");
    await fireEvent.click(screen.getByTestId("settings.theme.forest"));
    expect(env.root.dataset.theme).toBe("forest");
    expect(localStorage.getItem("theme")).toBe("forest");
    expect(screen.getByTestId("settings.theme.forest").getAttribute("aria-pressed")).toBe("true");
    expect(screen.getByTestId("settings.theme.system").getAttribute("aria-pressed")).toBe("false");
  });

  it("the card font picker and the first-letter switch sit under the theme, System and off by default (041 AC 1)", async () => {
    const { env } = await shown();
    const select = screen.getByTestId("settings.cardFont") as HTMLSelectElement;
    const toggle = screen.getByTestId("settings.firstLetter") as HTMLInputElement;
    expect([...select.options].map((o) => o.text)).toEqual(["System", "American Typewriter"]);
    expect([select.value, toggle.checked, toggle.getAttribute("role")]).toEqual(["system", false, "switch"]);
    expect(document.body.textContent).toContain("Card font");
    expect(document.body.textContent).toContain("Heavier first letter");

    await fireEvent.change(select, { target: { value: "americanTypewriter" } });
    await fireEvent.click(toggle);
    expect([env.root.dataset.cardFont, localStorage.getItem("cardFont")]).toEqual(["typewriter", "americanTypewriter"]);
    expect([toggle.checked, localStorage.getItem("cardFirstLetter")]).toEqual([true, "true"]);
  });

  it("the AI app picker lists the six apps, Vibe first, and stores the choice (AC 39)", async () => {
    await shown();
    const select = screen.getByTestId("settings.aiApp") as HTMLSelectElement;
    expect([...select.options].map((o) => o.text)).toEqual([
      "Vibe",
      "Claude",
      "ChatGPT",
      "Perplexity",
      "Grok",
      "Copy only",
    ]);
    expect(select.value).toBe("vibe");
    await fireEvent.change(select, { target: { value: "chatgpt" } });
    expect(localStorage.getItem("aiApp")).toBe("chatgpt");
    expect(select.closest("label")?.textContent).toContain("ChatGPT");
  });

  it("Sign Out signs out at once (AC 40)", async () => {
    const { env } = await shown();
    await fireEvent.click(screen.getByTestId("settings.signOut"));
    expect(env.signOut).toHaveBeenCalledOnce();
  });

  it("Delete Account asks with Cancel focused; Cancel closes, confirm deletes (AC 41)", async () => {
    const { api, env } = await shown();
    const dialog = () => screen.getByTestId("settings.deleteAccount.confirm").closest("dialog")!;
    await fireEvent.click(screen.getByTestId("settings.deleteAccount"));
    expect(dialog().open).toBe(true);
    expect(dialog().textContent).toContain("Delete your account?");
    expect(dialog().textContent).toContain(
      "Your deck, reviews, activity and feedback are deleted from the server. This can't be undone.",
    );
    expect(document.activeElement).toBe(screen.getByTestId("settings.deleteAccount.cancel"));
    await fireEvent.click(screen.getByTestId("settings.deleteAccount.cancel"));
    expect(dialog().open).toBe(false);
    expect(api.deleteMe).not.toHaveBeenCalled();
    await fireEvent.click(screen.getByTestId("settings.deleteAccount"));
    await fireEvent.click(screen.getByTestId("settings.deleteAccount.confirm"));
    await settle();
    expect(api.deleteMe).toHaveBeenCalledOnce();
    expect(env.signOut).toHaveBeenCalledOnce();
  });

  it("a failed delete says so in an alert with one OK, focused; OK closes it (AC 41, web-app.md §13)", async () => {
    const { env } = await shown(vi.fn(async () => Promise.reject(new Error("offline"))));
    const alert = () => screen.getByTestId("settings.error") as HTMLDialogElement;
    expect(alert().open).toBe(false);
    await fireEvent.click(screen.getByTestId("settings.deleteAccount"));
    await fireEvent.click(screen.getByTestId("settings.deleteAccount.confirm"));
    await settle();
    expect(alert().open).toBe(true);
    expect(text("settings.error")).toBe("Couldn't delete your account. Try again. OK");
    expect(alert().querySelectorAll("button")).toHaveLength(1);
    expect(document.activeElement).toBe(screen.getByTestId("settings.error.ok"));
    expect(env.signOut).not.toHaveBeenCalled();
    await fireEvent.click(screen.getByTestId("settings.error.ok"));
    expect(alert().open).toBe(false);
  });
});
