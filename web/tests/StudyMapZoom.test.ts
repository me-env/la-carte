// Station map cards on the network's map in Study (spec 052 ACs 5–10, 12): the 051 map started on the card's 049
// window with the target, names and roundels; pan and zoom while hidden, never revealing; a tap reveals without moving
// the map; frozen once revealed; the next card starts on its own window; 049's map until the network map is there.
// Driven through the real store and a fake api on 052a's fixtures; the map's frame is stubbed at 340 × 340 px (jsdom
// has no layout), so marks sit where `lib/placeMap.ts` puts them.
import { cleanup, fireEvent, render, screen } from "@testing-library/svelte";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import Study from "../src/components/Study.svelte";
import { ApiError } from "../src/lib/api";
import * as placeMap from "../src/lib/placeMap";
import type { Card } from "../src/lib/types";
import { settle, studyStore, withoutZoom } from "./fakes";
import chateletMap from "./fixtures/station-map/chatelet-map.json";
import laDefenseMap from "./fixtures/station-map/la-defense-map.json";

// The real module, with `mapCardLabels` counted (spec 065 AC 10: laid out on a bucket change only, never on a pan).
vi.mock("../src/lib/placeMap", async (actual) => {
  const real = await actual<typeof import("../src/lib/placeMap")>();
  return { ...real, mapCardLabels: vi.fn(real.mapCardLabels) };
});

const chatelet = chateletMap as unknown as Card;
const laDefense = { ...(laDefenseMap as unknown as Card), id: "la-defense" };
const side = 340;
/** The frame's width: the map card's frame is the stage's width (spec 061); 340 keeps 049's square numbers. */
let width = side;
/** The frame's height: the map card's height, 340 unless a test sets a short desktop stage's. */
let height = side;

