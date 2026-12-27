// Location cards in Study (spec 056 ACs 11–20, 23, 24): the name over an unlabelled map at the card's start, a tap
// that drops the pin (tint) and confirms it, pan and zoom, the revealed states, and the name card's marker. Driven
// through the real store and a fake api on 056a's fixtures; the map's frame is stubbed at 342 × 470 px (jsdom has no
// layout), so points sit where `lib/geoMap.ts` puts them.
import { cleanup, fireEvent, render, screen } from "@testing-library/svelte";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import Study from "../src/components/Study.svelte";
import { ApiError } from "../src/lib/api";
import { CANCEL_MS, cancelFrames } from "../src/lib/inhale";
import { kmPerUnit, project, startViewport } from "../src/lib/geoMap";
import { toScreen, type Viewport } from "../src/lib/placeMap";
import type { AreaMap, Card } from "../src/lib/types";
import { settle, studyStore } from "./fakes";
import cardsJson from "./fixtures/geo/cards.json";
import franceJson from "./fixtures/geo/france.json";
import parisJson from "./fixtures/geo/paris.json";
import worldJson from "./fixtures/geo/world.json";

const [lyon, brest, eiffel, arc, tokyo] = cardsJson as unknown as Card[];
const france = franceJson as AreaMap;
const paris = parisJson as AreaMap;
const world = worldJson as AreaMap;
const frame = { width: 342, height: 470 };

