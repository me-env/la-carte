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
const dot = (page: Page, index: number) => page.locator(`[data-testid="study.place.dot"][data-index="${index}"]`);

async function importPlace(): Promise<User> {
  const user = await newUser();
  const imported = await rest(user, "POST", "/networks", { network: "Paris metro", angles: ["place"], lines: ["1"] });
  expect(imported.network.map, "Paris metro is mapped").toBe(true);
  expect(imported.cards_added, "line 1: one place card per station").toBe(25);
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
async function expectFront(page: Page, name: string, roundels: string[]) {
  await expect(id(page, "study.place.station")).toHaveText(name);
  await expect(id(page, "study.place")).toHaveAttribute("data-value", "Zoom 100%");
  await expect(id(page, "study.place")).toHaveAttribute("aria-label", "Map of Paris metro");
  const lines = id(page, "study.lines.roundel");
  await expect(lines).toHaveCount(roundels.length);
  for (const [i, r] of (await lines.all()).entries()) await expect(r).toHaveAccessibleName(roundels[i]!);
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
  expect(map.x, "map keeps a side margin (edge swipes)").toBeGreaterThan(8);
  expect(map.x + map.width, "map keeps a side margin").toBeLessThan(vw - 8);
  if (vw < 768)
    expect
      .soft(map.height, `map fills the height (${map.width}×${map.height} in ${JSON.stringify(page.viewportSize())})`)
      .toBeGreaterThan(300);
  expect(map.y + map.height, "map inside the viewport").toBeLessThanOrEqual(page.viewportSize()!.height);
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
        await capture("study-place-front-ladefense");

        // AC 14 / 20: a tap on an empty spot (no dot within 22 px) and a tap off the map change nothing.
        const map = (await id(page, "study.place").boundingBox())!;
        const s = Math.min(map.width, map.height) / 2;
        await tapAt(page, { x: map.x + map.width / 2 - 0.85 * s, y: map.y + map.height / 2 + 0.85 * s });
        await tapAt(page, await boxCentre(page, "study.place.station"));
        await page.waitForTimeout(500);
        await expect(id(page, "study.place.selected")).toHaveCount(0);
        await expectHidden(page, "empty / off-map tap");

        // AC 12 / 14: at 1× a drag doesn't pan, and answers nothing.
        const before = await centre(page, DOT.laDefense);
        await page.mouse.move(map.x + map.width * 0.7, map.y + map.height * 0.7);
        await page.mouse.down();
        await page.mouse.move(map.x + map.width * 0.5, map.y + map.height * 0.5, { steps: 8 });
        await page.mouse.up();
        await page.waitForTimeout(300);
        const after = await centre(page, DOT.laDefense);
        expect(Math.hypot(after.x - before.x, after.y - before.y), "the map panned at 1×").toBeLessThan(0.5);
        await expectHidden(page, "after a drag at 1×");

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
        await expect(id(page, "study.place")).toHaveAttribute("data-value", "Zoom 100%");
        const reviewed = (await rest(user, "GET", "/cards")).filter(
          (c: { fields: { name: string }; last_review: string | null }) =>
            c.fields.name === "La Défense" && c.last_review,
        );
        expect(reviewed.length, "Got it didn't post La Défense's review").toBe(1);
        await serveFirst(page, user, "Châtelet");
        await expectFront(page, "Châtelet", ["1", "4", "7", "11", "14"]);
        await expectPaper(page, paper.background, "Châtelet front");
        await capture("study-place-front");

        // AC 12: keys + / - zoom ×2; the wheel zooms at the pointer (the dot under it stays put); a drag pans.
        await page.keyboard.press("+");
        await expect(id(page, "study.place")).toHaveAttribute("data-value", "Zoom 200%");
        await page.keyboard.press("-");
        await expect(id(page, "study.place")).toHaveAttribute("data-value", "Zoom 100%");
        await page.keyboard.press("-");
        await expect(id(page, "study.place"), "zoomed below 1×").toHaveAttribute("data-value", "Zoom 100%");
        // The wheel zooms at the pointer: the unit point under it stays put, so Châtelet's dot moves away from the
        // pointer by its 1× offset × the zoom (browsers deliver integer pointer coordinates: the pointer is rounded).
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
          const want = { x: pointer.x + (chatelet.x - pointer.x) * z, y: pointer.y + (chatelet.y - pointer.y) * z };
          const error = Math.hypot(c.x - want.x, c.y - want.y);
          worst = Math.max(worst, error);
          errors.push(`${value}: ${error.toFixed(2)} px`);
        }
        await page.waitForTimeout(400);
        test.info().annotations.push({ type: "wheel anchor error", description: errors.join("; ") });
        const zoomed = await id(page, "study.place").getAttribute("data-value");
        const zoomPct = Number(zoomed!.replace(/\D/g, ""));
        expect(zoomPct, `wheel didn't zoom (${zoomed})`).toBeGreaterThan(150);
        expect(zoomPct, `zoomed past 16× (${zoomed})`).toBeLessThanOrEqual(1600);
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
    await shot(page, browserName, "web-study-place-loading-390-light");
    release();
    await expect(id(page, "study.place")).toBeVisible();
    await expect(id(page, "study.place.loading")).toHaveCount(0);

    fail = true;
    await page.reload();
    await expect(id(page, "study.place.retry")).toBeVisible();
    await expect(id(page, "study.place")).toHaveCount(0);
    await shot(page, browserName, "web-study-place-error-390-light");
    fail = false;
    await id(page, "study.place.retry").click();
    await expect(id(page, "study.place")).toBeVisible();
    await expect(id(page, "study.place")).toHaveAttribute("data-value", "Zoom 100%");
  });

  test("place_editor_390: the station view lists Place (AC 24)", async ({ page, browserName }) => {
    const user = await importPlace();
    await signIn(page, user);
    const [chatelet] = await rest(user, "GET", `/notes?query=${encodeURIComponent("châtelet")}`);
    await id(page, "study.deck").click();
    await id(page, "deck.search").fill("châtelet");
    await id(page, `deck.row.${chatelet.id}`).click();
    await expect(id(page, "editor.station")).toBeVisible();
    const cards = (await id(page, "editor.station.cards").innerText()).split("\n").map((t) => t.trim());
    expect(cards).toEqual(["Place"]);
    await shot(page, browserName, "web-editor-station-place-390-light");
  });
});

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
    const s = Math.min(map.width, map.height) / 2;
    const empty = { x: map.x + map.width / 2 - 0.85 * s, y: map.y + map.height / 2 + 0.85 * s };
    await page.mouse.click(empty.x, empty.y);
    await id(page, "study.place.station").click();
    await page.waitForTimeout(300);
    await page.mouse.move(map.x + map.width * 0.7, map.y + map.height * 0.7);
    await page.mouse.down();
    await page.mouse.move(map.x + map.width * 0.5, map.y + map.height * 0.5, { steps: 8 });
    await page.mouse.up();
    await page.waitForTimeout(300);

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
    await page.keyboard.press("+");
    await expect(id(page, "study.place")).not.toHaveAttribute("data-value", "Zoom 100%");
    await page.keyboard.press("-");
    await expect(id(page, "study.place")).toHaveAttribute("data-value", "Zoom 100%");

    // Text off the map is still selectable with the mouse: drag across the station name.
    const name = (await id(page, "study.place.station").boundingBox())!;
    await page.mouse.move(name.x + 1, name.y + name.height / 2);
    await page.mouse.down();
    await page.mouse.move(name.x + name.width - 1, name.y + name.height / 2, { steps: 5 });
    await page.mouse.up();
    const selected = await page.evaluate(() => getSelection()?.toString() ?? "");
    expect(selected.length, `selected text: '${selected}'`).toBeGreaterThan(3);
    await expectHidden(page, "text selection");

    // A double-click on a dot: handled fast, reveals once (wrong pick), the second click opens nothing.
    await watchPending(page);
    const ms = await doubleTap(page, await centre(page, DOT.pontDeNeuilly));
    console.log(`double-click on a hidden dot ${browserName} 1280: ${ms.toFixed(0)} ms`);
    test.info().annotations.push({ type: `${browserName} double-click (ms)`, description: ms.toFixed(0) });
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
