// Sign-in and the access token (spec 034 decision 5). The access token lives in this module's memory only; the
// refresh token is the HttpOnly `lc_web` cookie, which script never sees. Refreshes are shared within a tab (one
// promise in flight) and serialized across tabs with the Web Locks API, so two tabs never present the same rotated
// cookie (which would revoke the family).

import { requestTimeout, timedOut } from "./api";
import { challenge, makeState, makeVerifier } from "./pkce";
import type { SessionToken } from "./types";

export type RefreshResult = "ok" | "signedOut" | "offline";

/** The part of `navigator.locks` used here; tests pass a fake. */
export interface Locks {
  request<T>(name: string, callback: () => Promise<T>): Promise<T>;
}

export interface SessionDeps {
  fetch: typeof fetch;
  locks?: Locks;
  now?: () => number;
}

export interface Session {
  /** A valid access token (refreshed when it expires within 60 s), or why the refresh couldn't give one (`timedOut`:
   *  the refresh got no answer within 10 s). */
  accessToken(): Promise<{ token: string } | { failed: "signedOut" } | { failed: "offline"; timedOut: boolean }>;
  /** Rotates the cookie for a new access token. Concurrent calls share one request. */
  refresh(): Promise<RefreshResult>;
  /** `POST /oauth/session`: the callback's code for the first access token (and the cookie). */
  exchange(code: string, verifier: string): Promise<boolean>;
  /** `DELETE /oauth/session`, after any refresh in flight; always signs out locally. */
  signOut(): Promise<void>;
}

const refreshMargin = 60_000;
const lockName = "la-carte-refresh";

export function createSession({ fetch, locks, now = Date.now }: SessionDeps): Session {
  let token: { value: string; expiresAt: number } | null = null;
  let inFlight: Promise<RefreshResult> | null = null;
  /** The last refresh, when it got no answer: whether it timed out, and whether it is still this task's. */
  let unanswered: { timedOut: boolean; thisTask: boolean } | null = null;

  function store(body: SessionToken) {
    token = { value: body.access_token, expiresAt: now() + body.expires_in * 1000 };
  }

  /** The response (null: no answer, a 10 s timeout included, spec 067 decision 2) and the signal that timed it. */
  async function send(path: string, init: RequestInit): Promise<{ response: Response | null; signal: AbortSignal }> {
    const signal = AbortSignal.timeout(requestTimeout);
    try {
      return {
        response: await fetch(path, { ...init, credentials: "same-origin", cache: "no-store", signal }),
        signal,
      };
    } catch {
      return { response: null, signal };
    }
  }

  /** Records a request that got no answer. Calls made in the same task (the launch refresh, then Study's first load)
   *  are told so rather than waiting 10 s more; any later call, a Retry included, tries again (spec 067 AC 6, 7).
   *  Relies on App.start() mounting Study without yielding a macrotask (see the note there). */
  function noAnswer(signal: AbortSignal): "offline" {
    const failure = { timedOut: timedOut(signal), thisTask: true };
    unanswered = failure;
    setTimeout(() => (failure.thisTask = false));
    return "offline";
  }

  async function rotate(): Promise<RefreshResult> {
    const { response, signal } = await send("/oauth/session/refresh", { method: "POST" });
    if (!response) return noAnswer(signal);
    unanswered = null;
    if (response.ok) {
      try {
        store((await response.json()) as SessionToken);
      } catch {
        // The body stalled past the timeout, or isn't JSON (a captive portal's page): no answer either.
        return noAnswer(signal);
      }
      return "ok";
    }
    // Refused (401 a dead cookie; 400/403 a request this server won't take, e.g. another origin): sign in again.
    // Only no answer, a 5xx, 408 or 429 is "offline", which Study retries.
    if (response.status >= 400 && response.status < 500 && response.status !== 408 && response.status !== 429) {
      if (response.status !== 401) console.warn(`la carte: session refresh refused (HTTP ${response.status})`);
      token = null;
      return "signedOut";
    }
    return "offline";
  }

  function refresh(): Promise<RefreshResult> {
    inFlight ??= (locks ? locks.request(lockName, rotate) : rotate()).finally(() => (inFlight = null));
    return inFlight;
  }

  return {
    async accessToken() {
      if (token && token.expiresAt - now() > refreshMargin) return { token: token.value };
      // In the task where a refresh got no answer (the launch's), another would only wait 10 s more: report that one.
      const result = unanswered?.thisTask ? "offline" : await refresh();
      if (result === "ok" && token) return { token: token.value };
      if (result !== "offline") return { failed: "signedOut" };
      return { failed: "offline", timedOut: unanswered?.timedOut ?? false };
    },
    refresh,
    async exchange(code, verifier) {
      const { response, signal } = await send("/oauth/session", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ code, code_verifier: verifier }),
      });
      if (!response?.ok) return false;
      try {
        store((await response.json()) as SessionToken);
      } catch {
        noAnswer(signal);
        return false;
      }
      return true;
    },
    async signOut() {
      // A refresh landing after the DELETE would store a token again: let it land first, then drop the token.
      if (inFlight) await inFlight.catch(() => undefined);
      await send("/oauth/session", { method: "DELETE" });
      token = null;
    },
  };
}

