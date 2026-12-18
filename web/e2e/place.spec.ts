import type { Page } from "@playwright/test";
import {
  expect,
  expectedSignedOut401,
  expectHeld,
  expectLetGo,
  expectRingOn,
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
// framing and distance text are the web engineer's vitest (AC 22); here: the screen, the pending state, input on real
// browsers. Pending = "Pending: Inhale" (051 design notes, 2026-12-17: #app.inhale, scaled about the pick, black
// backdrop); the paper tint only under Reduce Motion.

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

async function expectSelectedAt(page: Page, index: number, what: string) {
  await expect(id(page, "study.place.selected"), `${what}: no selection`).toBeVisible();
  await expect
    .poll(
      async () => {
        const s = await boxCentre(page, "study.place.selected");
        const d = await centre(page, index);
        return Math.max(Math.abs(s.x - d.x), Math.abs(s.y - d.y));
      },
      { message: `${what}: selected mark not on dot ${index}` },
    )
    .toBeLessThanOrEqual(2);
}

/** Held about the pick: the selected mark stays put through the breath (it is the scale's origin). */
async function expectStill(page: Page, what: string) {
  const a = await boxCentre(page, "study.place.selected");
  await page.waitForTimeout(900);
  const b = await boxCentre(page, "study.place.selected");
  expect(Math.hypot(a.x - b.x, a.y - b.y), `${what}: the pick drifts with the breath`).toBeLessThanOrEqual(0.75);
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

      test(`place_study_${size.width}_${scheme}: select, move, double tap, Right; zoom, pan, wrong pick framed; menus; past card (AC 11-17, 19, 20, 23)`, async ({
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

        // AC 13: a dot selects it; the screen takes placeTint; nothing revealed.
        await tapDot(page, DOT.pontDeNeuilly);
        await expectSelectedAt(page, DOT.pontDeNeuilly, "Pont de Neuilly");
        await expectHidden(page, "selected");
        await expectHeld(page, "selected", scheme);
        await expectStill(page, "selected");
        await capture("study-place-selected-ladefense");

        // AC 12 / 14: at 1× a drag doesn't pan, and keeps the selection.
        const before = await centre(page, DOT.laDefense);
        await page.mouse.move(map.x + map.width * 0.7, map.y + map.height * 0.7);
        await page.mouse.down();
        await page.mouse.move(map.x + map.width * 0.5, map.y + map.height * 0.5, { steps: 8 });
        await page.mouse.up();
        await page.waitForTimeout(300);
        // Held, the screen breathes about the pick: other dots drift by < 1 px; a pan would move them far more.
        const after = await centre(page, DOT.laDefense);
        expect(Math.hypot(after.x - before.x, after.y - before.y), "the map panned at 1×").toBeLessThan(1);
        await expectSelectedAt(page, DOT.pontDeNeuilly, "after a drag at 1×");

        // AC 15: a double tap / double-click on another dot = select, then nothing.
        const esplanade = await centre(page, DOT.esplanade);
        const t0 = performance.now();
        if (size.width < 768) {
          await page.touchscreen.tap(esplanade.x, esplanade.y);
          await page.touchscreen.tap(esplanade.x, esplanade.y);
        } else await page.mouse.dblclick(esplanade.x, esplanade.y);
        // QA 056 web bug 1: held, WebKit desktop took ~790 ms to handle this double-click (4 events); fixed ≈ 70-90 ms.
        const dbl = performance.now() - t0;
        console.log(`double tap wall ${browserName} ${size.width} ${scheme}: ${dbl.toFixed(0)} ms`);
        expect(dbl, "double tap while held: input handled slowly").toBeLessThan(300);
        await expectSelectedAt(page, DOT.esplanade, "double tap");
        await page.waitForTimeout(500);
        await expectHidden(page, "double tap");

        // AC 14 / 15 / 16: move to La Défense, confirm ≥ 0.3 s later → Right.
        await tapDot(page, DOT.laDefense);
        await expectSelectedAt(page, DOT.laDefense, "La Défense");
        await page.waitForTimeout(450);
        await tapDot(page, DOT.laDefense);
        await expect(id(page, "study.place.result")).toHaveText("Right");
        await expect(id(page, "study.place.answer")).toHaveAttribute("aria-label", "La Défense");
        await expect(id(page, "study.place.pick")).toHaveCount(0);
        await expect(id(page, "study.place.selected")).toHaveCount(0);
        await expect(id(page, "study.rate.good")).toBeVisible();
        await expect(id(page, "study.rate.again")).toBeVisible();
        await expectLetGo(page, "confirmed");
        await expectPaper(page, paper.background, "revealed");
        await page.waitForTimeout(600);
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
        await expect(id(page, "study.place.selected")).toHaveCount(0);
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

        // AC 13 / 17: select Les Halles (zoomed), confirm ≥ 0.3 s later → wrong, framed, distance.
        await tapDot(page, DOT.lesHalles);
        await expectSelectedAt(page, DOT.lesHalles, "Les Halles");
        await expectHeld(page, "Châtelet selected", scheme);
        await capture("study-place-selected");
        await page.waitForTimeout(450);
        await tapDot(page, DOT.lesHalles);
        await expect(id(page, "study.place.result")).toHaveText("You picked Les Halles · 0.4 km away");
        await expect(id(page, "study.place.answer")).toHaveAttribute("aria-label", "Châtelet");
        await expect(id(page, "study.place.pick")).toHaveAttribute("aria-label", "Your pick: Les Halles");
        await expectLetGo(page, "wrong confirmed");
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

      test(`place_gaveUp_${size.width}_${scheme}: right-click / long press on the hidden map, Space gives up, Enter confirms (AC 18, 20)`, async ({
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

        // AC 18: Enter with a selection confirms it.
        await id(page, "study.rate.good").click();
        await expect(id(page, "study.place.station")).not.toHaveText("La Défense");
        const station = (await id(page, "study.place.station").textContent())!.trim();
        const next = await rest(user, "GET", "/cards/due?limit=1");
        const stationsMap = await rest(user, "GET", `/networks/${next[0].transit.place.network_id}/map`);
        const other = stationsMap.stations.findIndex((s: { name: string }) => s.name === "La Défense");
        await tapDot(page, other);
        await expectSelectedAt(page, other, "Enter test");
        await page.keyboard.press("Enter");
        await expect(id(page, "study.place.result")).toHaveText(
          new RegExp(`^You picked La Défense · [0-9]+\\.[0-9] km away$`),
        );
        await expect(id(page, "study.place.answer")).toHaveAttribute("aria-label", station);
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

  test("place_forest_390: held (rim) and Right in forest (AC 23, Inhale)", async ({ page, browserName }) => {
    test.skip(browserName === "webkit", "forest: Chromium only");
    const user = await importPlace();
    await page.addInitScript(() => localStorage.setItem("theme", "forest"));
    await signIn(page, user);
    await expect(id(page, "study.place")).toBeVisible();
    await expectPaper(page, PAPER.forest.background, "forest front");
    await tapDot(page, DOT.laDefense);
    await expectSelectedAt(page, DOT.laDefense, "forest");
    await expectHeld(page, "forest selected", "dark");
    await shot(page, browserName, "web-study-place-selected-390-forest");
    await page.waitForTimeout(400);
    await tapDot(page, DOT.laDefense);
    await expect(id(page, "study.place.result")).toHaveText("Right");
    await expectLetGo(page, "forest confirmed");
    await expectPaper(page, PAPER.forest.background, "forest revealed");
    await shot(page, browserName, "web-study-place-right-390-forest");
  });

  test("place_reduceMotion_390: Reduce Motion: no inhale, the screen takes placeTint, static ring (AC 13)", async ({
    page,
    browserName,
  }) => {
    await page.emulateMedia({ reducedMotion: "reduce" });
    const user = await importPlace();
    await signIn(page, user);
    await expect(id(page, "study.place")).toBeVisible();
    await page.waitForTimeout(400);
    await tapDot(page, DOT.pontDeNeuilly);
    await expectSelectedAt(page, DOT.pontDeNeuilly, "reduced");
    await page.waitForTimeout(450);
    const s = await rootState(page);
    expect(s.scale, "Reduce Motion: scaled").toBe(1);
    expect(s.ring, "Reduce Motion: no ring around the pick").toBe(true);
    await expectPaper(page, PAPER.light.tint, "reduced selected");
    await shot(page, browserName, "web-study-place-selected-reduced-390-light");
    await tapDot(page, DOT.laDefense);
    await expectSelectedAt(page, DOT.laDefense, "reduced moved");
    await page.waitForTimeout(400);
    await tapDot(page, DOT.laDefense);
    await expect(id(page, "study.place.result")).toHaveText("Right");
    await expectPaper(page, PAPER.light.background, "reduced revealed");
    expect((await rootState(page)).scale).toBe(1);
  });

  test("place_inhaleBack_390: back to the past card lets the held screen go; the next card starts unheld (Inhale cancel)", async ({
    page,
    browserName,
  }) => {
    const user = await importPlace();
    await signIn(page, user);
    await expect(id(page, "study.place")).toBeVisible();
    await page.keyboard.press("Space");
    await id(page, "study.rate.good").click();
    await expect(id(page, "study.place.station")).not.toHaveText("La Défense");
    await page.waitForTimeout(400);
    expect((await rootState(page)).inhale, "next card starts held").toBe(false);
    await tapDot(page, DOT.laDefense);
    await expectHeld(page, "held", "light");
    // Taps land under the finger while held: another dot is selected where it is drawn now (scaled).
    await tapDot(page, DOT.esplanade);
    await expectSelectedAt(page, DOT.esplanade, "moved while held");
    await page.waitForTimeout(450);
    await expectSelectedAt(page, DOT.esplanade, "moved while held, re-targeted");
    await page.keyboard.press("b");
    await expect(id(page, "study.rated")).toBeVisible();
    await expectLetGo(page, "back");
    await shot(page, browserName, "web-study-place-inhale-back-390-light");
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

// Regression (QA 056 web bug 1): on WebKit desktop a drag on the map left the caret by its svg, and while a pick was
// held each event waited ~350 ms, so a double-click on another dot confirmed it. Presses must stay fast while held,
// after a drag; the map still zooms with the keys, and text off the map stays selectable.
test.describe(() => {
  test.use({
    viewport: { width: 1280, height: 800 },
    deviceScaleFactor: 2,
    colorScheme: "light",
    allowConsole: webkitShot,
  });

  test("place_heldInput_1280: presses stay fast while held after a drag; zoom keys; text selectable (Inhale, AC 12, 15)", async ({
    page,
    browserName,
  }) => {
    const user = await importPlace();
    await signIn(page, user);
    await expect(id(page, "study.place")).toBeVisible();
    await page.waitForTimeout(450);

    // place_study's opening clicks first (an empty spot on the map, then the station name): with the drag below they
    // set up what made every held frame slow before the fix.
    const map0 = (await id(page, "study.place").boundingBox())!;
    const s0 = Math.min(map0.width, map0.height) / 2;
    await page.mouse.click(map0.x + map0.width / 2 - 0.85 * s0, map0.y + map0.height / 2 + 0.85 * s0);
    await id(page, "study.place.station").click();
    await page.waitForTimeout(500);
    await tapDot(page, DOT.pontDeNeuilly);
    await expectHeld(page, "selected", "light");
    await expectRingOn(page, "study.place.selected", "Pont de Neuilly");
    const map = (await id(page, "study.place").boundingBox())!;
    await page.mouse.move(map.x + map.width * 0.7, map.y + map.height * 0.7);
    await page.mouse.down();
    await page.mouse.move(map.x + map.width * 0.5, map.y + map.height * 0.5, { steps: 8 });
    await page.mouse.up();
    await page.waitForTimeout(300);

    // Alternate two dots (a move each time, never a confirm): each click is handled in < 150 ms (~400 ms before).
    const lags: number[] = [];
    for (const index of [DOT.esplanade, DOT.pontDeNeuilly, DOT.esplanade, DOT.pontDeNeuilly, DOT.esplanade]) {
      lags.push(await clickLag(page, await centre(page, index)));
      await expectSelectedAt(page, index, `moved to ${index} while held`);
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
    await expectRingOn(page, "study.place.selected", "Esplanade");

    // A double-click on another dot still only selects it (the bug's symptom).
    const laDefense = await centre(page, DOT.laDefense);
    await page.mouse.dblclick(laDefense.x, laDefense.y);
    await expectSelectedAt(page, DOT.laDefense, "double-click");
    await page.waitForTimeout(500);
    await expectHidden(page, "double-click while held");
    await shot(page, browserName, "web-study-place-held-input-1280-light");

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
  });
});
