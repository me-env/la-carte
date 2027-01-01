import type { Page } from "@playwright/test";
import {
  addCards,
  expect,
  expectedSignedOut401,
  expectHeld,
  expectLetGo,
  expectRingOn,
  newUser,
  noteStatus,
  rest,
  rootState,
  shot,
  signIn,
  test,
  clickLag,
  type User,
} from "./helpers";

// Spec 056 (web, 056c): place a city or landmark on a map, or name the one marked, against the real API. Each test
// seeds its own deck of `location` notes over REST (POST /notes, one direction each, served in creation order) and
// reads the area map (GET /maps/{id}) and the card's `geo.start` to compute screen points (spec "Accessibility
// identifiers": p = project(lat, lon), z = 1 / start.half_width, s = min(w, h) / 2 of study.geo's box). Pending:
// Inhale (spec 051 design notes, 056 "Pending on a location card") is checked on the app root (#app.inhale).
// Chromium and WebKit, 390 × 844 (touch) and 1280 × 900, light and dark. Names: web-<screen>-<state>-<width>-<scheme>.
// The pure model (projection, haversine, framing, distance text) is the web engineer's vitest (AC 22); here: the
// screen and input on real browsers.

type LatLon = { lat: number; lon: number };
type Pt = { x: number; y: number };
interface AreaMap {
  id: string;
  lat0: number;
  lon0: number;
  deg_per_unit: number;
  max_zoom: number;
  right_km: number;
  close_km: number;
}
interface Start {
  x: number;
  y: number;
  half_width: number;
}

const PLACES = {
  lyon: { name: "Lyon", lat: 45.764, lon: 4.8357, map: "france" },
  bordeaux: { name: "Bordeaux", lat: 44.8378, lon: -0.5792, map: "france" },
  strasbourg: { name: "Strasbourg", lat: 48.5734, lon: 7.7521, map: "france" },
  toulouse: { name: "Toulouse", lat: 43.6047, lon: 1.4442, map: "france" },
  brest: { name: "Brest", lat: 48.3904, lon: -4.4861, map: "france" },
  eiffel: { name: "Eiffel Tower", lat: 48.8584, lon: 2.2945, map: "paris" },
  arc: { name: "Arc de Triomphe", lat: 48.8738, lon: 2.295, map: "paris" },
  tokyo: { name: "Tokyo", lat: 35.6762, lon: 139.6503, map: "world" },
} as const;
type Place = (typeof PLACES)[keyof typeof PLACES];

const id = (page: Page, testid: string) => page.getByTestId(testid);
const fmt = (n: number) => n.toFixed(4);

async function addLocation(user: User, p: Place, prompt: "name" | "position") {
  return rest(user, "POST", "/notes", {
    type: "location",
    fields: { name: p.name, position: `${fmt(p.lat)}, ${fmt(p.lon)}`, map: p.map },
    directions: [{ prompt: [prompt] }],
  });
}

const maps = new Map<string, AreaMap>();
async function areaMap(user: User, mapId: string): Promise<AreaMap> {
  if (!maps.has(mapId)) maps.set(mapId, await rest(user, "GET", `/maps/${mapId}`));
  return maps.get(mapId)!;
}

const rad = (d: number) => (d * Math.PI) / 180;
const project = (m: AreaMap, p: LatLon): Pt => ({
  x: ((p.lon - m.lon0) * Math.cos(rad(m.lat0))) / m.deg_per_unit,
  y: (m.lat0 - p.lat) / m.deg_per_unit,
});
const unproject = (m: AreaMap, p: Pt): LatLon => ({
  lat: m.lat0 - p.y * m.deg_per_unit,
  lon: m.lon0 + (p.x * m.deg_per_unit) / Math.cos(rad(m.lat0)),
});
const kmPerUnit = (m: AreaMap) => m.deg_per_unit * 111.195;
function haversineKm(a: LatLon, b: LatLon): number {
  const dLat = rad(b.lat - a.lat);
  const dLon = rad(b.lon - a.lon);
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(rad(a.lat)) * Math.cos(rad(b.lat)) * Math.sin(dLon / 2) ** 2;
  return 2 * 6371.0088 * Math.asin(Math.sqrt(h));
}

/** The current card (served first) as the API sees it. */
async function dueCard(user: User) {
  const [card] = await rest(user, "GET", "/cards/due?limit=1");
  expect(card?.geo, "the due card is a location card").toBeTruthy();
  return card as { id: string; fields: { name: string }; geo: { angle: string; map: string; start: Start } };
}

async function mapBox(page: Page) {
  return (await id(page, "study.geo").boundingBox())!;
}

/** A unit point on screen in the view `view` (centre + zoom), from study.geo's box as drawn now (scaled while held). */
async function toScreen(page: Page, view: { x: number; y: number; zoom: number }, u: Pt): Promise<Pt> {
  const b = await mapBox(page);
  const s = Math.min(b.width, b.height) / 2;
  return {
    x: b.x + b.width / 2 + (u.x - view.x) * view.zoom * s,
    y: b.y + b.height / 2 + (u.y - view.y) * view.zoom * s,
  };
}
async function toUnit(page: Page, view: { x: number; y: number; zoom: number }, p: Pt): Promise<Pt> {
  const b = await mapBox(page);
  const s = Math.min(b.width, b.height) / 2;
  return {
    x: view.x + (p.x - b.x - b.width / 2) / (view.zoom * s),
    y: view.y + (p.y - b.y - b.height / 2) / (view.zoom * s),
  };
}
const startView = (start: Start) => ({ x: start.x, y: start.y, zoom: 1 / start.half_width });

async function boxCentre(page: Page, testid: string): Promise<Pt> {
  const b = (await id(page, testid).boundingBox())!;
  return { x: b.x + b.width / 2, y: b.y + b.height / 2 };
}

