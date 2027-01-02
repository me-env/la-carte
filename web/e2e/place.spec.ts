import { readFileSync } from "node:fs";
import type { Page } from "@playwright/test";
import {
  expect,
  expectedSignedOut401,
  newUser,
  rest,
  rootState,
  shot,
  signIn,
  test,
  clickLag,
  type User,
} from "./helpers";
import { delta, grab, rgbOf } from "./pixels";
import {
  expectLandmarkUnits,
  expectLandmarksOnTop,
  expectSharedOpacity,
  landmarkGeometry,
  type Landmark,
} from "./landmarks";

/** Spec 057 decision (e): AC 17's zoom is N15's formula on the measured slot, so allow ±1 %. */
function expectZoomNear(value: string | null, percent: number, label: string) {
  const got = Number(/^Zoom (\d+)%$/.exec(value ?? "")?.[1]);
  expect(Math.abs(got - percent), `${label}: ${value}, want ${percent} % ±1 %`).toBeLessThanOrEqual(1);
}

// Spec 051 (web, 051c): place a station on a zoomable map of the whole network, against the real API. Decks are
// Paris metro line 1 imported with only the `place` angle (POST /networks): La Défense's place card comes first in
// teaching order; Châtelet's is served first by rating the cards before it over REST. Dots are found by
// `study.place.dot[data-index]` (the `stations` index of GET /networks/{id}/map: La Défense 133, Châtelet 63, Les
// Halles 145, Esplanade de La Défense 91, Pont de Neuilly 213). Chromium and WebKit, 390 × 844 (touch) and 1280 × 800,
// light and dark; forest at 390 light. Names: web-<screen>-<state>-<width>-<scheme>.png. The viewport model, hit test,
// framing and distance text are the web engineer's vitest (AC 22); here: the screen and input on real browsers.
// Amended 2026-12-17 (ACs 13-15, 18): one tap on a station dot reveals at once. No selected mark, no pending frame
// (no Inhale, no placeTint) ever shows on a station card: `watchPending` records every frame and mutation of the tap.
// Inhale is 056's free pin only: its held-state checks (incl. WebKit's held input lag) live in geo.spec.ts.

const DOT = { laDefense: 133, esplanade: 91, pontDeNeuilly: 213, chatelet: 63, lesHalles: 145 };
const PAPER = {
  light: { background: "rgb(249, 250, 245)", tint: "rgb(232, 235, 225)" },
  dark: { background: "rgb(26, 26, 26)", tint: "rgb(37, 37, 37)" },
  forest: { background: "rgb(14, 25, 19)", tint: "rgb(22, 36, 27)" },
};

/** 046's app section, as `web/e2e/long-press-menu.spec.ts` lists it for a hidden card. */
const APP_MENU = ["study.menu.settings", "study.menu.connect", "study.menu.feedback", "study.report.cancel"];
/** Every menu row on the page (the sheet's `study.report.*` / `study.menu.*` test ids, in order). */
const menuRows = (page: Page) =>
  page
    .locator('[data-testid^="study.report."], [data-testid^="study.menu."]')
    .evaluateAll((nodes) => nodes.map((n) => n.getAttribute("data-testid")));

const id = (page: Page, testid: string) => page.getByTestId(testid);

/** A measured value for the report: on the test's annotations and in the log. */
function note(a: { type: string; description: string }) {
  test.info().annotations.push(a);
  console.log(`${a.type}: ${a.description}`);
}
const dot = (page: Page, index: number) => page.locator(`[data-testid="study.place.dot"][data-index="${index}"]`);

async function importPlace(): Promise<User> {
  const user = await newUser();
  const imported = await rest(user, "POST", "/networks", { network: "Paris metro", angles: ["place"], lines: ["1"] });
  expect(imported.network.map, "Paris metro is mapped").toBe(true);
  expect(imported.cards_added, "line 1: one place card per station").toBe(25);
  const map = await rest(user, "GET", `/networks/${imported.network.id}/map`);
  expect(map.version, "the API's Paris map is the fixture the start-zoom math reads").toBe(PARIS.version);
  return user;
}

/** Rates Good over REST every card due before `name`'s place card, then reloads so it is served first. */
async function serveFirst(page: Page, user: User, name: string) {
  for (let i = 0; i < 40; i++) {
    const [card] = await rest(user, "GET", "/cards/due?limit=1");
    expect(card, `ran out of due cards before ${name}`).toBeTruthy();
    if (card.transit?.place?.station === name) break;
    await rest(user, "POST", `/cards/${card.id}/review`, { rating: "good" });
  }
  await page.reload();
  await expect(id(page, "study.place.station")).toHaveText(name);
  await expect(id(page, "study.place")).toBeVisible();
}

async function centre(page: Page, index: number) {
  const b = (await dot(page, index).boundingBox())!;
  return { x: b.x + b.width / 2, y: b.y + b.height / 2 };
}

async function boxCentre(page: Page, testid: string) {
  const b = (await id(page, testid).boundingBox())!;
  return { x: b.x + b.width / 2, y: b.y + b.height / 2 };
}

/** A tap (touch at 390) or a click at a point. */
async function tapAt(page: Page, p: { x: number; y: number }) {
  if (page.viewportSize()!.width < 768) await page.touchscreen.tap(p.x, p.y);
  else await page.mouse.click(p.x, p.y);
}

async function tapDot(page: Page, index: number) {
  await tapAt(page, await centre(page, index));
}

/** The Paris network map the API serves (`importPlace` checks GET /networks/{id}/map against its version). */
const PARIS = JSON.parse(
  readFileSync(new URL("../../api/tests/fixtures/place/paris-network-map.json", import.meta.url), "utf8"),
) as { version: string; stations: { name: string; x: number; y: number }[] };

/** Spec 061 N13: the stations' central box, the 5th–95th percentile of x and of y (`sorted[round((n − 1) · p)]`). */
function centralBox(stations: { x: number; y: number }[]) {
  const band = (v: number[]) => {
    const s = [...v].sort((a, b) => a - b);
    const at = (p: number) => s[Math.round((s.length - 1) * p)]!;
    return [at(0.05), at(0.95)] as const;
  };
  const [left, right] = band(stations.map((p) => p.x));
  const [top, bottom] = band(stations.map((p) => p.y));
  return { left, right, top, bottom };
}

/** Spec 061 N13 (replaces 057 N15 / 061 N8 for place cards): the place card's start zoom on its frame (W × H CSS px):
 *  the largest zoom fitting the central box in the clear area (frame less 40 px fades) less 20 px each side, ≥ 1×. */
/** Spec 061 N13 (amended 2027-01-01): max(central-box fit, 057 N15's width fill), never under 1×. */
function startZoom(frame: { width: number; height: number }) {
  const cw = frame.width - 80;
  const ch = frame.height - 80;
  const s = Math.min(cw, ch) / 2;
  const b = centralBox(PARIS.stations);
  const boxFit = Math.min((cw - 40) / ((b.right - b.left) * s), (ch - 40) / ((b.bottom - b.top) * s));
  // 057 N15's width fill with the start centred on the central box (x = its middle), not on 0: the base (±1.6 units)
  // reaches both side edges, so no bare paper shows inside the side fades (057 AC 17). Centred, it is W / (3.2 · s).
  const x = (b.left + b.right) / 2;
  const widthFill = Math.max(frame.width / 2 / ((1.6 + x) * s), frame.width / 2 / ((1.6 - x) * s));
  return Math.max(1, boxFit, widthFill);
}

/** AC 16: "Zoom n%" within ± 2 % of max(central-box fit, width fill). */
function expectStartZoom(value: string | null, frame: { width: number; height: number }, what: string) {
  const got = Number(/^Zoom (\d+)%$/.exec(value ?? "")?.[1]);
  const want = startZoom(frame) * 100;
  note({ type: `${what}: start zoom`, description: `${value}, max(box fit, width fill) ${want.toFixed(1)} %` });
  expect(Math.abs(got - want), `${what}: ${value}, want ${want.toFixed(1)} % ± 2 % (061 AC 16)`).toBeLessThanOrEqual(
    want * 0.02,
  );
}

const zoomPctOf = (value: string | null) => Number(value!.replace(/\D/g, ""));

async function zoomPct(page: Page) {
  return zoomPctOf(await id(page, "study.place").getAttribute("data-value"));
}

/** A point on the map with no dot within 40 px of it nor of the point 30 px right of it (taps there answer nothing). */
async function emptySpot(page: Page) {
  const map = (await id(page, "study.place").boundingBox())!;
  const dots = await id(page, "study.place.dot").evaluateAll((nodes) =>
    nodes.map((n) => {
      const r = n.getBoundingClientRect();
      return { x: r.x + r.width / 2, y: r.y + r.height / 2 };
    }),
  );
  const clear = (x: number, y: number) => dots.every((d) => Math.hypot(d.x - x, d.y - y) > 40);
  // 061 R3: the place card starts at ≈ 193 % on the central box at 390, so the dense core fills the middle: search the
  // whole frame but its outer 5 % (taps in the fades still count, 057).
  for (let ry = 0.05; ry <= 0.95; ry += 0.025)
    for (let rx = 0.05; rx <= 0.85; rx += 0.025) {
      const p = { x: map.x + map.width * rx, y: map.y + map.height * ry };
      if (clear(p.x, p.y) && clear(p.x + 30, p.y)) return p;
    }
  throw new Error("no empty spot on the map");
}

/** 057 AC 1: the slot's outermost device-pixel rows and columns are the paper (each edge fades to it). */
// ≤ 4 of 255 per channel: WebKit leaves a track 4 levels off the paper on the last device row at 1280 (Chromium ≤ 1);
// invisible (well under 1 ΔE), recorded in the QA report.
async function expectEdgesPaper(page: Page, paper: string, what: string, tolerance = 4) {
  const b = (await id(page, "study.place").boundingBox())!;
  const want = rgbOf(paper);
  const img = await grab(page, b);
  const last = (n: number) => (n * img.scale - 0.5) / img.scale;
  const worst: Record<string, number> = { top: 0, bottom: 0, left: 0, right: 0 };
  for (let x = 0; x < b.width; x += 0.5) {
    worst.top = Math.max(worst.top!, delta(img.at(x, 0), want));
    worst.bottom = Math.max(worst.bottom!, delta(img.at(x, last(b.height)), want));
  }
  for (let y = 0; y < b.height; y += 0.5) {
    worst.left = Math.max(worst.left!, delta(img.at(0, y), want));
    worst.right = Math.max(worst.right!, delta(img.at(last(b.width), y), want));
  }
  note({ type: `${what}: edge vs paper (max channel diff)`, description: JSON.stringify(worst) });
  // A frame ending mid-device-pixel (246.1 / 286.1 px tall since 061 R2) has its last device row half a pixel inside,
  // already 1-2 % into the fade: ≤ 10 there (map-card-stage.spec.ts's rule; invisible).
  const whole = (n: number) => Math.abs(n * img.scale - Math.round(n * img.scale)) < 0.01;
  for (const [side, d] of Object.entries(worst)) {
    const n = side === "bottom" ? b.height : side === "right" ? b.width : 0;
    const tol = whole(n) ? tolerance : Math.max(tolerance, 10);
    expect.soft(d, `${what}: the slot's ${side} edge isn't the paper (${d} off, ≤ ${tol})`).toBeLessThanOrEqual(tol);
  }
}

/** 057 AC 17 / N15: on md+ the base reaches both side fades: a non-paper pixel within 70 px of each side, mid-height. */
async function expectBaseFillsWidth(page: Page, paper: string, what: string) {
  const b = (await id(page, "study.place").boundingBox())!;
  const want = rgbOf(paper);
  const img = await grab(page, { x: b.x, y: b.y + b.height / 2 - 4, width: b.width, height: 8 });
  const reach = (from: number, to: number) => {
    let best = 0;
    for (let x = from; x < to; x += 0.5)
      for (let y = 0; y < 8; y += 1) best = Math.max(best, delta(img.at(x, y), want));
    return best;
  };
  const left = reach(0, 70);
  const right = reach(b.width - 70, b.width);
  note({ type: `${what}: base within 70 px of the sides`, description: `left ${left}, right ${right}` });
  expect.soft(left, `${what}: no base pixel within 70 px of the left side`).toBeGreaterThan(3);
  expect.soft(right, `${what}: no base pixel within 70 px of the right side`).toBeGreaterThan(3);
}

