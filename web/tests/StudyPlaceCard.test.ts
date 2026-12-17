// Place cards in Study (spec 051 ACs 11–20, 23): the name, roundels and the network's map with unnamed dots, a tap
// that selects (tint) and confirms, pan and zoom, the three revealed states, and the 050 gestures around the map.
// Driven through the real store and a fake api on 051a's fixtures; the map's frame is stubbed at 342 × 480 px (jsdom
// has no layout), so dots sit where `lib/placeMap.ts` puts them.
import { cleanup, fireEvent, render, screen } from "@testing-library/svelte";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import Study from "../src/components/Study.svelte";
import { ApiError } from "../src/lib/api";
import { fittedViewport, stationNamed, toScreen } from "../src/lib/placeMap";
import type { Card, NetworkMap } from "../src/lib/types";
import { basicCard, settle, studyStore } from "./fakes";
import chateletPlace from "./fixtures/place/chatelet-place.json";
import laDefensePlace from "./fixtures/place/la-defense-place.json";
import parisNetworkMap from "./fixtures/place/paris-network-map.json";

const chatelet = chateletPlace as unknown as Card;
const laDefense = { ...(laDefensePlace as unknown as Card), id: "la-defense" };
const map = parisNetworkMap as unknown as NetworkMap;
const frame = { width: 342, height: 480 };
const dotAt = (name: string) => toScreen(fittedViewport, frame, stationNamed(map, name)!);
const dotOf = (name: string) =>
  screen.getAllByTestId("study.place.dot")[map.stations.findIndex((s) => s.name === name)]!;

let now = Date.parse("2026-12-14T09:00:00Z");
beforeEach(() => {
  vi.spyOn(Date, "now").mockImplementation(() => now);
  // The map's frame: 342 × 480 at the page's origin.
  const real = Element.prototype.getBoundingClientRect;
  vi.spyOn(Element.prototype, "getBoundingClientRect").mockImplementation(function (this: Element) {
    if (this.getAttribute("data-testid") !== "study.place") return real.call(this);
    return { x: 0, y: 0, left: 0, top: 0, ...frame, right: frame.width, bottom: frame.height, toJSON() {} };
  });
  // Reduce Motion: the reveal's framing and the key zoom jump instead of animating.
  vi.stubGlobal("matchMedia", (query: string) => ({
    matches: query.includes("reduce"),
    addEventListener() {},
    removeEventListener() {},
  }));
});
afterEach(() => {
  cleanup();
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
});

async function shown(cards: Card[], init: Partial<Parameters<typeof studyStore>[0]> = {}) {
  const setup = studyStore({ cards: [cards], ...init });
  render(Study, { store: setup.store, onDeck: setup.onDeck, onAdd: setup.onAdd, onSettings() {} });
  await settle();
  return setup;
}

const place = () => screen.getByTestId("study.place");
const pointer = { pointerId: 1, button: 0, isPrimary: true };
async function tap(p: { x: number; y: number }) {
  await fireEvent.pointerDown(place(), { ...pointer, clientX: p.x, clientY: p.y });
  await fireEvent.pointerUp(place(), { ...pointer, clientX: p.x, clientY: p.y });
  await fireEvent.click(place(), { detail: 1 });
}
const press = async (key: string) => {
  await fireEvent(window, new KeyboardEvent("keydown", { key, bubbles: true }));
  await fireEvent(window, new KeyboardEvent("keyup", { key, bubbles: true }));
};
const tinted = () => document.querySelector(".place-pending") !== null;
const drawnTexts = () => [...document.querySelectorAll("text")].map((el) => el.textContent?.trim() ?? "");

