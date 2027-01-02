// Spec 034 decision 5 and ACs 2, 3, 5, 6, 7 (unit side): the memory token, refresh through the cookie, the cross-tab
// lock, and the callback's checks.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { ApiError, createApi } from "../src/lib/api";
import { createSession, readCallback, signInMessages, signInURL, type Locks } from "../src/lib/session";

const tick = () => new Promise((resolve) => setTimeout(resolve, 0));
const json = (status: number, body?: unknown) =>
  new Response(body === undefined ? null : JSON.stringify(body), { status });
const tokenBody = (n: number) => ({ access_token: `at-${n}`, token_type: "Bearer", expires_in: 3600, scope: "deck" });

/** One browser: a cookie jar shared by its tabs, and a server that rotates the refresh token and revokes the family
 *  when an old one comes back (030b decision 7). The cookie is read when the request leaves, as a browser does. */
function browser() {
  const server = { current: "rt-0", revoked: false, issued: 0 };
  const jar = { cookie: "rt-0" as string | null };
  const fetch = vi.fn(async (path: string | URL | Request, init?: RequestInit) => {
    const presented = jar.cookie;
    await tick();
    if (path === "/oauth/session/refresh") {
      if (server.revoked || presented !== server.current) {
        server.revoked = true;
        jar.cookie = null;
        return json(401, { error: "invalid_grant" });
      }
      server.current = `rt-${++server.issued}`;
      jar.cookie = server.current;
      return json(200, tokenBody(server.issued));
    }
    if (path === "/oauth/session" && init?.method === "POST") return json(200, tokenBody(99));
    if (path === "/oauth/session" && init?.method === "DELETE") {
      server.revoked = true;
      jar.cookie = null;
      return json(204);
    }
    throw new Error(`unexpected ${String(path)}`);
  }) as unknown as typeof globalThis.fetch;
  return { server, jar, fetch };
}

function fakeLocks(): Locks {
  let chain: Promise<unknown> = Promise.resolve();
  return {
    request(_name, callback) {
      const run = chain.then(callback);
      chain = run.catch(() => {});
      return run;
    },
  };
}

