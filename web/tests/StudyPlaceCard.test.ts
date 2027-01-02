// Place cards in Study (spec 051 ACs 11–20, 23): the name, roundels and the network's map with unnamed dots, a tap
// on a dot that reveals at once (no pending state: owner 2026-12-17), pan and zoom, the three revealed states, and the 050 gestures around the map.
// Driven through the real store and a fake api on 051a's fixtures; the map's frame is stubbed at 402 × 468 px, an
// iPhone's (jsdom has no layout), so dots sit where `lib/placeMap.ts` puts them.
import { cleanup, fireEvent, render, screen } from "@testing-library/svelte";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import Study from "../src/components/Study.svelte";
import { ApiError } from "../src/lib/api";
import { fittedViewport, framing, mapSlot, placeFades, stationNamed, toScreen, zoomText } from "../src/lib/placeMap";
import type { Card, NetworkMap } from "../src/lib/types";
import * as placeMap from "../src/lib/placeMap";
import { edgeFadeStops } from "../src/lib/transitMap";
import appCss from "../src/app.css?raw";
import { basicCard, settle, studyStore } from "./fakes";
import chateletPlace from "./fixtures/place/chatelet-place.json";
import laDefensePlace from "./fixtures/place/la-defense-place.json";
import parisNetworkMap from "./fixtures/place/paris-network-map.json";

// The real module, with `revealRoundels` counted (N13: placed once per reveal), and the map started at 1×, the
// pinch-out floor (spec 061 N13), so taps land on the fitted view's dots; the start view's own tests set
// `start.real` (and `lib/placeMap.ts`'s tests pin it).
const start = vi.hoisted(() => ({ real: false }));
vi.mock("../src/lib/placeMap", async (actual) => {
  const real = await actual<typeof import("../src/lib/placeMap")>();
  return {
    ...real,
    revealRoundels: vi.fn(real.revealRoundels),
    placeLabels: vi.fn(real.placeLabels),
    startViewport: (...args: Parameters<typeof real.startViewport>) =>
      start.real ? real.startViewport(...args) : real.fittedViewport,
  };
});

const chatelet = chateletPlace as unknown as Card;
const laDefense = { ...(laDefensePlace as unknown as Card), id: "la-defense" };
const map = parisNetworkMap as unknown as NetworkMap;
const phone = { width: 402, height: 468 };
let frame = phone;
/** The frame as the map sees it: the 40 px feather (spec 061), the fitted view in its clear area. */
const placeFrame = { ...phone, fades: placeFades };
const clear = mapSlot(placeFrame).clear;
/** Inside the clear area, at least `margin` px from its edges. */
const insideClear = ({ x, y }: { x: number; y: number }, margin: number) =>
  x >= clear.x + margin - 1e-9 &&
  x <= clear.x + clear.width - margin + 1e-9 &&
  y >= clear.y + margin - 1e-9 &&
  y <= clear.y + clear.height - margin + 1e-9;
const dotAt = (name: string) => toScreen(fittedViewport, placeFrame, stationNamed(map, name)!);
/** A landmark marker's centre, from its `translate(x y)`. */
const markerAt = (el: Element) => {
  const [, x, y] = el.getAttribute("transform")!.match(/translate\((\S+) (\S+)\)/)!;
  return { x: Number(x), y: Number(y) };
};
const dotOf = (name: string) =>
  screen.getAllByTestId("study.place.dot")[map.stations.findIndex((s) => s.name === name)]!;