/** The Study column (the md:h-study box) and the station name: they must not move between cards / states (N9). */
async function column(page: Page) {
  const col = await id(page, "study.card").evaluate((n) => {
    let el: Element | null = n;
    while (el && !String(el.className).includes("md:h-study") && !String(el.className).includes("md:h-dvh"))
      el = el.parentElement;
    const r = (el ?? n).getBoundingClientRect();
    return { x: r.x, y: r.y, width: r.width, height: r.height, cls: String(el?.className ?? "") };
  });
  const name = (await id(page, "study.place.station").boundingBox())!;
  return { ...col, nameY: name.y };
}

/** The first painted background under a point (walks up from the element there). */
async function paperAt(page: Page, x: number, y: number): Promise<string> {
  return page.evaluate(
    ([x, y]) => {
      let el: Element | null = document.elementFromPoint(x!, y!);
      while (el) {
        const c = getComputedStyle(el).backgroundColor;
        // Opaque paints only: a translucent overlay (oklab … / 0.03, rgba) is not the paper.
        const translucent = c.includes("/") || c.startsWith("rgba") || c === "transparent";
        if (c && !translucent) return c;
        el = el.parentElement;
      }
      return getComputedStyle(document.body).backgroundColor;
    },
    [x, y],
  );
}

/** "The whole screen" takes the paper: left edge, bottom-left corner, top-right corner. */
async function expectPaper(page: Page, colour: string, what: string) {
  const { width, height } = page.viewportSize()!;
  for (const [name, x, y] of [
    // From 1024 px the app's sidebar (≈ 218 px, not the card) is on the left: the stage starts after it.
    ["left edge", width >= 1024 ? 260 : 2, height / 2],
    ["bottom-left", width >= 1024 ? 260 : 2, height - 2],
    ["top-right", width - 2, 2],
  ] as const) {
    await expect
      .configure({ soft: true })
      .poll(() => paperAt(page, x, y), { message: `${what}: ${name} paper` })
      .toBe(colour);
  }
}

/** Records, from now on, every frame and DOM mutation: did anything pending ever show (selected mark, `#app.inhale`,
 *  a scaled root, the held ring, a paper other than the background at the stage's left edge)? */
async function watchPending(page: Page) {
  const { width, height } = page.viewportSize()!;
  await page.evaluate(
    ([x, y]) => {
      const seen = { frames: 0, selected: false, inhale: false, scaled: false, ring: false, papers: [] as string[] };
      const paper = () => {
        let el: Element | null = document.elementFromPoint(x!, y!);
        while (el) {
          const c = getComputedStyle(el).backgroundColor;
          if (c && !(c.includes("/") || c.startsWith("rgba") || c === "transparent")) return c;
          el = el.parentElement;
        }
        return getComputedStyle(document.body).backgroundColor;
      };
      const look = () => {
        const app = document.getElementById("app")!;
        if (document.querySelector('[data-testid="study.place.selected"]')) seen.selected = true;
        if (app.classList.contains("inhale")) seen.inhale = true;
        const sc = getComputedStyle(app).scale;
        if (sc !== "none" && Number(sc) !== 1) seen.scaled = true;
        if (document.querySelector(".inhale-ring")) seen.ring = true;
        const c = paper();
        if (!seen.papers.includes(c)) seen.papers.push(c);
      };
      const mo = new MutationObserver(look);
      mo.observe(document.body, { subtree: true, childList: true, attributes: true });
      let on = true;
      const tick = () => {
        seen.frames++;
        look();
        if (on) requestAnimationFrame(tick);
      };
      requestAnimationFrame(tick);
      (window as unknown as { __pending: unknown }).__pending = { seen, stop: () => ((on = false), mo.disconnect()) };
    },
    [width >= 1024 ? 260 : 2, height / 2],
  );
}

/** Stops `watchPending` (after the reveal settled) and expects no pending frame, the background paper throughout. */
async function expectNoPending(page: Page, background: string, what: string) {
  await page.waitForTimeout(600);
  const seen = await page.evaluate(() => {
    const w = (window as unknown as { __pending: { stop: () => void; seen: unknown } }).__pending;
    w.stop();
    return w.seen as {
      frames: number;
      selected: boolean;
      inhale: boolean;
      scaled: boolean;
      ring: boolean;
      papers: string[];
    };
  });
  expect(seen.frames, `${what}: frames watched`).toBeGreaterThan(5);
  expect(seen.selected, `${what}: a study.place.selected mark showed`).toBe(false);
  expect(seen.inhale, `${what}: #app went .inhale`).toBe(false);
  expect(seen.scaled, `${what}: the root scaled`).toBe(false);
  expect(seen.ring, `${what}: a held ring showed`).toBe(false);
  expect(seen.papers, `${what}: paper colours seen`).toEqual([background]);
}

/** Wall time of a double tap (390, touch) / double-click (1280) at `p`. */
async function doubleTap(page: Page, p: { x: number; y: number }) {
  const t0 = performance.now();
  if (page.viewportSize()!.width < 768) {
    await page.touchscreen.tap(p.x, p.y);
    await page.touchscreen.tap(p.x, p.y);
  } else await page.mouse.dblclick(p.x, p.y);
  return performance.now() - t0;
}

async function expectHidden(page: Page, what: string) {
  await expect(id(page, "study.place.answer"), `${what}: answer shown`).toHaveCount(0);
  await expect(id(page, "study.place.result"), `${what}: result shown`).toHaveCount(0);
  await expect(id(page, "study.rate.good"), `${what}: rating row`).toHaveCount(0);
  await expect(id(page, "study.reveal"), `${what}: Show answer gone`).toBeVisible();
}

/** AC 11: name, filled roundels, map fitted under them, Show answer under it, 321 unnamed dots, no names in the DOM. */
async function expectFront(page: Page, name: string, roundels: string[], more = false) {
  await expect(id(page, "study.place.station")).toHaveText(name);
  await expect(id(page, "study.place")).toHaveAttribute("aria-label", "Map of Paris metro");
  // 057 N15 / AC 17: the front starts at z0 (N15 on the slot as built; spec 061 N8: 100 % on 390-wide, ≈ 241 % at
  // 1280 × 800, ≈ 194 % at 1280 × 900 on R2's frames); 1× stays reachable.
  const vp = page.viewportSize()!;
  const slotBox = (await id(page, "study.place").boundingBox())!;
  const z0 = startZoom(slotBox);
  note({ type: `${name} slot`, description: `${slotBox.width}×${slotBox.height} at ${vp.width}×${vp.height}` });
  await expect(id(page, "study.place")).toHaveAttribute("data-value", /^Zoom \d+%$/);
  expectStartZoom(await id(page, "study.place").getAttribute("data-value"), slotBox, `${name} front`);
  // Spec 061 N13 (amended 2027-01-01) on R3's frames: 390 × 461.9 → 193 % (box fit, unchanged); at 1280 the
  // max(box fit, width fill) rule above is the expectation (expectStartZoom).
  if (vp.width < 768) expectZoomNear(await id(page, "study.place").getAttribute("data-value"), 193, "390 × 844 front");
  note({ type: `${name} front start`, description: `${(z0 * 100).toFixed(1)} %` });
  const lines = id(page, "study.lines.roundel");
  await expect(lines).toHaveCount(roundels.length);
  for (const [i, r] of (await lines.all()).entries()) await expect(r).toHaveAccessibleName(roundels[i]!);
  // Spec 064 AC 4 / 5: one line on the hidden face, and the "+" only when the station has others.
  await expect(id(page, "study.lines.more"), `${name} front: study.lines.more`).toHaveCount(more ? 1 : 0);
  await expect(id(page, "study.place.dot")).toHaveCount(321);
  await expect(id(page, "study.place.selected")).toHaveCount(0);
  await expectHidden(page, `${name} front`);
  const svgText = await id(page, "study.place").evaluate((n) => n.textContent ?? "");
  for (const leak of [name, "Esplanade", "Les Halles", "Pont de Neuilly"]) {
    expect(svgText.includes(leak), `${name} front: '${leak}' in the map's DOM before the reveal`).toBe(false);
  }
  const map = (await id(page, "study.place").boundingBox())!;
  const station = (await id(page, "study.place.station").boundingBox())!;
  const reveal = (await id(page, "study.reveal").boundingBox())!;
  const vw = page.viewportSize()!.width;
  expect(station.y + station.height, "name above the map").toBeLessThanOrEqual(map.y + 0.5);
  expect(reveal.y, "Show answer under the map").toBeGreaterThanOrEqual(map.y + map.height - 0.5);
  // 057 AC 1: the stage's width + 48 px (its -mx-6), no border, hairline or radius on the slot or the map.
  const slot = await id(page, "study.place").evaluate((svg) => {
    const box = (el: Element) => {
      const r = el.getBoundingClientRect();
      const cs = getComputedStyle(el);
      return {
        x: r.x,
        width: r.width,
        border: cs.borderTopWidth + cs.borderLeftWidth + cs.borderRightWidth + cs.borderBottomWidth,
        radius: cs.borderTopLeftRadius,
        shadow: cs.boxShadow,
        outline: cs.outlineStyle,
      };
    };
    let slotEl: Element = svg;
    while (slotEl.parentElement && !String(slotEl.className).includes("-mx-6")) slotEl = slotEl.parentElement;
    const stage = slotEl.parentElement!;
    const cs = getComputedStyle(stage);
    const r = stage.getBoundingClientRect();
    const content = r.width - parseFloat(cs.paddingLeft) - parseFloat(cs.paddingRight);
    const chain: ReturnType<typeof box>[] = [];
    for (let el: Element | null = svg; el && el !== stage; el = el.parentElement) chain.push(box(el));
    return { stageContent: content, stageX: r.x + parseFloat(cs.paddingLeft), slot: box(slotEl), chain };
  });
  expect(
    Math.abs(map.width - (slot.stageContent + 48)),
    `map ${map.width} wide vs stage ${slot.stageContent} + 48`,
  ).toBeLessThanOrEqual(1);
  expect(Math.abs(map.x - (slot.stageX - 24)), "map starts 24 px left of the stage's content").toBeLessThanOrEqual(1);
  if (vw < 768) {
    expect(Math.abs(map.x), "390: the map starts at the screen's left edge").toBeLessThanOrEqual(1);
    expect(Math.abs(map.width - vw), "390: the map spans the screen").toBeLessThanOrEqual(1);
  }
  for (const b of slot.chain) {
    expect.soft(b.border, "a border on the map slot").toBe("0px0px0px0px");
    expect.soft(b.radius, "a rounded corner on the map slot").toBe("0px");
    expect.soft(b.shadow, "a shadow/ring on the map slot").toBe("none");
  }
  // Spec 061 R3 (N12): the map takes the stage, 461.9 ± 2 at 390 × 844 (amended 2027-01-01); 246.1 at 1280 × 800, 286.1 at 1280 × 900 (N11).
  const vh = page.viewportSize()!.height;
  const want = vw < 768 ? 461.9 : vh === 800 ? 246.1 : vh === 900 ? 286.1 : null;
  if (want !== null)
    expect
      .soft(Math.abs(map.height - want), `map ${map.width}×${map.height}, want ${want} tall (061 AC 1 / 14)`)
      .toBeLessThanOrEqual(2);
  expect(map.y + map.height, "map inside the viewport").toBeLessThanOrEqual(page.viewportSize()!.height);
}

