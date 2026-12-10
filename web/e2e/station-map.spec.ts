import type { Locator, Page } from "@playwright/test";
import { expect, expectedSignedOut401, newUser, rest, shot, signIn, test, type User } from "./helpers";

// Spec 049 (web, 049c): station map cards on the bundled Paris metro, against the real API. Decks are imported
// through POST /networks (the spec's QA deck: Paris lines 1, 4, 8, 9 with both angles; Sentier needs line 3, the
// lines map is imported alone so no map sibling holds it back). A given card is served first by rating the ones due
// before it over REST (a fresh user per test). Light + dark at 390 × 844 and 1440 × 900 (2×) in Chromium, WebKit at
// 390 light. Names: web-<screen>-<state>-<width>-<scheme>.png. Labels are the drawn SVG <text>s (study.map.label /
// study.map.place); the expected sets are the spec's measured counts (design notes, round 3), the same as iOS.
//
// Which names fit depends on the label widths, so on the font: the app draws them in `system-ui` (SF on macOS, a
// Linux font in CI's Playwright image, where a different subset fits). The exact sets are checked on macOS only;
// elsewhere every drawn name must be one the card offers, with at least one label where the Mac draws some. The
// layout invariants (inside the square, no overlap, no answer leak) hold everywhere.
const MAC_FONTS = process.platform === "darwin";

/** The part of a card's `transit.map` (spec 049 API) that names things: neighbours (`stations[1…]`) and places. */
type TransitMap = { stations: { name: string | null }[]; base: { places: { name: string }[] } };

const PARIS = { network: "Paris metro", angles: ["neighbours", "lines"], lines: ["1", "4", "8", "9"] };
/** The short credit the card used to draw in its corner; decision 17 (2026-12-07) removed it: asserted absent. */
const CREDIT = "© OpenStreetMap · IDFM";
const ATTRIBUTION =
  "Map data © OpenStreetMap contributors (ODbL). Stations and lines: Île-de-France Mobilités (ODbL, Licence Ouverte 2.0)";

/** Drawn names per station (spec 049 design notes, round 3): station labels, then places. */
const EXPECTED: Record<string, { labels: string[]; places: string[] }> = {
  Châtelet: {
    // Louvre–Rivoli is offered but dropped: line 7 would cross its end letters (QA 049 bug 1).
    labels: ["Hôtel de Ville", "Pont Neuf", "Cité", "Les Halles", "Pont Marie", "Pyramides"],
    places: ["SAINTE-CHAPELLE", "LOUVRE"],
  },
  République: { labels: ["Temple", "Filles du Calvaire", "Arts et Métiers", "Goncourt", "Parmentier"], places: [] },
  "Grands Boulevards": { labels: ["Bonne Nouvelle", "Opéra"], places: ["LOUVRE"] },
  Sentier: { labels: ["Bourse"], places: ["LOUVRE"] },
  // Esplanade de La Défense shares a word with the asked station: not offered (no answer leak).
  "La Défense": { labels: ["Pont de Neuilly"], places: [] },
};

/**
 * WebKit measures label text differently from Chromium and iOS: one more label fits on these two maps (QA 049
 * re-validation, 2026-12-07: both checked clean on the screenshots, line 11 crossing "Arts et Métiers" mid-label).
 */
const EXPECTED_WEBKIT: Record<string, { labels: string[]; places: string[] }> = {
  République: {
    labels: ["Temple", "Jacques Bonsergent", "Filles du Calvaire", "Arts et Métiers", "Goncourt", "Parmentier"],
    places: ["POMPIDOU CENTRE"],
  },
  Sentier: { labels: ["Bourse", "Arts et Métiers"], places: ["LOUVRE"] },
};

const id = (page: Page, testid: string) => page.getByTestId(testid);

async function importParis(body: object = PARIS): Promise<User> {
  const user = await newUser();
  const imported = await rest(user, "POST", "/networks", body);
  expect(imported.warnings).toEqual([]);
  expect(imported.network.map, "Paris metro is a map network (049 AC 1)").toBe(true);
  return user;
}