describe("a hidden place card (AC 11)", () => {
  it("shows the name, filled roundels and the whole network with unnamed dots", async () => {
    await shown([chatelet]);
    expect(screen.getByTestId("study.place.station").textContent?.trim()).toBe("Châtelet");
    expect(screen.getAllByTestId("study.lines.roundel")).toHaveLength(5);
    expect(screen.getByTestId("study.front").contains(place())).toBe(true);
    expect(place().getAttribute("aria-label")).toBe("Map of Paris metro");
    expect(place().getAttribute("data-value")).toBe("Zoom 100%");
    const dots = screen.getAllByTestId("study.place.dot");
    expect(dots).toHaveLength(321);
    expect(dots.map((dot) => dot.getAttribute("data-index"))).toEqual(map.stations.map((_, i) => String(i)));
    // Every line in its colour; no station name in the page's SVG, no landmark at 1×, nothing revealed.
    const colours = new Set(screen.getAllByTestId("study.place.stroke").map((el) => el.getAttribute("stroke")));
    expect(colours).toEqual(new Set(map.lines.map((line) => line.color)));
    const names = new Set(map.stations.map((s) => s.name));
    expect(drawnTexts().filter((text) => names.has(text))).toEqual([]);
    expect(screen.queryByTestId("study.place.landmark")).toBeNull();
    expect(screen.queryByTestId("study.back")).toBeNull();
    expect(screen.getByTestId("study.reveal")).toBeTruthy();
    // Dots sit where the fitted view puts them; their paper follows the tint.
    expect(Number(dotOf("La Défense").getAttribute("cx"))).toBeCloseTo(dotAt("La Défense").x, 6);
    expect(Number(dotOf("La Défense").getAttribute("cy"))).toBeCloseTo(dotAt("La Défense").y, 6);
    expect(dotOf("La Défense").getAttribute("class")).toContain("fill-place-paper");
  });

  it("a click off the map reveals nothing (AC 20)", async () => {
    const { store } = await shown([chatelet]);
    await fireEvent.click(screen.getByTestId("study.card"), { detail: 1 });
    expect(store.isRevealed).toBe(false);
  });

  it("shows a spinner while the map loads", async () => {
    await shown([chatelet], { networkMap: [() => new Promise<never>(() => {}) as never] });
    expect(screen.getByTestId("study.place.loading")).toBeTruthy();
    expect(screen.queryByTestId("study.place")).toBeNull();
  });

  it("on failure an error line and Try again, which refetches", async () => {
    let fail = true;
    const { api } = await shown([chatelet], { networkMap: [() => (fail ? new ApiError("offline") : map)] });
    expect(screen.queryByTestId("study.place")).toBeNull();
    expect(screen.getByText("Couldn't load the map.")).toBeTruthy();
    fail = false;
    await fireEvent.click(screen.getByTestId("study.place.retry"));
    await settle();
    expect(api.networkMap).toHaveBeenCalledTimes(2);
    expect(place()).toBeTruthy();
  });
});