async function tapAt(page: Page, p: Pt) {
  if (page.viewportSize()!.width < 768) await page.touchscreen.tap(p.x, p.y);
  else await page.mouse.click(p.x, p.y);
}

/** Waits for the card's map to be drawn and the stage to stop moving (fades, the card's entry). */
async function settled(page: Page) {
  await expect(id(page, "study.geo")).toBeVisible();
  await page.waitForTimeout(450);
}

const zoomPct = async (page: Page) =>
  Number(((await id(page, "study.geo").getAttribute("data-value")) ?? "").replace(/\D/g, ""));

/** No text, label or name anywhere in the map's DOM before the reveal (AC 11, 18, 23). */
async function expectNoText(page: Page, what: string, forbidden: string[]) {
  await expect(id(page, "study.geo").locator("text"), `${what}: <text> in the map`).toHaveCount(0);
  const svg = await id(page, "study.geo").evaluate((n) => new XMLSerializer().serializeToString(n));
  for (const word of forbidden) expect(svg.includes(word), `${what}: '${word}' in the map's DOM`).toBe(false);
}

async function expectHidden(page: Page, what: string) {
  await expect(id(page, "study.geo.answer"), `${what}: answer shown`).toHaveCount(0);
  await expect(id(page, "study.geo.result"), `${what}: result shown`).toHaveCount(0);
  await expect(id(page, "study.geo.pick"), `${what}: pick shown`).toHaveCount(0);
  await expect(id(page, "study.rate.good"), `${what}: rating row`).toHaveCount(0);
  await expect(id(page, "study.reveal"), `${what}: Show answer gone`).toBeVisible();
}

/** A point `km` from `target` towards the view's centre (so it stays on screen). */
function towardCentre(m: AreaMap, target: Pt, start: Start, km: number): Pt {
  const dx = start.x - target.x;
  const dy = start.y - target.y;
  const len = Math.hypot(dx, dy) || 1;
  const u = km / kmPerUnit(m);
  return { x: target.x + (dx / len) * u, y: target.y + (dy / len) * u };
}

/** Decision 9's distance text. */
function distanceText(km: number): string {
  const r = Math.round(km * 10) / 10;
  return r < 10 ? `${r.toFixed(1)} km` : `${Math.round(r).toLocaleString("en-US")} km`;
}

async function pinUnit(page: Page): Promise<Pt> {
  const pin = id(page, "study.geo.pin");
  return { x: Number(await pin.getAttribute("data-x")), y: Number(await pin.getAttribute("data-y")) };
}

/** The pin is where the finger landed: its unit point = the tap's unit point (within 2 px on screen). */
async function expectPinAt(page: Page, unit: Pt, view: { zoom: number }, what: string) {
  await expect(id(page, "study.geo.pin"), `${what}: no pin`).toHaveCount(1);
  const b = await mapBox(page);
  const s = Math.min(b.width, b.height) / 2;
  const got = await pinUnit(page);
  const px = Math.hypot(got.x - unit.x, got.y - unit.y) * view.zoom * s;
  expect(px, `${what}: pin ${JSON.stringify(got)} vs tap ${JSON.stringify(unit)}`).toBeLessThanOrEqual(2);
}

/** Answer and pick framed (decision 9): inside the map with 44 px / 64 px margins (2 px slack), zoom ≤ start. */
async function expectFramed(page: Page, startZoomPct: number, what: string) {
  const b = await mapBox(page);
  for (const which of ["study.geo.answer", "study.geo.pick"]) {
    if ((await id(page, which).count()) === 0) continue;
    const c = await boxCentre(page, which);
    expect.soft(c.x, `${what}: ${which} left margin`).toBeGreaterThanOrEqual(b.x + 44 - 2);
    expect.soft(c.x, `${what}: ${which} right margin`).toBeLessThanOrEqual(b.x + b.width - 44 + 2);
    expect.soft(c.y, `${what}: ${which} top margin`).toBeGreaterThanOrEqual(b.y + 64 - 2);
    expect.soft(c.y, `${what}: ${which} bottom margin`).toBeLessThanOrEqual(b.y + b.height - 64 + 2);
  }
  expect(await zoomPct(page), `${what}: reveal zoomed in past the start`).toBeLessThanOrEqual(startZoomPct + 1);
}

