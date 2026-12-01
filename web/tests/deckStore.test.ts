// Cards' logic (spec 034 ACs 25–27): the list, the debounced search where the latest request wins, the messages,
// and delete at once with the row restored on failure.
import { afterEach, describe, expect, it, vi } from "vitest";
import { ApiError } from "../src/lib/api";
import type { Note } from "../src/lib/types";
import { DeckStore, searchDelay } from "../src/state/deck.svelte";
import { note, settle } from "./fakes";

afterEach(() => vi.useRealTimers());

function setup(notes: (query?: string) => Promise<Note[]> = async () => [note("a"), note("b")]) {
  const api = { notes: vi.fn(notes), deleteNote: vi.fn(async (id: string) => void id) };
  const env = { onSignedOut: vi.fn(), onChanged: vi.fn() };
  return { store: new DeckStore(api, env), api, env };
}

describe("DeckStore", () => {
  it("loads the notes, newest first as the API sends them, and counts notes and cards", async () => {
    const { store, api } = setup(async () => [note("a"), note("b", {}, [[["front"], ["back"]]])]);
    expect(store.phase).toBe("loading");
    store.load();
    await settle();
    expect(api.notes).toHaveBeenCalledWith(undefined);
    expect(store.notes.map((n) => n.id)).toEqual(["a", "b"]);
    expect(store.message).toBeNull();
    expect(store.countText).toBe("2 notes · 3 cards");
  });

  it("singular counts", async () => {
    const { store } = setup(async () => [note("a", {}, [[["front"], ["back"]]])]);
    store.load();
    await settle();
    expect(store.countText).toBe("1 note · 1 card");
  });

  it("searches once typing pauses for 0.3 s, one request per pause", async () => {
    vi.useFakeTimers();
    const { store, api } = setup();
    store.search("a");
    store.search("ad");
    store.search("ada ");
    await vi.advanceTimersByTimeAsync(searchDelay - 1);
    expect(api.notes).not.toHaveBeenCalled();
    await vi.advanceTimersByTimeAsync(1);
    expect(api.notes.mock.calls).toEqual([["ada"]]);
  });

  it("clearing the search asks for every note at once, dropping a pending search", async () => {
    vi.useFakeTimers();
    const { store, api } = setup();
    store.search("ada");
    store.clearSearch();
    expect(store.query).toBe("");
    expect(api.notes.mock.calls).toEqual([[undefined]]);
    await vi.advanceTimersByTimeAsync(searchDelay);
    vi.useRealTimers();
    expect(api.notes).toHaveBeenCalledOnce();
  });

  // Bug: a search matching nothing, then cleared, flashed "No cards yet" until the reload answered.
  for (const [how, clear] of [
    ["the clear button", (store: DeckStore) => store.clearSearch()],
    ["backspacing to empty", (store: DeckStore) => store.search("")],
  ] as const)
    it(`emptying the search (${how}) shows the last unfiltered list at once and reloads behind it`, async () => {
      vi.useFakeTimers();
      const answers: ((notes: Note[]) => void)[] = [];
      const { store, api } = setup(() => new Promise((resolve) => answers.push(resolve)));
      store.load();
      answers[0]!([note("a"), note("b")]);
      await settle();
      store.search("zzz");
      await vi.advanceTimersByTimeAsync(searchDelay);
      answers[1]!([]);
      await settle();
      expect(store.message).toEqual({ title: "No matches" });

      clear(store);
      expect(store.notes.map((n) => n.id)).toEqual(["a", "b"]);
      expect(store.message).toBeNull();
      expect(api.notes.mock.calls).toEqual([[undefined], ["zzz"], [undefined]]); // no 0.3 s pause
      answers[2]!([note("c"), note("a"), note("b")]);
      await settle();
      expect(store.notes.map((n) => n.id)).toEqual(["c", "a", "b"]);
    });

  it("emptying the search before any unfiltered list shows loading, never No cards yet", async () => {
    const answers: ((notes: Note[]) => void)[] = [];
    const { store } = setup(() => new Promise((resolve) => answers.push(resolve)));
    store.query = "zzz";
    store.load();
    answers[0]!([]);
    await settle();
    store.clearSearch();
    expect(store.phase).toBe("loading");
    expect(store.message).toBeNull();
  });

  it("the unfiltered list kept for the search follows saves and deletes, and is dropped by a failed load", async () => {
    vi.useFakeTimers();
    let fail = false;
    const { store } = setup(async (query) => {
      if (fail) throw new ApiError("offline");
      return query ? [note("a"), note("b")] : [note("a"), note("b"), note("c")];
    });
    store.load();
    await settle();
    store.search("a");
    await vi.advanceTimersByTimeAsync(searchDelay);
    store.saved(note("a", { fields: { front: "edited", back: "x" } }), false);
    store.saved(note("n"), true);
    store.delete("b");
    await settle();
    fail = true;
    store.clearSearch();
    expect(store.notes.map((n) => [n.id, n.fields.front])).toEqual([
      ["n", "front n"],
      ["a", "edited"],
      ["c", "front c"],
    ]);
    await settle();
    expect(store.phase).toBe("offline");

    store.search("a");
    store.clearSearch();
    expect(store.notes).toEqual([]);
    expect(store.phase).toBe("loading");
  });

  it("a failed delete during a search puts the row back in the unfiltered list too, where it was", async () => {
    vi.useFakeTimers();
    const { store, api } = setup(async (query) => (query ? [note("a"), note("b")] : [note("a"), note("b"), note("c")]));
    api.deleteNote.mockRejectedValue(new ApiError("offline"));
    store.load();
    await settle();
    store.search("x");
    await vi.advanceTimersByTimeAsync(searchDelay);
    store.delete("b");
    await settle();
    expect(store.deleteFailed).toBe(true);
    store.clearSearch();
    expect(store.notes.map((n) => n.id)).toEqual(["a", "b", "c"]);
  });

  it("a failed delete doesn't duplicate a row a reload already brought back", async () => {
    const answers: ((notes: Note[]) => void)[] = [];
    const { store, api } = setup(() => new Promise((resolve) => answers.push(resolve)));
    let failDelete: (error: unknown) => void = () => {};
    api.deleteNote.mockImplementation(() => new Promise((_, reject) => (failDelete = reject)));
    store.load();
    answers[0]!([note("a"), note("b")]);
    await settle();
    store.delete("b");
    store.load();
    answers[1]!([note("a"), note("b")]);
    await settle();
    failDelete(new ApiError("offline"));
    await settle();
    expect(store.notes.map((n) => n.id)).toEqual(["a", "b"]);
    store.search("x");
    store.clearSearch();
    expect(store.notes.map((n) => n.id)).toEqual(["a", "b"]);
  });

  it("a search answer arriving after the search was cleared is dropped", async () => {
    vi.useFakeTimers();
    const answers: ((notes: Note[]) => void)[] = [];
    const { store } = setup(() => new Promise((resolve) => answers.push(resolve)));
    store.load();
    answers[0]!([note("a"), note("b")]);
    await settle();
    store.search("zzz");
    await vi.advanceTimersByTimeAsync(searchDelay);
    store.clearSearch();
    answers[1]!([]);
    await settle();
    expect(store.notes.map((n) => n.id)).toEqual(["a", "b"]);
    expect(store.message).toBeNull();
    answers[2]!([note("c"), note("a"), note("b")]);
    await settle();
    expect(store.notes.map((n) => n.id)).toEqual(["c", "a", "b"]);
  });

  it("the latest request's answer wins, whatever order the answers arrive in", async () => {
    const answers: ((notes: Note[]) => void)[] = [];
    const { store } = setup(() => new Promise((resolve) => answers.push(resolve)));
    store.query = "a";
    store.load();
    store.query = "ad";
    store.load();
    answers[1]!([note("ad")]);
    answers[0]!([note("a")]);
    await settle();
    expect(store.notes.map((n) => n.id)).toEqual(["ad"]);
  });

  it("says No cards yet, No matches, or Can't reach your deck", async () => {
    const empty = setup(async () => []);
    empty.store.load();
    await settle();
    expect(empty.store.message).toEqual({ title: "No cards yet", detail: "Ask your agent to add some" });
    empty.store.query = "zzz";
    expect(empty.store.message).toEqual({ title: "No matches" });

    const offline = setup(async () => Promise.reject(new ApiError("offline")));
    offline.store.load();
    await settle();
    expect(offline.store.message).toEqual({ title: "Can't reach your deck" });
    offline.api.notes.mockImplementation(async () => [note("a")]);
    offline.store.retry();
    expect(offline.store.phase).toBe("loading");
    await settle();
    expect(offline.store.phase).toBe("loaded");
  });

  it("an unauthorized load signs out", async () => {
    const { store, env } = setup(async () => Promise.reject(new ApiError("unauthorized")));
    store.load();
    await settle();
    expect(env.onSignedOut).toHaveBeenCalledOnce();
  });

  it("deletes at once and tells Study", async () => {
    const { store, api, env } = setup();
    store.load();
    await settle();
    store.delete("a");
    expect(store.notes.map((n) => n.id)).toEqual(["b"]);
    expect(api.deleteNote).toHaveBeenCalledWith("a");
    await settle();
    expect(env.onChanged).toHaveBeenCalledOnce();
    expect(store.deleteFailed).toBe(false);
  });

  it("a failed delete puts the row back where it was and says so", async () => {
    const { store, api, env } = setup(async () => [note("a"), note("b"), note("c")]);
    store.load();
    await settle();
    api.deleteNote.mockImplementation(async () => Promise.reject(new ApiError("offline")));
    store.delete("b");
    expect(store.notes.map((n) => n.id)).toEqual(["a", "c"]);
    await settle();
    expect(store.notes.map((n) => n.id)).toEqual(["a", "b", "c"]);
    expect(store.deleteFailed).toBe(true);
    expect(env.onChanged).not.toHaveBeenCalled();
  });

  it("a load in flight when a row is deleted can't bring it back", async () => {
    let answer: (notes: Note[]) => void = () => {};
    const { store } = setup(() => new Promise((resolve) => (answer = resolve)));
    store.notes = [note("a"), note("b")];
    store.load();
    store.delete("a");
    answer([note("a"), note("b")]);
    await settle();
    expect(store.notes.map((n) => n.id)).toEqual(["b"]);
  });

  it("a search in flight when a row is deleted is asked again once the delete is done", async () => {
    const answers: ((notes: Note[]) => void)[] = [];
    const { store, api } = setup(() => new Promise((resolve) => answers.push(resolve)));
    store.notes = [note("a"), note("b")];
    store.query = "ad";
    store.load();
    store.delete("a");
    answers[0]!([note("a"), note("ada")]); // predates the delete: dropped
    await settle();
    expect(api.notes.mock.calls).toEqual([["ad"], ["ad"]]);
    answers[1]!([note("ada")]);
    await settle();
    expect([store.notes.map((n) => n.id), store.phase]).toEqual([["ada"], "loaded"]);
  });

  it("a delete with no load in flight doesn't reload", async () => {
    const { store, api } = setup();
    store.load();
    await settle();
    store.delete("a");
    await settle();
    expect(api.notes).toHaveBeenCalledOnce();
  });

  it("the editor's save updates a row in place or puts a new note first", () => {
    const { store } = setup();
    store.notes = [note("a"), note("b")];
    store.saved(note("b", { fields: { front: "edited", back: "x" } }), false);
    expect(store.notes.map((n) => n.fields.front)).toEqual(["front a", "edited"]);
    store.saved(note("c"), true);
    expect(store.notes.map((n) => n.id)).toEqual(["c", "a", "b"]);
    store.removed("a");
    expect(store.notes.map((n) => n.id)).toEqual(["c", "b"]);
  });

  it("total counts the whole deck whatever the search: set by a load without a query, kept by adds and deletes", async () => {
    vi.useFakeTimers();
    let failDelete = false;
    const { store, api } = setup(async (query) => (query ? [note("a")] : [note("a"), note("b"), note("c")]));
    api.deleteNote.mockImplementation(async () => {
      if (failDelete) throw new ApiError("offline");
    });
    expect(store.total).toBeNull();
    store.load();
    await settle();
    expect(store.total).toBe(3);

    store.search("a");
    vi.advanceTimersByTime(searchDelay);
    await settle();
    expect(store.notes).toHaveLength(1);
    expect(store.total).toBe(3);

    store.saved(note("a", { fields: { front: "edited", back: "x" } }), false);
    expect(store.total).toBe(3);
    store.saved(note("n"), true);
    expect(store.total).toBe(4);
    store.removed("n");
    expect(store.total).toBe(3);
    store.delete("a");
    await settle();
    expect(store.total).toBe(2);
    failDelete = true;
    store.saved(note("d"), true);
    store.delete("d");
    expect(store.total).toBe(2);
    await settle();
    expect(store.total).toBe(3); // the failed delete puts it back
  });
});