let now = Date.parse("2026-12-16T09:00:00Z");
beforeEach(() => {
  vi.spyOn(Date, "now").mockImplementation(() => now);
  const real = Element.prototype.getBoundingClientRect;
  vi.spyOn(Element.prototype, "getBoundingClientRect").mockImplementation(function (this: Element) {
    if (this.getAttribute("data-testid") !== "study.geo") return real.call(this);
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

const geoMap = () => screen.getByTestId("study.geo");
const pointer = { pointerId: 1, button: 0, isPrimary: true };
async function tap(p: { x: number; y: number }) {
  await fireEvent.pointerDown(geoMap(), { ...pointer, clientX: p.x, clientY: p.y });
  await fireEvent.pointerUp(geoMap(), { ...pointer, clientX: p.x, clientY: p.y });
  await fireEvent.click(geoMap(), { detail: 1 });
}
const press = async (key: string) => {
  await fireEvent(window, new KeyboardEvent("keydown", { key, bubbles: true }));
  await fireEvent(window, new KeyboardEvent("keyup", { key, bubbles: true }));
};
/** Whether the text is anywhere in the page: its text or any attribute (labels included). */
const inPage = (text: string) =>
  document.body.textContent!.includes(text) ||
  [...document.querySelectorAll("*")].some((el) => [...el.attributes].some((a) => a.value.includes(text)));
const tinted = () => document.querySelector(".place-pending") !== null;
const svgTexts = () => [...geoMap().querySelectorAll("text")].map((el) => el.textContent?.trim() ?? "");
const centre = (el: HTMLElement) => {
  const circle = el.querySelector("circle")!;
  return { x: Number(circle.getAttribute("cx")), y: Number(circle.getAttribute("cy")) };
};
/** Where the card's place is drawn at its start view, and a point `eastKm` / `southKm` from it. */
function startPoint(card: Card, map: AreaMap, eastKm = 0, southKm = 0, view?: Viewport) {
  const p = project(map, card.geo!);
  const at = { x: p.x + eastKm / kmPerUnit(map), y: p.y + southKm / kmPerUnit(map) };
  return toScreen(view ?? startViewport(card.geo!.start, map.max_zoom), frame, at);
}

describe("a hidden place card (AC 11)", () => {
  it("shows the name above the map at the card's start, with no text and no marker", async () => {
    await shown([lyon!]);
    expect(screen.getByTestId("study.geo.name").textContent?.trim()).toBe("Lyon");
    expect(geoMap().getAttribute("aria-label")).toBe("Map of France");
    expect(geoMap().getAttribute("data-value")).toBe("Zoom 299%");
    expect(svgTexts()).toEqual([]);
    for (const id of ["study.geo.marker", "study.geo.pin", "study.geo.answer", "study.back"]) {
      expect(screen.queryByTestId(id)).toBeNull();
    }
    // No sea fill (design notes revision 2): the coast (one path per land mass), the land in the paper over it,
    // borders, rivers, lakes.
    expect(geoMap().querySelector("rect")).toBeNull();
    expect(geoMap().querySelectorAll("path.stroke-map-coast.fill-transparent")).toHaveLength(france.land.length);
    expect(geoMap().querySelectorAll("path.fill-place-paper")).toHaveLength(france.land.length);
    expect(geoMap().querySelector("path.stroke-map-border")).not.toBeNull();
    expect(geoMap().querySelector("path.stroke-map-river")).not.toBeNull();
    expect(geoMap().querySelector("path.fill-map-sea.stroke-map-coast")).not.toBeNull();
    expect(screen.getByTestId("study.reveal")).toBeTruthy();
  });

  it("a click off the map reveals nothing", async () => {
    const { store } = await shown([lyon!]);
    await fireEvent.click(screen.getByTestId("study.card"), { detail: 1 });
    expect(store.isRevealed).toBe(false);
  });

  it("shows a spinner while the map loads, no sea", async () => {
    await shown([lyon!], { areaMap: [() => new Promise<never>(() => {}) as never] });
    expect(screen.getByTestId("study.geo.loading")).toBeTruthy();
    expect(screen.queryByTestId("study.geo")).toBeNull();
  });

  it("on failure an error line and Try again, which refetches", async () => {
    let fail = true;
    const { api } = await shown([lyon!], { areaMap: [() => (fail ? new ApiError("offline") : france)] });
    expect(screen.getByText("Couldn't load the map.")).toBeTruthy();
    fail = false;
    await fireEvent.click(screen.getByTestId("study.geo.retry"));
    await settle();
    expect(api.areaMap).toHaveBeenCalledTimes(2);
    expect(geoMap()).toBeTruthy();
  });
});

describe("zoom and pan (AC 12)", () => {
  it("+ and - zoom at the centre, a drag pans, a pinch zooms; none drops a pin", async () => {
    const { store } = await shown([lyon!]);
    await press("+");
    expect(geoMap().getAttribute("data-value")).toBe("Zoom 598%");
    await press("-");
    await press("-");
    expect(geoMap().getAttribute("data-value")).toBe("Zoom 150%");
    await fireEvent.pointerDown(geoMap(), { ...pointer, clientX: 100, clientY: 300 });
    await fireEvent.pointerMove(geoMap(), { ...pointer, clientX: 130, clientY: 300 });
    await fireEvent.pointerUp(geoMap(), { ...pointer, clientX: 130, clientY: 300 });
    await fireEvent.pointerDown(geoMap(), { ...pointer, clientX: 100, clientY: 200 });
    await fireEvent.pointerDown(geoMap(), { ...pointer, pointerId: 2, clientX: 200, clientY: 200 });
    await fireEvent.pointerMove(geoMap(), { ...pointer, pointerId: 2, clientX: 300, clientY: 200 });
    await fireEvent.pointerUp(geoMap(), { ...pointer, pointerId: 2, clientX: 300, clientY: 200 });
    await fireEvent.pointerUp(geoMap(), { ...pointer, clientX: 100, clientY: 200 });
    expect(geoMap().getAttribute("data-value")).toBe("Zoom 299%");
    expect(store.geoPin).toBeNull();
  });

  it("the wheel zooms out no further than 1× and in no further than the map's max", async () => {
    await shown([tokyo!]);
    await fireEvent.wheel(geoMap(), { deltaY: 5000, clientX: 100, clientY: 100 });
    expect(geoMap().getAttribute("data-value")).toBe("Zoom 100%");
    await fireEvent.wheel(geoMap(), { deltaY: -50000, clientX: 100, clientY: 100 });
    expect(geoMap().getAttribute("data-value")).toBe("Zoom 12800%");
  });
});

describe("the pin (ACs 13, 14)", () => {
  it("a tap drops it at the tap: its unit point in data-x / data-y, the tint on, nothing sent", async () => {
    const { store, api } = await shown([lyon!]);
    const at = startPoint(lyon!, france, 40, 0);
    await tap(at);
    const pin = screen.getByTestId("study.geo.pin");
    expect(pin.getAttribute("aria-label")).toBe("Your pin");
    expect(centre(pin).x).toBeCloseTo(at.x, 6);
    expect(centre(pin).y).toBeCloseTo(at.y, 6);
    expect(Number(pin.getAttribute("data-x"))).toBeCloseTo(store.geoPin!.x, 9);
    expect(tinted()).toBe(true);
    expect([store.isRevealed, api.review.mock.calls.length]).toEqual([false, 0]);
    await tap({ x: 20, y: 20 });
    expect(centre(screen.getByTestId("study.geo.pin"))).toEqual({ x: 20, y: 20 });
    // The old pin fades out where it was: no test id, hidden from assistive tech.
    const leaving = geoMap().querySelector("g.animate-fade-out")!;
    expect(leaving.getAttribute("aria-hidden")).toBe("true");
    expect(centre(leaving as HTMLElement).x).toBeCloseTo(at.x, 6);
  });

  it("a quick double tap on the pin does nothing; a tap after 0.3 s confirms it", async () => {
    const { store } = await shown([lyon!]);
    const at = startPoint(lyon!, france, 40, 0);
    await tap(at);
    now += 100;
    await tap({ x: at.x + 10, y: at.y });
    expect([store.isRevealed, screen.queryAllByTestId("study.geo.pin").length]).toEqual([false, 1]);
    now += 300;
    await tap({ x: at.x + 10, y: at.y });
    expect(store.isRevealed).toBe(true);
  });

  it("a press on the map never places the page's caret (WebKit then lagged ~350 ms a frame)", async () => {
    await shown([lyon!]);
    expect(await fireEvent.mouseDown(geoMap(), { button: 0, clientX: 100, clientY: 100 })).toBe(false);
  });

  it("a long press (right-click) drops no pin", async () => {
    const { store } = await shown([lyon!]);
    await fireEvent.pointerDown(geoMap(), { ...pointer, clientX: 100, clientY: 100 });
    await fireEvent.contextMenu(geoMap());
    await fireEvent.pointerUp(geoMap(), { ...pointer, clientX: 100, clientY: 100 });
    expect(store.geoPin).toBeNull();
  });
});

describe("Pending: Inhale (056 design notes)", () => {
  /** The app root Study holds, and the pin's box on screen (jsdom has no layout): 16 px with its halo… 22 px. */
  function withApp() {
    const app = document.createElement("div");
    app.id = "app";
    document.body.append(app);
    const map = vi.mocked(Element.prototype.getBoundingClientRect).getMockImplementation()!;
    vi.mocked(Element.prototype.getBoundingClientRect).mockImplementation(function (this: Element) {
      const id = this.getAttribute("data-testid");
      if (id !== "study.geo.pin") return map.call(this);
      const c = centre(this as HTMLElement);
      return {
        x: c.x - 11,
        y: c.y - 11,
        left: c.x - 11,
        top: c.y - 11,
        width: 22,
        height: 22,
        right: c.x + 11,
        bottom: c.y + 11,
        toJSON() {},
      };
    });
    return app;
  }
  afterEach(() => document.getElementById("app")?.remove());
  const anchor = (app: HTMLElement) => ({
    x: parseFloat(app.style.getPropertyValue("--inhale-x")),
    y: parseFloat(app.style.getPropertyValue("--inhale-y")),
  });

  it("a dropped pin holds the app root about the pin; a moved pin re-targets it; confirming lets it go", async () => {
    const app = withApp();
    await shown([lyon!]);
    expect(app.classList.contains("inhale")).toBe(false);
    const at = startPoint(lyon!, france, 40, 0);
    await tap(at);
    await settle();
    expect(app.classList.contains("inhale")).toBe(true);
    expect(anchor(app).x).toBeCloseTo(at.x, 6);
    expect(anchor(app).y).toBeCloseTo(at.y, 6);
    // The ring around the held pin: in its own svg on its own layer, not in the map's (WebKit re-rendered the whole
    // map every breath frame).
    expect(geoMap().querySelector(".inhale-ring")).toBeNull();
    const ring = document.querySelector("circle.inhale-ring")!;
    expect(ring.closest("svg")!.classList.contains("will-change-transform")).toBe(true);
    expect([Number(ring.getAttribute("r")), Number(ring.getAttribute("cx"))]).toEqual([17, at.x]);
    await tap({ x: 20, y: 30 });
    await settle();
    expect(anchor(app)).toEqual({ x: 20, y: 30 });
    now += 400;
    await tap({ x: 20, y: 30 });
    expect(app.classList.contains("inhale")).toBe(false);
    await vi.waitFor(() => expect(document.querySelector("circle.inhale-ring")).toBeNull());
  });

  it("a pan carries the pin; the anchor follows once the gesture ends, not during it", async () => {
    const app = withApp();
    await shown([lyon!]);
    await tap({ x: 100, y: 200 });
    await settle();
    await fireEvent.pointerDown(geoMap(), { ...pointer, clientX: 150, clientY: 150 });
    await fireEvent.pointerMove(geoMap(), { ...pointer, clientX: 130, clientY: 140 });
    await new Promise((resolve) => setTimeout(resolve, 0));
    expect(anchor(app).x).toBeCloseTo(100, 6);
    await fireEvent.pointerUp(geoMap(), { ...pointer, clientX: 130, clientY: 140 });
    await new Promise((resolve) => setTimeout(resolve, 0));
    expect(anchor(app).x).toBeCloseTo(80, 6);
    expect(anchor(app).y).toBeCloseTo(190, 6);
  });

  it("a tap on the held (scaled) screen lands on the map point under the finger", async () => {
    await shown([lyon!]);
    // The map's box on screen at 0.963 about its top-left corner.
    vi.mocked(Element.prototype.getBoundingClientRect).mockImplementation(() => {
      const [width, height] = [frame.width * 0.963, frame.height * 0.963];
      return { x: 0, y: 0, left: 0, top: 0, width, height, right: width, bottom: height, toJSON() {} };
    });
    await tap({ x: 96.3, y: 192.6 });
    expect(centre(screen.getByTestId("study.geo.pin")).x).toBeCloseTo(100, 6);
    expect(centre(screen.getByTestId("study.geo.pin")).y).toBeCloseTo(200, 6);
  });

  it("leaving the screen cancels the hold", async () => {
    const app = withApp();
    await shown([lyon!]);
    await tap({ x: 100, y: 200 });
    await settle();
    expect(app.classList.contains("inhale")).toBe(true);
    cleanup();
    expect(app.classList.contains("inhale")).toBe(false);
  });

  it("going back from a held pick cancels the hold: eased back, no confirm haptic", async () => {
    const app = withApp();
    const { store } = await shown([lyon!, tokyo!]);
    const at = startPoint(lyon!, france, 0, 0);
    await tap(at);
    now += 400;
    await tap(at);
    await fireEvent.click(screen.getByTestId("study.rate.good"));
    await settle();
    // Tokyo is up: hold its pick with motion on, the held look read from the root's computed style.
    vi.stubGlobal("matchMedia", () => ({ matches: false, addEventListener() {}, removeEventListener() {} }));
    const held = { scale: "0.963", radius: "55px", rim: "transparent" };
    const real = window.getComputedStyle.bind(window);
    vi.spyOn(window, "getComputedStyle").mockImplementation((el) =>
      el === app
        ? ({ scale: held.scale, borderTopLeftRadius: held.radius, outlineColor: held.rim } as CSSStyleDeclaration)
        : real(el),
    );
    const animate = vi.fn(() => ({ finished: new Promise(() => {}), cancel() {} }) as unknown as Animation);
    app.animate = animate;
    const vibrate = vi.fn();
    Object.defineProperty(navigator, "vibrate", { value: vibrate, configurable: true });
    await tap({ x: 100, y: 200 });
    await settle();
    expect(app.classList.contains("inhale")).toBe(true);
    store.back();
    await settle();
    expect(app.classList.contains("inhale")).toBe(false);
    expect(animate).toHaveBeenCalledWith(cancelFrames(held), { duration: CANCEL_MS, easing: "ease-in-out" });
    expect(vibrate).not.toHaveBeenCalledWith(18);
    Reflect.deleteProperty(navigator, "vibrate");
  });
});

describe("revealed (ACs 15–17, 20)", () => {
  async function confirmed(card: Card, map: AreaMap, eastKm: number, southKm: number) {
    const setup = await shown([card, tokyo!]);
    const at = startPoint(card, map, eastKm, southKm);
    await tap(at);
    now += 400;
    await tap(at);
    expect(setup.store.isRevealed).toBe(true);
    return setup;
  }
  const result = () => screen.getByTestId("study.geo.result").textContent;

  it("right on Lyon: the ring named Lyon, 'Right', no pick, the tint off, the map frozen", async () => {
    const { store } = await confirmed(lyon!, france, 0, 0);
    expect(screen.getByTestId("study.geo.answer").getAttribute("aria-label")).toBe("Lyon");
    expect(svgTexts()).toContain("Lyon");
    expect(result()).toBe("Right");
    expect(screen.queryByTestId("study.geo.pick")).toBeNull();
    expect(screen.queryByTestId("study.geo.pin")).toBeNull();
    expect(geoMap().querySelector("g.animate-fade-out[aria-hidden='true']")).not.toBeNull();
    expect(tinted()).toBe(false);
    const [zoom, pin] = [geoMap().getAttribute("data-value"), store.geoPin];
    await press("+");
    await tap({ x: 30, y: 30 });
    expect([geoMap().getAttribute("data-value"), store.geoPin]).toEqual([zoom, pin]);
  });

  it("≈ 40 km off: 'Close · 39 km away', the pick and the answer framed inside the map", async () => {
    await confirmed(lyon!, france, 30, 25);
    expect(result()).toBe("Close · 39 km away");
    for (const id of ["study.geo.pick", "study.geo.answer"]) {
      const c = centre(screen.getByTestId(id));
      expect(c.x).toBeGreaterThanOrEqual(44 - 1e-6);
      expect(c.x).toBeLessThanOrEqual(frame.width - 44 + 1e-6);
      expect(c.y).toBeGreaterThanOrEqual(64 - 1e-6);
      expect(c.y).toBeLessThanOrEqual(frame.height - 64 + 1e-6);
    }
    expect(screen.getByTestId("study.geo.pick").getAttribute("aria-label")).toBe("Your pin");
  });

  it("the reveal never zooms in past the start zoom, whatever the zoom reached while hidden (decision 9)", async () => {
    await shown([lyon!]);
    await press("+");
    await press("+");
    expect(geoMap().getAttribute("data-value")).toBe("Zoom 1196%");
    const start = lyon!.geo!.start;
    const zoomed = { zoom: 4 / start.half_width, center: { x: start.x, y: start.y } };
    const at = startPoint(lyon!, france, 30, 25, zoomed);
    await tap(at);
    now += 400;
    await tap(at);
    expect(result()).toBe("Close · 39 km away");
    expect(geoMap().getAttribute("data-value")).toBe("Zoom 299%");
  });

  it("≈ 150 km off: '149 km away'", async () => {
    await confirmed(lyon!, france, 110, -100);
    expect(result()).toBe("149 km away");
    expect(screen.getByTestId("study.geo.pick")).toBeTruthy();
  });

  it("Show answer without a pin: the answer framed and named, the result empty", async () => {
    await shown([lyon!]);
    await fireEvent.click(screen.getByTestId("study.reveal"));
    expect(screen.getByTestId("study.geo.answer").getAttribute("aria-label")).toBe("Lyon");
    expect(result()).toBe("");
    const c = centre(screen.getByTestId("study.geo.answer"));
    expect(c.x).toBeCloseTo(frame.width / 2, 6);
    expect(c.y).toBeCloseTo(frame.height / 2, 6);
  });

  it("the user's rating is sent; the next card starts at its own start with no pin", async () => {
    const { api } = await confirmed(lyon!, france, 30, 25);
    expect(document.querySelector("[aria-pressed='true'], [aria-checked='true']")).toBeNull();
    await fireEvent.click(screen.getByTestId("study.rate.good"));
    await settle();
    expect(api.review).toHaveBeenCalledWith(lyon!.id, "good");
    expect(geoMap().getAttribute("aria-label")).toBe("World map");
    expect(geoMap().getAttribute("data-value")).toBe("Zoom 1001%");
    expect(screen.queryByTestId("study.geo.pin")).toBeNull();
  });

  it("the world map: 'Right' on Tokyo's point (AC 24)", async () => {
    await shown([tokyo!]);
    const at = startPoint(tokyo!, world);
    expect(geoMap().querySelectorAll("path.fill-place-paper")).toHaveLength(world.land.length);
    await tap(at);
    now += 400;
    await tap(at);
    expect(screen.getByTestId("study.geo.result").textContent).toBe("Right");
  });
});

describe("a name card (ACs 18, 19)", () => {
  it("hidden: the marker at the frame's centre, the name nowhere; pan works, a tap does nothing", async () => {
    const { store } = await shown([brest!]);
    const marker = screen.getByTestId("study.geo.marker");
    expect(marker.getAttribute("aria-label")).toBe("Marked place");
    expect(centre(marker).x).toBeCloseTo(frame.width / 2, 2);
    expect(centre(marker).y).toBeCloseTo(frame.height / 2, 2);
    expect(inPage("Brest")).toBe(false);
    expect(screen.queryByTestId("study.geo.name")).toBeNull();
    await tap({ x: 50, y: 50 });
    expect([store.geoPin, store.isRevealed, tinted()]).toEqual([null, false, false]);
    await fireEvent.pointerDown(geoMap(), { ...pointer, clientX: 100, clientY: 300 });
    await fireEvent.pointerMove(geoMap(), { ...pointer, clientX: 130, clientY: 300 });
    await fireEvent.pointerUp(geoMap(), { ...pointer, clientX: 130, clientY: 300 });
    expect(centre(screen.getByTestId("study.geo.marker")).x).toBeCloseTo(frame.width / 2 + 30, 2);
  });

  it("revealed: Brest once, in the answer row (the ring named for assistive tech), the map frozen, the rating row shown", async () => {
    await shown([brest!]);
    await fireEvent.click(screen.getByTestId("study.reveal"));
    expect(screen.getByTestId("study.geo.answer").getAttribute("aria-label")).toBe("Brest");
    expect(centre(screen.getByTestId("study.geo.answer")).x).toBeCloseTo(frame.width / 2, 2);
    expect(svgTexts()).toEqual([]);
    expect(screen.getByTestId("study.back").textContent?.trim()).toBe("Brest");
    expect(screen.queryByTestId("study.geo.marker")).toBeNull();
    expect(screen.getByTestId("study.rate.good")).toBeTruthy();
    const zoom = geoMap().getAttribute("data-value");
    await press("+");
    expect(geoMap().getAttribute("data-value")).toBe(zoom);
  });
});

describe("the Paris map (AC 23)", () => {
  it("parks, roads, flat water over them (spec 057 N6), the metro tracks in their colours; no text before the reveal", async () => {
    await shown([eiffel!, arc!]);
    expect(geoMap().getAttribute("aria-label")).toBe("Map of Paris");
    // The base in the metro language: shaped parks, roads, then flat water in the sea's colour, no shore. Small rings
    // are dropped by the shaping.
    const parks = geoMap().querySelectorAll("path.fill-map-park");
    const water = geoMap().querySelectorAll("path.fill-map-sea");
    const road = geoMap().querySelector("path.stroke-map-road")!;
    expect(parks.length).toBeGreaterThan(0);
    expect(parks.length).toBeLessThanOrEqual(paris.parks.length);
    expect(water.length).toBeGreaterThan(0);
    expect(water.length).toBeLessThanOrEqual(paris.water.length);
    expect(geoMap().querySelector(".stroke-map-coast")).toBeNull();
    expect(parks[0]!.compareDocumentPosition(road) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    expect(road.compareDocumentPosition(water[0]!) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    expect(geoMap().querySelector(".fill-map-water")).toBeNull();
    expect(geoMap().querySelector("path.stroke-map-road")).not.toBeNull();
    const colours = new Set([...geoMap().querySelectorAll("path[stroke]")].map((el) => el.getAttribute("stroke")));
    expect(colours).toEqual(new Set(paris.lines.map((line) => line.color)));
    expect(svgTexts()).toEqual([]);
    expect(inPage("Arc de Triomphe")).toBe(false);
  });
});

describe("the Study menu (spec 049 decision 17)", () => {
  it("a Paris location card carries the OpenStreetMap notice; a France one none", async () => {
    const { store } = await shown([eiffel!]);
    store.openMenu();
    await settle();
    expect(screen.getByTestId("study.menu.mapCredit").textContent).toContain("OpenStreetMap");
    cleanup();
    const france = await shown([lyon!]);
    france.store.openMenu();
    await settle();
    expect(screen.queryByTestId("study.menu.mapCredit")).toBeNull();
  });
});

// Spec 061 N1–N3, N10: one stage for every map card, a fixed block: the title box (the name row only, no badge row,
// bottom-aligned 24 above the map; AC 11), the map, the answer box (the result line). No slot moves on reveal.
describe("the map card's stage (spec 061)", () => {
  const slots = () => {
    const stage = screen.getByTestId("study.front");
    expect(stage.classList.contains("grid-rows-map-card")).toBe(true);
    expect(stage.classList.contains("content-center-safe")).toBe(true);
    // Its map shrinks in a short stage (min-h-0); its name takes the card scale like every card face (N11).
    expect(stage.classList.contains("min-h-0")).toBe(true);
    expect(stage.classList.contains("map-card-type")).toBe(false);
    const [title, map, answer] = [...stage.children] as HTMLElement[];
    expect(title!.classList.contains("justify-end")).toBe(true);
    expect(title!.classList.contains("pb-6")).toBe(true);
    expect(title!.childElementCount).toBe(1);
    const nameRow = title!.firstElementChild!;
    expect(nameRow.classList.contains("h-map-name")).toBe(true);
    return [nameRow!, map!, answer!];
  };

  it("place it: the name in the name row, the map (full width, 40 px fades), the result in the answer box", async () => {
    await shown([lyon!]);
    const [nameRow, map, answer] = slots();
    expect(nameRow!.contains(screen.getByTestId("study.geo.name"))).toBe(true);
    expect(map!.classList.contains("-mx-6")).toBe(true);
    expect(map!.contains(geoMap())).toBe(true);
    expect(geoMap().closest(".map-fade-x")!.parentElement!.classList.contains("map-fade-y")).toBe(true);
    expect(answer!.classList.contains("pt-6")).toBe(true);
    expect(answer!.childElementCount).toBe(0);
    await tap(startPoint(lyon!, france));
    await tap(startPoint(lyon!, france));
    await fireEvent.click(screen.getByTestId("study.reveal"));
    expect(slots()).toEqual([nameRow, map, answer]);
    expect(answer!.contains(screen.getByTestId("study.back"))).toBe(true);
  });

  it('name it: "?" in the name row, then the name there in ink; the answer box stays empty (N3)', async () => {
    await shown([brest!]);
    const [nameRow, map, answer] = slots();
    expect(nameRow!.textContent?.trim()).toBe("?");
    expect(map!.contains(geoMap())).toBe(true);
    await fireEvent.click(screen.getByTestId("study.reveal"));
    const back = screen.getByTestId("study.back");
    expect(nameRow!.contains(back)).toBe(true);
    expect(back.textContent?.trim()).toBe("Brest");
    expect(back.parentElement!.classList.contains("text-ink")).toBe(true);
    expect(back.parentElement!.classList.contains("text-card-1")).toBe(true);
    expect(answer!.childElementCount).toBe(0);
  });
});

it("its column from md is every map card's frame (md:h-study, md:max-w-measure; spec 061 N7)", async () => {
  await shown([lyon!]);
  const column = document.getElementById("study-bar")!.parentElement!;
  expect(column.classList).toContain("md:h-study");
  expect(column.classList).toContain("md:max-w-measure");
  expect(screen.getByTestId("study.card").classList).toContain("md:pb-8");
});
