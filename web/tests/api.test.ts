// The typed client (spec 034 decision 9) and AC 7's unit side: one refresh and one retry on a 401, the error kinds.
import error404Note from "./fixtures/error-404-note.json";
import error422Note from "./fixtures/error-422-note.json";
import error422Tokens from "./fixtures/error-422-tokens.json";
import ankiError413 from "./fixtures/anki/error-413.json";
import ankiError422 from "./fixtures/anki/error-422.json";
import ankiError422Newer from "./fixtures/anki/error-422-newer.json";
import ankiError422Unreadable from "./fixtures/anki/error-422-unreadable.json";
import { describe, expect, it, vi } from "vitest";
import { analyticsConfig, ApiError, createApi } from "../src/lib/api";
import type { RefreshResult } from "../src/lib/session";

type Answer = Response | Error | DOMException;

function setup(answers: Answer[], refreshes: RefreshResult[] = ["ok"]) {
  let token = 1;
  const session = {
    accessToken: vi.fn(async () => ({ token: `at-${token}` })),
    refresh: vi.fn(async () => {
      const result = refreshes.shift() ?? "ok";
      if (result === "ok") token++;
      return result;
    }),
  };
  const fetch = vi.fn(async () => {
    const answer = answers.shift()!;
    if (answer instanceof Response) return answer;
    throw answer;
  });
  return { api: createApi(fetch as unknown as typeof globalThis.fetch, session), fetch, session };
}

const timedOutError = () => new DOMException("The operation timed out.", "TimeoutError");
const ok = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status });
const status = (code: number, body?: unknown) =>
  new Response(body === undefined ? null : JSON.stringify(body), { status: code });

async function kind(promise: Promise<unknown>) {
  try {
    await promise;
    return "resolved";
  } catch (error) {
    return error instanceof ApiError ? error.kind : String(error);
  }
}

