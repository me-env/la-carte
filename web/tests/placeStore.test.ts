// StudyStore on place cards (spec 051 decisions 4, 7; ACs 13–15, 18, 19, 21): select, move, confirm after 0.3 s,
// reveal with or without a pick, the network map fetched once per version, retry; station map cards' maps (spec 052
// AC 12). A controlled clock (fake timers).
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { ApiError } from "../src/lib/api";
import type { Card, NetworkMap } from "../src/lib/types";
import { basicCard, settle, studyStore, withoutZoom } from "./fakes";
import chateletPlace from "./fixtures/place/chatelet-place.json";
import laDefensePlace from "./fixtures/place/la-defense-place.json";
import parisNetworkMap from "./fixtures/place/paris-network-map.json";
import chateletLines from "./fixtures/station-map/chatelet-lines.json";
import chateletMap from "./fixtures/station-map/chatelet-map.json";
import laDefenseMap from "./fixtures/station-map/la-defense-map.json";

const chatelet = chateletPlace as unknown as Card;
const laDefense = { ...(laDefensePlace as unknown as Card), id: "la-defense" };

beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(new Date("2026-12-14T09:00:00Z"));
});
afterEach(() => vi.useRealTimers());

async function loaded(cards: Card[], init: Partial<Parameters<typeof studyStore>[0]> = {}) {
  const setup = studyStore({ cards: [cards], ...init });
  setup.store.load();
  await settle();
  return setup;
}

describe("selecting and confirming (decision 7)", () => {
  it("a first tap selects: the tint is on, nothing is revealed or sent (AC 13)", async () => {
    const { store, api } = await loaded([chatelet]);
    store.selectPlace("Les Halles");
    expect([store.placePick, store.isPlacePending, store.isRevealed]).toEqual(["Les Halles", true, false]);
    expect(api.review).not.toHaveBeenCalled();
  });

  it("another dot moves the selection and restarts the timer (AC 14)", async () => {
    const { store } = await loaded([chatelet]);
    store.selectPlace("Les Halles");
    vi.advanceTimersByTime(1000);
    store.selectPlace("Châtelet");
    expect(store.placePick).toBe("Châtelet");
    vi.advanceTimersByTime(299);
    store.selectPlace("Châtelet");
    expect(store.isRevealed).toBe(false);
  });

  it("the selected dot again confirms from 0.3 s on, not before (AC 15)", async () => {
    const { store } = await loaded([chatelet]);
    store.selectPlace("Châtelet");
    vi.advanceTimersByTime(299);
    store.selectPlace("Châtelet");
    expect([store.isRevealed, store.placePick]).toEqual([false, "Châtelet"]);
    vi.advanceTimersByTime(1);
    store.selectPlace("Châtelet");
    expect([store.isRevealed, store.placePick, store.isPlacePending]).toEqual([true, "Châtelet", false]);
  });

  it("Show answer confirms the selection, or reveals with no pick (AC 18)", async () => {
    const withPick = await loaded([chatelet]);
    withPick.store.selectPlace("Les Halles");
    withPick.store.reveal();
    expect([withPick.store.isRevealed, withPick.store.placePick]).toEqual([true, "Les Halles"]);
    const gaveUp = await loaded([chatelet]);
    gaveUp.store.reveal();
    expect([gaveUp.store.isRevealed, gaveUp.store.placePick]).toEqual([true, null]);
  });

  it("once revealed, taps change nothing; on other cards they do nothing at all", async () => {
    const { store } = await loaded([chatelet]);
    store.selectPlace("Les Halles");
    store.reveal();
    store.selectPlace("Cité");
    expect(store.placePick).toBe("Les Halles");
    const basic = await loaded([basicCard("a")]);
    basic.store.selectPlace("Cité");
    expect(basic.store.placePick).toBeNull();
  });

  it("rating is the user's: nothing pre-selected, the next card starts unselected (AC 19)", async () => {
    const { store, api } = await loaded([chatelet, laDefense]);
    store.selectPlace("Les Halles");
    store.reveal();
    expect(api.review).not.toHaveBeenCalled();
    store.rate("hard");
    await settle();
    expect(api.review).toHaveBeenCalledWith(chatelet.id, "hard");
    expect([store.card?.id, store.placePick, store.isPlacePending, store.isRevealed]).toEqual([
      "la-defense",
      null,
      false,
      false,
    ]);
  });

  it("a reload that keeps the card keeps its selection", async () => {
    const { store } = await loaded([chatelet]);
    store.selectPlace("Les Halles");
    store.refresh();
    await settle();
    expect(store.placePick).toBe("Les Halles");
  });
});