/** AC 15: the revealed map is frozen: wheel, +, drag and taps change nothing. */
async function expectFrozen(page: Page, what: string) {
  const zoom = await id(page, "study.geo").getAttribute("data-value");
  const answer = await boxCentre(page, "study.geo.answer");
  const b = await mapBox(page);
  const mid = { x: b.x + b.width / 2, y: b.y + b.height / 2 };
  await page.mouse.move(mid.x, mid.y);
  await page.mouse.wheel(0, -400);
  await page.keyboard.press("+");
  await page.mouse.down();
  await page.mouse.move(mid.x + 60, mid.y + 40, { steps: 6 });
  await page.mouse.up();
  await tapAt(page, { x: mid.x - 80, y: mid.y + 50 });
  await page.waitForTimeout(500);
  await expect(id(page, "study.geo"), `${what}: zoom changed`).toHaveAttribute("data-value", zoom!);
  expect(await boxCentre(page, "study.geo.answer"), `${what}: the revealed map moved`).toEqual(answer);
  await expect(id(page, "study.geo.pin"), `${what}: a tap pinned on the revealed map`).toHaveCount(0);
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
  { width: 1280, height: 900 },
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

      test(`geo_place_${size.width}_${scheme}: start view, pin, Inhale, double tap, Close / far / Right / gave up, framing, frozen (AC 11-17, 20)`, async ({
        page,
        browserName,
      }) => {
        test.setTimeout(180_000);
        const capture = (state: string) => shot(page, browserName, `web-${state}-${size.width}-${scheme}`);
        const user = await newUser();
        for (const p of [PLACES.lyon, PLACES.bordeaux, PLACES.strasbourg, PLACES.toulouse])
          await addLocation(user, p, "name");
        const france = await areaMap(user, "france");
        await signIn(page, user);
        await settled(page);

        // AC 11: Lyon's start view: the name above, no text / marker / pin, target 30–60 % from the centre.
        let card = await dueCard(user);
        expect(card.fields.name).toBe("Lyon");
        await expect(id(page, "study.geo.name")).toHaveText("Lyon");
        await expect(id(page, "study.geo")).toHaveAttribute("aria-label", "Map of France");
        const startPct = Math.round(100 / card.geo.start.half_width);
        expect(Math.abs((await zoomPct(page)) - startPct), "start zoom = 100 / half_width").toBeLessThanOrEqual(1);
        await expect(id(page, "study.geo.marker")).toHaveCount(0);
        await expect(id(page, "study.geo.pin")).toHaveCount(0);
        await expectNoText(page, "Lyon front", ["Lyon"]);
        await expectHidden(page, "Lyon front");
        const name = (await id(page, "study.geo.name").boundingBox())!;
        const reveal = (await id(page, "study.reveal").boundingBox())!;
        let b = await mapBox(page);
        expect(name.y + name.height, "name above the map").toBeLessThanOrEqual(b.y + 0.5);
        expect(reveal.y, "Show answer under the map").toBeGreaterThanOrEqual(b.y + b.height - 0.5);
        let view = startView(card.geo.start);
        const lyon = project(france, PLACES.lyon);
        const target = await toScreen(page, view, lyon);
        const s = Math.min(b.width, b.height) / 2;
        const off = Math.hypot(target.x - (b.x + b.width / 2), target.y - (b.y + b.height / 2)) / s;
        test.info().annotations.push({ type: "Lyon start offset", description: `${off.toFixed(3)} of the half width` });
        expect(off, "target 30–60 % from the centre").toBeGreaterThanOrEqual(0.29);
        expect(off, "target 30–60 % from the centre").toBeLessThanOrEqual(0.61);
        expect((await rootState(page)).inhale, "held before any pin").toBe(false);
        await capture("study-geo-place-front");

        // AC 13: a tap drops the pin there; the screen inhales about it; nothing revealed, no request.
        const requests: string[] = [];
        page.on("request", (r) => {
          if (r.method() !== "GET") requests.push(`${r.method()} ${new URL(r.url()).pathname}`);
        });
        const farUnit = towardCentre(france, lyon, card.geo.start, 150);
        const farTap = await toScreen(page, view, farUnit);
        await tapAt(page, farTap);
        await expectPinAt(page, farUnit, view, "first pin");
        await expectHeld(page, "pinned", scheme === "dark" ? "dark" : "light");
        // Held about the pin: the pin stays under the finger through the build and the breath.
        const pinA = await boxCentre(page, "study.geo.pin");
        expect(Math.hypot(pinA.x - farTap.x, pinA.y - farTap.y), "pin moved off the finger").toBeLessThanOrEqual(2);
        await page.waitForTimeout(900);
        const pinB = await boxCentre(page, "study.geo.pin");
        expect(Math.hypot(pinB.x - pinA.x, pinB.y - pinA.y), "pin drifts with the breath").toBeLessThanOrEqual(0.75);
        await expectHidden(page, "pinned");
        await capture("study-geo-place-pinned");

        // AC 13: pan and zoom never move the pin (it stays on its unit point); zoom back to the start.
        const pinned = await pinUnit(page);
        await page.keyboard.press("+");
        await page.keyboard.press("-");
        await page.waitForTimeout(500);
        expect(await pinUnit(page), "zoom moved the pin").toEqual(pinned);
        expect(Math.abs((await zoomPct(page)) - startPct)).toBeLessThanOrEqual(1);
        expect((await rootState(page)).inhale, "a zoom let the screen go").toBe(true);

        // AC 14 + Inhale: while held, a double tap elsewhere moves the pin under the finger and confirms nothing.
        const closeUnit = towardCentre(france, lyon, card.geo.start, 40);
        const dbl = await toScreen(page, view, { x: (closeUnit.x + farUnit.x) / 2, y: (closeUnit.y + farUnit.y) / 2 });
        const dblUnit = await toUnit(page, view, dbl);
        if (size.width < 768) {
          await page.touchscreen.tap(dbl.x, dbl.y);
          await page.touchscreen.tap(dbl.x, dbl.y);
        } else await page.mouse.dblclick(dbl.x, dbl.y);
        await expectPinAt(page, dblUnit, view, "double tap (held)");
        await page.waitForTimeout(500);
        await expectHidden(page, "double tap");
        expect((await rootState(page)).inhale, "double tap let the screen go").toBe(true);

        // Move to ≈ 40 km (held: the tap lands under the finger), then confirm on the pin ≥ 0.3 s later → Close.
        const closeTap = await toScreen(page, view, closeUnit);
        const closeTapUnit = await toUnit(page, view, closeTap);
        await tapAt(page, closeTap);
        await expectPinAt(page, closeTapUnit, view, "moved pin (held)");
        await page.waitForTimeout(500);
        const at = await boxCentre(page, "study.geo.pin");
        const pinFinal = await pinUnit(page);
        await tapAt(page, at);
        await expect(id(page, "study.geo.result")).toHaveText(/^Close · [0-9.,]+ km away$/);
        await expectLetGo(page, "confirmed");
        const km = haversineKm(unproject(france, pinFinal), PLACES.lyon);
        const shown = Number(
          (await id(page, "study.geo.result").innerText()).match(/· ([0-9.,]+) km/)![1]!.replace(",", ""),
        );
        // Decision 9 rounds to one decimal, then to whole km (39.45 → 39.5 → 40): up to 0.55 off; the text check is exact.
        expect(Math.abs(shown - km), `Close distance ${shown} vs haversine ${km.toFixed(2)}`).toBeLessThanOrEqual(0.55);
        await expect(id(page, "study.geo.result")).toHaveText(`Close · ${distanceText(km)} away`);
        await expect(id(page, "study.geo.answer")).toHaveAttribute("aria-label", "Lyon");
        await expect(id(page, "study.geo.pick")).toHaveAttribute("aria-label", "Your pin");
        await expect(id(page, "study.geo.pin")).toHaveCount(0);
        await expect(id(page, "study.rate.good")).toBeVisible();
        await expect(id(page, "study.geo").locator("text").first()).toHaveText("Lyon");
        await page.waitForTimeout(800);
        await expectFramed(page, startPct, "Close");
        await capture("study-geo-place-close");
        await expectFrozen(page, "Close");
        expect(
          requests.filter((r) => !r.includes("/review")),
          "requests before the rating",
        ).toEqual([]);

        // AC 20: Got it posts the review; Bordeaux next at its own start, no pin, screen not held.
        await id(page, "study.rate.good").click();
        await expect(id(page, "study.geo.name")).toHaveText("Bordeaux");
        expect(requests.filter((r) => r.includes("/review")).length, "Got it didn't post the review").toBe(1);
        await settled(page);
        card = await dueCard(user);
        expect(card.fields.name).toBe("Bordeaux");
        await expect(id(page, "study.geo.pin")).toHaveCount(0);
        expect(Math.abs((await zoomPct(page)) - Math.round(100 / card.geo.start.half_width))).toBeLessThanOrEqual(1);
        expect((await rootState(page)).inhale).toBe(false);

        // AC 16: ≈ 150 km → "<d> km away", pick + answer framed, zoom ≤ start; Space confirms the pin (AC 17).
        view = startView(card.geo.start);
        const bordeaux = project(france, PLACES.bordeaux);
        const far = towardCentre(france, bordeaux, card.geo.start, 150);
        await tapAt(page, await toScreen(page, view, far));
        await expectHeld(page, "Bordeaux pinned", scheme === "dark" ? "dark" : "light");
        const farPin = await pinUnit(page);
        await page.keyboard.press("Space");
        await expect(id(page, "study.geo.result")).toHaveText(/^[0-9.,]+ km away$/);
        await expectLetGo(page, "Space with a pin");
        const farKm = haversineKm(unproject(france, farPin), PLACES.bordeaux);
        await expect(id(page, "study.geo.result")).toHaveText(`${distanceText(farKm)} away`);
        await expect(id(page, "study.geo.pick")).toBeVisible();
        await expect(id(page, "study.geo.answer")).toHaveAttribute("aria-label", "Bordeaux");
        await page.waitForTimeout(800);
        await expectFramed(page, Math.round(100 / card.geo.start.half_width), "far");
        await capture("study-geo-place-far");

        // AC 15: Strasbourg: pin on its point, confirm → Right, no pick.
        await id(page, "study.rate.good").click();
        await expect(id(page, "study.geo.name")).toHaveText("Strasbourg");
        await settled(page);
        card = await dueCard(user);
        view = startView(card.geo.start);
        const stras = await toScreen(page, view, project(france, PLACES.strasbourg));
        await tapAt(page, stras);
        await expectHeld(page, "Strasbourg pinned", scheme === "dark" ? "dark" : "light");
        await page.waitForTimeout(500); // a pin tap confirms only ≥ 0.3 s after the drop (PLACE_CONFIRM_DELAY)
        await tapAt(page, await boxCentre(page, "study.geo.pin"));
        await expect(id(page, "study.geo.result")).toHaveText("Right");
        await expectLetGo(page, "Right");
        await expect(id(page, "study.geo.pick")).toHaveCount(0);
        await expect(id(page, "study.geo.answer")).toHaveAttribute("aria-label", "Strasbourg");
        await page.waitForTimeout(800);
        await expectFramed(page, Math.round(100 / card.geo.start.half_width), "Right");
        await capture("study-geo-place-right");
        await expectFrozen(page, "Right");

        // AC 17: Toulouse: Show answer with no pin → answer framed and named, empty result.
        await id(page, "study.rate.good").click();
        await expect(id(page, "study.geo.name")).toHaveText("Toulouse");
        await settled(page);
        await id(page, "study.reveal").click();
        await expect(id(page, "study.geo.answer")).toHaveAttribute("aria-label", "Toulouse");
        await expect(id(page, "study.geo.pick")).toHaveCount(0);
        await expect(id(page, "study.geo.result")).toHaveText("");
        await expect(id(page, "study.rate.good")).toBeVisible();
        expect((await rootState(page)).inhale).toBe(false);
        await page.waitForTimeout(800);
        b = await mapBox(page);
        const ans = await boxCentre(page, "study.geo.answer");
        expect(Math.abs(ans.x - (b.x + b.width / 2)), "gave up: answer centred").toBeLessThanOrEqual(2);
        expect(Math.abs(ans.y - (b.y + b.height / 2)), "gave up: answer centred").toBeLessThanOrEqual(2);
        await capture("study-geo-place-gaveup");
      });

      test(`geo_name_paris_world_${size.width}_${scheme}: Brest name card, Paris landmarks, Tokyo (AC 18, 19, 23, 24)`, async ({
        page,
        browserName,
      }) => {
        test.setTimeout(150_000);
        const capture = (state: string) => shot(page, browserName, `web-${state}-${size.width}-${scheme}`);
        const user = await newUser();
        await addLocation(user, PLACES.brest, "position");
        await addLocation(user, PLACES.eiffel, "name");
        await addLocation(user, PLACES.arc, "position");
        await addLocation(user, PLACES.tokyo, "name");
        const paris = await areaMap(user, "paris");
        const world = await areaMap(user, "world");
        await signIn(page, user);
        await settled(page);

        // AC 18: Brest's marker at the frame centre, no name anywhere; spec 061 R1 N3: "?" in the name row above the
        // map, on the column's frame (N7; R3 N12: 390 × 461.9 at 390 (amended), 640 × 286.1 at 1280 × 900).
        let b = await mapBox(page);
        const nameRow = await id(page, "study.front").evaluate((s) =>
          (s.children[0]?.children[0]?.textContent ?? "").trim(),
        );
        expect.soft(nameRow, "Brest front: the name row").toBe("?");
        expect
          .soft(Math.abs(b.width - (size.width === 390 ? 390 : 640)), `Brest front: map ${b.width} wide`)
          .toBeLessThanOrEqual(1);
        expect
          .soft(Math.abs(b.height - (size.width === 390 ? 461.9 : 286.1)), `Brest front: map ${b.height} tall`)
          .toBeLessThanOrEqual(size.width === 390 ? 2 : 1);
        await expect(id(page, "study.geo.marker")).toHaveAttribute("aria-label", "Marked place");
        let m = await boxCentre(page, "study.geo.marker");
        expect(Math.abs(m.x - (b.x + b.width / 2)), "marker x at the centre").toBeLessThanOrEqual(2);
        expect(Math.abs(m.y - (b.y + b.height / 2)), "marker y at the centre").toBeLessThanOrEqual(2);
        await expect(id(page, "study.geo.name")).toHaveCount(0);
        expect((await page.content()).includes("Brest"), "'Brest' in the DOM before the reveal").toBe(false);
        await expectNoText(page, "Brest front", ["Brest"]);
        await expectHidden(page, "Brest front");
        await capture("study-geo-name-front");

        // AC 18: wheel / keys zoom, a drag pans (the marker moves with the map), a tap pins nothing.
        const z0 = await zoomPct(page);
        await page.keyboard.press("-");
        await expect.poll(() => zoomPct(page), { message: "- didn't zoom out" }).toBeLessThan(z0);
        await page.mouse.move(b.x + b.width / 2, b.y + b.height / 2);
        await page.mouse.wheel(0, -300);
        await page.waitForTimeout(400);
        const before = await boxCentre(page, "study.geo.marker");
        await page.mouse.move(b.x + b.width / 2 - 40, b.y + b.height / 2);
        await page.mouse.down();
        await page.mouse.move(b.x + b.width / 2 + 40, b.y + b.height / 2 + 30, { steps: 8 });
        await page.mouse.up();
        await page.waitForTimeout(300);
        m = await boxCentre(page, "study.geo.marker");
        expect(Math.hypot(m.x - before.x, m.y - before.y), "a drag didn't pan the name card's map").toBeGreaterThan(20);
        await tapAt(page, { x: b.x + b.width / 2 + 60, y: b.y + b.height / 2 - 60 });
        await page.waitForTimeout(500);
        await expect(id(page, "study.geo.pin"), "a tap pinned on a name card").toHaveCount(0);
        expect((await rootState(page)).inhale, "a name card held the screen").toBe(false);
        await expectHidden(page, "Brest after a tap");

        // AC 19: revealed: "Brest" in the answer row, the marker is the answer, no text on the map, frozen.
        await id(page, "study.reveal").click();
        await expect(id(page, "study.back")).toHaveText("Brest");
        await expect(id(page, "study.geo.answer")).toHaveAttribute("aria-label", "Brest");
        await expect(id(page, "study.geo.marker")).toHaveCount(0);
        await expect(id(page, "study.geo").locator("text")).toHaveCount(0);
        await expect(id(page, "study.rate.good")).toBeVisible();
        await expectFrozen(page, "Brest revealed");
        await capture("study-geo-name-revealed");

        // AC 23: Eiffel Tower place card: Paris base + metro tracks, no dots, no labels.
        await id(page, "study.rate.good").click();
        await expect(id(page, "study.geo.name")).toHaveText("Eiffel Tower");
        await settled(page);
        await expect(id(page, "study.geo")).toHaveAttribute("aria-label", "Map of Paris");
        await expect(id(page, "study.place.dot")).toHaveCount(0);
        await expect(id(page, "study.geo").locator("circle"), "Paris front: a dot or mark").toHaveCount(0);
        await expectNoText(page, "Eiffel front", ["Eiffel", "Châtelet", "Louvre", "Arc de"]);
        const trackColours = await id(page, "study.geo").evaluate(
          (n) => new Set([...n.querySelectorAll("path")].map((p) => getComputedStyle(p).stroke)).size,
        );
        expect(trackColours, "Paris front: metro lines in colour").toBeGreaterThanOrEqual(10);
        await capture("study-geo-paris-place-front");
        let card = await dueCard(user);
        let view = startView(card.geo.start);
        await tapAt(page, await toScreen(page, view, project(paris, PLACES.eiffel)));
        await expectHeld(page, "Eiffel pinned", scheme === "dark" ? "dark" : "light");
        await page.waitForTimeout(500); // a pin tap confirms only ≥ 0.3 s after the drop (PLACE_CONFIRM_DELAY)
        await tapAt(page, await boxCentre(page, "study.geo.pin"));
        await expect(id(page, "study.geo.result")).toHaveText("Right");
        await expectLetGo(page, "Eiffel Right");
        await page.waitForTimeout(600);
        await capture("study-geo-paris-place-right");

        // AC 23: Arc de Triomphe name card revealed: the name in the answer row only.
        await id(page, "study.rate.good").click();
        await expect(id(page, "study.geo.marker")).toBeVisible();
        await settled(page);
        expect((await page.content()).includes("Arc de Triomphe"), "Arc's name in the DOM while hidden").toBe(false);
        await capture("study-geo-paris-name-front");
        await page.keyboard.press("Space");
        await expect(id(page, "study.back")).toHaveText("Arc de Triomphe");
        await expect(id(page, "study.geo").locator("text")).toHaveCount(0);
        await page.waitForTimeout(500);
        await capture("study-geo-paris-name-revealed");

        // AC 24: Tokyo on the world map: Right on its point.
        await id(page, "study.rate.good").click();
        await expect(id(page, "study.geo.name")).toHaveText("Tokyo");
        await settled(page);
        await expect(id(page, "study.geo")).toHaveAttribute("aria-label", "World map");
        await expectNoText(page, "Tokyo front", ["Tokyo", "Japan"]);
        await capture("study-geo-world-front");
        card = await dueCard(user);
        view = startView(card.geo.start);
        await tapAt(page, await toScreen(page, view, project(world, PLACES.tokyo)));
        await expectHeld(page, "Tokyo pinned", scheme === "dark" ? "dark" : "light");
        await capture("study-geo-world-pinned");
        await page.waitForTimeout(500); // a pin tap confirms only ≥ 0.3 s after the drop (PLACE_CONFIRM_DELAY)
        await tapAt(page, await boxCentre(page, "study.geo.pin"));
        await expect(id(page, "study.geo.result")).toHaveText("Right");
        await expect(id(page, "study.geo.answer")).toHaveAttribute("aria-label", "Tokyo");
        await expectLetGo(page, "Tokyo Right");
        await page.waitForTimeout(400);
        await capture("study-geo-world-right");
        b = await mapBox(page);
        expect(b.width).toBeGreaterThan(0);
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
    allowConsole: { patterns: [...webkitShot.patterns, /status of 503 .*\/maps\/[a-z]+$/] },
  });

  test("geo_inhaleCancel_390: back lets the held screen go; held ⇔ pending around the Cards sheet; the hidden-card menu pins nothing (Inhale cancel, AC 25)", async ({
    page,
    browserName,
  }) => {
    test.setTimeout(120_000);
    const user = await newUser();
    await addCards(user, [["First", "card"]]);
    await addLocation(user, PLACES.lyon, "name");
    await signIn(page, user);
    await id(page, "study.reveal").click();
    await id(page, "study.rate.good").click();
    await expect(id(page, "study.geo.name")).toHaveText("Lyon");
    await settled(page);
    const france = await areaMap(user, "france");
    const card = await dueCard(user);
    const view = startView(card.geo.start);
    const lyon = await toScreen(page, view, towardCentre(france, project(france, PLACES.lyon), card.geo.start, 60));

    // AC 25: the hidden card's menu (right-click) is the app section and drops no pin.
    await page.mouse.click(lyon.x, lyon.y, { button: "right" });
    await expect(id(page, "study.menu.settings")).toBeVisible();
    await expect(id(page, "study.report.wrong")).toHaveCount(0);
    await page.keyboard.press("Escape");
    await expect(id(page, "study.menu.settings")).toBeHidden();
    await expect(id(page, "study.geo.pin")).toHaveCount(0);
    expect((await rootState(page)).inhale).toBe(false);

    // Back (b) to the past card while held → let go.
    await tapAt(page, lyon);
    await expectHeld(page, "held before back", "light");
    await page.keyboard.press("b");
    await expect(id(page, "study.rated")).toBeVisible();
    await expectLetGo(page, "back");
    await shot(page, browserName, "web-study-geo-inhale-back-390-light");
    await page.keyboard.press("Escape");
    await expect(id(page, "study.geo")).toBeVisible();
    await page.waitForTimeout(500);
    const back = await rootState(page);
    test.info().annotations.push({
      type: "return from the past card",
      description: `pin ${await id(page, "study.geo.pin").count()}, inhale ${back.inhale}`,
    });
    // Whatever is kept, held ⇔ a pin is pending.
    expect(back.inhale, "held without a pending pin (or a pin without the held screen)").toBe(
      (await id(page, "study.geo.pin").count()) === 1,
    );

    // Opening the Cards sheet while held → let go.
    if ((await id(page, "study.geo.pin").count()) === 0) await tapAt(page, lyon);
    await expectHeld(page, "held before the Cards sheet", "light");
    await page.keyboard.press("d");
    await expect(id(page, "deck.search")).toBeVisible();
    await page.waitForTimeout(400);
    // The compact Cards sheet covers the screen (top layer, unscaled, paper behind it): the held study screen isn't
    // seen. Closing it returns to the card: held ⇔ the pin still pending.
    await shot(page, browserName, "web-study-geo-inhale-deck-390-light");
    const sheet = await page.evaluate(() => {
      const d = document.querySelector("dialog[open]");
      return d ? getComputedStyle(d).scale : "no dialog";
    });
    expect(["none", "1", "no dialog"], `the Cards sheet is scaled (${sheet})`).toContain(sheet);
    await page.keyboard.press("Escape");
    await expect(id(page, "deck.search")).toBeHidden();
    await page.waitForTimeout(500);
    expect((await rootState(page)).inhale, "after the Cards sheet: held ⇔ pin pending").toBe(
      (await id(page, "study.geo.pin").count()) === 1,
    );
    await shot(page, browserName, "web-study-geo-inhale-after-deck-390-light");
  });

  test("geo_reduceMotion_390: Reduce Motion: no inhale, the paper takes the tint, static ring (Inhale fallback, AC 13)", async ({
    page,
    browserName,
  }) => {
    await page.emulateMedia({ reducedMotion: "reduce" });
    const user = await newUser();
    await addLocation(user, PLACES.lyon, "name");
    await signIn(page, user);
    await settled(page);
    const france = await areaMap(user, "france");
    const card = await dueCard(user);
    const view = startView(card.geo.start);
    const paperBefore = await page.evaluate(() =>
      getComputedStyle(document.querySelector("#app > div")!).getPropertyValue("--place-paper").trim(),
    );
    const at = await toScreen(page, view, project(france, PLACES.lyon));
    await tapAt(page, at);
    await expect(id(page, "study.geo.pin")).toHaveCount(1);
    await page.waitForTimeout(500);
    const s = await rootState(page);
    expect(s.scale, "Reduce Motion: scaled").toBe(1);
    expect(s.body, "Reduce Motion: black backdrop").not.toBe("rgb(0, 0, 0)");
    expect(s.ring, "Reduce Motion: no ring").toBe(true);
    const ring = await page.evaluate(() => {
      const r = document.querySelector("svg .inhale-ring")!;
      return { opacity: getComputedStyle(r).opacity, animation: getComputedStyle(r).animationName };
    });
    expect(ring.opacity, "Reduce Motion: ring at 55 %").toBe("0.55");
    expect(ring.animation, "Reduce Motion: ring animates").toBe("none");
    // The stage's paper is the tint (light #E8EBE1) while pending, the background after the reveal.
    const bg = () => page.evaluate(() => getComputedStyle(document.querySelector("#app > div")!).backgroundColor);
    expect(await bg(), "Reduce Motion: pending paper").toBe("rgb(232, 235, 225)");
    await shot(page, browserName, "web-study-geo-place-pinned-reduced-390-light");
    await page.waitForTimeout(200);
    await tapAt(page, await boxCentre(page, "study.geo.pin"));
    await expect(id(page, "study.geo.result")).toHaveText("Right");
    await expect.poll(bg, { message: "Reduce Motion: tint left on after the reveal" }).toBe("rgb(249, 250, 245)");
    test.info().annotations.push({ type: "paper var before", description: paperBefore });
  });

  test("geo_loadError_390: spinner while the area map loads, error + Try again (AC 11)", async ({
    page,
    browserName,
  }) => {
    test.skip(browserName === "webkit", "Chromium only (route timing)");
    const user = await newUser();
    await addLocation(user, PLACES.lyon, "name");
    let release: () => void = () => {};
    const held = new Promise<void>((r) => (release = r));
    let fail = false;
    await page.route(/\/maps\/[a-z]+$/, async (route) => {
      if (fail) return route.fulfill({ status: 503, body: "down" });
      await held;
      await route.continue();
    });
    await signIn(page, user);
    await expect(id(page, "study.geo.loading")).toBeVisible();
    await expect(id(page, "study.geo.name")).toHaveText("Lyon");
    await shot(page, browserName, "web-study-geo-loading-390-light");
    release();
    await expect(id(page, "study.geo")).toBeVisible();
    await expect(id(page, "study.geo.loading")).toHaveCount(0);

    fail = true;
    await page.reload();
    await expect(id(page, "study.geo.retry")).toBeVisible();
    await expect(id(page, "study.geo")).toHaveCount(0);
    await shot(page, browserName, "web-study-geo-error-390-light");
    fail = false;
    await id(page, "study.geo.retry").click();
    await expect(id(page, "study.geo")).toBeVisible();
    await expect(id(page, "study.geo")).toHaveAttribute("aria-label", "Map of France");
  });
});

