// The typed REST client: one function per iOS `APIClient` endpoint, same names (spec 034 decision 9). Every call
// carries the session's access token; a 401 gets one refresh and one retry (030c decision 4). Every request but the
// Anki upload gives up after 10 s (spec 067 decision 2).

import type { Session } from "./session";
import type {
  AreaMap,
  AnkiImportReport,
  AnalyticsConfig,
  Card,
  DeckStats,
  Me,
  NetworkMap,
  Note,
  NoteDraft,
  NoteType,
  PersonalToken,
  Rating,
  Report,
  ReportReason,
} from "./types";
import { isKnown } from "./types";

/** `noConnection`: the browser has no usable network (a timeout, or any transport failure while `navigator.onLine` is
 *  false); `offline`: the server couldn't be reached otherwise (spec 067 decision 3). */
export type ApiErrorKind =
  "unauthorized" | "noConnection" | "offline" | "invalid" | "notFound" | "conflict" | "tooLarge" | "failed";

export class ApiError extends Error {
  constructor(
    readonly kind: ApiErrorKind,
    /** A 422's or 413's `detail`, when it is a message. */
    readonly detail?: string,
  ) {
    super(detail ?? kind);
  }
}

export type Api = ReturnType<typeof createApi>;

/** How long a request may wait for its answer (spec 067 decision 2). */
export const requestTimeout = 10_000;

/** Whether a request's own 10 s timeout fired. Asked of the signal, not the error: WebKit rejects the fetch (or its
 *  body) with an `AbortError` then, not the signal's `TimeoutError`. */
export function timedOut(signal: AbortSignal | undefined): boolean {
  return signal?.aborted === true && (signal.reason as { name?: unknown } | undefined)?.name === "TimeoutError";
}

/** A request that got no answer: a timeout says the network stalled; anything else depends on the browser's view. */
function noAnswer(timedOut: boolean): ApiError {
  return new ApiError(timedOut || !navigator.onLine ? "noConnection" : "offline");
}

/** The device's IANA zone, for `/stats` (per-day fields use local days, spec 007). */
function timeZone(): string {
  return Intl.DateTimeFormat().resolvedOptions().timeZone || "UTC";
}