beforeEach(() => {
  width = side;
  height = side;
  const real = Element.prototype.getBoundingClientRect;
  vi.spyOn(Element.prototype, "getBoundingClientRect").mockImplementation(function (this: Element) {
    if (this.getAttribute("data-testid") !== "study.map" || this.tagName !== "svg") return real.call(this);
    return { x: 0, y: 0, left: 0, top: 0, width, height, right: width, bottom: height, toJSON() {} };
  });
  // Reduce Motion: the key zoom jumps instead of animating, the roundels go at once.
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

const map = () => screen.getByTestId("study.map");
const zoom = () => map().getAttribute("data-value");
const target = () => {
  const c = screen.getByTestId("study.map.target");
  return { x: Number(c.getAttribute("cx")), y: Number(c.getAttribute("cy")) };
};
const texts = (id: string) => screen.queryAllByTestId(id).map((el) => el.textContent?.trim());
const pointer = { pointerId: 1, button: 0, isPrimary: true };
async function drag(from: { x: number; y: number }, by: { x: number; y: number }) {
  await fireEvent.pointerDown(map(), { ...pointer, clientX: from.x, clientY: from.y });
  await fireEvent.pointerMove(map(), { ...pointer, clientX: from.x + by.x, clientY: from.y + by.y });
  await fireEvent.pointerUp(map(), { ...pointer, clientX: from.x + by.x, clientY: from.y + by.y });
  await fireEvent.click(map(), { detail: 1 });
}
async function tap(p: { x: number; y: number }) {
  await drag(p, { x: 0, y: 0 });
}
const wheel = async (deltaY: number) => {
  map().dispatchEvent(new WheelEvent("wheel", { deltaY, clientX: 170, clientY: 170, bubbles: true, cancelable: true }));
  await settle();
};
const press = async (key: string) => {
  await fireEvent(window, new KeyboardEvent("keydown", { key, bubbles: true }));
  await fireEvent(window, new KeyboardEvent("keyup", { key, bubbles: true }));
};

describe("a hidden station map card on the network's map (AC 5)", () => {
  it("is the 051 map in 049's square, at the start framing, with the target, names and roundels", async () => {
    await shown([chatelet]);
    expect(map().tagName).toBe("svg");
    expect(map().closest(".grid-rows-map-card")).not.toBeNull();
    expect(map().getAttribute("aria-label")).toMatch(/^Map around the hidden station\. Lines 1, 4, 7, 11, 14\. /);
    expect(zoom()).toBe("Zoom 936%");
    // The target centred in the frame; the offered names beside their dots; no name for the target.
    expect(target()).toEqual({ x: 170, y: 170 });
    expect(texts("study.map.label")).toEqual([
      "Hôtel de Ville",
      "Pont Neuf",
      "Cité",
      "Les Halles",
      "Louvre–Rivoli",
      "Pont Marie",
      "Pyramides",
    ]);
    const drawn = [...map().querySelectorAll("text")].filter((el) => !el.closest(".invisible"));
    expect(drawn.map((el) => el.textContent).join(" ")).not.toContain("Châtelet");
    // Spec 057 N11, N12: the served lines first (14 no longer lost to a projection), then 3 and 10.
    expect(texts("study.map.roundel")).toEqual(["1", "4", "7", "11", "14", "3", "10"]);
    expect(screen.getByTestId("study.map.answer").textContent).toContain("?");
    expect(screen.queryByTestId("study.back")).toBeNull();
  });

  it("La Défense starts at about 4.5×, its target inside the frame", async () => {
    await shown([laDefense]);
    expect(zoom()).toBe("Zoom 449%");
    const t = target();
    expect(t.x > 13 && t.x < side - 13 && t.y > 13 && t.y < side - 13).toBe(true);
    expect(texts("study.map.label")).toEqual(["Pont de Neuilly"]);
  });
});

describe("pan and zoom while hidden (ACs 6, 7)", () => {
  it("the wheel and - zoom out to 100% and no lower; + and = zoom in to 1600%", async () => {
    await shown([chatelet]);
    for (let i = 0; i < 12; i++) await wheel(200);
    expect(zoom()).toBe("Zoom 100%");
    await press("-");
    expect(zoom()).toBe("Zoom 100%");
    await press("+");
    expect(zoom()).toBe("Zoom 200%");
    for (const key of ["=", "=", "=", "="]) await press(key);
    expect(zoom()).toBe("Zoom 1600%");
  });

  it("a drag moves the target with the pointer, reveals and sends nothing; the roundels go for good", async () => {
    const { store, api } = await shown([chatelet]);
    await drag({ x: 100, y: 100 }, { x: 30, y: -20 });
    expect(target()).toEqual({ x: 200, y: 150 });
    expect([store.isRevealed, store.isReportMenuShown]).toEqual([false, false]);
    expect(api.review).not.toHaveBeenCalled();
    expect(screen.queryByTestId("study.map.roundel")).toBeNull();
    // Back at the start framing, they stay gone.
    await drag({ x: 100, y: 100 }, { x: -30, y: 20 });
    expect(target()).toEqual({ x: 170, y: 170 });
    expect(screen.queryByTestId("study.map.roundel")).toBeNull();
  });

  it("a pinch never reveals; below 3× no names are drawn", async () => {
    const { store } = await shown([chatelet]);
    await fireEvent.pointerDown(map(), { ...pointer, clientX: 100, clientY: 170 });
    await fireEvent.pointerDown(map(), { ...pointer, pointerId: 2, clientX: 240, clientY: 170 });
    await fireEvent.pointerMove(map(), { ...pointer, pointerId: 2, clientX: 110, clientY: 170 });
    await fireEvent.pointerUp(map(), { ...pointer, pointerId: 2, clientX: 110, clientY: 170 });
    await fireEvent.pointerUp(map(), { ...pointer, clientX: 100, clientY: 170 });
    await fireEvent.click(map(), { detail: 1 });
    expect(store.isRevealed).toBe(false);
    expect(Number(zoom()!.match(/\d+/)![0])).toBeLessThan(300);
    expect(screen.queryByTestId("study.map.label")).toBeNull();
    expect(screen.queryByTestId("study.map.roundel")).toBeNull();
    expect(screen.getByTestId("study.map.target")).toBeTruthy();
  });
});

describe("reveal and the revealed map (ACs 8, 9)", () => {
  it("a tap anywhere on the map reveals; the map doesn't move", async () => {
    const { store } = await shown([chatelet]);
    await drag({ x: 100, y: 100 }, { x: 30, y: 0 });
    await wheel(100);
    const [before, value] = [target(), zoom()];
    await tap({ x: 20, y: 300 });
    expect(store.isRevealed).toBe(true);
    expect(screen.getByTestId("study.back").textContent?.trim()).toBe("Châtelet");
    expect([target(), zoom()]).toEqual([before, value]);
    // Still no name for the target on the map.
    expect(texts("study.map.label")).not.toContain("Châtelet");
  });

  it("a double-click on the hidden map reveals only", async () => {
    const { store } = await shown([chatelet]);
    await tap({ x: 50, y: 50 });
    await fireEvent.pointerDown(map(), { ...pointer, clientX: 50, clientY: 50 });
    await fireEvent.pointerUp(map(), { ...pointer, clientX: 50, clientY: 50 });
    await fireEvent.click(map(), { detail: 2 });
    await fireEvent.dblClick(map());
    expect([store.isRevealed, store.isReportMenuShown]).toEqual([true, false]);
  });

  it("revealed: the wheel, keys and a drag change nothing; a double-click opens the quick report (050)", async () => {
    const { store } = await shown([chatelet]);
    await press(" ");
    expect(store.isRevealed).toBe(true);
    const [before, value] = [target(), zoom()];
    await wheel(300);
    await press("-");
    await drag({ x: 100, y: 100 }, { x: 40, y: 0 });
    expect([target(), zoom()]).toEqual([before, value]);
    await fireEvent.click(map(), { detail: 2 });
    await fireEvent.dblClick(map());
    expect([store.isReportMenuShown, store.isQuickReport]).toEqual([true, true]);
  });

  it("a right-click on the hidden map opens the Study menu and reveals nothing", async () => {
    const { store } = await shown([chatelet]);
    await fireEvent.pointerDown(map(), { ...pointer, button: 2, clientX: 50, clientY: 50 });
    await fireEvent.contextMenu(map(), { clientX: 50, clientY: 50 });
    await fireEvent.pointerUp(map(), { ...pointer, button: 2, clientX: 50, clientY: 50 });
    expect([store.isReportMenuShown, store.isRevealed]).toEqual([true, false]);
  });
});

describe("the next card and the fallback (ACs 10, 12)", () => {
  it("the next map card starts at its own start framing, after zooming out on the previous one", async () => {
    const { store } = await shown([chatelet, laDefense]);
    for (let i = 0; i < 12; i++) await wheel(200);
    expect(zoom()).toBe("Zoom 100%");
    await press(" ");
    store.rate("good");
    await settle();
    expect(store.card?.id).toBe("la-defense");
    expect(zoom()).toBe("Zoom 449%");
    expect(texts("study.map.roundel")).toEqual(["1"]);
  });

  it("shows 049's map while the network map loads, after a failure, and without zoom; it still reveals", async () => {
    const pending = await shown([chatelet], { networkMap: [() => new Promise<never>(() => {}) as never] });
    expect(map().getAttribute("data-value")).toBeNull();
    expect(screen.queryByTestId("study.map.target")).toBeNull();
    await fireEvent.click(screen.getByTestId("study.card"), { detail: 1 });
    expect(pending.store.isRevealed).toBe(true);
    cleanup();

    await shown([chatelet], { networkMap: [new ApiError("offline")] });
    expect(screen.queryByTestId("study.map.target")).toBeNull();
    expect(screen.queryByTestId("study.place.retry")).toBeNull();
    cleanup();

    const older = await shown([withoutZoom(chatelet)]);
    expect(older.api.networkMap).not.toHaveBeenCalled();
    expect(screen.queryByTestId("study.map.target")).toBeNull();
    expect(map().getAttribute("viewBox")).toBe("0 0 340 340");
  });
});

describe("the map card's fade (spec 057 AC 6, design notes N3, N7; spec 061)", () => {
  it.each([
    [340, 340],
    [402, 340],
    [640, 259],
  ])(
    "%d × %d: no box; everything drawn fades over 40 px of screen through two nested masks, the last layer (N14, spec 061 N4)",
    async (frameWidth, frameHeight) => {
      width = frameWidth;
      height = frameHeight;
      await shown([chatelet]);
      const square = map().parentElement!;
      expect(square.getAttribute("class")).not.toMatch(/\b(border|rounded|overflow)[\w-]*\b/);
      // Every layer but the landmarks in its own pair of nested masks (spec 066 decision 8): v around h.
      const vertical = map().querySelector("g[mask]")!;
      const horizontal = vertical.querySelector(":scope > g[mask]")!;
      for (const [g, axis] of [
        [vertical, "v"],
        [horizontal, "h"],
      ] as const) {
        const id = g.getAttribute("mask")!.match(/^url\(#(.+)\)$/)![1]!;
        expect(id.endsWith(`-mask-${axis}`)).toBe(true);
        const gradient = map().querySelector(`#${CSS.escape(id.replace(/-mask-/, "-"))}`)!;
        const f = 40 / (axis === "h" ? frameWidth : frameHeight);
        expect(
          [...gradient.querySelectorAll("stop")].map((stop) => [
            Number(stop.getAttribute("offset")),
            Number(stop.getAttribute("stop-opacity")),
          ]),
        ).toEqual([
          [0, 0],
          [f / 2, 0.25],
          [f, 1],
          [1 - f, 1],
          [1 - f / 2, 0.25],
          [1, 0],
        ]);
      }
      const masked = (el: Element) =>
        el.closest('g[mask$="-mask-h)"]')?.parentElement?.closest('g[mask$="-mask-v)"]') != null;
      // Masked: the base (flat water, no shore: N6), the tracks, the dots.
      for (const selector of ["path.fill-map-sea", "path.fill-map-park", "path.stroke-map-road"])
        expect(masked(map().querySelector(selector)!)).toBe(true);
      expect(map().querySelector(".stroke-map-coast")).toBeNull();
      // No base fade (N8) in the square: it never shows the base's ±1.6 edge.
      expect(map().querySelector(".stop-place-paper")).toBeNull();
      // Under the masks too: the target, the names, the roundels (spec 061 N4).
      for (const id of [
        "study.place.stroke",
        "study.place.dot",
        "study.map.target",
        "study.map.label",
        "study.map.roundel",
      ]) {
        expect(screen.getAllByTestId(id).length).toBeGreaterThan(0);
        for (const el of screen.getAllByTestId(id)) expect(masked(el)).toBe(true);
      }
      // The landmarks out of them, at their own opacity (spec 066 decision 8).
      for (const id of ["study.place.landmarkMarker", "study.place.landmark"])
        for (const el of screen.queryAllByTestId(id)) {
          expect(el.closest("[mask]")).toBeNull();
          expect(Number(el.getAttribute("opacity"))).toBeGreaterThanOrEqual(0);
        }
      // 052's start framing is unchanged (AC 5 above): the target centred, at 936 % on a 340 px tall frame, whatever
      // its width.
      expect(target()).toEqual({ x: frameWidth / 2, y: frameHeight / 2 });
      if (frameHeight === 340) expect(zoom()).toBe("Zoom 936%");
    },
  );
});

describe("labels stay put while panning (spec 065)", () => {
  /** Every drawn name and landmark: its text and where it is drawn. */
  const drawnLabels = () =>
    [...map().querySelectorAll('[data-testid="study.map.label"] text, [data-testid="study.place.landmark"]')].map(
      (el) => ({
        text: el.textContent?.trim(),
        x: Number(el.getAttribute("x")),
        y: Number(el.getAttribute("y")),
      }),
    );

  /** The same labels, each moved by exactly the pan (± 0.5 px). */
  const expectMoved = (
    now: ReturnType<typeof drawnLabels>,
    before: ReturnType<typeof drawnLabels>,
    dx: number,
    dy: number,
  ) => {
    expect(now.map((l) => l.text)).toEqual(before.map((l) => l.text));
    now.forEach((l, i) => {
      expect(Math.abs(l.x - before[i]!.x - dx)).toBeLessThanOrEqual(0.5);
      expect(Math.abs(l.y - before[i]!.y - dy)).toBeLessThanOrEqual(0.5);
    });
  };

  it("panning the target to each edge moves every label with it, same names and sides, laid out once (AC 2, 4, 10)", async () => {
    const layouts = vi.mocked(placeMap.mapCardLabels);
    await shown([chatelet]);
    const start = drawnLabels();
    expect(start.length).toBeGreaterThan(0);
    const calls = layouts.mock.calls.length;
    // Target to the right, left, bottom and top edges, each time from the start framing.
    for (const [dx, dy] of [
      [150, 0],
      [-150, 0],
      [0, 150],
      [0, -150],
    ] as const) {
      await drag({ x: 170, y: 170 }, { x: dx, y: dy });
      expect(target().x).toBeCloseTo(170 + dx, 6);
      expect(target().y).toBeCloseTo(170 + dy, 6);
      expectMoved(drawnLabels(), start, dx, dy);
      await drag({ x: 170, y: 170 }, { x: -dx, y: -dy });
    }
    expectMoved(drawnLabels(), start, 0, 0);
    expect(layouts.mock.calls.length).toBe(calls);
  });
});