describe("session", () => {
  it("refreshes through the cookie and keeps the token in memory only", async () => {
    const { fetch } = browser();
    const session = createSession({ fetch });
    expect(await session.refresh()).toBe("ok");
    expect(await session.accessToken()).toEqual({ token: "at-1" });
    expect(localStorage.length + sessionStorage.length).toBe(0);
    expect(fetch).toHaveBeenCalledTimes(1); // the token is reused, not refreshed again
  });

  it("refreshes a token that expires within 60 s", async () => {
    const { fetch } = browser();
    let now = 0;
    const session = createSession({ fetch, now: () => now });
    await session.refresh();
    now = (3600 - 61) * 1000;
    expect(await session.accessToken()).toEqual({ token: "at-1" });
    now = (3600 - 59) * 1000;
    expect(await session.accessToken()).toEqual({ token: "at-2" });
  });

  it("shares one refresh within a tab", async () => {
    const { fetch } = browser();
    const session = createSession({ fetch });
    const results = await Promise.all([session.refresh(), session.refresh(), session.accessToken()]);
    expect(results).toEqual(["ok", "ok", { token: "at-1" }]);
    expect(fetch).toHaveBeenCalledTimes(1);
  });

  it("two tabs refreshing at once both stay signed in under the lock (AC 6)", async () => {
    const { fetch, server } = browser();
    const locks = fakeLocks();
    const tabs = [createSession({ fetch, locks }), createSession({ fetch, locks })];
    expect(await Promise.all(tabs.map((tab) => tab.refresh()))).toEqual(["ok", "ok"]);
    expect(server.revoked).toBe(false);
    expect(await Promise.all(tabs.map((tab) => tab.accessToken()))).toEqual([{ token: "at-1" }, { token: "at-2" }]);
  });

  it("without the lock the second tab would revoke the family (the race the lock closes)", async () => {
    const { fetch, server } = browser();
    const tabs = [createSession({ fetch }), createSession({ fetch })];
    expect(await Promise.all(tabs.map((tab) => tab.refresh()))).toEqual(["ok", "signedOut"]);
    expect(server.revoked).toBe(true);
  });

  it("tells a dead cookie (401) from no network", async () => {
    const dead = createSession({ fetch: async () => json(401, { error: "invalid_grant" }) });
    expect(await dead.refresh()).toBe("signedOut");
    expect(await dead.accessToken()).toEqual({ failed: "signedOut" });
    const offline = createSession({
      fetch: async () => {
        throw new TypeError("Failed to fetch");
      },
    });
    expect(await offline.refresh()).toBe("offline");
    expect(await offline.accessToken()).toEqual({ failed: "offline", timedOut: false });
  });

  it("signs out on a refused refresh (403 from another origin), with a warning; 5xx and 429 stay offline", async () => {
    const warn = vi.spyOn(console, "warn").mockImplementation(() => {});
    const refused = createSession({ fetch: async () => json(403, { error: "access_denied" }) });
    expect(await refused.refresh()).toBe("signedOut");
    expect(warn).toHaveBeenCalledWith("la carte: session refresh refused (HTTP 403)");
    warn.mockRestore();
    for (const status of [500, 503, 429, 408]) {
      expect(await createSession({ fetch: async () => json(status) }).refresh()).toBe("offline");
    }
  });

  it("exchanges the code with the verifier, and signs out", async () => {
    const { fetch } = browser();
    const session = createSession({ fetch });
    expect(await session.exchange("the-code", "the-verifier")).toBe(true);
    expect(vi.mocked(fetch).mock.calls[0]![1]).toMatchObject({
      method: "POST",
      body: JSON.stringify({ code: "the-code", code_verifier: "the-verifier" }),
      credentials: "same-origin",
    });
    expect(await session.accessToken()).toEqual({ token: "at-99" });
    await session.signOut();
    expect(vi.mocked(fetch).mock.calls[1]).toEqual(["/oauth/session", expect.objectContaining({ method: "DELETE" })]);
  });

  it("signs out after a refresh in flight, so a refresh landing late can't bring a token back", async () => {
    const { fetch } = browser();
    const session = createSession({ fetch });
    const refreshing = session.refresh();
    await session.signOut();
    expect(await refreshing).toBe("ok");
    const calls = vi.mocked(fetch).mock.calls.map(([path, init]) => `${init?.method} ${String(path)}`);
    expect(calls).toEqual(["POST /oauth/session/refresh", "DELETE /oauth/session"]);
    expect(await session.accessToken()).toEqual({ failed: "signedOut" });
  });
});

