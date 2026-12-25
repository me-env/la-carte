import type { Page } from "@playwright/test";
import {
  addNote,
  addPerson,
  expect,
  expectedSignedOut401,
  newUser,
  rest,
  shot,
  signIn,
  test,
  type User,
} from "./helpers";

// Web study screen on large screens (docs/design/web-app.md §15, owner: "the buttons like Show answer are too close to
// the actual question"). At 1280×800, 1440×900 and 1920×1080, for a word card, a person card, a station map card and a
// lines map card, question side and revealed:
//   - the gap from the card's lowest content to the controls row's labels is ≥ 64 px (≥ 48 on the map cards, spec 061
//     "Addition: web stage": md:pb-8) and ≥ 2× the largest gap between the card's own content bands (§15.1, §15.3;
//     a map card's reserved badge row counts as a band, spec 061 R1 N2);
//   - the rating row (footer#study-rating-row and its labels) doesn't move on reveal, nor to the next card;
//   - the column is never docked: the row's lowest ink (key caps) keeps ≥ 100 px to the window's bottom edge (§15.3,
//     §15.4 "row → window bottom" 110 / 140 / 230);
//   - the card's content fits its stage (no scrolling).
// Light + dark in Chromium; WebKit at 1440 light. Full-window screenshots: web-large-<type>-<state>-<w>-<scheme>.png.
//
// Measures: text by its Range client rects (the font's content box, close to ink), pictures (img, the map's svg,
// roundels) by their boxes, only what is visible (checkVisibility: no invisible placeholder counts). Rects merge into
// vertical bands; "internal gap" = the largest space between two consecutive bands.

const sizes = [
  { width: 1280, height: 800 },
  { width: 1440, height: 900 },
  { width: 1920, height: 1080 },
];
const allowConsole = {
  patterns: [
    expectedSignedOut401,
    /Failed to load resource|\/oauth\/session\/refresh/,
    /^style-src-elem blocked inline on \/app\//,
    /^Refused to apply a stylesheet because its hash, its nonce, or 'unsafe-inline' does not appear/,
  ],
};

type Kind = "word" | "person" | "map" | "lines";

/** Rates Good over REST every card due before `name`'s station card of that ask, so it is served first. */
async function serveFirst(user: User, name: string, ask: "station" | "lines") {
  for (let i = 0; i < 400; i++) {
    const [card] = await rest(user, "GET", "/cards/due?limit=1");
    expect(card, `ran out of due cards before ${name} (${ask})`).toBeTruthy();
    if ((card.back === name || card.fields?.name === name) && card.transit?.map?.ask === ask) return;
    await rest(user, "POST", `/cards/${card.id}/review`, { rating: "good" });
  }
  throw new Error(`${name} (${ask}) never came first`);
}

/** A fresh deck whose first card is of `kind`; the second card is another kind for words (word → person). */
async function seed(kind: Kind): Promise<User> {
  const user = await newUser();
  if (kind === "word") {
    await addNote(user, "basic", { front: "Capital of France?", back: "Paris" }, [{ prompt: ["front"] }]);
    await addPerson(user, "Ada Lovelace", "First programmer, wrote the first published algorithm for a machine");
  } else if (kind === "person") {
    await addPerson(user, "Ada Lovelace", "First programmer, wrote the first published algorithm for a machine");
    await addPerson(user, "Grace Hopper", "Computer scientist, United States Navy rear admiral");
  } else {
    const angles = kind === "map" ? ["neighbours"] : ["lines"];
    const imported = await rest(user, "POST", "/networks", { network: "Paris metro", angles, lines: ["1"] });
    expect(imported.warnings).toEqual([]);
    await serveFirst(user, "Châtelet", kind === "map" ? "station" : "lines");
  }
  return user;
}

interface Measure {
  /** Card content bottom (px from the viewport top) and its largest internal gap. */
  contentTop: number;
  contentBottom: number;
  internalGap: number;
  bands: [number, number][];
  /** Top of the controls row's visible labels, and the bottom of its lowest ink (labels and key caps). */
  labelsTop: number;
  labelsBottom: number;
  row: { x: number; y: number; width: number; height: number };
  stageOverflow: number;
  viewportHeight: number;
}