describe("network maps (decision 4)", () => {
  it("two place cards of one network make one request, by the card's network id (AC 21)", async () => {
    const { store, api } = await loaded([chatelet, laDefense]);
    expect(api.networkMap).toHaveBeenCalledTimes(1);
    expect(api.networkMap).toHaveBeenCalledWith(chatelet.transit!.place!.network_id);
    expect(store.networkMapFor(chatelet)?.version).toBe("1ed318636b85");
    store.reveal();
    store.rate("good");
    await settle();
    expect(store.card?.id).toBe("la-defense");
    expect(store.networkMapFor(store.card)?.stations.length).toBe(321);
    expect(api.networkMap).toHaveBeenCalledTimes(1);
  });

  it("is fetched ahead for the next card, and not for other cards", async () => {
    const ahead = await loaded([basicCard("a"), chatelet]);
    expect(ahead.api.networkMap).toHaveBeenCalledTimes(1);
    const none = await loaded([basicCard("a"), basicCard("b")]);
    expect(none.api.networkMap).not.toHaveBeenCalled();
  });

  it("a failure shows the error; Try again refetches (AC 11)", async () => {
    const paris = parisNetworkMap as unknown as NetworkMap;
    const { store, api } = await loaded([chatelet], { networkMap: [new ApiError("offline"), paris] });
    expect([store.networkMapFailed, store.networkMapFor(chatelet)]).toEqual([true, undefined]);
    store.retryNetworkMap();
    expect(store.networkMapFailed).toBe(false);
    await settle();
    expect(api.networkMap).toHaveBeenCalledTimes(2);
    expect(store.networkMapFor(chatelet)?.version).toBe(paris.version);
    store.retryNetworkMap(); // cached: no request
    expect(api.networkMap).toHaveBeenCalledTimes(2);
  });
});

describe("station map cards' network maps (spec 052 decision 8)", () => {
  const map1 = { ...(chateletMap as unknown as Card), id: "map-1" };
  const map2 = { ...(laDefenseMap as unknown as Card), id: "map-2" };

  it("two map cards and a place card of one network make one request (AC 12)", async () => {
    const { store, api } = await loaded([map1, map2, chatelet]);
    expect(api.networkMap).toHaveBeenCalledTimes(1);
    expect(api.networkMap).toHaveBeenCalledWith(map1.transit!.map!.zoom!.network_id);
    expect(store.networkMapFor(map1)?.version).toBe(map1.transit!.map!.zoom!.version);
    for (const next of ["map-2", chatelet.id]) {
      store.reveal();
      store.rate("good");
      await settle();
      expect(store.card?.id).toBe(next);
      expect(store.networkMapFor(store.card)?.stations.length).toBe(321);
    }
    expect(api.networkMap).toHaveBeenCalledTimes(1);
  });

  it("no request for a map card without zoom (an older server) or a lines card", async () => {
    const { store, api } = await loaded([withoutZoom(map1), chateletLines as unknown as Card]);
    expect(api.networkMap).not.toHaveBeenCalled();
    expect(store.networkMapFor(store.card)).toBeUndefined();
  });

  it("a failed load leaves the card without its network map (it keeps 049's map)", async () => {
    const { store } = await loaded([map1], { networkMap: [new ApiError("offline")] });
    expect([store.networkMapFailed, store.networkMapFor(map1)]).toEqual([true, undefined]);
  });
});