export function createApi(fetchFn: typeof fetch, session: Pick<Session, "accessToken" | "refresh">) {
  /** A `Blob` body (a file) goes as its bytes, anything else as JSON. `timed: false` waits as long as the server
   *  works (the Anki import). Returns the last attempt's signal too, for the body read. */
  async function send(
    method: string,
    path: string,
    body?: unknown,
    timed = true,
  ): Promise<{ response: Response; signal?: AbortSignal }> {
    const auth = await session.accessToken();
    if ("failed" in auth) throw auth.failed === "offline" ? noAnswer(auth.timedOut) : new ApiError("unauthorized");
    const isFile = body instanceof Blob;
    let signal: AbortSignal | undefined;
    const attempt = (token: string) => {
      signal = timed ? AbortSignal.timeout(requestTimeout) : undefined;
      return fetchFn(path, {
        method,
        headers: {
          Authorization: `Bearer ${token}`,
          ...(body === undefined ? {} : { "Content-Type": isFile ? "application/octet-stream" : "application/json" }),
        },
        body: body === undefined ? undefined : isFile ? body : JSON.stringify(body),
        signal,
      });
    };
    let response: Response;
    try {
      response = await attempt(auth.token);
      if (response.status === 401) {
        const refreshed = await session.refresh();
        if (refreshed === "offline") throw noAnswer(false);
        const retry = await session.accessToken();
        if (refreshed !== "ok" || "failed" in retry) throw new ApiError("unauthorized");
        response = await attempt(retry.token);
      }
    } catch (error) {
      if (error instanceof ApiError) throw error;
      throw noAnswer(timedOut(signal));
    }
    if (response.ok) return { response, signal };
    if (response.status === 401) throw new ApiError("unauthorized");
    if (response.status === 404) throw new ApiError("notFound");
    if (response.status === 409) throw new ApiError("conflict");
    if (response.status === 413) throw new ApiError("tooLarge", await detailOf(response));
    if (response.status === 422) throw new ApiError("invalid", await detailOf(response));
    throw new ApiError("failed");
  }

  async function empty(method: string, path: string, body?: unknown): Promise<void> {
    await send(method, path, body);
  }

  async function json<T>(method: string, path: string, body?: unknown, timed = true): Promise<T> {
    const { response, signal } = await send(method, path, body, timed);
    try {
      return (await response.json()) as T;
    } catch (error) {
      // A body that isn't JSON is a bug; one that stopped arriving (a timeout mid-body) is no answer.
      if (error instanceof SyntaxError) throw error;
      throw noAnswer(timedOut(signal));
    }
  }

  /** A list of cards or notes without the elements of a type (or station angle) this client doesn't know (AC 27). */
  async function known<T extends { type: string }>(path: string): Promise<T[]> {
    return (await json<T[]>("GET", path)).filter(isKnown);
  }

  return {
    dueCards: (limit = 100) => known<Card>(`/cards/due?limit=${limit}`),
    stats: () => json<DeckStats>("GET", `/stats?tz=${encodeURIComponent(timeZone())}`),
    review: (id: string, rating: Rating) => json<Card>("POST", `/cards/${id}/review`, { rating }),
    /** Replaces the card's latest review, the one recorded at `reviewedAt` (its `last_review`; spec 038). */
    rerate: (id: string, rating: Rating, reviewedAt: string) =>
      json<Card>("PUT", `/cards/${id}/review`, { rating, reviewed_at: reviewedAt }),
    updateCard: (id: string, front: string, back: string) => json<Card>("PATCH", `/cards/${id}`, { front, back }),
    reportCard: (id: string, reason: ReportReason, comment?: string) =>
      json<Report>("POST", `/cards/${id}/report`, comment === undefined ? { reason } : { reason, comment }),
    // 500 is the API's maximum: the list must not be cut at the default 100 (as iOS).
    // `query` and `type` combine (AND) on the server (spec 045).
    notes: (query?: string, type?: NoteType) =>
      known<Note>(
        `/notes?limit=500${query ? `&query=${encodeURIComponent(query)}` : ""}${type ? `&type=${type}` : ""}`,
      ),
    /** The id may come from the address bar (a deep link): encoded. */
    note: (id: string) => json<Note>("GET", `/notes/${encodeURIComponent(id)}`),
    addNote: (draft: NoteDraft) => json<Note>("POST", "/notes", draft),
    /** Fields merge key by key on the server (`""` clears one); `directions` is the full desired set. */
    updateNote: (id: string, draft: Partial<Pick<NoteDraft, "fields" | "directions">>) =>
      json<Note>("PATCH", `/notes/${id}`, draft),
    deleteNote: (id: string) => empty("DELETE", `/notes/${id}`),
    /** To the developer (spec 046): `kind` stays the server's default, `other`. */
    sendFeedback: (message: string) => empty("POST", "/feedback", { message }),
    /** A network's whole map for place cards (spec 051); the id is `Transit.place.network_id`. */
    networkMap: (id: string) => json<NetworkMap>("GET", `/networks/${encodeURIComponent(id)}/map`),
    /** A location card's base map (spec 056); the id is `Geo.map`. */
    areaMap: (id: string) => json<AreaMap>("GET", `/maps/${encodeURIComponent(id)}`),
    me: () => json<Me>("GET", "/me"),
    deleteMe: () => empty("DELETE", "/me"),
    listTokens: () => json<PersonalToken[]>("GET", "/me/tokens"),
    createToken: (name: string, expiresInDays: number | null) =>
      json<PersonalToken>("POST", "/me/tokens", { name, scope: "deck", expires_in_days: expiresInDays }),
    revokeToken: (id: string) => empty("DELETE", `/me/tokens/${id}`),
    /** An Anki export, sent as is (spec 053): the report of what it brings (`dryRun`, nothing written) or brought. */
    importAnki: (file: Blob, dryRun: boolean) =>
      json<AnkiImportReport>("POST", `/import/anki?dry_run=${dryRun}`, file, false),
  };
}

/** `GET /analytics/config` (spec 036): public, so no session token and no refresh. */
export async function analyticsConfig(fetchFn: typeof fetch): Promise<AnalyticsConfig> {
  const response = await fetchFn("/analytics/config");
  if (!response.ok) throw new ApiError("failed");
  return (await response.json()) as AnalyticsConfig;
}

async function detailOf(response: Response): Promise<string | undefined> {
  try {
    const body = (await response.json()) as { detail?: unknown };
    return typeof body.detail === "string" ? body.detail : undefined;
  } catch {
    return undefined;
  }
}