async function measure(page: Page): Promise<Measure> {
  return page.evaluate(() => {
    const visible = (el: Element) =>
      el.checkVisibility({ opacityProperty: true, visibilityProperty: true, contentVisibilityAuto: true });
    const textRects = (root: Element) => {
      const out: DOMRect[] = [];
      const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
      while (walker.nextNode()) {
        const node = walker.currentNode as Text;
        const parent = node.parentElement;
        if (!node.data.trim() || !parent || !visible(parent) || parent.closest("svg")) continue;
        const range = document.createRange();
        range.selectNodeContents(node);
        for (const r of range.getClientRects()) if (r.width > 0 && r.height > 0) out.push(r);
      }
      return out;
    };
    const stage = document.querySelector('[data-testid="study.card"]')!;
    const rects = textRects(stage);
    for (const el of stage.querySelectorAll("img, svg, [data-testid='study.lines.roundel']")) {
      if (el.tagName.toLowerCase() === "svg" && el.parentElement?.closest("svg")) continue;
      if (!visible(el)) continue;
      const r = el.getBoundingClientRect();
      if (r.width > 0 && r.height > 0) rects.push(r);
    }
    // A map card's reserved badge row (spec 061 R1 N2: one roundel row, kept when empty) is a slot of the block, not
    // space between bands: the hidden station's "?" → map is 16 + that row + 24 by design.
    const mapStage = stage.querySelector('[data-testid="study.front"]');
    if (mapStage?.querySelector('[data-testid="study.map"], [data-testid="study.place"], [data-testid="study.geo"]')) {
      const badgeRow = mapStage.children[0]?.children[1];
      if (badgeRow) rects.push(badgeRow.getBoundingClientRect());
    }
    rects.sort((a, b) => a.top - b.top);
    const bands: [number, number][] = [];
    for (const r of rects) {
      const last = bands[bands.length - 1];
      if (last && r.top <= last[1] + 0.5) last[1] = Math.max(last[1], r.bottom);
      else bands.push([r.top, r.bottom]);
    }
    let internalGap = 0;
    for (let i = 1; i < bands.length; i++) internalGap = Math.max(internalGap, bands[i]![0] - bands[i - 1]![1]);
    const footer = document.getElementById("study-rating-row")!;
    const labels = textRects(footer);
    const row = footer.getBoundingClientRect();
    return {
      contentTop: bands[0]![0],
      contentBottom: bands[bands.length - 1]![1],
      internalGap,
      bands,
      labelsTop: Math.min(...labels.map((r) => r.top)),
      labelsBottom: Math.max(...labels.map((r) => r.bottom)),
      row: { x: row.x, y: row.y, width: row.width, height: row.height },
      stageOverflow: stage.scrollHeight - stage.clientHeight,
      viewportHeight: window.innerHeight,
    };
  });
}

/** Waits for the card to settle: picture loaded / map drawn, fades done. */
async function settle(page: Page, kind: Kind | "any") {
  if (kind === "person") {
    const photo = page.locator('img[data-testid="study.photo"]');
    await expect(photo).toBeVisible();
    await expect.poll(() => photo.evaluate((img: HTMLImageElement) => img.complete && img.naturalWidth > 0)).toBe(true);
  }
  if (kind === "map" || kind === "lines") await expect(page.getByTestId("study.map")).toBeVisible();
  await page.mouse.move(0, 0);
  await page.waitForTimeout(500);
}

/** The card → row floor: 64 (§15.1), 48 on a map card (spec 061 "Addition: web stage": every map card keeps the place
 *  card's `md:pb-8`, 32 + the row's 16 = 48 = 2 × the stage's 24 px gaps). The 2× rule below applies to both. */
function expectSeparated(m: Measure, what: string, floor = 64) {
  const gap = m.labelsTop - m.contentBottom;
  const summary = `${what}: gap ${gap.toFixed(1)}, largest inner gap ${m.internalGap.toFixed(1)}, bands ${JSON.stringify(
    m.bands.map(([a, b]) => [Math.round(a), Math.round(b)]),
  )}, labels at ${m.labelsTop.toFixed(1)}`;
  console.log(summary);
  expect.soft(gap, `${summary}: card → row gap < ${floor}`).toBeGreaterThanOrEqual(floor);
  expect.soft(gap, `${summary}: card → row gap < 2× the inner gap`).toBeGreaterThanOrEqual(2 * m.internalGap);
  expect.soft(m.stageOverflow, `${what}: the stage scrolls by ${m.stageOverflow}`).toBeLessThanOrEqual(0);
  const bottom = m.viewportHeight - m.labelsBottom;
  expect
    .soft(bottom, `${what}: row ${bottom.toFixed(1)} px from the window's bottom (docked)`)
    .toBeGreaterThanOrEqual(100);
}

function expectRowStill(a: Measure, b: Measure, what: string) {
  for (const k of ["x", "y", "width", "height"] as const) {
    expect
      .soft(Math.abs(b.row[k] - a.row[k]), `${what}: row.${k} moved ${a.row[k]} → ${b.row[k]}`)
      .toBeLessThanOrEqual(0.5);
  }
  expect
    .soft(Math.abs(b.labelsTop - a.labelsTop), `${what}: row labels moved ${a.labelsTop} → ${b.labelsTop}`)
    .toBeLessThanOrEqual(0.5);
}