/** 057 AC 12: the spinner / error block is centred in the full-width slot, which has no border, ring or radius. */
async function expectCentredInSlot(page: Page, testid: string) {
  const r = await id(page, testid).evaluate((n) => {
    let slot: Element = n;
    while (slot.parentElement && !String(slot.className).includes("-mx-6")) slot = slot.parentElement;
    const cs = getComputedStyle(slot);
    const s = slot.getBoundingClientRect();
    // The visible content: the spinner, or the text + button.
    const block = n.tagName === "BUTTON" ? n.parentElement! : n;
    const kids = [...block.children].map((c) => c.getBoundingClientRect());
    const x0 = Math.min(...kids.map((k) => k.x));
    const x1 = Math.max(...kids.map((k) => k.x + k.width));
    const y0 = Math.min(...kids.map((k) => k.y));
    const y1 = Math.max(...kids.map((k) => k.y + k.height));
    return {
      dx: (x0 + x1) / 2 - (s.x + s.width / 2),
      dy: (y0 + y1) / 2 - (s.y + s.height / 2),
      slotX: s.x,
      slotW: s.width,
      border: cs.borderTopWidth + cs.borderLeftWidth,
      radius: cs.borderTopLeftRadius,
      shadow: cs.boxShadow,
    };
  });
  note({ type: `${testid} in slot`, description: JSON.stringify(r) });
  expect.soft(Math.abs(r.dx), `${testid} off-centre x`).toBeLessThanOrEqual(1);
  expect.soft(Math.abs(r.dy), `${testid} off-centre y`).toBeLessThanOrEqual(1);
  expect.soft(r.border, `${testid}: slot border`).toBe("0px0px");
  expect.soft(r.radius, `${testid}: slot radius`).toBe("0px");
  expect.soft(r.shadow, `${testid}: slot ring`).toBe("none");
  expect.soft(Math.abs(r.slotW - page.viewportSize()!.width), `${testid}: slot not full width`).toBeLessThanOrEqual(1);
}

const webkitShot = {
  patterns: [
    expectedSignedOut401,
    /^style-src-elem blocked inline on \/app\//,
    /^Refused to apply a stylesheet because its hash, its nonce, or 'unsafe-inline' does not appear/,
  ],
};

const sizes = [
  { width: 390, height: 844 },
  { width: 1280, height: 800 },
];