describe("a stalled network (spec 067 decision 2, AC 6)", () => {
  const timedOut = () => new DOMException("The operation timed out.", "TimeoutError");

  /** A fetch that never answers: it only fails when its signal aborts. */
  const stalled = () =>
    vi.fn(
      (_path: string | URL | Request, init?: RequestInit) =>
        new Promise<Response>((_resolve, reject) => {
          init!.signal!.addEventListener("abort", () => reject(init!.signal!.reason));
        }),
    );

  /** `AbortSignal.timeout` on vitest's fake clock. */
  function fakeTimeouts() {
    return vi.spyOn(AbortSignal, "timeout").mockImplementation((ms) => {
      const controller = new AbortController();
      setTimeout(() => controller.abort(timedOut()), ms);
      return controller.signal;
    });
  }

  it("gives the refresh up after 10 s: offline", async () => {
    vi.useFakeTimers();
    const timeouts = fakeTimeouts();
    try {
      const fetch = stalled();
      const session = createSession({ fetch: fetch as unknown as typeof globalThis.fetch });
      const result = session.refresh();
      await vi.advanceTimersByTimeAsync(9_999);
      expect(fetch).toHaveBeenCalledOnce();
      expect(timeouts).toHaveBeenCalledExactlyOnceWith(10_000);
      expect(fetch.mock.calls[0]![1]!.signal).toBe(timeouts.mock.results[0]!.value);
      await vi.advanceTimersByTimeAsync(1);
      expect(await result).toBe("offline");
    } finally {
      timeouts.mockRestore();
      vi.useRealTimers();
    }
  });

  it("launching on a stalled API reaches no connection within 12 s: no second refresh right after the first", async () => {
    vi.useFakeTimers();
    const timeouts = fakeTimeouts();
    try {
      const fetch = stalled();
      const session = createSession({ fetch: fetch as unknown as typeof globalThis.fetch });
      const api = createApi(fetch as unknown as typeof globalThis.fetch, session);
      const started = Date.now();
      // App.start(), then Study's first load.
      const launch = session.refresh().then(() => api.dueCards());
      let failure: { kind: string; after: number } | undefined;
      launch.catch((error: ApiError) => (failure = { kind: error.kind, after: Date.now() - started }));
      await vi.advanceTimersByTimeAsync(12_000);
      expect(failure).toEqual({ kind: "noConnection", after: 10_000 });
      expect(fetch).toHaveBeenCalledOnce();

      // Later (the Retry button, the 30 s reload), the refresh is tried again.
      await vi.advanceTimersByTimeAsync(1_000);
      const retry = session.accessToken();
      await vi.advanceTimersByTimeAsync(10_000);
      expect(await retry).toEqual({ failed: "offline", timedOut: true });
      expect(fetch).toHaveBeenCalledTimes(2);
    } finally {
      timeouts.mockRestore();
      vi.useRealTimers();
    }
  });

  it("a quick Retry right after the launch's failure tries again (AC 7)", async () => {
    vi.useFakeTimers();
    const timeouts = fakeTimeouts();
    try {
      let apiBack = false;
      const stall = stalled();
      const fetch = vi.fn((path: string | URL | Request, init?: RequestInit) =>
        apiBack ? Promise.resolve(json(200, tokenBody(1))) : stall(path, init),
      );
      const session = createSession({ fetch: fetch as unknown as typeof globalThis.fetch });
      const launch = session.refresh();
      await vi.advanceTimersByTimeAsync(10_000);
      expect(await launch).toBe("offline");

      // The offline screen shows about 0.4 s later; the API is back and the user taps Retry at once.
      apiBack = true;
      await vi.advanceTimersByTimeAsync(400);
      expect(await session.accessToken()).toEqual({ token: "at-1" });
      expect(fetch).toHaveBeenCalledTimes(2);
    } finally {
      timeouts.mockRestore();
      vi.useRealTimers();
    }
  });

  it("a timeout WebKit reports as an AbortError is still a timeout: the signal says so (AC 6)", async () => {
    // WebKit rejects the fetch (or its body read) with "AbortError: Fetch is aborted", the signal's reason is the timeout.
    const aborted = () => new DOMException("Fetch is aborted", "AbortError");
    const timeouts = vi.spyOn(AbortSignal, "timeout").mockImplementation(() => AbortSignal.abort(timedOut()));
    try {
      const session = createSession({ fetch: () => Promise.reject(aborted()) });
      expect(await session.refresh()).toBe("offline");
      expect(await session.accessToken()).toEqual({ failed: "offline", timedOut: true });

      const stalledBody = json(200, tokenBody(1));
      vi.spyOn(stalledBody, "json").mockRejectedValue(aborted());
      const slow = createSession({ fetch: async () => stalledBody });
      expect(await slow.refresh()).toBe("offline");
      expect(await slow.accessToken()).toEqual({ failed: "offline", timedOut: true });
    } finally {
      timeouts.mockRestore();
    }
  });

  it("a 200 whose body stalls (or isn't JSON) is offline too, for the refresh and the code exchange", async () => {
    const stalledBody = () => {
      const response = json(200, tokenBody(1));
      vi.spyOn(response, "json").mockRejectedValue(timedOut());
      return response;
    };
    const session = createSession({ fetch: async () => stalledBody() });
    expect(await session.refresh()).toBe("offline");
    // A body that errs before the 10 s (not JSON) got no answer, but didn't time out.
    expect(await session.accessToken()).toEqual({ failed: "offline", timedOut: false });
    expect(await session.exchange("the-code", "the-verifier")).toBe(false);

    const portal = createSession({ fetch: async () => new Response("<html>Sign in to Wi-Fi</html>", { status: 200 }) });
    expect(await portal.refresh()).toBe("offline");
  });
});