/** Rates Good, over REST, every card due before `name`'s card of that ask, so it is served first; returns it. */
async function serveFirst(user: User, name: string, ask: "station" | "lines" = "station") {
  for (let i = 0; i < 400; i++) {
    const [card] = await rest(user, "GET", "/cards/due?limit=1");
    expect(card, `ran out of due cards before ${name} (${ask})`).toBeTruthy();
    if (card.back === name && card.transit?.map?.ask === ask) return card;
    if (card.fields?.name === name && card.transit?.map?.ask === ask) return card;
    await rest(user, "POST", `/cards/${card.id}/review`, { rating: "good" });
  }
  throw new Error(`${name} (${ask}) never came first`);
}

type Box = { x: number; y: number; width: number; height: number };

async function boxes(locator: Locator): Promise<Box[]> {
  return Promise.all((await locator.all()).map(async (l) => (await l.boundingBox())!));
}

async function texts(locator: Locator): Promise<string[]> {
  return (await locator.allTextContents()).map((t) => t.trim());
}

/** Every drawn label, place and roundel, keyed by kind + text (order kept for roundels). */
async function mapItems(page: Page): Promise<Record<string, Box>> {
  const out: Record<string, Box> = { map: (await id(page, "study.map").boundingBox())! };
  for (const kind of ["study.map.label", "study.map.place"]) {
    for (const el of await id(page, kind).all())
      out[`${kind}:${(await el.textContent())!.trim()}`] = (await el.boundingBox())!;
  }
  for (const [i, el] of (await id(page, "study.map.roundel").all()).entries()) {
    out[`roundel${i}`] = (await el.boundingBox())!;
  }
  return out;
}

function expectSame(before: Record<string, Box>, after: Record<string, Box>, what: string, keys = Object.keys(before)) {
  for (const key of keys) {
    const a = before[key]!;
    const b = after[key];
    expect(b, `${what}: ${key} gone`).toBeTruthy();
    for (const k of ["x", "y", "width", "height"] as const) {
      expect(Math.abs(b![k] - a[k]), `${what}: ${key}.${k} moved ${a[k]} → ${b![k]}`).toBeLessThanOrEqual(0.5);
    }
  }
}

/**
 * Labels, places and roundels: inside the square, no two overlapping; no credit on the card (decision 17). The map is
 * square, 200…340 px, 380 from lg (it shrinks in a short stage, like photo-fit; exactly 340 at 390 wide), and the answer under it
 * (the "?"/name slot, or the lines card's name + roundels) lies whole inside the card stage's visible box (QA 049:
 * at 1440 the answer was cut in half at the rating row).
 */