describe("selecting and confirming (ACs 13–15)", () => {
  it("a tap at a dot selects it: the mark on the dot, the tint on, nothing revealed or sent", async () => {
    const { store, api } = await shown([chatelet]);
    await tap(dotAt("La Défense"));
    expect(store.placePick).toBe("La Défense");
    const mark = screen.getByTestId("study.place.selected");
    expect(mark.getAttribute("aria-label")).toBe("Selected station");
    const circle = mark.querySelector("circle")!;
    expect(Number(circle.getAttribute("cx"))).toBeCloseTo(dotAt("La Défense").x, 6);
    expect(Number(circle.getAttribute("cy"))).toBeCloseTo(dotAt("La Défense").y, 6);
    expect(tinted()).toBe(true);
    expect(store.isRevealed).toBe(false);
    expect(api.review).not.toHaveBeenCalled();
    expect(drawnTexts()).not.toContain("La Défense");
  });

  it("another dot moves the selection; empty map changes nothing", async () => {
    const { store } = await shown([chatelet]);
    await tap(dotAt("La Défense"));
    await tap(dotAt("Pont de Sèvres"));
    expect(store.placePick).toBe("Pont de Sèvres");
    await tap({ x: 10, y: 10 });
    expect(store.placePick).toBe("Pont de Sèvres");
  });

  it("a pan or a pinch never selects", async () => {
    const { store } = await shown([chatelet]);
    const p = dotAt("La Défense");
    await fireEvent.pointerDown(place(), { ...pointer, clientX: p.x, clientY: p.y });
    await fireEvent.pointerMove(place(), { ...pointer, clientX: p.x + 30, clientY: p.y });
    await fireEvent.pointerUp(place(), { ...pointer, clientX: p.x + 30, clientY: p.y });
    expect(store.placePick).toBeNull();
    // At 1× the map already shows everything: a drag doesn't move it.
    expect(Number(dotOf("La Défense").getAttribute("cx"))).toBeCloseTo(p.x, 6);
    // Two pointers pinch; releasing them taps nothing.
    await fireEvent.pointerDown(place(), { ...pointer, clientX: 100, clientY: 200 });
    await fireEvent.pointerDown(place(), { ...pointer, pointerId: 2, clientX: 200, clientY: 200 });
    await fireEvent.pointerMove(place(), { ...pointer, pointerId: 2, clientX: 300, clientY: 200 });
    expect(place().getAttribute("data-value")).toBe("Zoom 200%");
    await fireEvent.pointerUp(place(), { ...pointer, pointerId: 2, clientX: 300, clientY: 200 });
    await fireEvent.pointerUp(place(), { ...pointer, clientX: 100, clientY: 200 });
    expect(store.placePick).toBeNull();
    // Zoomed in, a drag moves the map with the pointer, and still selects nothing.
    const x = Number(dotOf("La Défense").getAttribute("cx"));
    await fireEvent.pointerDown(place(), { ...pointer, clientX: 100, clientY: 300 });
    await fireEvent.pointerMove(place(), { ...pointer, clientX: 130, clientY: 300 });
    await fireEvent.pointerUp(place(), { ...pointer, clientX: 130, clientY: 300 });
    expect(Number(dotOf("La Défense").getAttribute("cx"))).toBeCloseTo(x + 30, 6);
    expect(store.placePick).toBeNull();
  });

  it("the selected dot again confirms after 0.3 s; a double-click only selects (AC 15)", async () => {
    const { store } = await shown([chatelet]);
    const p = dotAt("La Défense");
    await tap(p);
    now += 100;
    await fireEvent.pointerDown(place(), { ...pointer, clientX: p.x, clientY: p.y });
    await fireEvent.pointerUp(place(), { ...pointer, clientX: p.x, clientY: p.y });
    await fireEvent.click(place(), { detail: 2 });
    await fireEvent.dblClick(place());
    expect([store.isRevealed, store.placePick, store.isReportMenuShown]).toEqual([false, "La Défense", false]);
    now += 300;
    await tap(p);
    expect(store.isRevealed).toBe(true);
  });

  it("a confirming click sequence doesn't open the quick report when it ends in a double-click", async () => {
    const { store } = await shown([chatelet]);
    const p = dotAt("La Défense");
    await tap(p);
    now += 400;
    await tap(p);
    await fireEvent.pointerDown(place(), { ...pointer, clientX: p.x, clientY: p.y });
    await fireEvent.pointerUp(place(), { ...pointer, clientX: p.x, clientY: p.y });
    await fireEvent.click(place(), { detail: 2 });
    await fireEvent.dblClick(place());
    expect([store.isRevealed, store.isReportMenuShown]).toEqual([true, false]);
  });
});