for (const size of sizes) {
  for (const scheme of ["light", "dark"] as const) {
    test.describe(() => {
      test.use({
        viewport: size,
        deviceScaleFactor: 2,
        colorScheme: scheme,
        hasTouch: size.width === 390,
        allowConsole: webkitShot,
      });

      test(`place_study_${size.width}_${scheme}: empty taps, one tap reveals Right; zoom, pan, one tap reveals wrong framed; menus; past card (AC 11-14, 16, 17, 19, 20, 23)`, async ({
        page,
        browserName,
      }) => {
        test.setTimeout(150_000);
        const capture = (state: string) => shot(page, browserName, `web-${state}-${size.width}-${scheme}`);
        const paper = PAPER[scheme];
        const user = await importPlace();
        await signIn(page, user);
        await expect(id(page, "study.place")).toBeVisible();

        // AC 11: La Défense, fitted, nothing selected.
        await expectFront(page, "La Défense", ["1"]);
        await expectPaper(page, paper.background, "front");
        await expectEdgesPaper(page, paper.background, "La Défense front");
        if (size.width >= 768) await expectBaseFillsWidth(page, paper.background, "La Défense front");
        const columns = [{ state: "La Défense front", ...(await column(page)) }];
        await capture("study-place-front-ladefense");

        // AC 14 / 20: a tap on an empty spot (no dot within 40 px) and a tap off the map change nothing.
        const map = (await id(page, "study.place").boundingBox())!;
        await tapAt(page, await emptySpot(page));
        await tapAt(page, await boxCentre(page, "study.place.station"));
        await page.waitForTimeout(500);
        await expect(id(page, "study.place.selected")).toHaveCount(0);
        await expectHidden(page, "empty / off-map tap");

        // AC 12 / 14: a drag answers nothing; at 1× it doesn't pan (057 N15: a start zoom over 1× pans like a scroll view).
        const startedAt = await zoomPct(page);
        const before = await centre(page, DOT.laDefense);
        await page.mouse.move(map.x + map.width * 0.7, map.y + map.height * 0.7);
        await page.mouse.down();
        await page.mouse.move(map.x + map.width * 0.5, map.y + map.height * 0.5, { steps: 8 });
        await page.mouse.up();
        await page.waitForTimeout(300);
        const after = await centre(page, DOT.laDefense);
        note({
          type: "drag at the start zoom",
          description: `${startedAt} %: moved ${Math.hypot(after.x - before.x, after.y - before.y).toFixed(1)} px`,
        });
        if (startedAt === 100)
          expect(Math.hypot(after.x - before.x, after.y - before.y), "the map panned at 1×").toBeLessThan(0.5);
        await expectHidden(page, "after a drag at 1×");
        if (startedAt > 100) {
          // Pan back (the reverse drag), so the right reveal below is taken at the start view.
          await page.mouse.move(map.x + map.width * 0.5, map.y + map.height * 0.5);
          await page.mouse.down();
          await page.mouse.move(map.x + map.width * 0.7, map.y + map.height * 0.7, { steps: 8 });
          await page.mouse.up();
          await page.waitForTimeout(300);
          const back = await centre(page, DOT.laDefense);
          // The pan clamp can make the reverse drag asymmetric (390: 17 px left over): only La Défense must be in view.
          note({
            type: "reverse drag",
            description: `${Math.hypot(back.x - before.x, back.y - before.y).toFixed(1)} px off the start view`,
          });
          expect(
            back.x > map.x && back.x < map.x + map.width && back.y > map.y && back.y < map.y + map.height,
            "La Défense left the frame",
          ).toBe(true);
        }

        // AC 13 / 16: one tap on La Défense's dot reveals at once: Right, no pick, no pending frame.
        await watchPending(page);
        await tapDot(page, DOT.laDefense);
        await expect(id(page, "study.place.result")).toHaveText("Right");
        await expect(id(page, "study.place.answer")).toHaveAttribute("aria-label", "La Défense");
        await expect(id(page, "study.place.pick")).toHaveCount(0);
        await expect(id(page, "study.rate.good")).toBeVisible();
        await expect(id(page, "study.rate.again")).toBeVisible();
        await expectNoPending(page, paper.background, "La Défense tap");
        await expectPaper(page, paper.background, "revealed");
        // N11 / N13 on spec 061's frame: at 390 the reveal framing is 1× and no line leaves the clear area (no roundel);
        // at 1280 × 800 the 240 px band cuts line 1's track, so it gets its roundel, served first (as 1280 × 900 below).
        // 061 R3: the right reveal keeps the start view (≈ 193 % at 390, ≈ 246 % at 1280 × 800, 061 N13 max rule), which cuts line 1's
        // track at both widths: its roundel may show, served first.
        {
          const roundels = (await id(page, "study.place.roundel").allTextContents()).map((t) => t.trim());
          note({ type: `${size.width} right reveal roundels`, description: roundels.join(", ") || "none" });
          if (roundels.length) expect(roundels[0], "N13: the served line's roundel first").toBe("1");
        }
        columns.push({ state: "La Défense right", ...(await column(page)) });
        await capture("study-place-right-ladefense");

        // AC 16: frozen: wheel, + and taps change nothing.
        const zoom = await id(page, "study.place").getAttribute("data-value");
        const answerAt = await boxCentre(page, "study.place.answer");
        const m = (await id(page, "study.place").boundingBox())!;
        await page.mouse.move(m.x + m.width / 2, m.y + m.height / 2);
        await page.mouse.wheel(0, -400);
        await page.keyboard.press("+");
        await tapDot(page, DOT.pontDeNeuilly);
        await page.waitForTimeout(500);
        await expect(id(page, "study.place")).toHaveAttribute("data-value", zoom!);
        expect(await boxCentre(page, "study.place.answer"), "the revealed map moved").toEqual(answerAt);
        await expect(id(page, "study.place.pick")).toHaveCount(0);
        await expect(id(page, "study.place.result")).toHaveText("Right");

        // AC 19: Got it posts the review; Châtelet next (served first over REST), fitted and unselected.
        await id(page, "study.rate.good").click();
        await expect(id(page, "study.place.station")).not.toHaveText("La Défense");
        // The next card starts at its own z0 (its slot: a two-line name leaves a shorter one).
        await page.waitForTimeout(300);
        // Spec 061 N13: every card of a network starts the same (the central box, not the target).
        expectStartZoom(
          await id(page, "study.place").getAttribute("data-value"),
          (await id(page, "study.place").boundingBox())!,
          "next card",
        );
        const reviewed = (await rest(user, "GET", "/cards")).filter(
          (c: { fields: { name: string }; last_review: string | null }) =>
            c.fields.name === "La Défense" && c.last_review,
        );
        expect(reviewed.length, "Got it didn't post La Défense's review").toBe(1);
        await serveFirst(page, user, "Châtelet");
        // Spec 064 AC 4: Châtelet lists all its lines (1 4 7 11 14) even on a line-1 import: hidden "1 +".
        await expectFront(page, "Châtelet", ["1"], true);
        const startPct = await zoomPct(page);
        await expectPaper(page, paper.background, "Châtelet front");
        await expectEdgesPaper(page, paper.background, "Châtelet front");
        if (size.width >= 768) await expectBaseFillsWidth(page, paper.background, "Châtelet front");
        await expect(id(page, "study.place.roundel"), "front: no roundel (N11)").toHaveCount(0);
        columns.push({ state: "Châtelet front", ...(await column(page)) });
        await capture("study-place-front");

        // AC 12: keys + / - zoom ×2 from the start zoom (N15); 1× stays reachable and is the floor; the wheel zooms at
        // the pointer (the dot under it stays put); a drag pans.
        await page.keyboard.press("+");
        await expect.poll(() => zoomPct(page), "+ doubles the zoom").toBeGreaterThanOrEqual(startPct * 2 - 1);
        expect(await zoomPct(page), "+ doubles the zoom").toBeLessThanOrEqual(startPct * 2 + 1);
        await page.keyboard.press("-");
        await expect(id(page, "study.place")).toHaveAttribute("data-value", `Zoom ${startPct}%`);
        for (let i = 0; i < 3; i++) await page.keyboard.press("-");
        await expect(id(page, "study.place"), "1× reachable, never below").toHaveAttribute("data-value", "Zoom 100%");
        await capture("study-place-front-1x");
        // The wheel zooms at the pointer: the unit point under it stays put, so Châtelet's dot moves away from the
        // pointer by its 1× offset × the zoom (browsers deliver integer pointer coordinates: the pointer is rounded).
        const z1 = await zoomPct(page);
        const chatelet = await centre(page, DOT.chatelet);
        const pointer = { x: Math.round(chatelet.x), y: Math.round(chatelet.y) };
        await page.mouse.move(pointer.x, pointer.y);
        const errors: string[] = [];
        let worst = 0;
        for (let i = 0; i < 6; i++) {
          await page.mouse.wheel(0, -200);
          await page.waitForTimeout(300);
          const value = (await id(page, "study.place").getAttribute("data-value"))!;
          const z = Number(value.replace(/\D/g, "")) / 100;
          const c = await centre(page, DOT.chatelet);
          const k = z / (z1 / 100);
          const want = { x: pointer.x + (chatelet.x - pointer.x) * k, y: pointer.y + (chatelet.y - pointer.y) * k };
          const error = Math.hypot(c.x - want.x, c.y - want.y);
          worst = Math.max(worst, error);
          errors.push(`${value}: ${error.toFixed(2)} px`);
        }
        await page.waitForTimeout(400);
        note({ type: "wheel anchor error", description: errors.join("; ") });
        const zoomed = await id(page, "study.place").getAttribute("data-value");
        const wheelPct = Number(zoomed!.replace(/\D/g, ""));
        expect(wheelPct, `wheel didn't zoom (${zoomed})`).toBeGreaterThan(z1 + 50);
        expect(wheelPct, `zoomed past 16× (${zoomed})`).toBeLessThanOrEqual(1600);
        expect(worst, `wheel zoom not anchored at the pointer (${errors.join("; ")})`).toBeLessThanOrEqual(1);
        const anchored = await centre(page, DOT.chatelet);
        await expect(id(page, "study.place.selected")).toHaveCount(0);
        await expectHidden(page, "zoomed");
        await capture("study-place-zoomed");
        await page.mouse.move(m.x + m.width / 2, m.y + m.height / 2);
        await page.mouse.down();
        await page.mouse.move(m.x + m.width / 2 + 60, m.y + m.height / 2 + 40, { steps: 8 });
        await page.mouse.up();
        await page.waitForTimeout(300);
        const panned = await centre(page, DOT.chatelet);
        expect(
          Math.hypot(panned.x - anchored.x, panned.y - anchored.y),
          "a drag didn't pan the zoomed map",
        ).toBeGreaterThan(20);
        await expect(id(page, "study.place.selected"), "a pan selected a station").toHaveCount(0);

        // AC 13 / 17: one tap on Les Halles (zoomed) → wrong at once, framed, distance; no pending frame.
        await watchPending(page);
        await tapDot(page, DOT.lesHalles);
        await expect(id(page, "study.place.result")).toHaveText("You picked Les Halles · 0.4 km away");
        await expect(id(page, "study.place.answer")).toHaveAttribute("aria-label", "Châtelet");
        await expect(id(page, "study.place.pick")).toHaveAttribute("aria-label", "Your pick: Les Halles");
        await expectNoPending(page, paper.background, "Les Halles tap");
        const frame = (await id(page, "study.place").boundingBox())!;
        for (const which of ["study.place.answer", "study.place.pick"]) {
          const b = (await id(page, which).boundingBox())!;
          expect(
            b.x >= frame.x &&
              b.y >= frame.y &&
              b.x + b.width <= frame.x + frame.width &&
              b.y + b.height <= frame.y + frame.height,
            `${which} ${JSON.stringify(b)} outside the map ${JSON.stringify(frame)}`,
          ).toBe(true);
        }
        const a = await boxCentre(page, "study.place.answer");
        const p = await boxCentre(page, "study.place.pick");
        test.info().annotations.push({
          type: "wrong framing",
          description: `${await id(page, "study.place").getAttribute("data-value")}, answer→pick ${Math.hypot(a.x - p.x, a.y - p.y).toFixed(1)} px`,
        });
        expect(Math.hypot(a.x - p.x, a.y - p.y), "answer and pick not framed apart").toBeGreaterThan(40);
        await expectPaper(page, paper.background, "wrong revealed");
        // AC 1 is the hidden card (≤ 4); revealed, a mark or name may sit near an edge: visually paper (≤ 6).
        // (The slot's height is fractional, 274.16: its last whole device row is up to 2 rows inside the edge, where a
        // revealed dark track still reads 7; the fade itself reaches the paper exactly at the edge in both browsers.)
        await expectEdgesPaper(page, paper.background, "Châtelet wrong", 8);
        // 057 N10's NOTRE-DAME is no longer asserted: spec 066 decision 4 draws a landmark whole, clear of every dot,
        // or not at all, so which landmarks show depends on the zoom. Checked instead: every landmark drawn on the
        // revealed map is a named marker clear of the dots (066 AC 3, 9).
        const units = await expectLandmarkUnits(
          page,
          "place",
          (await id(page, "study.place").boundingBox())!,
          scheme,
          "Châtelet wrong",
        );
        note({ type: "wrong-state landmarks", description: units.lines.join("; ") || "none" });
        test.info().annotations.push({
          type: "wrong-state roundels",
          description: (await id(page, "study.place.roundel").allTextContents()).map((t) => t.trim()).join(", "),
        });
        columns.push({ state: "Châtelet wrong", ...(await column(page)) });
        if (size.width >= 768) {
          // N9: the 1280 wrong-state slot is landscape, the column is the station cards' md:h-study stage and steady.
          expect(frame.width, `wrong-state slot ${frame.width}×${frame.height} not landscape`).toBeGreaterThan(
            frame.height * 1.5,
          );
          const study = Math.min(720, Math.max(600, size.height - 120));
          for (const c of columns) {
            expect.soft(c.cls, `${c.state}: column class`).toContain("md:h-study");
            expect
              .soft(Math.abs(c.height - study), `${c.state}: column ${c.height} tall vs h-study ${study}`)
              .toBeLessThanOrEqual(1);
          }
        }
        note({ type: "columns", description: JSON.stringify(columns) });
        for (const c of columns.slice(1))
          for (const k of ["x", "y", "width", "height", "nameY"] as const)
            expect.soft(Math.abs(c[k] - columns[0]![k]), `${c.state}: column ${k} jumped`).toBeLessThanOrEqual(0.5);
        await capture("study-place-wrong");

        // AC 20: revealed: a double-click / double tap opens the quick report; a right-click the full menu.
        const quiet = { x: frame.x + frame.width / 2, y: frame.y + 20 };
        // WebKit's synthetic touch taps raise no dblclick (Playwright): a mouse double-click there.
        if (size.width < 768 && browserName === "chromium") {
          await page.touchscreen.tap(quiet.x, quiet.y);
          await page.touchscreen.tap(quiet.x, quiet.y);
        } else await page.mouse.dblclick(quiet.x, quiet.y);
        await expect(id(page, "study.report.wrong"), "double tap on the revealed card: no quick report").toBeVisible();
        await page.keyboard.press("Escape");
        await expect(id(page, "study.report.wrong")).toBeHidden();
        await page.mouse.click(quiet.x, quiet.y, { button: "right" });
        await expect(
          id(page, "study.report.reasons"),
          "right-click on the revealed card: not the full menu",
        ).toBeVisible();
        await expect(id(page, "study.menu.settings")).toBeVisible();
        await capture("study-place-revealed-menu");
        await page.keyboard.press("Escape");
        await expect(id(page, "study.menu.settings")).toBeHidden();
        await expect(id(page, "study.place.pick")).toBeVisible();

        // AC 19 / 20: Forgot; Back (b) shows the past card: revealed, answer framed, no pick.
        await id(page, "study.rate.again").click();
        await expect(id(page, "study.place.station")).not.toHaveText("Châtelet");
        await page.keyboard.press("b");
        await expect(id(page, "study.rated")).toBeVisible();
        await expect(id(page, "study.place.answer")).toHaveAttribute("aria-label", "Châtelet");
        await expect(id(page, "study.place.pick")).toHaveCount(0);
        await capture("study-place-past");
      });

      test(`place_gaveUp_${size.width}_${scheme}: right-click on the hidden map, Space / Enter give up, double tap reveals once (AC 15, 18, 20)`, async ({
        page,
        browserName,
      }) => {
        test.setTimeout(90_000);
        const capture = (state: string) => shot(page, browserName, `web-${state}-${size.width}-${scheme}`);
        const user = await importPlace();
        await signIn(page, user);
        await expect(id(page, "study.place")).toBeVisible();
        await page.waitForTimeout(400);

        // AC 20: the hidden card's menu is the app section; the press selects nothing.
        const d = await centre(page, DOT.laDefense);
        await page.mouse.click(d.x, d.y, { button: "right" });
        await expect(id(page, "study.menu.settings")).toBeVisible();
        const shown = await menuRows(page);
        for (const row of APP_MENU) expect(shown, `hidden place card: ${row} missing`).toContain(row);
        for (const row of ["study.report.ask", "study.report.reasons", "study.report.wrong"])
          expect(shown, `hidden place card: card row ${row} in the menu (decision 8: app section)`).not.toContain(row);
        await capture("study-place-hidden-menu");
        await page.keyboard.press("Escape");
        await expect(id(page, "study.menu.settings")).toBeHidden();
        await expect(id(page, "study.place.selected")).toHaveCount(0);
        await expectHidden(page, "after the menu");

        // AC 18: Space with no selection: answer framed and named, no pick, no result.
        await page.keyboard.press("Space");
        await expect(id(page, "study.place.answer")).toHaveAttribute("aria-label", "La Défense");
        await expect(id(page, "study.place.pick")).toHaveCount(0);
        // "Nothing" under the map: the web keeps an empty result element (iOS has none); no visible text either way.
        await expect(id(page, "study.place.result")).toHaveText("");
        await expect(id(page, "study.rate.good")).toBeVisible();
        await page.waitForTimeout(600);
        await capture("study-place-gaveup");

        // AC 18: Enter with no pick gives up too.
        await id(page, "study.rate.good").click();
        await expect(id(page, "study.place.station")).not.toHaveText("La Défense");
        const second = (await id(page, "study.place.station").textContent())!.trim();
        await page.waitForTimeout(400);
        await page.keyboard.press("Enter");
        await expect(id(page, "study.place.answer")).toHaveAttribute("aria-label", second);
        await expect(id(page, "study.place.pick")).toHaveCount(0);
        await expect(id(page, "study.place.result")).toHaveText("");

        // AC 15: a double tap on a dot reveals once with that dot as the pick; the second tap changes nothing (no quick
        // report, same pick), and nothing pending shows in between.
        await id(page, "study.rate.good").click();
        await expect(id(page, "study.place.station")).not.toHaveText(second);
        const third = (await id(page, "study.place.station").textContent())!.trim();
        expect(third, "the La Défense dot would be the right answer").not.toBe("La Défense");
        await page.waitForTimeout(400);
        await watchPending(page);
        const ms = await doubleTap(page, await centre(page, DOT.laDefense));
        console.log(`double tap on a hidden dot ${browserName} ${size.width} ${scheme}: ${ms.toFixed(0)} ms`);
        await expect(id(page, "study.place.result")).toHaveText(/^You picked La Défense · [0-9]+\.[0-9] km away$/);
        await expect(id(page, "study.place.answer")).toHaveAttribute("aria-label", third);
        await expect(id(page, "study.place.pick")).toHaveAttribute("aria-label", "Your pick: La Défense");
        await expectNoPending(page, PAPER[scheme].background, "double tap");
        await expect(id(page, "study.report.wrong"), "the second tap opened the quick report").toBeHidden();
        await expect(id(page, "study.menu.settings"), "the second tap opened the menu").toBeHidden();
        await expect(id(page, "study.place.pick")).toHaveAttribute("aria-label", "Your pick: La Défense");
        await capture("study-place-doubletap");
      });
    });
  }
}

// Spec 064: the place card names one line. Paris lines 1, 4, 7, 11, 14 imported with `place` only (Châtelet is on all
// five, La Défense on 1 only); every other card rated Good over REST, so La Défense and Châtelet are the due cards.
// Hidden Châtelet: one roundel "1" and a bare receded "+" (`study.lines.more`, "and other lines"), no other line or count;
// revealed (Show answer, then a wrong tap, then a right tap, each after an Again that re-serves the same card, spec
// 048): 1 4 7 11 14, no mark, the name, map and badge row where they were. Every frame of each Again → next front is
// sampled (rAF + MutationObserver) for a flash of the revealed row on the re-served hidden face.
// Shots: web-study-place-oneline-{front,revealed,single}-<w>-<scheme>.png.

const ONELINE_LINES = ["1", "4", "7", "11", "14"];

type Box4 = { x: number; y: number; width: number; height: number };

/** The place card's badge row (the stage's 44 px row) and its "Lines" group. */
async function badgeRowOf(page: Page) {
  return id(page, "study.front")
    .first()
    .evaluate((s) => {
      const r = (e: Element) => {
        const b = e.getBoundingClientRect();
        return { x: b.x, y: b.y, width: b.width, height: b.height };
      };
      const group = s.querySelector('[role="group"][aria-label="Lines"]');
      const row = group?.parentElement ?? null;
      return { row: row ? r(row) : null, group: group ? r(group) : null };
    });
}