for (const wide of [false, true]) {
  test.describe(() => {
    test.use({
      viewport: wide ? { width: 1280, height: 900 } : { width: 390, height: 844 },
      deviceScaleFactor: 2,
      colorScheme: "light",
      hasTouch: !wide,
      allowConsole: webkitShot,
    });

    test(`geo_deck_${wide ? 1280 : 390}: filter "Places", rows, read-only editor, Delete, Add sheet unchanged (AC 26, 27)`, async ({
      page,
      browserName,
    }) => {
      const w = wide ? 1280 : 390;
      const user = await newUser();
      await addCards(user, [["Bonjour", "Hello"]]);
      const lyon = await rest(user, "POST", "/notes", {
        type: "location",
        fields: { name: "Lyon", position: "45.764,4.8357", map: "france" },
      });
      const eiffel = await addLocation(user, PLACES.eiffel, "name");
      await signIn(page, user);
      await id(page, wide ? "nav.cards" : "study.deck").click();
      await expect(id(page, "deck.filter")).toBeVisible();
      await page.waitForTimeout(400);

      // AC 27: "Places" in the filter; only location notes, each with its map's display name.
      await id(page, "deck.filter").click();
      await expect(id(page, "deck.filter.location")).toHaveText(/Places/);
      await shot(page, browserName, `web-deck-filter-menu-places-${w}-light`);
      await id(page, "deck.filter.location").click();
      await expect(id(page, "deck.filter.location")).toBeHidden();
      await expect(id(page, `deck.row.${lyon.id}`)).toBeVisible();
      await expect(id(page, `deck.row.${eiffel.id}`)).toBeVisible();
      const ids = await page
        .locator('[data-testid^="deck.row."]')
        .evaluateAll((n) =>
          n.map((e) => (e as HTMLElement).dataset.testid!).filter((t) => /^deck\.row\.[^.]+$/.test(t)),
        );
      expect(ids.sort(), "Places shows only the two location notes").toEqual(
        [`deck.row.${lyon.id}`, `deck.row.${eiffel.id}`].sort(),
      );
      await expect(id(page, `deck.row.${lyon.id}`)).toContainText("Lyon");
      await expect(id(page, `deck.row.${lyon.id}`)).toContainText("France");
      await expect(id(page, `deck.row.${eiffel.id}`)).toContainText("Eiffel Tower");
      await expect(id(page, `deck.row.${eiffel.id}`)).toContainText("Paris");
      await shot(page, browserName, `web-deck-filter-places-${w}-light`);

      // AC 26: Lyon opens read-only: name, map, position in degrees, cards "Place it" / "Name it", no fields to edit.
      await id(page, `deck.row.${lyon.id}`).click();
      await expect(id(page, "editor.location")).toBeVisible();
      await expect(id(page, "editor.location")).toContainText("Lyon");
      await expect(id(page, "editor.location.map")).toContainText("France");
      await expect(id(page, "editor.location.position")).toContainText("45.7640° N, 4.8357° E");
      const cards = (await id(page, "editor.location.cards").allInnerTexts()).map((t) => t.trim());
      expect(cards.sort()).toEqual(["Name it", "Place it"]);
      await expect(id(page, "editor.location").locator("input, textarea")).toHaveCount(0);
      await expect(id(page, "editor.save")).toHaveCount(0);
      await shot(page, browserName, `web-editor-location-${w}-light`);
      await id(page, "editor.delete").click();
      await expect(id(page, `deck.row.${lyon.id}`)).toHaveCount(0);
      expect(await noteStatus(user, lyon.id), "Delete didn't delete the note").toBe(404);

      // AC 26: the Add sheet still offers basic and person only.
      await page.keyboard.press("Escape");
      await page.goto(`${user.base}/app/cards/new`);
      await expect(id(page, "editor.type.basic")).toBeVisible();
      await expect(id(page, "editor.type.person")).toBeVisible();
      await expect(id(page, "editor.type.location")).toHaveCount(0);
      const types = await page
        .locator('[data-testid^="editor.type."]')
        .evaluateAll((n) => n.map((e) => (e as HTMLElement).dataset.testid));
      expect(types).toEqual(["editor.type.basic", "editor.type.person"]);
    });
  });
}