async function expectCleanLayout(page: Page, what: string) {
  const map = (await id(page, "study.map").boundingBox())!;
  expect
    .soft(Math.abs(map.width - map.height), `${what}: map ${map.width}×${map.height} not square`)
    .toBeLessThanOrEqual(0.5);
  // The cap is 340 px, 380 from lg (1024 px, web-app.md §15.3); the label square below is the SVG's 340 viewBox.
  const cap = page.viewportSize()!.width >= 1024 ? 380 : 340;
  expect.soft(map.width, `${what}: map ${map.width} wide (cap ${cap})`).toBeLessThanOrEqual(cap + 0.5);
  expect.soft(map.width, `${what}: map ${map.width} wide`).toBeGreaterThanOrEqual(199.5);
  if (page.viewportSize()!.width === 390)
    expect.soft(Math.abs(map.width - 340), `${what}: map ${map.width} wide at 390`).toBeLessThanOrEqual(0.5);
  const stage = (await id(page, "study.card").boundingBox())!;
  const answer = (await id(page, "study.lines").count())
    ? [id(page, "study.lines.station"), id(page, "study.lines.roundel")]
    : [id(page, "study.map.answer")];
  for (const locator of answer) {
    for (const [i, b] of (await boxes(locator)).entries()) {
      const inside =
        b.x >= stage.x - 0.5 &&
        b.y >= stage.y - 0.5 &&
        b.x + b.width <= stage.x + stage.width + 0.5 &&
        b.y + b.height <= stage.y + stage.height + 0.5;
      expect
        .soft(inside, `${what}: ${locator} #${i} ${JSON.stringify(b)} not inside the stage ${JSON.stringify(stage)}`)
        .toBe(true);
    }
  }
  // Overlaps on the drawn glyph boxes (SVG getBBox, in map px = CSS px), as the layout measures them (AC 24: 4 px).
  const items: [string, Box][] = [];
  for (const kind of ["study.map.label", "study.map.place", "study.map.roundel"]) {
    for (const el of await id(page, kind).all()) {
      const b = await el.evaluate((n) => {
        const r = (n as SVGGraphicsElement).getBBox();
        return { x: r.x, y: r.y, width: r.width, height: r.height };
      });
      items.push([`${kind} '${(await el.textContent())!.trim()}'`, b]);
    }
  }
  for (const [name, b] of items) {
    expect.soft(b.x >= -0.5 && b.y >= -0.5, `${what}: ${name} leaves the square ${JSON.stringify(b)}`).toBe(true);
    expect
      .soft(b.x + b.width <= 340.5 && b.y + b.height <= 340.5, `${what}: ${name} past the square ${JSON.stringify(b)}`)
      .toBe(true);
  }
  for (let i = 0; i < items.length; i++) {
    for (let j = i + 1; j < items.length; j++) {
      const [na, a] = items[i]!;
      const [nb, b] = items[j]!;
      const gap = Math.max(
        b.x - (a.x + a.width),
        a.x - (b.x + b.width),
        b.y - (a.y + a.height),
        a.y - (b.y + b.height),
      );
      expect.soft(gap, `${what}: ${na} ${JSON.stringify(a)} and ${nb} ${JSON.stringify(b)} overlap`).toBeGreaterThan(0);
    }
  }
  // One line each: a label's box is one text line tall (SVG <text> never wraps; guard anyway).
  for (const [name, b] of items.filter(([n]) => n.startsWith("study.map.label"))) {
    expect.soft(b.height, `${what}: ${name} taller than one line`).toBeLessThan(24);
  }
  // AC 19/21: no credit drawn on the card (it lives in the Study menu row and the station view footer).
  await expect(id(page, "study.map.credit"), `${what}: study.map.credit on the card`).toHaveCount(0);
  await expect(id(page, "study.card").getByText(CREDIT), `${what}: '${CREDIT}' on the card`).toHaveCount(0);
}

/** The answer slot's visible text (its spacer spans are `invisible` and aria-hidden, so `innerText` skips them). */
async function expectAnswer(page: Page, text: string) {
  await expect.poll(async () => (await id(page, "study.map.answer").innerText()).trim()).toBe(text);
}

async function expectNames(page: Page, station: string, browser: string, map: TransitMap) {
  const want = (browser === "webkit" && EXPECTED_WEBKIT[station]) || EXPECTED[station]!;
  const labels = await texts(id(page, "study.map.label"));
  const places = await texts(id(page, "study.map.place"));
  if (MAC_FONTS) {
    expect.soft([...labels].sort(), `${station} labels`).toEqual([...want.labels].sort());
    expect.soft([...places].sort(), `${station} places`).toEqual([...want.places].sort());
  } else {
    const offered = map.stations.slice(1).flatMap((s) => (s.name ? [s.name] : []));
    const offeredPlaces = map.base.places.map((p) => p.name.toUpperCase());
    for (const l of labels) expect.soft(offered, `${station}: label '${l}' not offered`).toContain(l);
    for (const p of places) expect.soft(offeredPlaces, `${station}: place '${p}' not offered`).toContain(p);
    if (want.labels.length) expect.soft(labels.length, `${station}: no label drawn`).toBeGreaterThan(0);
  }
  const leaks = [...labels, ...places].filter((l) => l.toLowerCase().includes(station.toLowerCase()));
  expect.soft(leaks, `${station}: the asked station's name drawn on the map`).toEqual([]);
  return { labels, places };
}