describe("revealed (ACs 16–19)", () => {
  async function confirmed(name: string) {
    const setup = await shown([chatelet, laDefense]);
    await tap(dotAt(name));
    now += 400;
    await tap(dotAt(name));
    return setup;
  }

  it("right: the answer named on its dot, 'Right', the tint off, the map frozen, then rated by the user", async () => {
    const { store, api } = await confirmed("Châtelet");
    const answer = screen.getByTestId("study.place.answer");
    expect(answer.getAttribute("aria-label")).toBe("Châtelet");
    expect(screen.queryByTestId("study.place.pick")).toBeNull();
    expect(screen.queryByTestId("study.place.selected")).toBeNull();
    expect(screen.getByTestId("study.place.result").textContent?.trim()).toBe("Right");
    expect(screen.getByTestId("study.back").contains(screen.getByTestId("study.place.result"))).toBe(true);
    expect(drawnTexts()).toContain("Châtelet");
    expect(tinted()).toBe(false);
    // The asked name recedes, as every question does once revealed.
    expect(screen.getByTestId("study.place.station").classList).toContain("text-ink-receded");
    // The map's frame holds one SVG: the labels are measured inside it.
    expect(place().parentElement!.querySelectorAll(":scope > svg")).toHaveLength(1);
    // Framed on the answer at the current zoom, clamped like a pan: at 1× the fitted view stays, Châtelet where it was.
    const target = () => answer.querySelector("circle")!;
    const chateletAt = dotAt("Châtelet");
    expect(Number(target().getAttribute("cx"))).toBeCloseTo(chateletAt.x, 6);
    expect(Number(target().getAttribute("cy"))).toBeCloseTo(chateletAt.y, 6);
    // Frozen: a drag, the wheel and the keys change nothing.
    await fireEvent.pointerDown(place(), { ...pointer, clientX: 100, clientY: 100 });
    await fireEvent.pointerMove(place(), { ...pointer, clientX: 160, clientY: 100 });
    await fireEvent.pointerUp(place(), { ...pointer, clientX: 160, clientY: 100 });
    place().dispatchEvent(new WheelEvent("wheel", { deltaY: -200, bubbles: true, cancelable: true }));
    await press("+");
    expect(place().getAttribute("data-value")).toBe("Zoom 100%");
    expect(Number(target().getAttribute("cx"))).toBeCloseTo(chateletAt.x, 6);
    // The rating is the user's.
    expect(api.review).not.toHaveBeenCalled();
    await fireEvent.click(screen.getByTestId("study.rate.good"));
    await settle();
    expect(api.review).toHaveBeenCalledWith(chatelet.id, "good");
    // The next card starts unselected, hidden, fitted.
    expect(store.card?.id).toBe("la-defense");
    expect(screen.queryByTestId("study.place.selected")).toBeNull();
    expect(place().getAttribute("aria-label")).toBe("Map of Paris metro");
    expect(place().getAttribute("data-value")).toBe("Zoom 100%");
  });

  it("wrong: the answer and the pick, both named, inside the frame; the distance", async () => {
    await confirmed("La Défense");
    expect(screen.getByTestId("study.place.pick").getAttribute("aria-label")).toBe("Your pick: La Défense");
    expect(screen.getByTestId("study.place.result").textContent?.trim()).toBe("You picked La Défense · 8.9 km away");
    expect(drawnTexts()).toContain("Châtelet");
    expect(drawnTexts()).toContain("La Défense");
    for (const id of ["study.place.answer", "study.place.pick"]) {
      const c = screen.getByTestId(id).querySelector("circle")!;
      const [x, y] = [Number(c.getAttribute("cx")), Number(c.getAttribute("cy"))];
      expect(x >= 44 - 1e-9 && x <= frame.width - 44 + 1e-9 && y >= 44 - 1e-9 && y <= frame.height - 44 + 1e-9).toBe(
        true,
      );
    }
    // Zoomed in from the fitted view to the zoom that fits both (the width is the tighter side here).
    expect(place().getAttribute("data-value")).not.toBe("Zoom 100%");
    expect(place().getAttribute("aria-label")).toBe("Map of Paris metro: Châtelet. Your pick: La Défense");
  });

  it("a near miss on a phone (342 px frame): animated in to 16×, the pick and the answer well apart (decision 7)", async () => {
    // Motion on: the framing runs on animation frames, driven here by hand.
    vi.stubGlobal("matchMedia", () => ({ matches: false, addEventListener() {}, removeEventListener() {} }));
    let clock = 0;
    vi.spyOn(performance, "now").mockImplementation(() => clock);
    let frames: FrameRequestCallback[] = [];
    vi.stubGlobal("requestAnimationFrame", (step: FrameRequestCallback) => frames.push(step));
    vi.stubGlobal("cancelAnimationFrame", () => {});
    const runFrames = async (ms: number) => {
      clock += ms;
      const due = frames;
      frames = [];
      for (const step of due) step(clock);
      await settle();
    };
    await shown([chatelet]);
    expect(screen.getByTestId("study.place.station").classList).toContain("text-ink");
    await tap(dotAt("Les Halles"));
    now += 400;
    await tap(dotAt("Les Halles"));
    expect(place().getAttribute("data-value")).toBe("Zoom 100%");
    // The framing waits 260 ms for the held screen's release (Pending: Inhale), then takes 250 ms.
    await runFrames(250);
    expect(place().getAttribute("data-value")).toBe("Zoom 100%");
    await runFrames(135);
    const halfway = Number(place().getAttribute("data-value")!.match(/\d+/)![0]);
    expect(halfway).toBeGreaterThan(100);
    expect(halfway).toBeLessThan(1600);
    await runFrames(150);
    expect(place().getAttribute("data-value")).toBe("Zoom 1600%");
    expect(frames).toHaveLength(0);
    const centre = (id: string) => {
      const c = screen.getByTestId(id).querySelector("circle")!;
      return { x: Number(c.getAttribute("cx")), y: Number(c.getAttribute("cy")) };
    };
    const [a, p] = [centre("study.place.answer"), centre("study.place.pick")];
    // 0.4 km at 16× on a 342 px frame: about 95 px apart (25 px at the fitted view), both inside the frame.
    expect(Math.hypot(a.x - p.x, a.y - p.y)).toBeGreaterThan(90);
    for (const c of [a, p])
      expect(c.x > 44 && c.x < frame.width - 44 && c.y > 44 && c.y < frame.height - 44).toBe(true);
    expect(screen.getByTestId("study.place.result").textContent?.trim()).toBe("You picked Les Halles · 0.4 km away");
  });

  it("the past card (038): revealed, framed on the answer, no pick, no tint", async () => {
    const { store, queues } = await confirmed("La Défense");
    queues.review.push({ ...chatelet, state: "learning", last_review: "2026-12-14T09:00:00Z" });
    await fireEvent.click(screen.getByTestId("study.rate.again"));
    await settle();
    await press("b");
    expect(store.revisiting).toBe(0);
    const past = screen.getByTestId("study.pastCard");
    expect(past.querySelector('[data-testid="study.place.answer"]')).not.toBeNull();
    expect(past.querySelector('[data-testid="study.place.pick"]')).toBeNull();
    // Framed on the answer at 1×: the fitted view, Châtelet where it is drawn there.
    const target = past.querySelector('[data-testid="study.place.answer"] circle')!;
    expect(Number(target.getAttribute("cx"))).toBeCloseTo(dotAt("Châtelet").x, 6);
    expect(Number(target.getAttribute("cy"))).toBeCloseTo(dotAt("Châtelet").y, 6);
    expect(tinted()).toBe(false);
  });

  it("Show answer confirms the selection (AC 18)", async () => {
    const { store } = await shown([chatelet]);
    await tap(dotAt("La Défense"));
    await press(" ");
    expect(store.isRevealed).toBe(true);
    expect(screen.getByTestId("study.place.pick")).toBeTruthy();
  });

  it("Show answer without a selection: the answer, no pick, no result text (AC 18)", async () => {
    await shown([chatelet]);
    await fireEvent.click(screen.getByTestId("study.reveal"));
    expect(screen.getByTestId("study.place.answer")).toBeTruthy();
    expect(screen.queryByTestId("study.place.pick")).toBeNull();
    expect(screen.getByTestId("study.place.result").textContent?.trim()).toBe("");
  });
});

