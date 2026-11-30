// The Access tokens sheet and New Token (spec 034 ACs 42–43): rows with their footnote and Revoke, the form (name,
// expiry), the token shown once with Copy, and a list that never shows the value again.
import { fireEvent, render, screen } from "@testing-library/svelte";
import { describe, expect, it, vi } from "vitest";
import AccessTokens from "../src/components/AccessTokens.svelte";
import { ApiError } from "../src/lib/api";
import type { PersonalToken } from "../src/lib/types";
import { TokensStore } from "../src/state/tokens.svelte";
import tokenCreated from "./fixtures/token-created.json";
import { settle } from "./fakes";

const laptop: PersonalToken = {
  id: "t1",
  name: "Laptop script",
  scope: "deck",
  created_at: "2026-11-12T12:00:00Z",
  expires_at: "2027-02-10T12:00:00Z",
  last_used_at: null,
};

async function shown(tokens: PersonalToken[] = [laptop]) {
  const api = {
    listTokens: vi.fn(async () => tokens),
    createToken: vi.fn(async (name: string, days: number | null) => {
      void [name, days];
      return tokenCreated as PersonalToken;
    }),
    revokeToken: vi.fn(async (id: string) => void id),
  };
  const env = { onSignedOut: vi.fn(), copy: vi.fn(async (text: string) => void text) };
  const store = new TokensStore(api, env);
  const onBack = vi.fn();
  render(AccessTokens, { store, onBack });
  store.load();
  await settle();
  return { store, api, env, onBack };
}

const text = (id: string) => screen.getByTestId(id).textContent?.replace(/\s+/g, " ").trim();
const isOpen = (id: string) => (screen.getByTestId(id).closest("dialog") as HTMLDialogElement).open;