/** Visible line marks in the badge row (every role=img, the fading-out copy included), with their opacity chain. */
async function visibleMarks(page: Page) {
  return page.evaluate(() => {
    const group = document.querySelector('[data-testid="study.front"] [role="group"][aria-label="Lines"]');
    if (!group) return [];
    const opacity = (e: Element | null) => {
      let o = 1;
      for (let n = e; n && n !== document.body; n = n.parentElement) o *= Number(getComputedStyle(n).opacity);
      return o;
    };
    return [...group.querySelectorAll('[role="img"]')]
      .map((e) => ({ label: e.getAttribute("aria-label") ?? "", opacity: opacity(e) }))
      .filter((m) => m.opacity > 0.05);
  });
}

/** Records every frame from now: the station name, whether the face is hidden (Show answer present, no rating row),
 *  and the visible marks in the badge row. */
async function watchRow(page: Page) {
  await page.evaluate(() => {
    const frames: { t: number; station: string; hidden: boolean; marks: string[] }[] = [];
    const t0 = performance.now();
    const look = () => {
      const station = document.querySelector('[data-testid="study.place.station"]')?.textContent?.trim() ?? "";
      const hidden =
        !!document.querySelector('[data-testid="study.reveal"]') &&
        !document.querySelector('[data-testid="study.rate.good"]');
      const group = document.querySelector('[data-testid="study.front"] [role="group"][aria-label="Lines"]');
      const opacity = (e: Element | null) => {
        let o = 1;
        for (let n = e; n && n !== document.body; n = n.parentElement) o *= Number(getComputedStyle(n).opacity);
        return o;
      };
      const marks = group
        ? [...group.querySelectorAll('[role="img"]')]
            .filter((e) => opacity(e) > 0.05 && e.getBoundingClientRect().width > 0)
            .map((e) => e.getAttribute("aria-label") ?? "")
        : [];
      frames.push({ t: Math.round(performance.now() - t0), station, hidden, marks });
    };
    const mo = new MutationObserver(look);
    mo.observe(document.body, { subtree: true, childList: true, attributes: true, characterData: true });
    let on = true;
    const tick = () => {
      look();
      if (on) requestAnimationFrame(tick);
    };
    requestAnimationFrame(tick);
    (window as unknown as { __row: unknown }).__row = { frames, stop: () => ((on = false), mo.disconnect()) };
  });
}

async function stopRow(page: Page) {
  return page.evaluate(() => {
    const w = (
      window as unknown as {
        __row: { stop: () => void; frames: { t: number; station: string; hidden: boolean; marks: string[] }[] };
      }
    ).__row;
    w.stop();
    return w.frames;
  });
}

/** Spec 064 AC 4: the hidden Châtelet face: one roundel "1", one receded bare "+", no other line or count. */
async function expectOneLineFront(page: Page, scheme: "light" | "dark", what: string) {
  const roundels = id(page, "study.lines.roundel");
  await expect(roundels, `${what}: roundels`).toHaveCount(1);
  await expect(roundels.first()).toHaveAccessibleName("1");
  const more = id(page, "study.lines.more");
  await expect(more, `${what}: study.lines.more`).toHaveCount(1);
  await expect(more).toBeVisible();
  await expect(more).toHaveAccessibleName("and other lines");
  await expect(more).toHaveText("+");
  const look = await more.evaluate((e) => {
    const probe = document.createElement("span");
    probe.className = "text-ink-receded";
    e.parentElement!.append(probe);
    const want = getComputedStyle(probe).color;
    probe.remove();
    const cs = getComputedStyle(e);
    const r = e.getBoundingClientRect();
    const roundel = document.querySelector('[data-testid="study.lines.roundel"]')!.getBoundingClientRect();
    return {
      color: cs.color,
      want,
      background: cs.backgroundColor,
      border: cs.borderTopWidth + cs.borderRightWidth + cs.borderBottomWidth + cs.borderLeftWidth,
      shadow: cs.boxShadow,
      outline: cs.outlineStyle,
      svg: e.querySelectorAll("svg, circle, rect").length,
      fontSize: cs.fontSize,
      fontWeight: cs.fontWeight,
      box: { width: r.width, height: r.height },
      midDy: r.y + r.height / 2 - (roundel.y + roundel.height / 2),
      gap: r.x - (roundel.x + roundel.width),
    };
  });
  note({ type: `${what}: mark (${scheme})`, description: JSON.stringify(look) });
  expect.soft(look.color, `${what}: the mark isn't text-ink-receded (064 AC 11)`).toBe(look.want);
  expect.soft(look.background, `${what}: the mark has a fill`).toBe("rgba(0, 0, 0, 0)");
  expect.soft(look.border, `${what}: the mark has a ring`).toBe("0px0px0px0px");
  expect.soft(look.shadow, `${what}: the mark has a shadow ring`).toBe("none");
  expect.soft(look.svg, `${what}: the mark draws a shape`).toBe(0);
  expect.soft(look.box, `${what}: the mark's box (size-7)`).toEqual({ width: 28, height: 28 });
  expect.soft(Math.abs(look.midDy), `${what}: mark off the roundel's middle`).toBeLessThanOrEqual(0.5);
  expect.soft(Math.abs(look.gap - 8), `${what}: roundel → mark gap ${look.gap} (gap-2)`).toBeLessThanOrEqual(0.5);
  // No other line and no count anywhere on the card's visible text.
  const text = await id(page, "study.front")
    .first()
    .evaluate((e) => (e as HTMLElement).innerText);
  const words = text.split(/\s+/).filter(Boolean);
  for (const l of ["4", "7", "11", "14"])
    expect.soft(words, `${what}: "${l}" shown on the hidden card`).not.toContain(l);
  expect.soft(/\+\s*\d/.test(text), `${what}: a count on the hidden card ('${text}')`).toBe(false);
  expect.soft(await visibleMarks(page), `${what}: visible marks`).toEqual([
    { label: "1", opacity: 1 },
    { label: "and other lines", opacity: 1 },
  ]);
}

/** Spec 064 AC 6: revealed, five roundels 1 4 7 11 14 in order, no `study.lines.more` (none visible, none named). */
async function expectAllLines(page: Page, what: string) {
  const roundels = id(page, "study.lines.roundel");
  await expect(roundels, `${what}: roundels`).toHaveCount(5);
  for (const [i, r] of (await roundels.all()).entries()) await expect(r).toHaveAccessibleName(ONELINE_LINES[i]!);
  await expect(id(page, "study.lines.more"), `${what}: study.lines.more`).toHaveCount(0);
  await page.waitForTimeout(700); // the cross-fade
  const marks = await visibleMarks(page);
  expect
    .soft(
      marks.map((m) => m.label),
      `${what}: visible marks after the cross-fade`,
    )
    .toEqual(ONELINE_LINES);
  // The faded-out hidden copy stays out of the accessibility tree.
  await expect(page.getByRole("img", { name: "and other lines" }), `${what}: an accessible "+"`).toHaveCount(0);
}

async function stageBoxes(page: Page) {
  const b = await badgeRowOf(page);
  return {
    station: (await id(page, "study.place.station").boundingBox())! as Box4,
    map: (await id(page, "study.place").boundingBox())! as Box4,
    badgeRow: b.row!,
    badgeGroupHeight: b.group!.height,
  };
}

function expectStill(
  a: Awaited<ReturnType<typeof stageBoxes>>,
  b: Awaited<ReturnType<typeof stageBoxes>>,
  what: string,
) {
  const deltas: Record<string, number> = {};
  for (const key of ["station", "map", "badgeRow"] as const)
    for (const k of ["x", "y", "width", "height"] as const)
      deltas[`${key}.${k}`] = Math.round((b[key][k] - a[key][k]) * 10) / 10;
  deltas.badgeGroupHeight = Math.round((b.badgeGroupHeight - a.badgeGroupHeight) * 10) / 10;
  note({ type: `${what}: reveal deltas (px)`, description: JSON.stringify(deltas) });
  for (const [k, d] of Object.entries(deltas)) {
    // The badge row's content re-centres under the cross-fade (accepted); its own box and height stay.
    expect.soft(Math.abs(d), `${what}: ${k} moved ${d} px on reveal (064 AC 7)`).toBeLessThanOrEqual(1);
  }
}

/** Again on the revealed Châtelet card: the same card comes back hidden (spec 048), and no frame of the hand-over
 *  shows the revealed row (more than one roundel, or any of 4 7 11 14) on the hidden face. */
async function againAndWatch(page: Page, what: string) {
  await watchRow(page);
  await id(page, "study.rate.again").click();
  // The API serves a failed card again after its learning step (≈ 1 min, "Next card in …" until then; the iOS live
  // run saw 45 s): Châtelet is the only card left, so wait past it.
  await expect(id(page, "study.reveal"), `${what}: no hidden face after Again`).toBeVisible({ timeout: 100_000 });
  await expect(id(page, "study.place.station"), `${what}: Again didn't re-serve Châtelet`).toHaveText("Châtelet");
  await page.waitForTimeout(1200);
  const frames = await stopRow(page);
  const flash = frames.filter(
    (f) =>
      f.hidden &&
      f.station === "Châtelet" &&
      (f.marks.filter((m) => m !== "and other lines").length > 1 ||
        f.marks.some((m) => ["4", "7", "11", "14"].includes(m))),
  );
  const states = [
    ...new Set(frames.map((f) => `${f.station}|${f.hidden ? "hidden" : "revealed"}|${f.marks.join(" ")}`)),
  ];
  note({
    type: `${what}: Again hand-over`,
    description: `${frames.length} samples; states in order: ${states.join(" → ")}; flash frames ${flash.length}${flash.length ? ` (first at ${flash[0]!.t} ms: ${flash[0]!.marks.join(" ")})` : ""}`,
  });
  expect.soft(flash.length, `${what}: the revealed row flashed on the re-served hidden face`).toBe(0);
}

