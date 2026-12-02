// The typed REST client: one function per iOS `APIClient` endpoint, same names (spec 034 decision 9). Every call
// carries the session's access token; a 401 gets one refresh and one retry (030c decision 4).

import type { Session } from "./session";
import type {
  AnalyticsConfig,
  Card,
  DeckStats,
  Me,
  Network,
  Note,
  NoteDraft,
  PersonalToken,
  Rating,
  Report,
  ReportReason,
} from "./types";
import { isKnownType } from "./types";

export type ApiErrorKind = "unauthorized" | "offline" | "invalid" | "notFound" | "conflict" | "failed";

export class ApiError extends Error {
  constructor(
    readonly kind: ApiErrorKind,
    /** A 422's `detail`, when it is a message. */
    readonly detail?: string,
  ) {
    super(detail ?? kind);
  }
}

export type Api = ReturnType<typeof createApi>;

/** The device's IANA zone, for `/stats` (per-day fields use local days, spec 007). */
function timeZone(): string {
  return Intl.DateTimeFormat().resolvedOptions().timeZone || "UTC";
}

export function createApi(fetchFn: typeof fetch, session: Pick<Session, "accessToken" | "refresh">) {
  async function send(method: string, path: string, body?: unknown): Promise<Response> {
    const auth = await session.accessToken();
    if ("failed" in auth) throw new ApiError(auth.failed === "offline" ? "offline" : "unauthorized");
    const attempt = (token: string) =>
      fetchFn(path, {
        method,
        headers: {
          Authorization: `Bearer ${token}`,
          ...(body === undefined ? {} : { "Content-Type": "application/json" }),
        },
        body: body === undefined ? undefined : JSON.stringify(body),
      });
    let response: Response;
    try {
      response = await attempt(auth.token);
      if (response.status === 401) {
        const refreshed = await session.refresh();
        if (refreshed === "offline") throw new ApiError("offline");
        const retry = await session.accessToken();
        if (refreshed !== "ok" || "failed" in retry) throw new ApiError("unauthorized");
        response = await attempt(retry.token);
      }
    } catch (error) {
      if (error instanceof ApiError) throw error;
      throw new ApiError("offline");
    }
    if (response.ok) return response;
    if (response.status === 401) throw new ApiError("unauthorized");
    if (response.status === 404) throw new ApiError("notFound");
    if (response.status === 409) throw new ApiError("conflict");
    if (response.status === 422) throw new ApiError("invalid", await detailOf(response));
    throw new ApiError("failed");
  }

  async function empty(method: string, path: string): Promise<void> {
    await send(method, path);
  }

  async function json<T>(method: string, path: string, body?: unknown): Promise<T> {
    return (await (await send(method, path, body)).json()) as T;
  }

  /** A list of cards or notes without the elements of a type this client doesn't know (spec 039 AC 27). */
  async function known<T extends { type: string }>(path: string): Promise<T[]> {
    return (await json<T[]>("GET", path)).filter((item) => isKnownType(item.type));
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
    notes: (query?: string) => known<Note>(`/notes?limit=500${query ? `&query=${encodeURIComponent(query)}` : ""}`),
    /** The id may come from the address bar (a deep link): encoded. */
    note: (id: string) => json<Note>("GET", `/notes/${encodeURIComponent(id)}`),
    addNote: (draft: NoteDraft) => json<Note>("POST", "/notes", draft),
    /** Fields merge key by key on the server (`""` clears one); `directions` is the full desired set. */
    updateNote: (id: string, draft: Partial<Pick<NoteDraft, "fields" | "directions">>) =>
      json<Note>("PATCH", `/notes/${id}`, draft),
    deleteNote: (id: string) => empty("DELETE", `/notes/${id}`),
    /** Bundled networks and the deck's: a station's attribution (spec 039). */
    networks: () => json<Network[]>("GET", "/networks"),
    me: () => json<Me>("GET", "/me"),
    deleteMe: () => empty("DELETE", "/me"),
    listTokens: () => json<PersonalToken[]>("GET", "/me/tokens"),
    createToken: (name: string, expiresInDays: number | null) =>
      json<PersonalToken>("POST", "/me/tokens", { name, scope: "deck", expires_in_days: expiresInDays }),
    revokeToken: (id: string) => empty("DELETE", `/me/tokens/${id}`),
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