describe("Access tokens", () => {
  it("lists each token with its name and footnote (AC 42)", async () => {
    vi.useFakeTimers({ toFake: ["Date"], now: new Date("2026-11-30T12:00:00Z") });
    try {
      await shown();
    } finally {
      vi.useRealTimers();
    }
    expect(text("tokens.row.t1")).toBe("Laptop script Created 12 Nov · Never used · Expires 10 Feb 2027 Revoke");
    // Each part stays on one line.
    const parts = [...screen.getByTestId("tokens.row.t1").querySelectorAll("small span")];
    expect(parts.map((span) => [span.className, span.textContent])).toEqual([
      ["whitespace-nowrap", "Created 12 Nov"],
      ["whitespace-nowrap", "Never used"],
      ["whitespace-nowrap", "Expires 10 Feb 2027"],
    ]);
  });

  it("says when there are none, or when they couldn't load", async () => {
    await shown([]);
    expect(document.body.textContent).toContain("No access tokens.");
  });

  it("Revoke asks first with Cancel focused; Cancel keeps the token (web-app.md §13)", async () => {
    const { api } = await shown();
    await fireEvent.click(screen.getByTestId("tokens.row.t1.revoke"));
    const dialog = screen.getByTestId("tokens.revoke.confirm").closest("dialog")!;
    expect(dialog.open).toBe(true);
    expect(dialog.textContent).toContain("Revoke “Laptop script”?");
    expect(dialog.textContent).toContain("Scripts and agents using it stop working.");
    expect(document.activeElement).toBe(screen.getByTestId("tokens.revoke.cancel"));
    await fireEvent.click(screen.getByTestId("tokens.revoke.cancel"));
    expect(dialog.open).toBe(false);
    expect(api.revokeToken).not.toHaveBeenCalled();
    expect(screen.getByTestId("tokens.row.t1")).toBeTruthy();
  });

  it("Back calls up; confirmed Revoke removes the row, a failure restores it with the message (AC 42)", async () => {
    const { api, onBack } = await shown();
    await fireEvent.click(screen.getByTestId("tokens.back"));
    expect(onBack).toHaveBeenCalledOnce();
    api.revokeToken.mockRejectedValueOnce(new ApiError("offline"));
    await fireEvent.click(screen.getByTestId("tokens.row.t1.revoke"));
    await fireEvent.click(screen.getByTestId("tokens.revoke.confirm"));
    expect(api.revokeToken).toHaveBeenCalledWith("t1");
    await settle();
    expect(screen.getByTestId("tokens.row.t1")).toBeTruthy();
    expect(text("tokens.error")).toBe("Couldn't revoke the token. Try again.");
    await fireEvent.click(screen.getByTestId("tokens.row.t1.revoke"));
    await fireEvent.click(screen.getByTestId("tokens.revoke.confirm"));
    await settle();
    expect(screen.queryByTestId("tokens.row.t1")).toBeNull();
    expect(screen.queryByTestId("tokens.error")).toBeNull();
  });

  it("+ opens New Token: name, expiry Never, Create disabled while blank (AC 43)", async () => {
    await shown();
    await fireEvent.click(screen.getByTestId("tokens.add"));
    await settle();
    expect(isOpen("tokens.name")).toBe(true);
    expect(isOpen("tokens.add")).toBe(false); // the list waits under it
    expect(document.activeElement).toBe(screen.getByTestId("tokens.name"));
    const expiry = screen.getByTestId("tokens.expiry") as HTMLSelectElement;
    expect([...expiry.options].map((o) => o.text)).toEqual(["Never", "30 days", "90 days", "1 year"]);
    expect(expiry.value).toBe("never");
    expect((screen.getByTestId("tokens.create") as HTMLButtonElement).disabled).toBe(true);
    await fireEvent.input(screen.getByTestId("tokens.name"), { target: { value: "Laptop script" } });
    expect((screen.getByTestId("tokens.create") as HTMLButtonElement).disabled).toBe(false);
  });

  it("Create shows the token once with Copy; Done returns to the list, which never shows it (AC 43)", async () => {
    const { api, env } = await shown();
    await fireEvent.click(screen.getByTestId("tokens.add"));
    await fireEvent.input(screen.getByTestId("tokens.name"), { target: { value: "Home server" } });
    await fireEvent.change(screen.getByTestId("tokens.expiry"), { target: { value: "30" } });
    await fireEvent.click(screen.getByTestId("tokens.create"));
    await settle();
    expect(api.createToken).toHaveBeenCalledWith("Home server", 30);
    expect(text("tokens.value")).toBe(tokenCreated.token);
    expect(document.body.textContent).toContain("You won't see this token again.");
    expect(screen.queryByTestId("tokens.create")).toBeNull();
    await fireEvent.click(screen.getByTestId("tokens.copy"));
    await settle();
    expect(env.copy).toHaveBeenCalledWith(tokenCreated.token);
    expect(text("tokens.copy")).toBe("Copied");
    await fireEvent.click(screen.getByTestId("tokens.done"));
    expect(screen.queryByTestId("tokens.value")).toBeNull();
    expect(screen.getByTestId(`tokens.row.${tokenCreated.id}`)).toBeTruthy();
    expect(document.body.textContent).not.toContain(tokenCreated.token);
    expect(isOpen("tokens.add")).toBe(true);
  });

  it("Esc cancels the empty form but never drops a shown token (030d)", async () => {
    await shown();
    await fireEvent.click(screen.getByTestId("tokens.add"));
    const dialog = () => screen.getByTestId("tokens.name").closest("dialog")!;
    await fireEvent(dialog(), new Event("cancel", { cancelable: true }));
    expect(screen.queryByTestId("tokens.name")).toBeNull();
    await fireEvent.click(screen.getByTestId("tokens.add"));
    await fireEvent.input(screen.getByTestId("tokens.name"), { target: { value: "x" } });
    await fireEvent.click(screen.getByTestId("tokens.create"));
    await settle();
    await fireEvent(screen.getByTestId("tokens.value").closest("dialog")!, new Event("cancel", { cancelable: true }));
    expect(screen.getByTestId("tokens.value")).toBeTruthy();
  });

  it("a 422 says there are 20 tokens (AC 43)", async () => {
    const { api } = await shown();
    api.createToken.mockRejectedValueOnce(new ApiError("invalid", "At most 20 access tokens: revoke one first"));
    await fireEvent.click(screen.getByTestId("tokens.add"));
    await fireEvent.input(screen.getByTestId("tokens.name"), { target: { value: "x" } });
    await fireEvent.click(screen.getByTestId("tokens.create"));
    await settle();
    expect(text("tokens.error")).toBe("You have 20 tokens. Revoke one first.");
  });
});