describe("zoom and gestures (ACs 12, 20)", () => {
  it("+ / = and - zoom a hidden card's map between 1× and 16×", async () => {
    await shown([chatelet]);
    await press("+");
    expect(place().getAttribute("data-value")).toBe("Zoom 200%");
    for (const key of ["=", "=", "=", "="]) await press(key);
    expect(place().getAttribute("data-value")).toBe("Zoom 1600%");
    await press("-");
    expect(place().getAttribute("data-value")).toBe("Zoom 800%");
  });

  it("the wheel zooms at the pointer: the dot under it stays", async () => {
    await shown([chatelet]);
    const p = dotAt("La Défense");
    place().dispatchEvent(
      new WheelEvent("wheel", { deltaY: -100, clientX: p.x, clientY: p.y, bubbles: true, cancelable: true }),
    );
    await settle();
    expect(place().getAttribute("data-value")).toBe("Zoom 135%");
    expect(Number(dotOf("La Défense").getAttribute("cx"))).toBeCloseTo(p.x, 6);
  });

  it("a press on the map never places the page's caret (WebKit then lagged ~350 ms a frame)", async () => {
    await shown([chatelet]);
    expect(await fireEvent.mouseDown(place(), { button: 0, clientX: 10, clientY: 10 })).toBe(false);
  });

  it("the held pick's ring breathes in its own svg on its own layer, not in the map's", async () => {
    await shown([chatelet]);
    await tap(dotAt("La Défense"));
    expect(place().querySelector(".inhale-ring")).toBeNull();
    const ring = document.querySelector("circle.inhale-ring")!;
    expect(Number(ring.getAttribute("cx"))).toBeCloseTo(dotAt("La Défense").x, 6);
    expect(ring.closest("svg")!.classList.contains("will-change-transform")).toBe(true);
  });

  it("a right-click on the map opens the Study menu and selects nothing", async () => {
    const { store } = await shown([chatelet]);
    const p = dotAt("La Défense");
    await fireEvent.pointerDown(place(), { ...pointer, button: 2, clientX: p.x, clientY: p.y });
    await fireEvent.contextMenu(place(), { clientX: p.x, clientY: p.y });
    await fireEvent.pointerUp(place(), { ...pointer, button: 2, clientX: p.x, clientY: p.y });
    expect(store.isReportMenuShown).toBe(true);
    expect(store.placePick).toBeNull();
  });

  it("revealed: a double-click on the map opens the quick report (050)", async () => {
    const { store } = await shown([chatelet]);
    await press(" ");
    await fireEvent.pointerDown(place(), { ...pointer, clientX: 50, clientY: 50 });
    await fireEvent.pointerUp(place(), { ...pointer, clientX: 50, clientY: 50 });
    await fireEvent.click(place(), { detail: 1 });
    await fireEvent.click(place(), { detail: 2 });
    await fireEvent.dblClick(place());
    expect([store.isReportMenuShown, store.isQuickReport]).toEqual([true, true]);
  });

  it("the Study menu carries the network map's notice", async () => {
    const { store } = await shown([chatelet]);
    store.openMenu();
    await settle();
    expect(screen.getByTestId("study.menu.mapCredit").textContent).toContain(map.attribution);
  });

  it("other cards take no tint and still reveal on a click", async () => {
    const { store } = await shown([basicCard("a")]);
    await fireEvent.click(screen.getByTestId("study.card"), { detail: 1 });
    expect(store.isRevealed).toBe(true);
    expect(document.querySelector(".bg-place-paper")).toBeNull();
  });
});