/** Serves `name`'s card first and opens it; returns its map payload. */
async function cardFor(page: Page, user: User, name: string, ask: "station" | "lines" = "station") {
  const card = await serveFirst(user, name, ask);
  await page.reload();
  await expect(id(page, "study.map")).toBeVisible();
  await page.mouse.move(0, 0);
  await page.waitForTimeout(400);
  return card.transit.map as TransitMap;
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

      test(`map_station_${size.width}_${scheme}: front, reveal, terminus, shared 8+9, République, Sentier (AC 19, 20, 23, 24, 25)`, async ({
        page,
        browserName,
      }) => {
        test.skip(browserName === "webkit" && (scheme !== "light" || size.width !== 390), "WebKit: 390 light only");
        test.setTimeout(180_000);
        const capture = (state: string) => shot(page, browserName, `web-${state}-${size.width}-${scheme}`);
        const user = await importParis();

        // La Défense first (teaching order, AC 5): terminus window, line 1 leaving the edge.
        const [first] = await rest(user, "GET", "/cards/due?limit=1");
        expect(first.back).toBe("La Défense");
        await signIn(page, user);
        await expect(id(page, "study.map")).toBeVisible();
        await expectAnswer(page, "?");
        await page.mouse.move(0, 0);
        await page.waitForTimeout(400);
        await expect(id(page, "study.map")).toHaveAttribute("aria-label", /^Map around the hidden station\. Lines 1\b/);
        await expectNames(page, "La Défense", browserName, first.transit.map);
        await expectCleanLayout(page, "La Défense");
        await expect(id(page, "study.map.roundel")).toHaveCount(1);
        await capture("study-map-terminus");

        // Châtelet (AC 19, 20).
        const chatelet = await cardFor(page, user, "Châtelet");
        await expect(id(page, "study.strip")).toHaveCount(0);
        await expect(id(page, "study.front")).toBeVisible();
        await expectAnswer(page, "?");
        await expect(id(page, "study.back")).toHaveCount(0);
        await expect(id(page, "study.rate.good")).toHaveCount(0);
        const { labels } = await expectNames(page, "Châtelet", browserName, chatelet);
        await expectCleanLayout(page, "Châtelet front");
        expect(await id(page, "study.map.stroke").count()).toBeGreaterThan(5);
        expect(await id(page, "study.map.roundel").count(), "no roundel where lines leave the window").toBeGreaterThan(
          3,
        );
        const label = await id(page, "study.map").getAttribute("aria-label");
        expect(label).toContain("Map around the hidden station");
        expect(label).not.toContain("Châtelet");
        // No other station name anywhere outside the map's labels (the answer slot is "?").
        const pageText = await page.locator("main, body").first().innerText();
        expect(pageText).not.toContain("Châtelet");
        const before = await mapItems(page);
        await capture("study-map-front");
        await page.keyboard.press("Space");
        await expect(id(page, "study.back")).toHaveText("Châtelet");
        await expect(id(page, "study.rate.good")).toBeVisible();
        await page.waitForTimeout(500);
        expectSame(before, await mapItems(page), "Châtelet reveal");
        await expectCleanLayout(page, "Châtelet revealed");
        expect(await texts(id(page, "study.map.label"))).toEqual(labels);
        await expect(id(page, "study.map")).toHaveAttribute("aria-label", /^Map around Châtelet\./);
        await capture("study-map-revealed");

        // Grands Boulevards: lines 8 + 9 side by side (AC 23), butt caps on the shared edge.
        const boulevards = await cardFor(page, user, "Grands Boulevards");
        await expectNames(page, "Grands Boulevards", browserName, boulevards);
        await expectCleanLayout(page, "Grands Boulevards");
        const shared = await page
          .locator('[data-testid="study.map.stroke"][stroke-linecap="butt"]')
          .evaluateAll((els) => els.map((e) => e.getAttribute("stroke")?.toUpperCase()));
        expect(shared, "8 and 9 drawn as shared (butt-capped) strokes").toContain("#D282BE");
        expect(shared).toContain("#D2D200");
        await capture("study-map-shared");

        // République: the busiest labels (5 of 8 offered).
        const republique = await cardFor(page, user, "République");
        await expectNames(page, "République", browserName, republique);
        await expectCleanLayout(page, "République");
        await capture("study-map-republique");

        // Sentier (line 3, a thin window) needs line 3: its own user.
        const sentier = await importParis({ network: "Paris metro", angles: ["neighbours"], lines: ["3"] });
        const sentierCard = await serveFirst(sentier, "Sentier");
        await page.context().clearCookies();
        await signIn(page, sentier);
        await expect(id(page, "study.map")).toBeVisible();
        await page.mouse.move(0, 0);
        await page.waitForTimeout(400);
        await expectNames(page, "Sentier", browserName, sentierCard.transit.map);
        await expectCleanLayout(page, "Sentier");
        await capture("study-map-sentier");
      });

      test(`map_lines_${size.width}_${scheme}: Châtelet's lines map, dots only, lines drawn on reveal (AC 21, 22)`, async ({
        page,
        browserName,
      }) => {
        test.skip(browserName === "webkit" && (scheme !== "light" || size.width !== 390), "WebKit: 390 light only");
        test.setTimeout(120_000);
        const capture = (state: string) => shot(page, browserName, `web-${state}-${size.width}-${scheme}`);
        const user = await importParis({ network: "Paris metro", angles: ["lines"], lines: ["1"] });
        const linesCard = await serveFirst(user, "Châtelet", "lines");
        await signIn(page, user);
        const svg = id(page, "study.map");
        await expect(svg).toBeVisible();
        await expect(id(page, "study.lines.station")).toHaveText("Châtelet");
        const roundels = id(page, "study.lines.roundel");
        await expect(roundels).toHaveCount(5);
        for (const r of await roundels.all()) await expect(r).toHaveAccessibleName("?");
        await page.mouse.move(0, 0);
        await page.waitForTimeout(400);
        // Front: no stroke, no map roundel, no data colour anywhere in the map (AC 21).
        await expect(id(page, "study.map.stroke")).toHaveCount(0);
        await expect(id(page, "study.map.roundel")).toHaveCount(0);
        expect(await svg.locator("[stroke]").count(), "a data colour stroke on the lines front").toBe(0);
        expect(await svg.locator("[fill]:not(text):not(rect)").count()).toBe(0);
        expect(await svg.locator("circle.opacity-30").count(), "receded dots on the front").toBe(0);
        const dotClasses = await svg
          .locator("circle")
          .evaluateAll((els) => els.slice(1).map((e) => e.getAttribute("class")));
        expect(new Set(dotClasses).size, `non-centre dots not all alike: ${[...new Set(dotClasses)]}`).toBe(1);
        const { labels } = await expectNames(page, "Châtelet", browserName, linesCard.transit.map);
        await expectCleanLayout(page, "Châtelet lines front");
        await expect(svg).toHaveAttribute("aria-label", /^Map around Châtelet\. Next to:/);
        const before = await mapItems(page);
        const rowBefore = await boxes(roundels);
        const nameBefore = (await id(page, "study.lines.station").boundingBox())!;
        await capture("study-linesmap-front");

        await page.keyboard.press("Space");
        await expect(id(page, "study.rate.good")).toBeVisible();
        const names = await Promise.all((await roundels.all()).map((r) => r.getAttribute("aria-label")));
        expect(names).toEqual(["1", "4", "7", "11", "14"]);
        await page.waitForTimeout(600);
        expect(await id(page, "study.map.stroke").count()).toBeGreaterThan(0);
        const mapRoundels = (await texts(id(page, "study.map.roundel"))).sort();
        for (const r of mapRoundels)
          expect(["1", "4", "7", "11", "14"], `map roundel ${r} not Châtelet's`).toContain(r);
        const colours = await id(page, "study.map.stroke").evaluateAll((els) =>
          els.map((e) => e.getAttribute("stroke")!.toUpperCase()),
        );
        for (const c of new Set(colours)) {
          expect(
            ["#FFBE00", "#A0006E", "#FF82B4", "#6E491E", "#640082"],
            `stroke ${c} not one of Châtelet's lines`,
          ).toContain(c);
        }
        expect(await svg.locator("circle.opacity-30").count(), "off-line dots recede on reveal").toBeGreaterThan(0);
        expect(await texts(id(page, "study.map.label")), "labels changed on reveal").toEqual(labels);
        const after = await mapItems(page);
        expectSame(before, after, "lines map reveal");
        expect(await boxes(roundels)).toEqual(rowBefore);
        expect((await id(page, "study.lines.station").boundingBox())!).toEqual(nameBefore);
        await expectCleanLayout(page, "Châtelet lines revealed");
        await expect(svg).toHaveAttribute("aria-label", /Lines 1, 4, 7, 11, 14/);
        await capture("study-linesmap-revealed");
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

    test(`map_menuEditor_390_${scheme}: no inline edit, menu map-data row, station view lists Map (AC 26, 27)`, async ({
      page,
      browserName,
    }) => {
      test.skip(browserName === "webkit" && scheme !== "light", "WebKit: light only");
      test.setTimeout(120_000);
      const capture = (state: string) => shot(page, browserName, `web-${state}-390-${scheme}`);
      const user = await importParis();
      await serveFirst(user, "Châtelet");
      await signIn(page, user);
      await expectAnswer(page, "?");
      await page.keyboard.press("Space");
      await expect(id(page, "study.back")).toHaveText("Châtelet");
      await page.waitForTimeout(400);

      // AC 26: a double-click on the revealed name opens no editor; it opens the quick report (050 #22).
      const answerBox = (await id(page, "study.back").boundingBox())!;
      await page.mouse.dblclick(answerBox.x + answerBox.width / 2, answerBox.y + answerBox.height / 2);
      await page.waitForTimeout(500);
      await expect(page.locator("[data-testid='study.card'] input, [data-testid='study.card'] textarea")).toHaveCount(
        0,
      );
      await expect(page.locator("[contenteditable='true']")).toHaveCount(0);
      const quick = id(page, "study.report.wrong");
      await expect(quick, "double-click on the station name: the quick report (050 #22)").toBeVisible();
      await expect(id(page, "study.menu.mapCredit"), "quick report: no map credit row (050 decision 1)").toHaveCount(0);
      await expect(id(page, "study.report.reasons")).toHaveCount(0);
      await page.keyboard.press("Escape");
      await expect(quick).toBeHidden();
      await page.waitForTimeout(300);
      const row = id(page, "study.menu.mapCredit");

      // The Study menu on a map card has the map-data row: right-click on the map (inside the card).
      await id(page, "study.map").click({ button: "right" });
      await expect(row).toBeVisible();
      await expect(row).toHaveText(ATTRIBUTION);
      await expect(row).toHaveAttribute("href", "https://www.openstreetmap.org/copyright");
      await expect(row).toHaveAttribute("target", "_blank");
      await expect(row).toHaveAttribute("rel", /noopener/);
      await capture("study-map-menu");
      await page.keyboard.press("Escape");
      await page.waitForTimeout(300);

      // AC 27: the station view lists Map and Lines, and its footer has the OSM credit.
      const [chatelet] = await rest(user, "GET", `/notes?query=${encodeURIComponent("châtelet")}`);
      await id(page, "study.deck").click();
      await id(page, "deck.search").fill("châtelet");
      const deckRow = id(page, `deck.row.${chatelet.id}`);
      await expect(deckRow).toBeVisible();
      await deckRow.click();
      const station = id(page, "editor.station");
      await expect(station).toBeVisible();
      const cards = (await id(page, "editor.station.cards").innerText()).split("\n").map((t) => t.trim());
      expect(cards).toEqual(["Map", "Lines"]);
      const footer = id(page, "editor.station.attribution");
      await expect(footer).toContainText("Contains data from Île-de-France Mobilités (ODbL, Licence Ouverte 2.0)");
      await expect(footer).toContainText("OpenStreetMap");
      await capture("editor-station-map");
    });
  });
}
