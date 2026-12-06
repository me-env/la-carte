import { readFileSync } from "node:fs";
import type { Locator, Page } from "@playwright/test";
import { expect, expectedSignedOut401, newUser, rest, shot, signIn, test, textLines, type User } from "./helpers";

// Spec 039 (web, 039c): station cards as line strips / line roundels, the Deck's station rows and the read-only
// station view, against the real API. Decks are imported through POST /networks (Paris metro); the spec's QA deck is
// lines 1, 3bis and 13 with both angles. To show a given card first, the cards due before it are rated over REST
// (a fresh user per test, so nothing is shared). Light + dark at 390 × 844 and 1440 × 900 (2×) in Chromium, WebKit
// at 390 light. Names: web-<screen>-<state>-<width>-<scheme>.png.

// Since spec 049 the bundled Paris metro is drawn on a map; sent as agent `data` (the bundle file itself) it keeps the
// 039 strips and text lines cards with the same stations, so these tests and their screenshots stay those of 039
// (049 AC 29). Map cards: station-map.spec.ts.
const PARIS_DATA = JSON.parse(
  readFileSync(new URL("../../api/src/la_carte_api/networks/paris-metro.json", import.meta.url), "utf8"),
);
const PARIS = { network: "Paris metro", angles: ["neighbours", "lines"], lines: ["1", "3bis", "13"] };
const CHATELET_1 = "Line 1: Louvre–Rivoli · ? · Hôtel de Ville";
const AGNETTES_13 = "Line 13: Gabriel Péri · ? · Asnières–Gennevilliers–Les Courtilles";
const PELLEPORT_3BIS = "Line 3bis: Gambetta · ? · Saint-Fargeau";

const id = (page: Page, testid: string) => page.getByTestId(testid);

async function importParis(body: object = PARIS): Promise<User> {
  const user = await newUser();
  const imported = await rest(user, "POST", "/networks", { ...body, data: PARIS_DATA });
  expect(imported.warnings).toEqual([]);
  expect(imported.network.map, "agent data must give strips (049 decision 12)").toBe(false);
  return user;
}

/** Rates Good, over REST, every card due before the one whose `front` is `front`, so it is served first. */
async function serveFirst(user: User, front: string) {
  for (let i = 0; i < 120; i++) {
    const [card] = await rest(user, "GET", "/cards/due?limit=1");
    expect(card, `ran out of due cards before '${front}'`).toBeTruthy();
    if (card.front === front) return;
    await rest(user, "POST", `/cards/${card.id}/review`, { rating: "good" });
  }
  throw new Error(`'${front}' never came first`);
}

/** Bounding boxes of every strip element, keyed by role (order kept for stops). */
async function stripBoxes(
  page: Page,
): Promise<Record<string, { x: number; y: number; width: number; height: number }>> {
  const boxes: Record<string, { x: number; y: number; width: number; height: number }> = {};
  for (const key of ["study.strip", "study.strip.roundel", "study.strip.from", "study.strip.to"]) {
    const el = id(page, key);
    if ((await el.count()) > 0) boxes[key] = (await el.boundingBox())!;
  }
  const stops = await id(page, "study.strip.stop").all();
  for (const [i, s] of stops.entries()) boxes[`stop${i}`] = (await s.boundingBox())!;
  // The hidden row (its cell holds both the "?" and the name, so the row itself must not move).
  boxes.hiddenRow = (await id(page, "study.strip.hidden").locator("xpath=../..").boundingBox())!;
  return boxes;
}

/** The whole strip is on screen, above the rating row when it shows (bug 3 of the first 039 run: clipped at 1440). */
async function expectStripVisible(page: Page, what: string) {
  const viewport = page.viewportSize()!;
  const strip = (await id(page, "study.strip").boundingBox())!;
  expect(strip.y, `${what}: strip starts above the viewport`).toBeGreaterThanOrEqual(0);
  expect(strip.y + strip.height, `${what}: strip past the viewport`).toBeLessThanOrEqual(viewport.height);
  const last = id(page, "study.strip.to");
  const bottom = (await last.count()) > 0 ? last : id(page, "study.strip.stop").last();
  const lastBox = (await bottom.boundingBox())!;
  const visible = await bottom.evaluate((node) => {
    const r = node.getBoundingClientRect();
    const hit = document.elementFromPoint(r.left + Math.min(10, r.width / 2), r.bottom - 2);
    return hit !== null && (node === hit || node.contains(hit));
  });
  expect(visible, `${what}: last strip label covered or clipped at its bottom`).toBe(true);
  if ((await id(page, "study.rate.good").count()) > 0) {
    const rate = (await id(page, "study.rate.good").boundingBox())!;
    expect(lastBox.y + lastBox.height, `${what}: last strip label under the rating row`).toBeLessThanOrEqual(
      rate.y + 0.5,
    );
  }
}