const now = Date.parse("2026-12-14T09:00:00Z");
beforeEach(() => {
  frame = phone;
  start.real = false;
  vi.spyOn(Date, "now").mockImplementation(() => now);
  // The map's frame: 402 × 468 at the page's origin (started at 1×: `start` above).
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

describe("picking a dot (ACs 13–15)", () => {
  it("a tap at a dot reveals at once: the pick, one firm haptic, no pending tint, no inhale, nothing sent", async () => {
    // Motion on, with the app root Study would hold: a pick on a drawn dot never holds it.
    vi.stubGlobal("matchMedia", () => ({ matches: false, addEventListener() {}, removeEventListener() {} }));
    const app = document.createElement("div");
    app.id = "app";
    document.body.append(app);
    const vibrate = vi.fn();
    vi.stubGlobal("navigator", { ...navigator, vibrate });
    try {
      const { store, api } = await shown([chatelet]);
      await tap(dotAt("La Défense"));
      expect(vibrate.mock.calls).toEqual([[18]]);
      expect([store.placePick, store.isRevealed, store.isPlacePending]).toEqual(["La Défense", true, false]);
      expect(screen.getByTestId("study.place.pick").getAttribute("aria-label")).toBe("Your pick: La Défense");
      expect(screen.queryByTestId("study.place.selected")).toBeNull();
      expect(document.querySelector(".inhale-ring")).toBeNull();
      expect(app.classList.contains("inhale")).toBe(false);
      expect(tinted()).toBe(false);
      expect(api.review).not.toHaveBeenCalled();
    } finally {
      app.remove();
    }
  });

  it("a tap off every dot changes nothing", async () => {
    const { store } = await shown([chatelet]);
    await tap({ x: 10, y: 10 });
    expect([store.placePick, store.isRevealed]).toEqual([null, false]);
  });

  it("a pan or a pinch never picks", async () => {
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
    // Zoomed in, a drag moves the map with the pointer, and still picks nothing.
    const x = Number(dotOf("La Défense").getAttribute("cx"));
    await fireEvent.pointerDown(place(), { ...pointer, clientX: 100, clientY: 300 });
    await fireEvent.pointerMove(place(), { ...pointer, clientX: 130, clientY: 300 });
    await fireEvent.pointerUp(place(), { ...pointer, clientX: 130, clientY: 300 });
    expect(Number(dotOf("La Défense").getAttribute("cx"))).toBeCloseTo(x + 30, 6);
    expect(store.placePick).toBeNull();
  });

  it("a double-click on a dot reveals once: its second click picks nothing else, no quick report", async () => {
    const { store } = await shown([chatelet]);
    await tap(dotAt("La Défense"));
    const q = dotAt("Pont de Sèvres");
    await fireEvent.pointerDown(place(), { ...pointer, clientX: q.x, clientY: q.y });
    await fireEvent.pointerUp(place(), { ...pointer, clientX: q.x, clientY: q.y });
    await fireEvent.click(place(), { detail: 2 });
    await fireEvent.dblClick(place());
    expect([store.isRevealed, store.placePick, store.isReportMenuShown]).toEqual([true, "La Défense", false]);
  });
});

describe("revealed (ACs 16–19)", () => {
  async function confirmed(name: string) {
    const setup = await shown([chatelet, laDefense]);
    await tap(dotAt(name));
    return setup;
  }

  it("right: the answer named on its dot, 'Right', the tint off, the map frozen, then rated by the user", async () => {
    const { store, api } = await confirmed("Châtelet");
    const answer = screen.getByTestId("study.place.answer");
    expect(answer.getAttribute("aria-label")).toBe("Châtelet");
    expect(screen.queryByTestId("study.place.pick")).toBeNull();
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
    // The next card starts with no pick, hidden, fitted.
    expect(store.card?.id).toBe("la-defense");
    expect(store.placePick).toBeNull();
    expect(place().getAttribute("aria-label")).toBe("Map of Paris metro");
    expect(place().getAttribute("data-value")).toBe("Zoom 100%");
  });

  it("wrong: the answer and the pick, both named, inside the clear area; the distance", async () => {
    await confirmed("La Défense");
    expect(screen.getByTestId("study.place.pick").getAttribute("aria-label")).toBe("Your pick: La Défense");
    expect(screen.getByTestId("study.place.result").textContent?.trim()).toBe("You picked La Défense · 8.9 km away");
    expect(drawnTexts()).toContain("Châtelet");
    expect(drawnTexts()).toContain("La Défense");
    for (const id of ["study.place.answer", "study.place.pick"]) {
      const c = screen.getByTestId(id).querySelector("circle")!;
      expect(insideClear({ x: Number(c.getAttribute("cx")), y: Number(c.getAttribute("cy")) }, 44)).toBe(true);
    }
    // Zoomed in from the fitted view to the zoom that fits both (the width is the tighter side here).
    expect(place().getAttribute("data-value")).not.toBe("Zoom 100%");
    expect(place().getAttribute("aria-label")).toBe("Map of Paris metro: Châtelet. Your pick: La Défense");
  });

  it("a near miss on a phone (402 px frame): animated in to the zoom that fits both, well apart (decision 7)", async () => {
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
    expect(place().getAttribute("data-value")).toBe("Zoom 100%");
    // The framing starts at once (nothing held to release) and takes 250 ms.
    await runFrames(125);
    const halfway = Number(place().getAttribute("data-value")!.match(/\d+/)![0]);
    expect(halfway).toBeGreaterThan(100);
    const end = framing(fittedViewport, placeFrame, stationNamed(map, "Châtelet")!, stationNamed(map, "Les Halles")!);
    expect(end.zoom).toBe(16);
    expect(halfway).toBeLessThan(end.zoom * 100);
    await runFrames(150);
    expect(place().getAttribute("data-value")).toBe(zoomText(end.zoom));
    expect(frames).toHaveLength(0);
    const centre = (id: string) => {
      const c = screen.getByTestId(id).querySelector("circle")!;
      return { x: Number(c.getAttribute("cx")), y: Number(c.getAttribute("cy")) };
    };
    const [a, p] = [centre("study.place.answer"), centre("study.place.pick")];
    // 0.4 km at 16× in the clear area (s = 151.5 px): about 84 px apart (5 px at the fitted view), both 44 px inside it.
    expect(Math.hypot(a.x - p.x, a.y - p.y)).toBeGreaterThan(60);
    for (const c of [a, p]) expect(insideClear(c, 44)).toBe(true);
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

  it("at 4× a 120 px pan in any direction moves every landmark by the pan, none laid out again or removed (spec 065 AC 2, 10)", async () => {
    await shown([chatelet]);
    await press("+");
    await press("+");
    expect(place().getAttribute("data-value")).toBe("Zoom 400%");
    const landmarks = () =>
      screen.getAllByTestId("study.place.landmark").map((el) => ({
        text: el.textContent?.trim(),
        x: Number(el.getAttribute("x")),
        y: Number(el.getAttribute("y")),
      }));
    /** Every marker's centre, from its `translate(x y)`. */
    const markers = () => screen.getAllByTestId("study.place.landmarkMarker").map(markerAt);
    const start = landmarks();
    const startMarkers = markers();
    expect(start.length).toBeGreaterThan(0);
    expect(startMarkers.length).toBeGreaterThanOrEqual(start.length);
    const layouts = vi.mocked(placeMap.placeLabels);
    const calls = layouts.mock.calls.length;
    for (const [dx, dy] of [
      [120, 0],
      [-120, 0],
      [0, 120],
      [0, -120],
    ] as const) {
      await fireEvent.pointerDown(place(), { ...pointer, clientX: 200, clientY: 230 });
      await fireEvent.pointerMove(place(), { ...pointer, clientX: 200 + dx, clientY: 230 + dy });
      await fireEvent.pointerUp(place(), { ...pointer, clientX: 200 + dx, clientY: 230 + dy });
      const moved = landmarks();
      expect(moved.map((l) => l.text)).toEqual(start.map((l) => l.text));
      moved.forEach((l, i) => {
        expect(Math.abs(l.x - start[i]!.x - dx)).toBeLessThanOrEqual(0.5);
        expect(Math.abs(l.y - start[i]!.y - dy)).toBeLessThanOrEqual(0.5);
      });
      const movedMarkers = markers();
      expect(movedMarkers).toHaveLength(startMarkers.length);
      movedMarkers.forEach((m, i) => {
        expect(Math.abs(m.x - startMarkers[i]!.x - dx)).toBeLessThanOrEqual(0.5);
        expect(Math.abs(m.y - startMarkers[i]!.y - dy)).toBeLessThanOrEqual(0.5);
      });
      await fireEvent.pointerDown(place(), { ...pointer, clientX: 200 + dx, clientY: 230 + dy });
      await fireEvent.pointerMove(place(), { ...pointer, clientX: 200, clientY: 230 });
      await fireEvent.pointerUp(place(), { ...pointer, clientX: 200, clientY: 230 });
    }
    expect(layouts.mock.calls.length).toBe(calls);
  });

  it("landmarks at 4× (spec 066): each marker named, both drawn last, out of the edge fades, at one opacity, sentence case; a tap on a marker picks the nearest station (AC 3, 4, 13, 14)", async () => {
    const { store } = await shown([chatelet]);
    await press("+");
    await press("+");
    expect(place().getAttribute("data-value")).toBe("Zoom 400%");
    const markers = screen.getAllByTestId("study.place.landmarkMarker");
    const dots = screen.getAllByTestId("study.place.dot");
    const labels = screen.getAllByTestId("study.place.landmark");
    expect(labels).toHaveLength(markers.length);
    const before = (a: Element, b: Element) => (a.compareDocumentPosition(b) & Node.DOCUMENT_POSITION_FOLLOWING) !== 0;
    // Base → lines → dots → marks → names → landmarks (decision 8): the landmarks in their own SVG over the faded map,
    // the same frame px (no viewBox or transform on either), out of the CSS masks; no SVG mask on the place card
    // (Chromium stalled on the base fade inside one).
    const faded = place().closest(".map-fade-y")!;
    const overlay = markers[0]!.closest("svg")!;
    expect(overlay).not.toBe(place());
    expect(overlay.parentElement).toBe(faded.parentElement);
    expect(before(faded, overlay)).toBe(true);
    for (const svg of [place(), overlay]) {
      expect(svg.getAttribute("class")).toContain("absolute inset-0 size-full");
      expect([svg.getAttribute("viewBox"), svg.getAttribute("transform")]).toEqual([null, null]);
    }
    expect(overlay.getAttribute("class")).toContain("pointer-events-none");
    expect(place().querySelector("[mask]")).toBeNull();
    for (const el of [...markers, ...labels]) {
      expect(overlay.contains(el)).toBe(true);
      expect(el.closest(".map-fade-x, .map-fade-y, [mask]")).toBeNull();
    }
    for (const [i, label] of labels.entries()) {
      expect(before(dots.at(-1)!, label)).toBe(true);
      expect(label.getAttribute("opacity")).toBe(markers[i]!.getAttribute("opacity"));
      expect(map.base.places.map((p) => p.name)).toContain(label.textContent?.trim());
      expect(label.getAttribute("class")).toContain("fill-map-landmark");
    }
    // One glyph for every marker, 16 px, never a tap target.
    const glyphs = new Set(markers.map((m) => m.querySelector("use")!.getAttribute("href")));
    expect(glyphs.size).toBe(1);
    expect(document.querySelector(`path${[...glyphs][0]}`)).not.toBeNull();
    for (const marker of markers) {
      expect(marker.querySelector("rect")!.getAttribute("width")).toBe("16");
      expect(marker.getAttribute("class")).toContain("pointer-events-none");
    }
    // A tap on a marker, at its box's point nearest a dot, picks that dot's station (the badge keeps 3 px off every
    // dot, so a marker's centre is beyond the 22 px tap reach).
    const centres = dots.map((dot) => ({ x: Number(dot.getAttribute("cx")), y: Number(dot.getAttribute("cy")) }));
    const closest = (m: { x: number; y: number }) =>
      centres
        .map((c, i) => ({ name: map.stations[i]!.name, gap: Math.hypot(m.x - c.x, m.y - c.y) }))
        .sort((p, q) => p.gap - q.gap)[0]!;
    const clamp = (v: number, c: number) => Math.min(Math.max(v, c - 8), c + 8);
    const [spot] = markers
      .map(markerAt)
      .flatMap((m) => centres.map((c) => ({ x: clamp(c.x, m.x), y: clamp(c.y, m.y) })))
      .sort((p, q) => closest(p).gap - closest(q).gap);
    const station = closest(spot!);
    expect(station.gap).toBeLessThan(22);
    await tap(spot!);
    expect(store.placePick).toBe(station.name);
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

  it("a right-click on the map opens the Study menu and picks nothing", async () => {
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

describe("the soft frame (spec 057)", () => {
  /** No box: no border, hairline or rounded corner on the map's frame or anything around the map. */
  const boxed = (el: Element | null) => {
    for (let at = el; at && at !== document.body; at = at.parentElement)
      if (/\b(border|rounded)[\w-]*\b/.test(at.getAttribute("class") ?? "")) return true;
    return false;
  };

  it("the map spans the stage (-mx-6) with no box, the whole frame in two nested 40 px masks (ACs 1, 3; spec 061)", async () => {
    await shown([chatelet]);
    expect(boxed(place())).toBe(false);
    const x = place().closest(".map-fade-x") as HTMLElement;
    const y = x.parentElement!.closest(".map-fade-y") as HTMLElement;
    expect(y.parentElement!.classList).toContain("-mx-6");
    // The masks' 40 px are app.css's; nothing set inline (spec 061: no short-frame shrink).
    expect(y.getAttribute("style")).toBeNull();
  });

  it("app.css's map-fade-y / -x are edgeFadeStops' straight 0 → 1 over 40 px, the landmarks' opacity source (spec 066 decision 8)", () => {
    for (const axis of ["y", "x"]) {
      const gradient = appCss.match(
        new RegExp(`@utility map-fade-${axis} \\{\\s*mask-image: linear-gradient\\((.+)\\);`),
      )![1]!;
      const [direction, ...stops] = gradient.split(", ");
      expect(direction).toBe(axis === "y" ? "to bottom" : "to right");
      for (const length of [frame.width, frame.height, 800]) {
        /** A CSS stop as `[offset, opacity]` along `length` px: no position = the ends, `N px`, `calc(100% - N px)`. */
        const parsed = stops.map((stop, i): [number, number] => {
          const opacity = stop.startsWith("transparent") ? 0 : 1;
          const px = stop.match(/(\d+)px\)?$/);
          if (!px) return [i === 0 ? 0 : 1, opacity];
          const at = Number(px[1]) / length;
          return [stop.includes("calc(100% -") ? 1 - at : at, opacity];
        });
        expect(parsed).toEqual(edgeFadeStops("place", length));
      }
    }
  });

  it("the place card's stage from md is the station cards' (md:h-study, the column's measure), not the window's (N9)", async () => {
    await shown([chatelet]);
    const column = document.getElementById("study-bar")!.parentElement!;
    expect(column.classList).toContain("md:h-study");
    expect(column.classList).toContain("md:max-w-measure");
    expect(column.classList).not.toContain("md:h-dvh");
  });

  it("parks, roads, then flat water (no shore) over them, then the base fade, under the tracks (ACs 3, 7; N6, N8)", async () => {
    await shown([chatelet]);
    const parks = place().querySelectorAll("path.fill-map-park");
    const roads = place().querySelectorAll("path.stroke-map-road");
    const water = place().querySelectorAll("path.fill-map-sea");
    expect(parks.length).toBeGreaterThan(0);
    expect(place().querySelector("path.fill-map-park[stroke], path.fill-map-park[class*='stroke-']")).toBeNull();
    expect(water.length).toBeGreaterThan(0);
    expect(place().querySelector(".stroke-map-coast")).toBeNull();
    expect(place().querySelector(".fill-map-water")).toBeNull();
    const after = (a: Element, b: Element) => !!(a.compareDocumentPosition(b) & Node.DOCUMENT_POSITION_FOLLOWING);
    expect(after(parks[parks.length - 1]!, roads[0]!)).toBe(true);
    expect(after(roads[roads.length - 1]!, water[0]!)).toBe(true);
    // The base fade: four rects in unit coordinates, paper at ±1.6 to clear at ±1.2, after the water, before the tracks.
    const fades = [...place().querySelectorAll("rect[fill^='url(#']")].filter((rect) => !rect.closest("mask"));
    expect(fades).toHaveLength(4);
    const box = (el: Element) => ["x", "y", "width", "height"].map((k) => Number(el.getAttribute(k)));
    const [left, right, top, bottom] = fades.map(box);
    expect(left![0]).toBeCloseTo(-1.6, 9);
    expect(left![2]).toBeCloseTo(0.4, 9);
    expect(left![3]).toBeCloseTo(3.2, 9);
    expect(right![0]).toBeCloseTo(1.2, 9);
    expect(top![1]).toBeCloseTo(-1.6, 9);
    expect(top![2]).toBeCloseTo(3.2, 9);
    expect(bottom![1]).toBeCloseTo(1.2, 9);
    expect(after(water[water.length - 1]!, fades[0]!)).toBe(true);
    expect(after(fades[3]!, screen.getAllByTestId("study.place.stroke")[0]!)).toBe(true);
    for (const rect of fades) {
      const id = rect.getAttribute("fill")!.match(/^url\(#(.+)\)$/)![1]!;
      const stops = [...document.getElementById(id)!.querySelectorAll("stop")];
      expect(stops.map((stop) => stop.getAttribute("class"))).toEqual(["stop-place-paper", "stop-place-paper"]);
      expect(stops.map((stop) => stop.getAttribute("stop-opacity"))).toEqual([null, "0"]);
    }
    // Paper at the outer edge: the gradient starts at the rect's outer side.
    const vector = (el: Element) => {
      const g = document.getElementById(el.getAttribute("fill")!.match(/^url\(#(.+)\)$/)![1]!)!;
      return ["x1", "y1", "x2", "y2"].map((k) => Number(g.getAttribute(k)));
    };
    expect(fades.map(vector)).toEqual([
      [0, 0, 1, 0],
      [1, 0, 0, 0],
      [0, 0, 0, 1],
      [0, 1, 0, 0],
    ]);
  });

  it("loading and error: centred in the slot, no border (AC 12)", async () => {
    await shown([chatelet], { networkMap: [() => new Promise<never>(() => {}) as never] });
    expect(boxed(screen.getByTestId("study.place.loading"))).toBe(false);
    cleanup();
    await shown([chatelet], { networkMap: [() => new ApiError("offline")] });
    expect(boxed(screen.getByText("Couldn't load the map.").parentElement)).toBe(false);
  });
});

describe("the start zoom and the revealed roundels (spec 057 N13, N15; ACs 15, 17)", () => {
  const roundels = () => screen.queryAllByTestId("study.place.roundel").map((el) => el.textContent?.trim());

  it("starts on the stations' central box (061 N13): Zoom 193% on a 390 × 468 phone frame, the base's width fill (246%) on a 640 × 246 laptop one, the same for every target", async () => {
    start.real = true;
    frame = { width: 390, height: 468 };
    await shown([chatelet]);
    expect(place().getAttribute("data-value")).toBe("Zoom 193%");
    const drawnAt = () => place().querySelector("g[transform]")?.getAttribute("transform");
    const chateletStart = drawnAt();
    expect(chateletStart).toContain("scale(");
    cleanup();
    await shown([laDefense]);
    expect(place().getAttribute("data-value")).toBe("Zoom 193%");
    expect(drawnAt()).toBe(chateletStart);
    cleanup();
    frame = { width: 640, height: 246 };
    await shown([chatelet]);
    expect(place().getAttribute("data-value")).toBe("Zoom 246%");
  });

  it("none on the front, none on a 1× reveal; a zoomed reveal labels the lines leaving the clear area, the answer's first, under the fades (061 N4)", async () => {
    await shown([chatelet, laDefense]);
    expect(roundels()).toEqual([]);
    await tap(dotAt("Les Halles"));
    expect(place().getAttribute("data-value")).toBe("Zoom 1600%");
    const drawn = roundels();
    const own = ["1", "4", "7", "11", "14"];
    expect(drawn.length).toBeGreaterThan(0);
    // The answer's lines first (payload order), then the others.
    const firstOther = drawn.findIndex((line) => !own.includes(line!));
    if (firstOther >= 0) for (const line of drawn.slice(firstOther)) expect(own).not.toContain(line);
    // In the map's SVG, under the fades' masks: the mask is the last layer (spec 061 N4).
    const layer = screen.getAllByTestId("study.place.roundel")[0]!.closest("svg")!;
    expect(layer).toBe(place());
    expect(layer.closest(".map-fade-x")!.parentElement!.classList.contains("map-fade-y")).toBe(true);
    // A badge's width from the answer's ring.
    const answer = screen.getByTestId("study.place.answer").querySelector("circle")!;
    const c = { x: Number(answer.getAttribute("cx")), y: Number(answer.getAttribute("cy")) };
    for (const el of screen.getAllByTestId("study.place.roundel")) {
      const r = el.querySelector("rect")!;
      const [x, y, w, h] = ["x", "y", "width", "height"].map((k) => Number(r.getAttribute(k))) as [
        number,
        number,
        number,
        number,
      ];
      const d = Math.hypot(Math.max(x - c.x, 0, c.x - x - w), Math.max(y - c.y, 0, c.y - y - h));
      expect(d).toBeGreaterThanOrEqual(33);
    }
    // The next card (a right answer at 1×) has none.
    await fireEvent.click(screen.getByTestId("study.rate.good"));
    await settle();
    expect(roundels()).toEqual([]);
    await tap(dotAt("La Défense"));
    expect(place().getAttribute("data-value")).toBe("Zoom 100%");
    expect(roundels()).toEqual([]);
  });

  it("placed once, on the settled framing: not on the animation's frames, nor again after", async () => {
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
    const placed = vi.mocked(placeMap.revealRoundels);
    placed.mockClear();
    await shown([chatelet]);
    await tap(dotAt("Les Halles"));
    for (let i = 0; i < 20 && frames.length > 0; i++) await runFrames(16);
    expect(frames).toHaveLength(0);
    expect(roundels().length).toBeGreaterThan(0);
    // The pointer over the frozen map, a re-measure: the roundels stay where they were placed.
    await fireEvent.pointerMove(place(), { ...pointer, clientX: 200, clientY: 230 });
    await settle();
    expect(placed).toHaveBeenCalledTimes(1);
  });
});

// Spec 061: one stage for every map card: the name over its roundels 16 px apart, 24 px above the map, bottom-aligned
// in the title box (N10, AC 10); the result line 24 px under it (AC 3), the answer itself (`study.back`); no slot moves
// on reveal (ACs 5, 12).
describe("the map card's stage (spec 061)", () => {
  it("title box (name row, badge row), map, answer box (result); the same slots on both faces", async () => {
    await shown([chatelet]);
    const stage = screen.getByTestId("study.front");
    expect(stage.classList.contains("grid-rows-map-card")).toBe(true);
    expect(stage.classList.contains("content-center-safe")).toBe(true);
    expect(stage.classList.contains("pb-4")).toBe(true);
    // 6 px over the title box (N12 amended): bar ink → name ink 43 on a 390 × 844 phone, the map 6 px shorter.
    expect(stage.classList.contains("pt-1.5")).toBe(true);
    // Phone only: the desktop layout (md and up) keeps spec 061 Rev 2's table.
    expect(stage.classList.contains("md:pt-0")).toBe(true);
    const [title, map, answer] = [...stage.children] as HTMLElement[];
    expect(title!.classList.contains("pb-6")).toBe(true);
    expect(title!.classList.contains("justify-end")).toBe(true);
    expect(title!.classList.contains("gap-4")).toBe(true);
    const [nameRow, badgeRow] = [...title!.children] as HTMLElement[];
    expect(nameRow!.classList.contains("h-map-name")).toBe(true);
    expect(nameRow!.contains(screen.getByTestId("study.place.station"))).toBe(true);
    expect(badgeRow!.classList.contains("h-11")).toBe(true);
    expect(badgeRow!.contains(screen.getAllByTestId("study.lines.roundel")[0]!)).toBe(true);
    expect(map!.classList.contains("-mx-6")).toBe(true);
    expect(map!.contains(place())).toBe(true);
    expect(answer!.classList.contains("pt-6")).toBe(true);
    await fireEvent.click(screen.getByTestId("study.reveal"));
    expect([...stage.children]).toEqual([title, map, answer]);
    expect([...title!.children]).toEqual([nameRow, badgeRow]);
    expect(screen.getByTestId("study.back").parentElement).toBe(answer);
  });
});

// Spec 064: the hidden face names one line and only whether there are others; the revealed face names every line.
describe("the badge row (spec 064, ACs 4–6, 8, 11)", () => {
  const roundels = (root: ParentNode = document) =>
    [...root.querySelectorAll('[data-testid="study.lines.roundel"]')].map((el) => el.getAttribute("aria-label"));
  const more = (root: ParentNode = document) => root.querySelector('[data-testid="study.lines.more"]');

  it("hidden Châtelet: roundel 1 and a receded, unringed '+' labelled 'and other lines', no other line or count", async () => {
    await shown([chatelet]);
    expect(roundels()).toEqual(["1"]);
    const mark = more()!;
    expect(mark.getAttribute("aria-label")).toBe("and other lines");
    expect(mark.textContent?.trim()).toBe("+");
    expect(mark.classList).toContain("text-ink-receded");
    expect(mark.querySelector("svg")).toBeNull();
    const row = screen.getByRole("group", { name: "Lines" });
    expect(row.textContent?.replace(/\s+/g, "")).toBe("11+");
  });

  it("hidden La Défense (line 1 only): one roundel, no mark", async () => {
    await shown([laDefense]);
    expect(roundels()).toEqual(["1"]);
    expect(more()).toBeNull();
  });

  it("revealed Châtelet: the five lines in order, no mark; the hidden row fades out without ids", async () => {
    await shown([chatelet]);
    await fireEvent.click(screen.getByTestId("study.reveal"));
    await settle();
    expect(roundels()).toEqual(["1", "4", "7", "11", "14"]);
    expect(more()).toBeNull();
    const fading = screen.getByRole("group", { name: "Lines" }).querySelector('[aria-hidden="true"]')!;
    expect(fading.classList).toContain("animate-fade-out");
  });

  it("revealed La Défense: the same single roundel, nothing animates", async () => {
    await shown([laDefense]);
    await fireEvent.click(screen.getByTestId("study.reveal"));
    await settle();
    expect(roundels()).toEqual(["1"]);
    const row = screen.getByRole("group", { name: "Lines" });
    expect(row.querySelector(".animate-fade-in, .animate-fade-out")).toBeNull();
  });

  it("the past card (038) shows the revealed row", async () => {
    const { queues } = await shown([chatelet, laDefense]);
    await tap(dotAt("Châtelet"));
    // The rated card as the API returns it is what the past card shows.
    queues.review.push({ ...chatelet, state: "learning", last_review: "2026-12-14T09:00:00Z" });
    await fireEvent.click(screen.getByTestId("study.rate.again"));
    await settle();
    await press("b");
    const past = screen.getByTestId("study.pastCard");
    expect(roundels(past)).toEqual(["1", "4", "7", "11", "14"]);
    expect(more(past)).toBeNull();
  });
});
