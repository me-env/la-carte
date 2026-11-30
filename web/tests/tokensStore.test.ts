// Access tokens' logic (spec 034 ACs 42–43, 030d): the list without the widget's tokens, revoke after it asks, with
// the row restored on failure, and the New Token form: validity, the request, the value shown once, copy, the errors.
import { afterEach, describe, expect, it, vi } from "vitest";
import { ApiError } from "../src/lib/api";
import type { PersonalToken } from "../src/lib/types";
import { copyNoticeDuration, TokensStore } from "../src/state/tokens.svelte";
import tokenCreated from "./fixtures/token-created.json";
import tokensWithStats from "./fixtures/tokens-with-stats.json";
import { settle } from "./fakes";

afterEach(() => vi.useRealTimers());

const token = (id: string, name = `token ${id}`): PersonalToken => ({
  id,
  name,
  scope: "deck",
  created_at: "2026-11-12T12:00:00Z",
  expires_at: null,
  last_used_at: null,
});

function setup(list: () => Promise<PersonalToken[]> = async () => [token("a"), token("b"), token("c")]) {
  const api = {
    listTokens: vi.fn(list),
    createToken: vi.fn(async (name: string, days: number | null) => {
      void [name, days];
      return tokenCreated as PersonalToken;
    }),
    revokeToken: vi.fn(async (id: string) => void id),
  };
  const env = { onSignedOut: vi.fn(), copy: vi.fn(async (text: string) => void text) };
  return { store: new TokensStore(api, env), api, env };
}

async function loaded(list?: () => Promise<PersonalToken[]>) {
  const context = setup(list);
  context.store.load();
  await settle();
  return context;
}

describe("TokensStore", () => {
  it("lists the tokens, without the widget's stats tokens (AC 42)", async () => {
    const { store } = await loaded(async () => tokensWithStats as PersonalToken[]);
    expect(store.phase).toBe("loaded");
    expect(store.tokens.map((t) => t.name)).toEqual(["Laptop script"]);
  });

  it("a failed load says so; a 401 signs out", async () => {
    const failed = await loaded(async () => Promise.reject(new ApiError("offline")));
    expect(failed.store.phase).toBe("failed");
    const signedOut = await loaded(async () => Promise.reject(new ApiError("unauthorized")));
    expect(signedOut.env.onSignedOut).toHaveBeenCalledOnce();
  });

  it("asks before revoking: Cancel keeps the token, confirm revokes it (web-app.md §13)", async () => {
    const { store, api } = await loaded();
    const b = store.tokens[1]!;
    store.requestRevoke(b);
    expect(store.revoking).toBe(b);
    store.cancelRevoke();
    expect(store.revoking).toBeNull();
    expect(store.tokens).toHaveLength(3);
    store.requestRevoke(b);
    store.confirmRevoke();
    expect(store.revoking).toBeNull();
    expect(store.tokens.map((t) => t.id)).toEqual(["a", "c"]);
    await settle();
    expect(api.revokeToken).toHaveBeenCalledExactlyOnceWith("b");
  });

  it("revokes at once (AC 42)", async () => {
    const { store, api } = await loaded();
    store.revoke("b");
    expect(store.tokens.map((t) => t.id)).toEqual(["a", "c"]);
    await settle();
    expect(api.revokeToken).toHaveBeenCalledWith("b");
    expect(store.revokeFailed).toBe(false);
  });

  it("a failed revoke puts the row back where it was and says so (AC 42)", async () => {
    const { store, api } = await loaded();
    api.revokeToken.mockRejectedValueOnce(new ApiError("offline"));
    store.revoke("b");
    await settle();
    expect(store.tokens.map((t) => t.id)).toEqual(["a", "b", "c"]);
    expect(store.revokeFailed).toBe(true);
  });

  it("a token already gone stays gone", async () => {
    const { store, api } = await loaded();
    api.revokeToken.mockRejectedValueOnce(new ApiError("notFound"));
    store.revoke("b");
    await settle();
    expect([store.tokens.length, store.revokeFailed]).toEqual([2, false]);
  });
});

describe("CreateTokenForm", () => {
  async function opened() {
    const context = await loaded();
    context.store.openForm();
    return { ...context, form: context.store.form! };
  }

  it("starts blank with Never; Create needs a name (AC 43)", async () => {
    const { form } = await opened();
    expect([form.name, form.expiry, form.canCreate]).toEqual(["", "never", false]);
    form.setName("   ");
    expect(form.canCreate).toBe(false);
    form.setName("Laptop script");
    expect(form.canCreate).toBe(true);
  });

  it("caps the name at 60 characters", async () => {
    const { form } = await opened();
    form.setName("x".repeat(80));
    expect(form.name).toHaveLength(60);
  });

  it("creates a deck token with the trimmed name: null (Never) by default, else the expiry in days (AC 43)", async () => {
    const { form, api } = await opened();
    form.setName("  Home server ");
    await form.create();
    expect(api.createToken).toHaveBeenLastCalledWith("Home server", null);
    const days = await opened();
    days.form.setName("Laptop script");
    days.form.expiry = "90";
    await days.form.create();
    expect(days.api.createToken).toHaveBeenLastCalledWith("Laptop script", 90);
  });

  it("shows the value once; the list gets the token without it; Done drops it (AC 43)", async () => {
    const { store, form } = await opened();
    form.setName("Laptop script");
    await form.create();
    expect(form.value).toBe(tokenCreated.token);
    expect(form.canDismiss).toBe(false);
    expect(store.tokens[0]!.id).toBe(tokenCreated.id);
    expect(store.tokens[0]).not.toHaveProperty("token");
    store.closeForm();
    expect(store.form).toBeNull();
    expect(JSON.stringify(store.tokens)).not.toContain(tokenCreated.token);
  });

  it("422 says there are 20 tokens; anything else says try again (AC 43)", async () => {
    const { form, api } = await opened();
    form.setName("one too many");
    api.createToken.mockRejectedValueOnce(new ApiError("invalid", "At most 20 access tokens: revoke one first"));
    await form.create();
    expect(form.error).toBe("You have 20 tokens. Revoke one first.");
    api.createToken.mockRejectedValueOnce(new ApiError("failed"));
    await form.create();
    expect(form.error).toBe("Couldn't create the token. Try again.");
    expect([form.value, form.isCreating, form.canDismiss]).toEqual([null, false, true]);
  });

  it("copies the value with a short-lived Copied (AC 43)", async () => {
    const { form, env } = await opened();
    form.setName("Laptop script");
    await form.create();
    vi.useFakeTimers();
    await form.copy();
    expect(env.copy).toHaveBeenCalledWith(tokenCreated.token);
    expect(form.copyNotice).toBe("Copied");
    vi.advanceTimersByTime(copyNoticeDuration);
    expect(form.copyNotice).toBeNull();
  });

  it("a refused copy says Couldn't copy", async () => {
    const { form, env } = await opened();
    form.setName("Laptop script");
    await form.create();
    env.copy.mockRejectedValueOnce(new DOMException("denied", "NotAllowedError"));
    await form.copy();
    expect(form.copyNotice).toBe("Couldn't copy");
  });
});