describe("the OAuth round trip", () => {
  const origin = "https://deck.example";
  beforeEach(() => sessionStorage.clear());

  async function started(path = "/app/") {
    const url = new URL(await signInURL("google", path, sessionStorage, origin), origin);
    return url.searchParams.get("state")!;
  }

  it("sends the tab to /authorize as la-carte-web with PKCE S256; Apple adds provider=apple", async () => {
    const url = new URL(await signInURL("google", "/app/", sessionStorage, origin), origin);
    expect(url.pathname).toBe("/authorize");
    expect(Object.fromEntries(url.searchParams)).toMatchObject({
      response_type: "code",
      client_id: "la-carte-web",
      redirect_uri: "https://deck.example/app/callback",
      code_challenge_method: "S256",
      scope: "deck",
    });
    expect(url.searchParams.get("code_challenge")).toMatch(/^[A-Za-z0-9_-]{43}$/);
    expect(url.searchParams.has("provider")).toBe(false);
    const apple = new URL(await signInURL("apple", "/app/", sessionStorage, origin), origin);
    expect(apple.searchParams.get("provider")).toBe("apple");
  });

  it("returns the code and the verifier, and leaves sessionStorage empty (AC 2)", async () => {
    const state = await started("/app/");
    const callback = readCallback(`?code=c1&state=${state}&iss=${origin}`, sessionStorage, origin);
    expect(callback).toMatchObject({ code: "c1", path: "/app/" });
    expect("verifier" in callback && callback.verifier).toMatch(/^[A-Za-z0-9_-]{64}$/);
    expect(sessionStorage.length).toBe(0);
  });

  it("maps every callback error to the iOS copy (AC 3)", async () => {
    const cases: [string, string | null][] = [
      ["error=access_denied&error_description=not_allowed", "This account can't be used yet."],
      ["error=access_denied&error_description=unverified_email", "Use a Google account with a verified email."],
      [
        "error=access_denied&error_description=use_google",
        "This email already has an account. Use Continue with Google.",
      ],
      [
        "error=access_denied&error_description=use_apple",
        "This email already has an account. Use Continue with Apple.",
      ],
      ["error=access_denied&error_description=cancelled", null],
      ["error=temporarily_unavailable", "This sign-in isn't available on this server."],
      ["error=access_denied&error_description=sign_in_failed", signInMessages.failed],
      ["error=server_error", signInMessages.failed],
    ];
    for (const [query, message] of cases) {
      const state = await started();
      expect(readCallback(`?${query}&state=${state}&iss=${origin}`, sessionStorage, origin)).toEqual({ message });
    }
  });

  it("refuses a state or iss mismatch, or a lost round trip (AC 3)", async () => {
    await started();
    expect(readCallback(`?code=c&state=other&iss=${origin}`, sessionStorage, origin)).toEqual({
      message: signInMessages.failed,
    });
    const state = await started();
    expect(readCallback(`?code=c&state=${state}&iss=https://evil.example`, sessionStorage, origin)).toEqual({
      message: signInMessages.failed,
    });
    expect(readCallback(`?code=c&state=${state}&iss=${origin}`, sessionStorage, origin)).toEqual({
      message: signInMessages.failed,
    });
  });
});