function expectSameBoxes(before: Record<string, object>, after: Record<string, object>, what: string) {
  expect(Object.keys(after).sort(), `${what}: elements changed`).toEqual(Object.keys(before).sort());
  for (const [key, box] of Object.entries(before)) {
    const now = after[key] as Record<string, number>;
    for (const [k, v] of Object.entries(box as Record<string, number>)) {
      expect(Math.abs(now[k] - v), `${what}: ${key}.${k} moved ${v} → ${now[k]}`).toBeLessThanOrEqual(0.5);
    }
  }
}

async function stopTexts(page: Page) {
  return (await id(page, "study.strip.stop").allTextContents()).map((t) => t.trim());
}

/** Each label renders on at most `max` lines and none overlaps the next (AC 21). */
async function expectWrapsAtMost(labels: Locator, max: number) {
  const all = await labels.all();
  for (const label of all) {
    const lines = (await textLines(label)).length;
    expect(lines, `'${await label.textContent()}' on ${lines} lines`).toBeLessThanOrEqual(max);
    const overflow = await label.evaluate((node) => node.scrollWidth > node.clientWidth + 0.5);
    expect(overflow, `'${await label.textContent()}' clipped`).toBe(false);
  }
}

// WebKit's page.screenshot injects a <style> the app's CSP refuses (docs/testing.md, WebKit gotchas): those two lines
// only; Chromium stays at zero (the fixture fails any other CSP report or console error).
const webkitShot = {
  patterns: [
    expectedSignedOut401,
    /^style-src-elem blocked inline on \/app\//,
    /^Refused to apply a stylesheet because its hash, its nonce, or 'unsafe-inline' does not appear/,
  ],
};