for (const size of [
  { width: 390, height: 844 },
  { width: 1280, height: 800 },
]) {
  for (const scheme of ["light", "dark"] as const) {
    test.describe(() => {
      test.use({
        viewport: size,
        deviceScaleFactor: 2,
        colorScheme: scheme,
        hasTouch: size.width === 390,
        allowConsole: webkitShot,
      });

      test(`place_oneLine_${size.width}_${scheme}: hidden "1 +", revealed 1 4 7 11 14 in place (Show answer, wrong, right), single-line La Défense, no flash on Again (064 AC 4-7, 11)`, async ({
        page,
        browserName,
      }) => {
        test.setTimeout(480_000);
        const capture = (state: string) => shot(page, browserName, `web-${state}-${size.width}-${scheme}`);
        const user = await newUser();
        // Line 1 is enough: a place card lists every line of its station (Châtelet 1 4 7 11 14, La Défense 1).
        const imported = await rest(user, "POST", "/networks", {
          network: "Paris metro",
          angles: ["place"],
          lines: ["1"],
        });
        note({ type: "oneLine import", description: `cards_added ${imported.cards_added}` });
        const cards: { id: string; fields: { name: string } }[] = await rest(user, "GET", "/cards");
        for (const c of cards)
          if (c.fields.name !== "Châtelet" && c.fields.name !== "La Défense")
            await rest(user, "POST", `/cards/${c.id}/review`, { rating: "good" });
        const [first] = await rest(user, "GET", "/cards/due?limit=1");
        note({
          type: "oneLine first due",
          description: `${first?.transit?.place?.station}: ${(first?.transit?.lines ?? []).map((l: { line: string }) => l.line).join(" ")}`,
        });
        await signIn(page, user);
        await expect(id(page, "study.place")).toBeVisible();
        await page.mouse.move(0, 0);
        await page.waitForTimeout(600);

        // La Défense (line 1 only), when it is served first: one roundel, no mark, on both faces (AC 5).
        if ((await id(page, "study.place.station").textContent())?.trim() === "La Défense") {
          await expect(id(page, "study.lines.roundel")).toHaveCount(1);
          await expect(id(page, "study.lines.roundel").first()).toHaveAccessibleName("1");
          await expect(id(page, "study.lines.more"), "La Défense: a mark on a single-line card").toHaveCount(0);
          await capture("study-place-oneline-single");
          const before = await stageBoxes(page);
          await id(page, "study.reveal").click();
          await expect(id(page, "study.rate.good")).toBeVisible();
          await expect(id(page, "study.lines.roundel")).toHaveCount(1);
          await expect(id(page, "study.lines.more")).toHaveCount(0);
          await page.waitForTimeout(700);
          expect
            .soft(await visibleMarks(page), "La Défense revealed: one roundel")
            .toEqual([{ label: "1", opacity: 1 }]);
          expectStill(before, await stageBoxes(page), "La Défense");
          await id(page, "study.rate.good").click();
        } else note({ type: "oneLine order", description: "Châtelet served before La Défense" });

        // Châtelet hidden: "1 +".
        await expect(id(page, "study.place.station")).toHaveText("Châtelet");
        await expect(id(page, "study.reveal")).toBeVisible();
        await page.mouse.move(0, 0);
        await page.waitForTimeout(700);
        await expectOneLineFront(page, scheme, "Châtelet front");
        await capture("study-place-oneline-front");

        // 1. Show answer.
        let before = await stageBoxes(page);
        await id(page, "study.reveal").click();
        await expect(id(page, "study.rate.good")).toBeVisible();
        await expectAllLines(page, "Châtelet Show answer");
        expectStill(before, await stageBoxes(page), "Châtelet Show answer");
        await capture("study-place-oneline-revealed");

        // 2. Again → the same card, hidden again (no flash); a wrong tap (Les Halles).
        await againAndWatch(page, "Again 1");
        await page.mouse.move(0, 0);
        await page.waitForTimeout(400);
        await expectOneLineFront(page, scheme, "Châtelet re-served");
        before = await stageBoxes(page);
        await tapDot(page, DOT.lesHalles);
        await expect(id(page, "study.place.result")).toHaveText("You picked Les Halles · 0.4 km away");
        await expectAllLines(page, "Châtelet wrong tap");
        expectStill(before, await stageBoxes(page), "Châtelet wrong tap");

        // 3. Again → the same card; a right tap.
        await againAndWatch(page, "Again 2");
        await page.mouse.move(0, 0);
        await page.waitForTimeout(400);
        before = await stageBoxes(page);
        await tapDot(page, DOT.chatelet);
        await expect(id(page, "study.place.result")).toHaveText("Right");
        await expectAllLines(page, "Châtelet right tap");
        expectStill(before, await stageBoxes(page), "Châtelet right tap");
      });
    });
  }
}

test.describe(() => {
  test.use({
    viewport: { width: 390, height: 844 },
    deviceScaleFactor: 2,
    colorScheme: "light",
    hasTouch: true,
    // The load/error test fails the map fetch on purpose (503): the browser logs it.
    allowConsole: { patterns: [...webkitShot.patterns, /status of 503 .*\/networks\/[^/]+\/map$/] },
  });

  test("place_forest_390: one tap reveals Right in forest, no pending frame (AC 13, 23)", async ({
    page,
    browserName,
  }) => {
    test.skip(browserName === "webkit", "forest: Chromium only");
    const user = await importPlace();
    await page.addInitScript(() => localStorage.setItem("theme", "forest"));
    await signIn(page, user);
    await expect(id(page, "study.place")).toBeVisible();
    await expectPaper(page, PAPER.forest.background, "forest front");
    await page.waitForTimeout(400);
    await shot(page, browserName, "web-study-place-front-390-forest");
    await watchPending(page);
    await tapDot(page, DOT.laDefense);
    await expect(id(page, "study.place.result")).toHaveText("Right");
    await expectNoPending(page, PAPER.forest.background, "forest tap");
    await shot(page, browserName, "web-study-place-right-390-forest");
  });

  test("place_reduceMotion_390: Reduce Motion: one tap reveals at once, never the placeTint (AC 13)", async ({
    page,
    browserName,
  }) => {
    await page.emulateMedia({ reducedMotion: "reduce" });
    const user = await importPlace();
    await signIn(page, user);
    await expect(id(page, "study.place")).toBeVisible();
    await page.waitForTimeout(400);
    await watchPending(page);
    await tapDot(page, DOT.pontDeNeuilly);
    await expect(id(page, "study.place.result")).toHaveText(/^You picked Pont de Neuilly · [0-9]+\.[0-9] km away$/);
    await expectNoPending(page, PAPER.light.background, "reduced tap");
    expect((await rootState(page)).scale).toBe(1);
    await shot(page, browserName, "web-study-place-wrong-reduced-390-light");
  });

  test("place_loadError_390: spinner while the map loads, error + Try again on failure (AC 11)", async ({
    page,
    browserName,
  }) => {
    test.skip(browserName === "webkit", "Chromium only (route timing)");
    const user = await importPlace();
    let release: () => void = () => {};
    const held = new Promise<void>((r) => (release = r));
    let fail = false;
    await page.route("**/networks/*/map", async (route) => {
      if (fail) return route.fulfill({ status: 503, body: "down" });
      await held;
      await route.continue();
    });
    await signIn(page, user);
    await expect(id(page, "study.place.loading")).toBeVisible();
    await expect(id(page, "study.place.station")).toHaveText("La Défense");
    await expectCentredInSlot(page, "study.place.loading");
    await shot(page, browserName, "web-study-place-loading-390-light");
    release();
    await expect(id(page, "study.place")).toBeVisible();
    await expect(id(page, "study.place.loading")).toHaveCount(0);

    fail = true;
    await page.reload();
    await expect(id(page, "study.place.retry")).toBeVisible();
    await expect(id(page, "study.place")).toHaveCount(0);
    await expectCentredInSlot(page, "study.place.retry");
    await shot(page, browserName, "web-study-place-error-390-light");
    fail = false;
    await id(page, "study.place.retry").click();
    await expect(id(page, "study.place")).toBeVisible();
    await page.waitForTimeout(300);
    expectStartZoom(
      await id(page, "study.place").getAttribute("data-value"),
      (await id(page, "study.place").boundingBox())!,
      "after Try again",
    );
  });

  test("place_editor_390: the station view lists Place (AC 24)", async ({ page, browserName }) => {
    const user = await importPlace();
    await signIn(page, user);
    const [chatelet] = await rest(user, "GET", `/notes?query=${encodeURIComponent("châtelet")}`);
    await id(page, "study.deck").click();
    await id(page, "deck.search").fill("châtelet");
    await expect(id(page, "deck.count")).toHaveText("1 note · 1 card"); // the 0.3 s search settled: the row stays put
    await id(page, `deck.row.${chatelet.id}`).click();
    await expect(id(page, "editor.station")).toBeVisible();
    const cards = (await id(page, "editor.station.cards").innerText()).split("\n").map((t) => t.trim());
    expect(cards).toEqual(["Place"]);
    await shot(page, browserName, "web-editor-station-place-390-light");
  });
});

// Spec 057 AC 15 (N11, N13; manager 2026-12-23 a): revealed place card at 1280 × 900, Pont de Neuilly answer, La Défense
// pick: line 1's `study.place.roundel` on its own stroke, served lines first, clear of the labels and the ring; a line
// that only clips a corner of the clear area (line 3's west end) may have none; the front shows none; AC 17 at 900.
for (const scheme of ["light", "dark"] as const) {
  test.describe(() => {
    test.use({
      viewport: { width: 1280, height: 900 },
      deviceScaleFactor: 2,
      colorScheme: scheme,
      allowConsole: webkitShot,
    });

    test(`place_revealRoundels_1280x900_${scheme}: Pont de Neuilly, pick La Défense: roundel 1 on its stroke, none on the front (057 AC 15, 17)`, async ({
      page,
      browserName,
    }) => {
      test.setTimeout(90_000);
      const user = await importPlace();
      await signIn(page, user);
      await serveFirst(page, user, "Pont de Neuilly");
      await page.mouse.move(0, 0);
      await page.waitForTimeout(400);
      const frame = (await id(page, "study.place").boundingBox())!;
      const z0 = startZoom(frame);
      test.info().annotations.push({
        type: "1280×900 slot / start",
        description: `${frame.width}×${frame.height}, z0 ${(z0 * 100).toFixed(1)} %, value ${await id(page, "study.place").getAttribute("data-value")}`,
      });
      // AC 16 / 057 AC 17 (061 N13 amended 2027-01-01): max(box fit, width fill) on the frame drawn.
      expectStartZoom(await id(page, "study.place").getAttribute("data-value"), frame, "Pont de Neuilly 1280 × 900");
      await expectBaseFillsWidth(page, PAPER[scheme].background, "Pont de Neuilly front 900");
      await expect(id(page, "study.place.roundel"), "front: roundels").toHaveCount(0);
      await shot(page, browserName, `web-study-place-front-pontdeneuilly-1280x900-${scheme}`);

      await tapDot(page, DOT.laDefense);
      await expect(id(page, "study.place.pick")).toHaveAttribute("aria-label", "Your pick: La Défense");
      await expect(id(page, "study.place.answer")).toHaveAttribute("aria-label", "Pont de Neuilly");
      await page.waitForTimeout(800);
      const roundels = (await id(page, "study.place.roundel").allTextContents()).map((t) => t.trim());
      note({ type: "revealed roundels", description: roundels.join(", ") });
      expect(roundels[0], `served line 1 first (${roundels.join(", ")})`).toBe("1");

      const geo = await page.evaluate(() => {
        const svg = document.querySelector('[data-testid="study.place"]') as SVGSVGElement;
        const rect = (r: DOMRect) => ({ x: r.x, y: r.y, width: r.width, height: r.height });
        const roundels = [...document.querySelectorAll('[data-testid="study.place.roundel"]')].map((g) => {
          const box = g.querySelector("rect")!;
          return {
            line: g.textContent!.trim(),
            color: box.getAttribute("fill"),
            box: rect(box.getBoundingClientRect()),
          };
        });
        const labels = [...svg.querySelectorAll("text")]
          // Not a roundel's own number (its <text>, drawn inside the roundel).
          .filter(
            (t) =>
              !t.closest(".invisible") &&
              !t.closest('[data-testid="study.place.roundel"]') &&
              t.getBoundingClientRect().width > 0,
          )
          .map((t) => ({ text: t.textContent!.trim(), box: rect(t.getBoundingClientRect()) }));
        const ring = svg.querySelector('[data-testid="study.place.answer"] circle')!.getBoundingClientRect();
        const strokes = [...svg.querySelectorAll('[data-testid="study.place.stroke"]')] as SVGPathElement[];
        const onStroke = roundels.map((r) => {
          const c = { x: r.box.x + r.box.width / 2, y: r.box.y + r.box.height / 2 };
          let best = Infinity;
          for (const path of strokes.filter((p) => p.getAttribute("stroke") === r.color)) {
            const m = path.getScreenCTM()!;
            const len = path.getTotalLength();
            for (let i = 0; i <= 600; i++) {
              const p = path.getPointAtLength((len * i) / 600).matrixTransform(m);
              best = Math.min(best, Math.hypot(p.x - c.x, p.y - c.y));
            }
          }
          return {
            line: r.line,
            distance: best,
            width: Number(strokes.find((p) => p.getAttribute("stroke") === r.color)?.getAttribute("stroke-width") ?? 0),
          };
        });
        return { roundels, labels, ring: { x: ring.x + ring.width / 2, y: ring.y + ring.height / 2 }, onStroke };
      });
      note({ type: "revealed geometry", description: JSON.stringify(geo) });
      for (const s of geo.onStroke)
        expect
          .soft(s.distance, `roundel ${s.line} not on its stroke (${s.distance.toFixed(1)} px)`)
          .toBeLessThanOrEqual(s.width / 2 + 2);
      const scale = (geo.roundels[0]?.box.height ?? 20) / 20;
      for (const r of geo.roundels) {
        const b = r.box;
        const d = Math.hypot(
          Math.max(b.x - geo.ring.x, 0, geo.ring.x - (b.x + b.width)),
          Math.max(b.y - geo.ring.y, 0, geo.ring.y - (b.y + b.height)),
        );
        expect
          .soft(d, `roundel ${r.line} ${d.toFixed(1)} px from the answer ring's centre (≥ 33)`)
          .toBeGreaterThanOrEqual(33 * scale - 0.5);
        for (const l of geo.labels) {
          const gap = Math.max(
            l.box.x - (b.x + b.width),
            b.x - (l.box.x + l.box.width),
            l.box.y - (b.y + b.height),
            b.y - (l.box.y + l.box.height),
          );
          expect.soft(gap, `roundel ${r.line} overlaps label '${l.text}'`).toBeGreaterThan(0);
        }
        expect
          .soft(
            b.x >= frame.x &&
              b.x + b.width <= frame.x + frame.width &&
              b.y >= frame.y &&
              b.y + b.height <= frame.y + frame.height,
            `roundel ${r.line} outside the frame`,
          )
          .toBe(true);
      }
      // Frozen on reveal: nothing moves, so the roundels stay.
      await page.mouse.move(frame.x + frame.width / 2, frame.y + frame.height / 2);
      await page.mouse.wheel(0, -300);
      await page.waitForTimeout(400);
      await expect(id(page, "study.place.roundel")).toHaveCount(roundels.length);
      await shot(page, browserName, `web-study-place-wrong-pontdeneuilly-1280x900-${scheme}`);
    });
  });
}