for (const size of sizes) {
  for (const scheme of ["light", "dark"] as const) {
    for (const kind of ["word", "person", "map", "lines"] as const) {
      test.describe(() => {
        test.use({ viewport: size, deviceScaleFactor: 2, colorScheme: scheme, allowConsole });
        test(`largeScreen_${kind}_${size.width}_${scheme}: card and row separated, row still (§15)`, async ({
          page,
          browserName,
        }) => {
          test.skip(browserName === "webkit" && (scheme !== "light" || size.width !== 1440), "WebKit: 1440 light only");
          test.setTimeout(120_000);
          const capture = (state: string) =>
            shot(page, browserName, `web-large-${kind}-${state}-${size.width}-${scheme}`);
          const floor = kind === "map" || kind === "lines" ? 48 : 64;
          const user = await seed(kind);
          await signIn(page, user);
          await expect(page.getByTestId("study.reveal")).toBeVisible();
          await settle(page, kind);
          const front = await measure(page);
          expectSeparated(front, `${kind} question`, floor);
          await capture("front");

          await page.keyboard.press(" ");
          await expect(page.getByTestId("study.rate.good")).toBeVisible();
          await settle(page, kind);
          const revealed = await measure(page);
          expectSeparated(revealed, `${kind} revealed`, floor);
          expectRowStill(front, revealed, `${kind} reveal`);
          await capture("revealed");

          // The next card (word → person; person → person; map/lines → another station).
          await page.keyboard.press("3");
          await expect(page.getByTestId("study.reveal")).toBeVisible();
          await settle(page, kind === "word" ? "person" : kind);
          const next = await measure(page);
          expectSeparated(next, `${kind} next question`, floor);
          expectRowStill(front, next, `${kind} → next card`);
          await capture("next");
        });
      });
    }
  }
}

// §15.3: from lg the action sheet (Study's report menu) is centred on the content pane, not the window:
// x centre = 232 (sidebar) + pane / 2. Cards' row menu and filter are popovers when wide (§14.7): at the pointer / the
// button, never an action sheet; checked here so the "Cards menus" of §15.3 are covered.
for (const size of sizes.slice(0, 2)) {
  for (const scheme of ["light", "dark"] as const) {
    test.describe(() => {
      test.use({ viewport: size, deviceScaleFactor: 2, colorScheme: scheme, allowConsole });
      test(`largeScreen_sheets_${size.width}_${scheme}: report menu centred on the pane; Cards menus are popovers (§15.3)`, async ({
        page,
        browserName,
      }) => {
        test.skip(browserName === "webkit" && (scheme !== "light" || size.width !== 1440), "WebKit: 1440 light only");
        const capture = (state: string) => shot(page, browserName, `web-large-${state}-${size.width}-${scheme}`);
        const user = await seed("word");
        await signIn(page, user);
        await expect(page.getByTestId("study.reveal")).toBeVisible();
        await page.keyboard.press(" ");
        await page.keyboard.press("r");
        const cancel = page.getByTestId("study.report.cancel");
        await expect(cancel).toBeVisible();
        const dialog = page.locator("dialog[open]");
        await page.waitForTimeout(500);
        const box = (await dialog.boundingBox())!;
        const centre = 232 + (size.width - 232) / 2;
        expect(
          Math.abs(box.x + box.width / 2 - centre),
          `report menu centre ${box.x + box.width / 2}`,
        ).toBeLessThanOrEqual(1);
        expect(Math.round(box.width)).toBe(300);
        const sheet = (await cancel.boundingBox())!;
        expect(Math.abs(sheet.x + sheet.width / 2 - centre), "Cancel centred on the pane").toBeLessThanOrEqual(1);
        await capture("report-menu");
        await page.keyboard.press("Escape");
        await expect(cancel).toBeHidden();

        await page.getByTestId("nav.cards").click();
        const filter = page.getByTestId("deck.filter");
        await filter.click();
        await expect(page.getByTestId("deck.filter.all")).toBeVisible();
        await expect(page.locator("dialog[open]")).toHaveCount(0);
        await capture("cards-filter");
        await page.keyboard.press("Escape");
        const row = page.locator('[data-testid^="deck.row."]').first();
        const r = (await row.boundingBox())!;
        await page.mouse.click(r.x + 140, r.y + 24, { button: "right" });
        await expect(page.locator('[data-testid^="deck.row."][data-testid$=".delete"]').first()).toBeVisible();
        await expect(page.locator("dialog[open]")).toHaveCount(0);
        await page.waitForTimeout(300);
        if (process.env.E2E_SHOTS)
          await page.screenshot({
            path: `${process.env.E2E_SHOTS}/${browserName}/web-large-cards-rowmenu-${size.width}-${scheme}.png`,
            caret: "initial",
          });
      });
    });
  }
}