describe("api", () => {
  it("skips a card or note of a type it doesn't know, keeps the others (spec 039 AC 27)", async () => {
    const future = { id: "x", type: "future" };
    const { api } = setup([
      ok([{ id: "a", type: "basic" }, future, { id: "b", type: "station" }]),
      ok([future, { id: "n", type: "person" }]),
    ]);
    expect((await api.dueCards()).map((card) => card.id)).toEqual(["a", "b"]);
    expect((await api.notes()).map((note) => note.id)).toEqual(["n"]);
  });

  it("skips a station card of an angle it doesn't know, keeps the others, `map` included (specs 039 AC 27, 049)", async () => {
    const station = (id: string, angle: string) => ({ id, type: "station", transit: { angle } });
    const { api } = setup([
      ok([station("a", "neighbours"), station("z", "zone"), station("m", "map"), station("b", "lines")]),
      ok([station("p", "place"), station("z", "zone")]),
    ]);
    expect((await api.dueCards()).map((card) => card.id)).toEqual(["a", "m", "b"]);
    // Spec 051: the place angle is drawn too.
    expect((await api.dueCards()).map((card) => card.id)).toEqual(["p"]);
  });

  it("calls each endpoint as APIClient does", async () => {
    // Lists for the list endpoints (0 /cards/due, 6–9 /notes), an object for the rest, then DELETE and POST /feedback (204).
    const { api, fetch } = setup([
      ...Array.from({ length: 13 }, (_, index) => ok([0, 6, 7, 8, 9].includes(index) ? [] : {})),
      new Response(null, { status: 204 }),
      new Response(null, { status: 204 }),
    ]);
    await api.dueCards(100);
    await api.review("c1", "good");
    await api.rerate("c1", "again", "2026-12-02T09:14:03.120Z");
    await api.updateCard("c1", "front", "back");
    await api.reportCard("c1", "other", "typo");
    await api.reportCard("c1", "wrong");
    await api.notes("ada lovelace");
    await api.notes();
    await api.notes(undefined, "person");
    await api.notes("bak", "station");
    await api.note("n 1");
    await api.addNote({ type: "basic", fields: { front: "f", back: "b" }, directions: [{ prompt: ["front"] }] });
    await api.updateNote("n1", { fields: { back: "" }, directions: [] });
    await api.deleteNote("n1");
    await api.sendFeedback("The widget is late");
    const calls = fetch.mock.calls as unknown as [string, RequestInit][];
    expect(calls.map(([path, init]) => [init.method, path, init.body])).toEqual([
      ["GET", "/cards/due?limit=100", undefined],
      ["POST", "/cards/c1/review", '{"rating":"good"}'],
      ["PUT", "/cards/c1/review", '{"rating":"again","reviewed_at":"2026-12-02T09:14:03.120Z"}'],
      ["PATCH", "/cards/c1", '{"front":"front","back":"back"}'],
      ["POST", "/cards/c1/report", '{"reason":"other","comment":"typo"}'],
      ["POST", "/cards/c1/report", '{"reason":"wrong"}'],
      ["GET", "/notes?limit=500&query=ada%20lovelace", undefined],
      ["GET", "/notes?limit=500", undefined],
      ["GET", "/notes?limit=500&type=person", undefined],
      ["GET", "/notes?limit=500&query=bak&type=station", undefined],
      ["GET", "/notes/n%201", undefined],
      ["POST", "/notes", '{"type":"basic","fields":{"front":"f","back":"b"},"directions":[{"prompt":["front"]}]}'],
      ["PATCH", "/notes/n1", '{"fields":{"back":""},"directions":[]}'],
      ["DELETE", "/notes/n1", undefined],
      ["POST", "/feedback", '{"message":"The widget is late"}'],
    ]);
    expect(calls[0]![1].headers).toEqual({ Authorization: "Bearer at-1" });
    expect(calls[1]![1].headers).toEqual({ Authorization: "Bearer at-1", "Content-Type": "application/json" });
  });

  it("GETs a network's map for place cards (spec 051)", async () => {
    const { api, fetch } = setup([ok({ version: "1ed318636b85" })]);
    expect((await api.networkMap("8f0c-1")).version).toBe("1ed318636b85");
    const calls = fetch.mock.calls as unknown as [string, RequestInit][];
    expect(calls.map(([path, init]) => [init.method, path])).toEqual([["GET", "/networks/8f0c-1/map"]]);
  });

  it("asks /stats for the device's time zone", async () => {
    const { api, fetch } = setup([ok({})]);
    await api.stats();
    const zone = Intl.DateTimeFormat().resolvedOptions().timeZone;
    expect(fetch.mock.calls[0]).toEqual([`/stats?tz=${encodeURIComponent(zone)}`, expect.anything()]);
  });

  it("calls the account and token endpoints as APIClient does (ACs 41–43)", async () => {
    const noContent = () => new Response(null, { status: 204 });
    const { api, fetch } = setup([ok({}), noContent(), ok([]), ok({}, 201), noContent()]);
    await api.me();
    await api.deleteMe();
    await api.listTokens();
    await api.createToken("Laptop script", 90);
    await api.revokeToken("t1");
    const calls = fetch.mock.calls as unknown as [string, RequestInit][];
    expect(calls.map(([path, init]) => [init.method, path, init.body])).toEqual([
      ["GET", "/me", undefined],
      ["DELETE", "/me", undefined],
      ["GET", "/me/tokens", undefined],
      ["POST", "/me/tokens", '{"name":"Laptop script","scope":"deck","expires_in_days":90}'],
      ["DELETE", "/me/tokens/t1", undefined],
    ]);
  });

  it("reads the real 'At most 20 access tokens' 422 as invalid (AC 43)", async () => {
    await expect(setup([status(422, error422Tokens)]).api.createToken("x", null)).rejects.toMatchObject({
      kind: "invalid",
      detail: error422Tokens.detail,
    });
  });

  it("POSTs an Anki file as its bytes, dry run or not (spec 053)", async () => {
    const file = new File(["PK"], "deck.apkg");
    const { api, fetch } = setup([ok({}), status(401), ok({})]);
    await api.importAnki(file, true);
    await api.importAnki(file, false);
    const calls = fetch.mock.calls as unknown as [string, RequestInit][];
    expect(calls.map(([path, init]) => [init.method, path, init.body])).toEqual([
      ["POST", "/import/anki?dry_run=true", file],
      ["POST", "/import/anki?dry_run=false", file],
      ["POST", "/import/anki?dry_run=false", file], // the retry after a refresh sends the file again
    ]);
    expect(calls[0]![1].headers).toEqual({ Authorization: "Bearer at-1", "Content-Type": "application/octet-stream" });
  });

  it("reads an Anki import's 413 and 422 with their detail (spec 053 AC 18)", async () => {
    const file = new File(["x"], "big.apkg");
    await expect(setup([status(413, ankiError413)]).api.importAnki(file, true)).rejects.toMatchObject({
      kind: "tooLarge",
      detail: ankiError413.detail,
    });
    await expect(setup([status(413)]).api.importAnki(file, true)).rejects.toMatchObject({
      kind: "tooLarge",
      detail: undefined,
    });
    for (const error of [ankiError422, ankiError422Unreadable, ankiError422Newer]) {
      await expect(setup([status(422, error)]).api.importAnki(file, true)).rejects.toMatchObject({
        kind: "invalid",
        detail: error.detail,
      });
    }
  });

  it("creates deck tokens only", async () => {
    const { api, fetch } = setup([ok({}, 201)]);
    await api.createToken("script", null);
    expect((fetch.mock.calls[0] as unknown as [string, RequestInit])[1].body).toBe(
      '{"name":"script","scope":"deck","expires_in_days":null}',
    );
  });

  it("retries a 401 once after a refresh, with the new token", async () => {
    const { api, fetch, session } = setup([status(401), ok([])]);
    expect(await api.dueCards()).toEqual([]);
    expect(session.refresh).toHaveBeenCalledTimes(1);
    const calls = fetch.mock.calls as unknown as [string, RequestInit][];
    expect(calls.map(([, init]) => (init.headers as Record<string, string>).Authorization)).toEqual([
      "Bearer at-1",
      "Bearer at-2",
    ]);
  });

  it("is unauthorized when the retry or the refresh answers 401; offline when the refresh can't connect", async () => {
    expect(await kind(setup([status(401), status(401)]).api.dueCards())).toBe("unauthorized");
    expect(await kind(setup([status(401)], ["signedOut"]).api.dueCards())).toBe("unauthorized");
    expect(await kind(setup([status(401)], ["offline"]).api.dueCards())).toBe("offline");
  });

  it("maps the failures to one kind each", async () => {
    expect(await kind(setup([new TypeError("Failed to fetch")]).api.dueCards())).toBe("offline");
    expect(await kind(setup([status(404)]).api.deleteNote("n"))).toBe("notFound");
    const conflict = { detail: "This review can no longer be changed" };
    expect(await kind(setup([status(409, conflict)]).api.rerate("c1", "good", "2026-12-02T09:14:03Z"))).toBe(
      "conflict",
    );
    expect(await kind(setup([status(500)]).api.me())).toBe("failed");
    const invalid = setup([status(422, { detail: "You have 20 tokens." })]).api.createToken("x", 90);
    await expect(invalid).rejects.toMatchObject({ kind: "invalid", detail: "You have 20 tokens." });
  });

  it("reads the notes routes' real 422 and 404 answers", async () => {
    const draft = { type: "person" as const, fields: { photo: "ftp://x", name: "Ada" }, directions: [] };
    await expect(setup([status(422, error422Note)]).api.addNote(draft)).rejects.toMatchObject({
      kind: "invalid",
      detail: error422Note.detail,
    });
    expect(await kind(setup([status(404, error404Note)]).api.note("missing"))).toBe("notFound");
  });

  it("doesn't send a request without a token", async () => {
    const { api, fetch, session } = setup([]);
    session.accessToken.mockResolvedValueOnce({ failed: "offline" } as never);
    expect(await kind(api.dueCards())).toBe("offline");
    session.accessToken.mockResolvedValueOnce({ failed: "signedOut" } as never);
    expect(await kind(api.dueCards())).toBe("unauthorized");
    expect(fetch).not.toHaveBeenCalled();
  });
});