// Regression (QA 056 web bug 1): on WebKit desktop a drag on the map left the caret by its svg and made input slow.
// Station cards no longer hold (2026-12-17; the held-input check is geo_heldInput_1280 on 056's pin): here presses on
// the hidden station map stay fast after the same set-up, a double-click on a dot reveals once, keys zoom, text off
// the map stays selectable.
test.describe(() => {
  test.use({
    viewport: { width: 1280, height: 800 },
    deviceScaleFactor: 2,
    colorScheme: "light",
    allowConsole: webkitShot,
  });

  test("place_hiddenInput_1280: presses stay fast on the hidden map after a drag; zoom keys; text selectable; double-click reveals once (AC 12, 14, 15)", async ({
    page,
    browserName,
  }) => {
    const user = await importPlace();
    await signIn(page, user);
    await expect(id(page, "study.place")).toBeVisible();
    await page.waitForTimeout(450);

    // place_study's opening clicks (an empty spot on the map, then the station name) and a drag on the map: the
    // set-up that made WebKit slow before the fix.
    const map = (await id(page, "study.place").boundingBox())!;
    // 057: at the start zoom (≈ 241 %) 051's "0.85 s" corner hits a dot; any spot clear of dots (also 30 px right).
    const opening = await emptySpot(page);
    await page.mouse.click(opening.x, opening.y);
    await id(page, "study.place.station").click();
    await page.waitForTimeout(300);
    await page.mouse.move(map.x + map.width * 0.7, map.y + map.height * 0.7);
    await page.mouse.down();
    await page.mouse.move(map.x + map.width * 0.5, map.y + map.height * 0.5, { steps: 8 });
    await page.mouse.up();
    await page.waitForTimeout(300);
    const empty = await emptySpot(page); // the drag pans at ≈ 241 %: find the spot again

    // Clicks on empty map (no dot within 22 px; 30 px apart): each handled in < 150 ms, and none answers.
    const lags: number[] = [];
    for (const dx of [0, 30, 0, 30, 0]) {
      lags.push(await clickLag(page, { x: empty.x + dx, y: empty.y }));
      await page.waitForTimeout(150);
    }
    console.log(`click lags ${browserName} place_hiddenInput_1280: ${lags.map((l) => l.toFixed(0)).join(", ")} ms`);
    test.info().annotations.push({
      type: `${browserName} click lags (ms)`,
      description: lags.map((l) => l.toFixed(0)).join(", "),
    });
    expect(Math.max(...lags), `mouse click (down + up) on the hidden map: ${lags.join(", ")} ms`).toBeLessThan(150);
    await expectHidden(page, "empty clicks");

    // The map's keys still work after mouse presses on it (no focus needed).
    const start = await id(page, "study.place").getAttribute("data-value");
    expectStartZoom(start, (await id(page, "study.place").boundingBox())!, "AC 16 (N13 max rule): 1280 × 800 front");
    await page.keyboard.press("+");
    await expect(id(page, "study.place")).not.toHaveAttribute("data-value", start!);
    await page.keyboard.press("-");
    await expect(id(page, "study.place")).toHaveAttribute("data-value", start!);

    // Text off the map is still selectable with the mouse: drag across the station name.
    const name = (await id(page, "study.place.station").boundingBox())!;
    await page.mouse.move(name.x + 1, name.y + name.height / 2);
    await page.mouse.down();
    await page.mouse.move(name.x + name.width - 1, name.y + name.height / 2, { steps: 5 });
    await page.mouse.up();
    const selected = await page.evaluate(() => getSelection()?.toString() ?? "");
    expect(selected.length, `selected text: '${selected}'`).toBeGreaterThan(3);
    await expectHidden(page, "text selection");

    // Back to 1× (the drag above panned the 228 % start view: Pont de Neuilly may have left the frame).
    for (let i = 0; i < 3; i++) await page.keyboard.press("-");
    await expect(id(page, "study.place")).toHaveAttribute("data-value", "Zoom 100%");
    await page.waitForTimeout(300);
    // A double-click on a dot: handled fast, reveals once (wrong pick), the second click opens nothing.
    await watchPending(page);
    const ms = await doubleTap(page, await centre(page, DOT.pontDeNeuilly));
    console.log(`double-click on a hidden dot ${browserName} 1280: ${ms.toFixed(0)} ms`);
    note({ type: `${browserName} double-click (ms)`, description: ms.toFixed(0) });
    // The first click reveals: WebKit renders the reveal on the main thread (≈ 170-230 ms isolated, up to 330 ms under
    // a loaded suite; Chromium ≈ 30 ms) before the second click is handled. The pre-fix held lag was 819 ms.
    expect(ms, "double-click on the hidden map handled slowly").toBeLessThan(500);
    await expect(id(page, "study.place.pick")).toHaveAttribute("aria-label", "Your pick: Pont de Neuilly");
    await expectNoPending(page, PAPER.light.background, "double-click");
    await expect(id(page, "study.report.wrong"), "the second click opened the quick report").toBeHidden();
    await expect(id(page, "study.menu.settings"), "the second click opened the menu").toBeHidden();
    await shot(page, browserName, "web-study-place-doubleclick-1280-light");
  });
});

// Spec 065: labels stay put while panning. Châtelet's hidden place card at ≈ 4× ("+" once from the ≈ 193 % start at
// 390: bucket 4, laid out at 3.36×, so landmarks show), dragged 120 px right, 240 left, 120 right, 120 down, 240 up.
// After each drag every landmark's text box moves by exactly Châtelet's dot's delta (± 0.5), none appears or
// vanishes (AC 2, 6), one crossing an edge stays drawn (AC 3). Then at the start zoom a tap on La Défense reveals the
// wrong pick framed with Châtelet at the east margin: its name may run into the fade (065 decision 2; the revealed map
// is frozen, 051 AC 16, so it is not panned). Shots: web-place-pan-{start,moved,edge}-390-<scheme>.png.

type Rect = { x: number; y: number; width: number; height: number };

/** Every landmark's text box (no halo: getBoundingClientRect), keyed by its text. */
async function landmarkRects(page: Page): Promise<Record<string, Rect>> {
  return id(page, "study.place.landmark").evaluateAll((nodes) =>
    Object.fromEntries(
      nodes.map((n) => {
        const r = n.getBoundingClientRect();
        return [n.textContent!.trim(), { x: r.x, y: r.y, width: r.width, height: r.height }];
      }),
    ),
  );
}

/** Which frame edges a box crosses (part in, part out). */
function crossing(r: Rect, f: Rect): string[] {
  const out: string[] = [];
  if (r.x < f.x && r.x + r.width > f.x) out.push("left");
  if (r.x < f.x + f.width && r.x + r.width > f.x + f.width) out.push("right");
  if (r.y < f.y && r.y + r.height > f.y) out.push("top");
  if (r.y < f.y + f.height && r.y + r.height > f.y + f.height) out.push("bottom");
  return out;
}

/** AC 2 / 4 on screen: the same labels, each moved by the reference point's delta (± 0.5 px). */
function expectMovedWith(
  before: Record<string, Rect>,
  after: Record<string, Rect>,
  by: { x: number; y: number },
  what: string,
) {
  expect
    .soft(Object.keys(after).sort(), `${what}: the set of labels changed on a pan`)
    .toEqual(Object.keys(before).sort());
  for (const [text, a] of Object.entries(before)) {
    const b = after[text];
    if (!b) continue;
    const dx = b.x - a.x - by.x;
    const dy = b.y - a.y - by.y;
    expect
      .soft(
        Math.max(Math.abs(dx), Math.abs(dy)),
        `${what}: '${text}' off the pan by (${dx.toFixed(2)}, ${dy.toFixed(2)})`,
      )
      .toBeLessThanOrEqual(0.5);
  }
}

for (const scheme of ["light", "dark"] as const) {
  test.describe(() => {
    test.use({
      viewport: { width: 390, height: 844 },
      deviceScaleFactor: 2,
      colorScheme: scheme,
      hasTouch: true,
      allowConsole: webkitShot,
    });

    test(`place_panLabels_390_${scheme}: landmarks move exactly with a pan at ≈ 4×, same set and sides; a name at the edge is cut (065 AC 2, 3, 6)`, async ({
      page,
      browserName,
    }) => {
      test.setTimeout(120_000);
      const capture = (state: string) => shot(page, browserName, `web-${state}-390-${scheme}`);
      const user = await importPlace();
      await signIn(page, user);
      await serveFirst(page, user, "Châtelet");
      await page.waitForTimeout(400);
      const startPct = await zoomPct(page);
      await page.keyboard.press("+");
      await expect.poll(() => zoomPct(page)).toBeGreaterThanOrEqual(336);
      await page.waitForTimeout(500);
      note({ type: "065 zoom", description: `${startPct} % → ${await zoomPct(page)} %` });
      const frame = (await id(page, "study.place").boundingBox())!;
      let before = await landmarkRects(page);
      expect(Object.keys(before).length, "no landmark at ≈ 4× (AC 6: from a layout zoom ≥ 3)").toBeGreaterThan(0);
      let dotBefore = await centre(page, DOT.chatelet);
      note({ type: "065 start landmarks", description: Object.keys(before).join(", ") });
      await capture("place-pan-start");
      const crossed: string[] = [];
      const moves = [
        ["moved", 120, 0],
        ["left", -240, 0],
        ["back", 120, 0],
        ["down", 0, 120],
        ["up", 0, -240],
      ] as const;
      for (const [name, dx, dy] of moves) {
        const from = { x: frame.x + frame.width / 2 - dx / 2, y: frame.y + frame.height / 2 - dy / 2 };
        await page.mouse.move(from.x, from.y);
        await page.mouse.down();
        await page.mouse.move(from.x + dx, from.y + dy, { steps: 10 });
        await page.mouse.up();
        await page.waitForTimeout(400);
        const dot = await centre(page, DOT.chatelet);
        const by = { x: dot.x - dotBefore.x, y: dot.y - dotBefore.y };
        const after = await landmarkRects(page);
        note({
          type: `065 pan ${name} (${dx}, ${dy})`,
          description: `map moved (${by.x.toFixed(2)}, ${by.y.toFixed(2)}); ${Object.keys(after).join(", ")}`,
        });
        expect(Math.hypot(by.x, by.y), `${name}: the drag didn't pan`).toBeGreaterThan(20);
        expectMovedWith(before, after, by, `pan ${name}`);
        for (const [text, r] of Object.entries(after)) {
          const edges = crossing(r, frame);
          if (edges.length) crossed.push(`${text} (${name}: ${edges.join("+")})`);
        }
        await expectHidden(page, `pan ${name}`);
        if (name === "moved") await capture("place-pan-moved");
        before = after;
        dotBefore = dot;
      }
      note({ type: "065 labels crossing an edge", description: crossed.join("; ") || "none" });
      expect.soft(crossed.length, "no landmark crossed an edge in the pans (AC 3 not exercised)").toBeGreaterThan(0);

      // Wrong pick at the start zoom: La Défense (west), so Châtelet is framed at the east margin.
      await page.keyboard.press("-");
      await page.waitForTimeout(400);
      await tapDot(page, DOT.laDefense);
      await expect(id(page, "study.place.pick")).toHaveAttribute("aria-label", "Your pick: La Défense");
      await page.waitForTimeout(900);
      const names = await page.locator('[data-testid="study.place.answer"] ~ g text').evaluateAll((nodes) =>
        nodes
          .filter((n) => !n.closest('[data-testid$=".roundel"]'))
          .map((n) => {
            const r = n.getBoundingClientRect();
            return { text: n.textContent!.trim(), x: r.x, y: r.y, width: r.width, height: r.height };
          }),
      );
      const f = (await id(page, "study.place").boundingBox())!;
      note({
        type: "065 revealed names",
        description:
          names
            .map((n) => `${n.text} [${n.x.toFixed(1)}, ${(n.x + n.width).toFixed(1)}] ${crossing(n, f).join("+")}`)
            .join("; ") + ` frame [${f.x}, ${f.x + f.width}]`,
      });
      expect(
        names.map((n) => n.text),
        "the revealed names are drawn",
      ).toEqual(["Châtelet", "La Défense"]);
      await capture("place-pan-edge");
    });
  });
}

