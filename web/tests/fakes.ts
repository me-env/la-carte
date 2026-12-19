// Test doubles for Study: cards, stats, and a fake `api` whose answers the test queues (the web's TCA dependencies).
import { vi } from "vitest";
import { ApiError } from "../src/lib/api";
import type { AreaMap, Card, DeckStats, NetworkMap, Note, NoteCard } from "../src/lib/types";
import { StudyStore, type StudyEnvironment } from "../src/state/study.svelte";
import franceAreaMap from "./fixtures/geo/france.json";
import parisAreaMap from "./fixtures/geo/paris.json";
import worldAreaMap from "./fixtures/geo/world.json";
import parisNetworkMap from "./fixtures/place/paris-network-map.json";

export function basicCard(id: string, front = `front ${id}`, back = `back ${id}`): Card {
  return {
    id,
    note_id: `note-${id}`,
    type: "basic",
    prompt: ["front"],
    answer: ["back"],
    fields: { front, back },
    front,
    back,
    state: "new",
    due: "2026-11-30T12:00:00Z",
    last_review: null,
    created_at: "2026-11-30T12:00:00Z",
    updated_at: "2026-11-30T12:00:00Z",
    transit: null,
  };
}

export function personCard(id: string, prompt: string[] = ["photo"]): Card {
  const fields = { photo: "https://example.com/ada.jpg", name: "Ada Lovelace", description: "wrote the first program" };
  const answer = ["photo", "name", "description"].filter((name) => !prompt.includes(name));
  return { ...basicCard(id), type: "person", prompt, answer, fields, front: fields.photo, back: "" };
}

/** A station map card as a server before spec 052 sends it: no `map.zoom` (049's static map). */
export function withoutZoom(card: Card): Card {
  const map = { ...card.transit!.map! };
  delete map.zoom;
  return { ...card, transit: { ...card.transit!, map } };
}

export function stats(overrides: Partial<DeckStats> = {}): DeckStats {
  return {
    total: 10,
    due: 2,
    new: 0,
    reviewed_today: 0,
    next_due: null,
    new_today: 0,
    milestone: 15,
    streak: 0,
    streak_start: null,
    history_start: "2026-11-30",
    history: "p",
    due_new: 0,
    at_risk_total: 0,
    at_risk_done: 0,
    reviews_total: 0,
    reviews_done: 0,
    ...overrides,
  };
}

/** A card as `POST/PUT /cards/{id}/review` returns it: reviewed now. */
export function reviewed(id: string): Card {
  return { ...basicCard(id), state: "learning", last_review: "2026-11-30T12:00:00Z" };
}

type Answer<T> = T | ApiError | (() => T | ApiError);

/** Each endpoint answers from its queue (the last answer repeats); every call is recorded. */
export function fakeApi(
  init: {
    cards?: Answer<Card[]>[];
    stats?: Answer<DeckStats>[];
    networkMap?: Answer<NetworkMap>[];
    areaMap?: Answer<AreaMap>[];
  } = {},
) {
  const queues = {
    dueCards: init.cards ?? [[]],
    stats: init.stats ?? [stats()],
    review: [] as Answer<Card>[],
    rerate: [] as Answer<Card>[],
    updateCard: [] as Answer<Card>[],
    reportCard: [] as Answer<object>[],
    sendFeedback: [] as Answer<void>[],
    networkMap: init.networkMap ?? [],
    areaMap: init.areaMap ?? [],
  };
  function answer<T>(queue: Answer<T>[], fallback: () => T): Promise<T> {
    const next = queue.length > 1 ? queue.shift()! : (queue[0] ?? fallback());
    const value = typeof next === "function" ? (next as () => T | ApiError)() : next;
    return value instanceof ApiError ? Promise.reject(value) : Promise.resolve(value);
  }
  const api = {
    dueCards: vi.fn(() => answer(queues.dueCards, () => [])),
    stats: vi.fn(() => answer(queues.stats, () => stats())),
    review: vi.fn((id: string) => answer(queues.review, () => reviewed(id))),
    rerate: vi.fn((id: string) => answer(queues.rerate, () => reviewed(id))),
    updateCard: vi.fn((id: string, front: string, back: string) =>
      answer(queues.updateCard, () => basicCard(id, front, back)),
    ),
    reportCard: vi.fn(() => answer(queues.reportCard, () => ({}))),
    sendFeedback: vi.fn((message: string) => answer(queues.sendFeedback, () => void message)),
    /** 051a's Paris map, whatever the id (spec 051). */
    networkMap: vi.fn(() => answer(queues.networkMap, () => parisNetworkMap as unknown as NetworkMap)),
    /** 056a's area map of that id (spec 056). */
    areaMap: vi.fn((id: string) => answer(queues.areaMap, () => areaMaps[id]!)),
  };
  return { api, queues };
}

const areaMaps: Record<string, AreaMap> = {
  france: franceAreaMap as AreaMap,
  paris: parisAreaMap as AreaMap,
  world: worldAreaMap as AreaMap,
};

export function fakeEnvironment() {
  return {
    onSignedOut: vi.fn<StudyEnvironment["onSignedOut"]>(),
    aiApp: vi.fn<StudyEnvironment["aiApp"]>(() => "claude"),
    copy: vi.fn<StudyEnvironment["copy"]>(async () => {}),
    open: vi.fn<StudyEnvironment["open"]>(),
  };
}

export function studyStore(init: Parameters<typeof fakeApi>[0] = {}) {
  const { api, queues } = fakeApi(init);
  const env = fakeEnvironment();
  return { store: new StudyStore(api as never, env), api, queues, env, onDeck: vi.fn(), onAdd: vi.fn() };
}

/** Lets every pending promise settle (fake timers don't run them). */
export async function settle() {
  for (let i = 0; i < 5; i++) await Promise.resolve();
}

/** A note as `GET /notes` returns it: one card per direction, `next` the first card, ready now. */
export function note(id: string, overrides: Partial<Note> = {}, directions: [string[], string[]][] = []): Note {
  const fields = overrides.fields ?? { front: `front ${id}`, back: `back ${id}` };
  const type = overrides.type ?? "basic";
  const pairs: [string[], string[]][] =
    directions.length > 0
      ? directions
      : type === "basic"
        ? [
            [["front"], ["back"]],
            [["back"], ["front"]],
          ]
        : [[["photo"], ["name", "description"]]];
  const cards: NoteCard[] = pairs.map(([prompt, answer], index) => ({
    id: `${id}-c${index}`,
    prompt,
    answer,
    state: "new",
    due: "2026-11-30T12:00:00Z",
    last_review: null,
  }));
  return {
    id,
    type,
    fields,
    cards,
    next: { card_id: cards[0]!.id, ready_at: "2026-11-30T12:00:00Z" },
    created_at: "2026-11-30T12:00:00Z",
    updated_at: "2026-11-30T12:00:00Z",
    station: null,
    ...overrides,
  };
}

/** The window's width for App's `matchMedia("(min-width: 64rem)")`: `set` resizes it across 1024 px. */
export function fakeWidth(wide: boolean) {
  const listeners = new Set<() => void>();
  const list = {
    matches: wide,
    addEventListener: (_: string, listener: () => void) => listeners.add(listener),
    removeEventListener: (_: string, listener: () => void) => listeners.delete(listener),
  };
  vi.stubGlobal("matchMedia", () => list);
  return {
    set(next: boolean) {
      list.matches = next;
      for (const listener of listeners) listener();
    },
  };
}