describe("request timeout and no connection (spec 067 AC 14)", () => {
  it("gives up after 10 s without an answer: no connection", async () => {
    // The timeout fired: the signal is aborted with a TimeoutError, which Chrome's fetch rejects with.
    const timeout = vi.spyOn(AbortSignal, "timeout").mockImplementation(() => AbortSignal.abort(timedOutError()));
    try {
      const { api, fetch } = setup([timedOutError()]);
      expect(await kind(api.dueCards())).toBe("noConnection");
      expect(timeout).toHaveBeenCalledExactlyOnceWith(10_000);
      const [, init] = (fetch.mock.calls as unknown as [string, RequestInit][])[0]!;
      expect(init.signal).toBe(timeout.mock.results[0]!.value);
    } finally {
      timeout.mockRestore();
    }
  });

  it("times every request but the Anki import", async () => {
    const { api, fetch } = setup([ok([]), ok({}), ok({})]);
    await api.dueCards();
    await api.me();
    await api.importAnki(new Blob(["x"]), true);
    const signals = (fetch.mock.calls as unknown as [string, RequestInit][]).map(([, init]) => init.signal);
    expect(signals[0]).toBeInstanceOf(AbortSignal);
    expect(signals[1]).toBeInstanceOf(AbortSignal);
    expect(signals[2]).toBeUndefined();
  });

  it("a transport failure is no connection while the browser is offline, offline otherwise; a 5xx is failed", async () => {
    const onLine = vi.spyOn(navigator, "onLine", "get");
    try {
      onLine.mockReturnValue(false);
      expect(await kind(setup([new TypeError("Failed to fetch")]).api.dueCards())).toBe("noConnection");
      const noToken = setup([]);
      noToken.session.accessToken.mockResolvedValueOnce({ failed: "offline" } as never);
      expect(await kind(noToken.api.dueCards())).toBe("noConnection");
      onLine.mockReturnValue(true);
      expect(await kind(setup([new TypeError("Failed to fetch")]).api.dueCards())).toBe("offline");
      expect(await kind(setup([status(503)]).api.dueCards())).toBe("failed");
    } finally {
      onLine.mockRestore();
    }
  });
});