// Spec 066: landmark markers on the hidden place card. Châtelet's hidden card, zoomed with the wheel anchored at
// Châtelet's dot (as the spec's measurements) into the ≈ 3.8× (layout 3.36), ≈ 6× (4.76) and ≈ 6.8× (6.73) buckets.
// At each: AC 9's invariant on screen (every marker named and every name marked, badge ≥ 3 px from every dot, no
// name over a dot, no dot or coloured stroke in a name–badge gap; which landmarks show is not asserted), AC 1's look
// (sentence case, beside the point, ochre), AC 2 (16 px at every zoom), AC 4 (on top, outside the edge masks), AC 13
// (not tap targets), AC 14 (marker and name at one opacity, faded together near an edge). At ≈ 3.8× the map is also
// dragged 70 px up so landmarks north of the centre reach the top fade and edge: every marker and name moved by the
// dot's delta (AC 10) and still share one opacity (AC 14). Last, a click on a marker's centre picks the nearest
// station (AC 13). Shots: web-place-landmarks-central-{3p8x,6x,6p8x}, web-place-landmark-fade (≈ 3.8×),
// web-place-landmark-pan-edge, web-place-landmarks-6x, -<width>-<scheme>.png.

/** Wheel-zooms the place map at `at` until its zoom is in [lo, hi) percent, aiming at `aim`. */
async function wheelZoomTo(page: Page, at: { x: number; y: number }, lo: number, hi: number, aim: number) {
  for (let i = 0; i < 4; i++) {
    const now = await zoomPct(page);
    if (now >= lo && now < hi) break;
    await page.mouse.move(at.x, at.y);
    await page.mouse.wheel(0, -Math.log(aim / now) / 0.003);
    await page.waitForTimeout(500);
  }
  const got = await zoomPct(page);
  expect(got >= lo && got < hi, `zoom ${got} % not in [${lo}, ${hi})`).toBe(true);
  return got;
}

for (const size of [
  { width: 390, height: 844 },
  { width: 1280, height: 800 },
]) {
  for (const scheme of ["light", "dark"] as const) {
    test.describe(() => {
      test.use({
        viewport: size,
        deviceScaleFactor: 2,
        colorScheme: scheme,
        hasTouch: size.width < 768,
        allowConsole: webkitShot,
      });

      test(`place_landmarks_${size.width}_${scheme}: every marker named, clear of dots, nothing in a name–badge gap, on top, faded as one unit, at ≈ 3.8×, 6×, 6.8× (066 AC 1, 2, 4, 9, 10, 13, 14)`, async ({
        page,
        browserName,
      }) => {
        test.setTimeout(150_000);
        const capture = (state: string) => shot(page, browserName, `web-${state}-${size.width}-${scheme}`);
        const user = await importPlace();
        await signIn(page, user);
        await serveFirst(page, user, "Châtelet");
        await page.waitForTimeout(400);
        const frame = (await id(page, "study.place").boundingBox())!;
        const check = async (state: string) => {
          const units = await expectLandmarkUnits(page, "place", frame, scheme, state);
          await expectLandmarksOnTop(page, "place", false, state);
          const opacity = expectSharedOpacity(units.geometry, 40, state);
          note({
            type: `066 ${state} ${browserName} (${await zoomPct(page)} %)`,
            description: units.lines.join("; ") || "none",
          });
          note({ type: `066 ${state} opacity`, description: opacity.join("; ") || "none" });
          await expectHidden(page, state);
          return units.geometry;
        };

        await wheelZoomTo(page, await centre(page, DOT.chatelet), 336, 476, 385);
        const at38 = await check("≈ 3.8×");
        expect.soft(at38.landmarks.length, "no landmark at ≈ 3.8× (layout 3.36 ≥ 3)").toBeGreaterThan(0);
        await capture("place-landmarks-central-3p8x");
        await capture("place-landmark-fade");

        // AC 14 on screen: pan so one named landmark's unit (marker + name) sits 15 px inside its nearest frame edge
        // (in the 40 px fade), then 25 px further so it crosses the edge. Each pan moves every marker and name by
        // exactly the dot's delta (AC 10); the chosen one is faded (0 < opacity < 1, then 0) with marker and name equal.
        const drag = async (dx: number, dy: number) => {
          const from = { x: frame.x + frame.width / 2 - dx / 2, y: frame.y + frame.height / 2 - dy / 2 };
          await page.mouse.move(from.x, from.y);
          await page.mouse.down();
          await page.mouse.move(from.x + dx, from.y + dy, { steps: 12 });
          await page.mouse.up();
          await page.waitForTimeout(500);
        };
        const unitBox = (l: Landmark) => {
          const x = Math.min(l.marker.x, l.label.x);
          const y = Math.min(l.marker.y, l.label.y);
          const r = Math.max(l.marker.x + l.marker.width, l.label.x + l.label.width);
          const b = Math.max(l.marker.y + l.marker.height, l.label.y + l.label.height);
          return {
            left: x - frame.x,
            top: y - frame.y,
            right: frame.x + frame.width - r,
            bottom: frame.y + frame.height - b,
          };
        };
        // The landmark nearest its nearest frame edge (inside or outside the frame: at 390 the outskirts' landmarks
        // laid out at 3.36× are all off screen at the start view).
        const chosen = at38.landmarks
          .map((l) => {
            const [edge, inset] = Object.entries(unitBox(l)).sort((a, b) => a[1] - b[1])[0]!;
            return { l, edge, inset };
          })
          .sort((a, b) => Math.abs(a.inset - 15) - Math.abs(b.inset - 15))[0];
        expect(chosen, "no landmark laid out at ≈ 3.8× to pan into the fade").toBeTruthy();
        const dir = { left: [-1, 0], right: [1, 0], top: [0, -1], bottom: [0, 1] }[chosen!.edge as "left"]!;
        let before = Object.fromEntries(at38.landmarks.map((l) => [l.name, l]));
        let dotBefore = await centre(page, DOT.chatelet);
        const panTo = async (state: string, distance: number, want: (o: number) => boolean) => {
          await drag(dir[0]! * distance, dir[1]! * distance);
          const dotAfter = await centre(page, DOT.chatelet);
          const by = { x: dotAfter.x - dotBefore.x, y: dotAfter.y - dotBefore.y };
          expect(Math.hypot(by.x, by.y), `${state}: the drag didn't pan`).toBeGreaterThan(Math.abs(distance) / 2);
          const g = await check(state);
          expect
            .soft(g.landmarks.map((l) => l.name).sort(), `${state}: the landmark set changed`)
            .toEqual(Object.keys(before).sort());
          for (const l of g.landmarks) {
            const b = before[l.name];
            if (!b) continue;
            for (const [part, was, now] of [
              ["marker", b.marker, l.marker],
              ["name", b.label, l.label],
            ] as const) {
              const off = Math.max(Math.abs(now.x - was.x - by.x), Math.abs(now.y - was.y - by.y));
              expect
                .soft(off, `${state}: ${l.name}'s ${part} off the pan by ${off.toFixed(2)} px (AC 10)`)
                .toBeLessThanOrEqual(0.5);
            }
          }
          const it = g.landmarks.find((l) => l.name === chosen!.l.name)!;
          const inset = unitBox(it)[chosen!.edge as "left"];
          note({
            type: `066 ${state}: ${it.name}`,
            description: `${inset.toFixed(1)} px from the ${chosen!.edge} edge; marker ${it.markerOpacity.toFixed(3)}, name ${it.labelOpacity.toFixed(3)}`,
          });
          expect
            .soft(Math.abs(it.markerOpacity - it.labelOpacity), `${state}: ${it.name} marker ≠ name opacity (AC 14)`)
            .toBeLessThan(0.002);
          expect.soft(want(it.labelOpacity), `${state}: ${it.name} opacity ${it.labelOpacity} (AC 14)`).toBe(true);
          before = Object.fromEntries(g.landmarks.map((l) => [l.name, l]));
          dotBefore = dotAfter;
        };
        const first = chosen!.inset - 15;
        await panTo("in the fade", first, (o) => o > 0.02 && o < 0.98);
        await capture("place-landmark-fade-pan");
        await panTo("across the edge", 25, (o) => o < 0.002);
        await capture("place-landmark-pan-edge");
        await drag(-dir[0]! * (first + 25), -dir[1]! * (first + 25));

        await wheelZoomTo(page, await centre(page, DOT.chatelet), 476, 673, 600);
        await check("≈ 6×");
        await capture("place-landmarks-central-6x");
        await capture("place-landmarks-6x");
        await wheelZoomTo(page, await centre(page, DOT.chatelet), 673, 951, 690);
        await check("≈ 6.8×");
        await capture("place-landmarks-central-6p8x");
        // One bucket deeper (≈ 10×, layout 9.51): central landmarks have room (decision 4: a zoom step later).
        await wheelZoomTo(page, await centre(page, DOT.chatelet), 951, 1345, 1050);
        const at10 = await check("≈ 10×");
        await capture("place-landmarks-central-10x");

        // AC 13: a click on a marker is a tap on the map, not on the landmark: it picks the nearest station when a dot
        // lies within the 22 px tap radius (051), else it is an empty tap (nothing happens, as anywhere else).
        const target = at10.landmarks.find((l) => l.labelOpacity > 0.99);
        if (target) {
          const g = await landmarkGeometry(page, "place", frame);
          const m = g.landmarks.find((l) => l.name === target.name)?.marker;
          if (m) {
            const c = { x: m.x + m.width / 2, y: m.y + m.height / 2 };
            const nearest = Math.min(
              ...g.dots.map((d) => Math.hypot(d.x + d.width / 2 - c.x, d.y + d.height / 2 - c.y)),
            );
            await tapAt(page, c);
            await page.waitForTimeout(600);
            if (nearest <= 20)
              await expect(
                id(page, "study.place.answer"),
                `a click on ${target.name}'s marker (dot ${nearest.toFixed(1)} px away) didn't pick it`,
              ).toHaveCount(1);
            else if (nearest >= 24) await expectHidden(page, `click on ${target.name}'s marker, no dot within 22 px`);
            const result = (await id(page, "study.place.result").count())
              ? await id(page, "study.place.result").innerText()
              : "nothing (empty tap)";
            note({
              type: "066 marker click",
              description: `${target.name}: nearest dot ${nearest.toFixed(1)} px → ${result}`,
            });
          }
        } else note({ type: "066 marker click", description: "no landmark in the clear area at ≈ 10×" });
      });
    });
  }
}