// Regression (QA 056 web bug 1, WebKit desktop): presses stay fast while a pin is held, after a drag on the map; the
// zoom keys still work after mouse presses on the map.
test.describe(() => {
  test.use({
    viewport: { width: 1280, height: 900 },
    deviceScaleFactor: 2,
    colorScheme: "light",
    allowConsole: webkitShot,
  });

  test("geo_heldInput_1280: presses and a double-click stay fast while held after a drag; zoom keys; text selectable (Inhale, AC 12, 14)", async ({
    page,
    browserName,
  }) => {
    const user = await newUser();
    await addLocation(user, PLACES.lyon, "name");
    await signIn(page, user);
    await settled(page);
    const b = await mapBox(page);
    const mid = { x: b.x + b.width / 2, y: b.y + b.height / 2 };

    // A click on the place's name first (as on the station card): before the fix, that caret, carried next to the map
    // by the drag below, made every held frame slow.
    await id(page, "study.geo.name").click();
    await tapAt(page, mid);
    await expect(id(page, "study.geo.pin")).toBeVisible();
    await expectHeld(page, "pinned", "light");
    await expectRingOn(page, "study.geo.pin", "first pin");
    await page.mouse.move(mid.x + 100, mid.y + 100);
    await page.mouse.down();
    await page.mouse.move(mid.x + 40, mid.y + 40, { steps: 8 });
    await page.mouse.up();
    await page.waitForTimeout(300);

    // Alternate two points 120 px apart (a move each time, never a confirm): each click handled in < 150 ms.
    const lags: number[] = [];
    for (const dx of [-60, 60, -60, 60, -60]) {
      lags.push(await clickLag(page, { x: mid.x + dx, y: mid.y - 40 }));
      await page.waitForTimeout(150);
    }
    console.log(
      `click lags ${browserName} ${test.info().title.split(":")[0]}: ${lags.map((l) => l.toFixed(0)).join(", ")} ms`,
    );
    test.info().annotations.push({
      type: `${browserName} click lags (ms)`,
      description: lags.map((l) => l.toFixed(0)).join(", "),
    });
    expect(Math.max(...lags), `mouse click (down + up) while held: ${lags.join(", ")} ms`).toBeLessThan(150);
    await expectHidden(page, "moves while held");
    await expectRingOn(page, "study.geo.pin", "moved pin");
    await shot(page, browserName, "web-study-geo-held-input-1280-light");

    // A double-click while held (the bug's symptom, moved from place_heldInput_1280 since station cards no longer
    // hold, 051 amended 2026-12-17): handled in < 300 ms wall (819 ms in WebKit before the fix), moves the pin under
    // the pointer, confirms nothing.
    const dblAt = { x: mid.x, y: mid.y + 60 };
    const t0 = performance.now();
    await page.mouse.dblclick(dblAt.x, dblAt.y);
    const dbl = performance.now() - t0;
    console.log(`double-click wall ${browserName} geo_heldInput_1280: ${dbl.toFixed(0)} ms`);
    test.info().annotations.push({ type: `${browserName} double-click (ms)`, description: dbl.toFixed(0) });
    expect(dbl, "double-click while held: input handled slowly").toBeLessThan(300);
    await page.waitForTimeout(500);
    await expectHidden(page, "double-click while held");
    expect((await rootState(page)).inhale, "double-click let the screen go").toBe(true);
    const pinAt = await boxCentre(page, "study.geo.pin");
    // The pin lands at the pointer; then the anchor re-targets to it (051 "Anchor"), which shifts the held screen by
    // (1 − s) / s × the anchor's move ≈ 0.033 × 117 px ≈ 3.9 px here: up to 5 px on screen is that re-target.
    expect(Math.hypot(pinAt.x - dblAt.x, pinAt.y - dblAt.y), "double-click: pin not under the pointer").toBeLessThan(5);
    await expectRingOn(page, "study.geo.pin", "double-clicked pin");

    const zoom = await zoomPct(page);
    await page.keyboard.press("+");
    await expect.poll(() => zoomPct(page), { message: "+ after mouse presses on the map" }).toBeGreaterThan(zoom);

    // Text off the map stays selectable while held: drag across the place's name.
    const name = (await id(page, "study.geo.name").boundingBox())!;
    await page.mouse.move(name.x + 1, name.y + name.height / 2);
    await page.mouse.down();
    await page.mouse.move(name.x + name.width - 1, name.y + name.height / 2, { steps: 5 });
    await page.mouse.up();
    const selected = await page.evaluate(() => getSelection()?.toString() ?? "");
    expect(selected.length, `selected text: '${selected}'`).toBeGreaterThan(3);
    await expectHidden(page, "text selection while held");
  });
});