/** The browser's lock manager, when it has one (every current browser; jsdom doesn't). */
export function browserLocks(): Locks | undefined {
  const locks = globalThis.navigator?.locks;
  return locks ? { request: (name, callback) => locks.request(name, callback) } : undefined;
}

// ---------- The OAuth round trip ----------

const pendingKey = "la-carte-signin";

interface Pending {
  state: string;
  verifier: string;
  /** Where the user was going when they signed in (spec 034 decision 7). */
  path: string;
}

export type Provider = "apple" | "google";

/** Stores the round trip's `state`, verifier and path in sessionStorage, then the URL to send the tab to. */
export async function signInURL(provider: Provider, path: string, storage: Storage, origin: string): Promise<string> {
  const pending: Pending = { state: makeState(), verifier: makeVerifier(), path };
  storage.setItem(pendingKey, JSON.stringify(pending));
  const query = new URLSearchParams({
    response_type: "code",
    client_id: "la-carte-web",
    redirect_uri: `${origin}/app/callback`,
    code_challenge: await challenge(pending.verifier),
    code_challenge_method: "S256",
    state: pending.state,
    scope: "deck",
  });
  if (provider === "apple") query.set("provider", "apple");
  return `/authorize?${query}`;
}

export const signInMessages = {
  not_allowed: "This account can't be used yet.",
  unverified_email: "Use a Google account with a verified email.",
  use_google: "This email already has an account. Use Continue with Google.",
  use_apple: "This email already has an account. Use Continue with Apple.",
  temporarily_unavailable: "This sign-in isn't available on this server.",
  failed: "Couldn't sign in. Try again.",
  sessionExpired: "You were signed out. Sign in again.",
};

/** What `/app/callback`'s query says: a code to exchange, or the message to show (null: none, e.g. cancelled). */
export type Callback = { code: string; verifier: string; path: string } | { message: string | null };

/** Reads the callback and deletes the stored round trip. Checks `state`, then `error`, then `iss` (RFC 9207). */
export function readCallback(search: string, storage: Storage, origin: string): Callback {
  const stored = storage.getItem(pendingKey);
  storage.removeItem(pendingKey);
  const query = new URLSearchParams(search);
  let pending: Pending | null;
  try {
    pending = stored ? (JSON.parse(stored) as Pending) : null;
  } catch {
    pending = null;
  }
  if (!pending || query.get("state") !== pending.state) return { message: signInMessages.failed };
  const error = query.get("error");
  if (error === "temporarily_unavailable") return { message: signInMessages.temporarily_unavailable };
  if (error) {
    const reason = query.get("error_description");
    if (error === "access_denied" && reason === "cancelled") return { message: null };
    const known = ["not_allowed", "unverified_email", "use_google", "use_apple"] as const;
    const match = known.find((name) => error === "access_denied" && name === reason);
    return { message: match ? signInMessages[match] : signInMessages.failed };
  }
  const code = query.get("code");
  if (!code || originOf(query.get("iss")) !== origin) return { message: signInMessages.failed };
  return { code, verifier: pending.verifier, path: pending.path };
}

function originOf(url: string | null): string | null {
  try {
    return url ? new URL(url).origin : null;
  } catch {
    return null;
  }
}