describe("a timeout WebKit reports as an AbortError (spec 067 AC 6)", () => {
  // WebKit rejects the fetch (or its body read) with "AbortError: Fetch is aborted"; the signal's reason is the timeout.
  const aborted = () => new DOMException("Fetch is aborted", "AbortError");

  it("is no connection, for the request and for its body; an abort without a timeout depends on navigator.onLine", async () => {
    const timeout = vi.spyOn(AbortSignal, "timeout");
    const onLine = vi.spyOn(navigator, "onLine", "get").mockReturnValue(true);
    try {
      timeout.mockImplementation(() => AbortSignal.abort(timedOutError()));
      expect(await kind(setup([aborted()]).api.dueCards())).toBe("noConnection");
      const stalledBody = new Response("[]");
      vi.spyOn(stalledBody, "json").mockRejectedValue(aborted());
      expect(await kind(setup([stalledBody]).api.dueCards())).toBe("noConnection");

      timeout.mockRestore();
      expect(await kind(setup([aborted()]).api.dueCards())).toBe("offline");
    } finally {
      timeout.mockRestore();
      onLine.mockRestore();
    }
  });

  it("the session's timed-out refresh is no connection", async () => {
    const { api, session } = setup([]);
    session.accessToken.mockResolvedValueOnce({ failed: "offline", timedOut: true } as never);
    expect(await kind(api.dueCards())).toBe("noConnection");
  });
});

describe("a body that stops arriving (spec 067 AC 14)", () => {
  it("is no connection when the read times out; a body that isn't JSON still throws as is", async () => {
    const timeout = vi.spyOn(AbortSignal, "timeout").mockImplementation(() => AbortSignal.abort(timedOutError()));
    try {
      const stalledBody = new Response("[]");
      vi.spyOn(stalledBody, "json").mockRejectedValue(timedOutError());
      expect(await kind(setup([stalledBody]).api.dueCards())).toBe("noConnection");
    } finally {
      timeout.mockRestore();
    }
    expect(await kind(setup([new Response("not json")]).api.dueCards())).toMatch(/^SyntaxError/);
  });
});

describe("analyticsConfig (spec 036)", () => {
  it("GETs /analytics/config without a token and throws on an error status", async () => {
    const fetch = vi.fn(async () => ok({ posthog: null }));
    expect(await analyticsConfig(fetch as unknown as typeof globalThis.fetch)).toEqual({ posthog: null });
    expect(fetch).toHaveBeenCalledWith("/analytics/config");
    const failing = vi.fn(async () => new Response("", { status: 503 }));
    await expect(analyticsConfig(failing as unknown as typeof globalThis.fetch)).rejects.toBeInstanceOf(ApiError);
  });
});
