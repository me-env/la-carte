// StudyStore on location cards (spec 056 decisions 8, 9, 11; ACs 11, 13, 14, 17, 20, 21): drop, move and confirm the
// pin after 0.3 s, reveal with or without it, the name card takes no pin, the area map fetched once per version,
// retry. A controlled clock (fake timers).
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { ApiError } from "../src/lib/api";
import type { AreaMap, Card } from "../src/lib/types";
import { basicCard, settle, studyStore } from "./fakes";
import cardsJson from "./fixtures/geo/cards.json";
import france from "./fixtures/geo/france.json";

const [lyon, brest, eiffel, , tokyo] = cardsJson as unknown as Card[];
const lyon2 = { ...lyon!, id: "lyon-2" };

beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(new Date("2026-12-16T09:00:00Z"));
});
afterEach(() => vi.useRealTimers());

async function loaded(cards: Card[], init: Partial<Parameters<typeof studyStore>[0]> = {}) {
  const setup = studyStore({ cards: [cards], ...init });
  setup.store.load();
  await settle();
  return setup;
}

describe("the pin (decision 8)", () => {
  it("a tap drops it: the tint is on, nothing is revealed or sent (AC 13)", async () => {
    const { store, api } = await loaded([lyon!]);
    store.pinAt({ x: 0.3, y: 0.1 });
    expect([store.geoPin, store.isPlacePending, store.isRevealed]).toEqual([{ x: 0.3, y: 0.1 }, true, false]);
    expect(api.review).not.toHaveBeenCalled();
  });

  it("a tap elsewhere moves it and restarts the timer (AC 13, 14)", async () => {
    const { store } = await loaded([lyon!]);
    store.pinAt({ x: 0.3, y: 0.1 });
    vi.advanceTimersByTime(1000);
    store.pinAt({ x: 0.4, y: 0.1 });
    vi.advanceTimersByTime(299);
    store.confirmPin();
    expect([store.isRevealed, store.geoPin]).toEqual([false, { x: 0.4, y: 0.1 }]);
  });

  it("a tap on the pin confirms from 0.3 s on, not before; the pin stays as the pick (AC 14)", async () => {
    const { store } = await loaded([lyon!]);
    store.pinAt({ x: 0.3, y: 0.1 });
    vi.advanceTimersByTime(299);
    store.confirmPin();
    expect(store.isRevealed).toBe(false);
    vi.advanceTimersByTime(1);
    store.confirmPin();
    expect([store.isRevealed, store.geoPin, store.isPlacePending]).toEqual([true, { x: 0.3, y: 0.1 }, false]);
  });

  it("no pin: confirming does nothing; Show answer reveals without one (AC 17)", async () => {
    const { store } = await loaded([lyon!]);
    vi.advanceTimersByTime(1000);
    store.confirmPin();
    expect(store.isRevealed).toBe(false);
    store.reveal();
    expect([store.isRevealed, store.geoPin]).toEqual([true, null]);
  });

  it("Show answer with a pin confirms it", async () => {
    const { store } = await loaded([lyon!]);
    store.pinAt({ x: 0.3, y: 0.1 });
    store.reveal();
    expect([store.isRevealed, store.geoPin]).toEqual([true, { x: 0.3, y: 0.1 }]);
  });

  it("is refused on a name card, once revealed, and on a basic card", async () => {
    const named = await loaded([brest!]);
    named.store.pinAt({ x: 0, y: 0 });
    expect([named.store.geoPin, named.store.isPlacePending]).toEqual([null, false]);
    const shown = await loaded([lyon!]);
    shown.store.reveal();
    shown.store.pinAt({ x: 0.3, y: 0.1 });
    expect(shown.store.geoPin).toBeNull();
    const basic = await loaded([basicCard("1")]);
    basic.store.pinAt({ x: 0, y: 0 });
    expect(basic.store.geoPin).toBeNull();
  });

  it("the user rates; the next card starts with no pin (AC 20)", async () => {
    const { store, api } = await loaded([lyon!, tokyo!]);
    store.pinAt({ x: 0.3, y: 0.1 });
    store.reveal();
    store.rate("hard");
    await settle();
    expect(api.review).toHaveBeenCalledWith(lyon!.id, "hard");
    expect([store.card?.id, store.geoPin, store.isRevealed, store.isPlacePending]).toEqual([
      tokyo!.id,
      null,
      false,
      false,
    ]);
  });
});

describe("area maps (decision 11)", () => {
  it("two consecutive france cards make one request; loaded, the card has its map (AC 21)", async () => {
    const { store, api } = await loaded([lyon!, lyon2]);
    expect(api.areaMap).toHaveBeenCalledTimes(1);
    expect(api.areaMap).toHaveBeenCalledWith("france");
    expect(store.areaMapFor(lyon!)?.version).toBe(lyon!.geo!.version);
    store.reveal();
    store.rate("good");
    await settle();
    expect(store.card?.id).toBe("lyon-2");
    expect(api.areaMap).toHaveBeenCalledTimes(1);
    expect(store.areaMapFor(store.card)?.id).toBe("france");
  });

  it("the live and the next card's maps are fetched, each once", async () => {
    const { api } = await loaded([lyon!, eiffel!, tokyo!]);
    expect(api.areaMap.mock.calls).toEqual([["france"], ["paris"]]);
  });

  it("a failed fetch shows the error; Try again refetches (AC 11)", async () => {
    const { store, api } = await loaded([lyon!], { areaMap: [new ApiError("offline"), france as AreaMap] });
    expect([store.areaMapFailed, store.areaMapFor(lyon!)]).toEqual([true, undefined]);
    store.retryAreaMap();
    expect(store.areaMapFailed).toBe(false);
    await settle();
    expect(api.areaMap).toHaveBeenCalledTimes(2);
    expect(store.areaMapFor(lyon!)?.id).toBe("france");
  });

  it("no request for cards without a geo", async () => {
    const { api } = await loaded([basicCard("1"), basicCard("2")]);
    expect(api.areaMap).not.toHaveBeenCalled();
  });
});