const sizes = [
  { width: 390, height: 844 },
  { width: 1440, height: 900 },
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

      test(`transit_strips_${size.width}_${scheme}: strip front/revealed, terminus, long names, 3bis (AC 17-19, 21, 22)`, async ({
        page,
        browserName,
      }) => {
        test.skip(browserName === "webkit" && (scheme !== "light" || size.width !== 390), "WebKit: 390 light only");
        test.setTimeout(120_000);
        const capture = (state: string) => shot(page, browserName, `web-${state}-${size.width}-${scheme}`);
        const user = await importParis();

        // La Défense first (teaching order): no `from`, "?" first, ↓ Château de Vincennes (AC 19).
        await signIn(page, user);
        await expect(id(page, "study.strip.hidden")).toHaveText("?");
        await expect(id(page, "study.strip.roundel")).toHaveAccessibleName("1");
        await expect(id(page, "study.strip.from")).toHaveCount(0);
        await expect(id(page, "study.strip.to")).toHaveText("↓ Château de Vincennes");
        expect(await stopTexts(page)).toEqual(["Esplanade de La Défense", "Pont de Neuilly"]);
        await capture("study-strip-terminus");

        // Châtelet on line 1 (AC 17), then revealed by Space (AC 18): nothing moves, the rating row appears.
        await serveFirst(user, CHATELET_1);
        await page.reload();
        await expect(id(page, "study.strip.hidden")).toHaveText("?");
        await expect(id(page, "study.strip.from")).toHaveText("↑ La Défense");
        await expect(id(page, "study.strip.to")).toHaveText("↓ Château de Vincennes");
        expect(await stopTexts(page)).toEqual([
          "Palais Royal–Musée du Louvre",
          "Louvre–Rivoli",
          "Hôtel de Ville",
          "Saint-Paul",
        ]);
        await expect(id(page, "study.rate.good")).toHaveCount(0);
        const strip = (await id(page, "study.strip").boundingBox())!;
        expect(strip.width).toBeLessThanOrEqual(340.5);
        const card = (await id(page, "study.card").boundingBox())!;
        expect(
          Math.abs(strip.x + strip.width / 2 - (card.x + card.width / 2)),
          "strip not centred in the card",
        ).toBeLessThanOrEqual(1);
        await page.mouse.move(0, 0);
        await page.waitForTimeout(400);
        const before = await stripBoxes(page);
        await expectStripVisible(page, "Châtelet front");
        await capture("study-strip-front");
        await page.keyboard.press("Space");
        await expect(id(page, "study.strip.hidden")).toHaveText("Châtelet");
        await expect(id(page, "study.rate.good")).toBeVisible();
        await page.waitForTimeout(400);
        expectSameBoxes(before, await stripBoxes(page), "Châtelet reveal");
        await expectStripVisible(page, "Châtelet revealed");
        await capture("study-strip-revealed");

        // 3bis: a capsule roundel, wider than tall.
        await serveFirst(user, PELLEPORT_3BIS);
        await page.reload();
        await expect(id(page, "study.strip.hidden")).toHaveText("?");
        await expect(id(page, "study.strip.roundel")).toHaveAccessibleName("3bis");
        const roundel = (await id(page, "study.strip.roundel").boundingBox())!;
        expect(roundel.height).toBeCloseTo(36, 0);
        expect(roundel.width).toBeGreaterThan(roundel.height);
        await capture("study-strip-bis");
        // Long names on line 13 (AC 21): ≤ 2 lines each, never clipped.
        await serveFirst(user, AGNETTES_13);
        await page.reload();
        await expect(id(page, "study.strip.hidden")).toHaveText("?");
        expect(await stopTexts(page)).toEqual([
          "Mairie de Clichy",
          "Gabriel Péri",
          "Asnières–Gennevilliers–Les Courtilles",
        ]);
        await expect(id(page, "study.strip.roundel")).toHaveAccessibleName("13");
        await expectWrapsAtMost(id(page, "study.strip.stop"), 2);
        await capture("study-strip-longnames");
        const longBefore = await stripBoxes(page);
        await page.keyboard.press("Space");
        await expect(id(page, "study.strip.hidden")).toHaveText("Les Agnettes");
        await page.waitForTimeout(400);
        expectSameBoxes(longBefore, await stripBoxes(page), "Les Agnettes reveal");
        await expectStripVisible(page, "Les Agnettes revealed");
        await capture("study-strip-longnames-revealed");
      });

      test(`transit_lines_${size.width}_${scheme}: Châtelet over 5 empty roundels, filled on reveal (AC 20)`, async ({
        page,
        browserName,
      }) => {
        test.skip(browserName === "webkit" && (scheme !== "light" || size.width !== 390), "WebKit: 390 light only");
        test.setTimeout(90_000);
        const capture = (state: string) => shot(page, browserName, `web-${state}-${size.width}-${scheme}`);
        // `lines` only: no neighbours sibling holds the lines card back.
        const user = await importParis({ network: "Paris metro", angles: ["lines"], lines: ["1"] });
        await serveFirst(user, "Châtelet: which lines?");
        await signIn(page, user);
        await expect(id(page, "study.lines.station")).toHaveText("Châtelet");
        const roundels = id(page, "study.lines.roundel");
        await expect(roundels).toHaveCount(5);
        for (const r of await roundels.all()) {
          await expect(r).toHaveAccessibleName("?");
          const box = (await r.boundingBox())!;
          expect(Math.abs(box.width - box.height)).toBeLessThanOrEqual(0.5);
        }
        await page.mouse.move(0, 0);
        await page.waitForTimeout(400);
        const before = await Promise.all((await roundels.all()).map((r) => r.boundingBox()));
        await capture("study-lines-front");
        await page.keyboard.press("Space");
        await expect(id(page, "study.rate.good")).toBeVisible();
        const names = await Promise.all((await roundels.all()).map((r) => r.getAttribute("aria-label")));
        expect(names).toEqual(["1", "4", "7", "11", "14"]);
        await page.waitForTimeout(400);
        const after = await Promise.all((await roundels.all()).map((r) => r.boundingBox()));
        expect(after).toEqual(before);
        await capture("study-lines-revealed");

        // A lines card with a "3bis" capsule: empty slot as wide as the filled capsule, nothing moves on reveal.
        const bis = await importParis({ network: "Paris metro", angles: ["lines"], lines: ["3bis"] });
        await serveFirst(bis, "Gambetta: which lines?");
        await page.context().clearCookies();
        await signIn(page, bis);
        await expect(id(page, "study.lines.station")).toHaveText("Gambetta");
        await page.waitForTimeout(400);
        const empty = await Promise.all((await roundels.all()).map((r) => r.boundingBox()));
        await capture("study-lines-bis-front");
        await page.keyboard.press("Space");
        await expect(roundels.nth(1)).toHaveAccessibleName("3bis");
        await page.waitForTimeout(400);
        const filled = await Promise.all((await roundels.all()).map((r) => r.boundingBox()));
        expect(filled).toEqual(empty);
        expect(filled[1]!.width).toBeGreaterThan(filled[1]!.height);
        await capture("study-lines-bis-revealed");
      });
    });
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

    test(`transit_deckEditor_390_${scheme}: station rows, search, read-only station view, no Station type (AC 24, 25)`, async ({
      page,
      browserName,
    }) => {
      test.skip(browserName === "webkit" && scheme !== "light", "WebKit: light only");
      test.setTimeout(90_000);
      const capture = (state: string) => shot(page, browserName, `web-${state}-390-${scheme}`);
      const user = await importParis();
      const [chatelet] = await rest(user, "GET", `/notes?query=${encodeURIComponent("châtelet")}`);
      expect(chatelet.fields.name).toBe("Châtelet");
      await signIn(page, user);
      await id(page, "study.deck").click();
      await id(page, "deck.search").fill("ch");
      const row = id(page, `deck.row.${chatelet.id}`);
      await expect(row).toBeVisible();
      await page.waitForTimeout(600); // search debounce settled before the capture
      const text = (await row.innerText()).split("\n").map((t) => t.trim());
      expect(text.indexOf("Châtelet"), `row text ${JSON.stringify(text)}`).toBeGreaterThanOrEqual(0);
      expect(text.indexOf("Paris metro")).toBeGreaterThan(text.indexOf("Châtelet"));
      await capture("deck-stations");
      await id(page, "deck.search").fill("châtelet");
      const rows = () =>
        page
          .locator('[data-testid^="deck.row."]')
          .evaluateAll((els) =>
            els.map((e) => e.getAttribute("data-testid")).filter((t) => t && t.split(".").length === 3),
          );
      await expect.poll(rows).toEqual([`deck.row.${chatelet.id}`]);

      await row.click();
      const station = id(page, "editor.station");
      await expect(station).toBeVisible();
      await expect(station).toContainText("Châtelet");
      await expect(station).toContainText("Paris metro");
      const lineNames = await id(page, "editor.station.lines")
        .getByRole("img")
        .evaluateAll((els) => els.map((e) => e.getAttribute("aria-label")));
      expect(lineNames).toEqual(["1", "4", "7", "11", "14"]);
      const cards = (await id(page, "editor.station.cards").innerText()).split("\n").map((t) => t.trim());
      expect(cards).toEqual(["Neighbours · 1", "Lines"]);
      await expect(id(page, "editor.station.attribution")).toHaveText(
        "Contains data from Île-de-France Mobilités (ODbL, Licence Ouverte 2.0)",
      );
      await expect(id(page, "editor.save")).toHaveCount(0);
      await expect(id(page, "editor.type")).toHaveCount(0);
      await expect(station.locator("input, textarea")).toHaveCount(0);
      await expect(id(page, "editor.delete").first()).toHaveText("Delete station");
      await capture("editor-station");
      await id(page, "editor.close").click();
      await expect(station).toHaveCount(0);

      await id(page, "deck.add").first().click();
      const picker = id(page, "editor.type");
      await expect(picker).toBeVisible();
      await expect(picker).not.toContainText(/station/i);
    });
  });
}
