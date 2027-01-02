import type { Locator, Page } from "@playwright/test";
import { expect, expectedSignedOut401, newUser, rest, shot, signIn, test, type User } from "./helpers";
import { grab, rgbOf } from "./pixels";
import { expectLandmarkUnits, expectLandmarksOnTop, expectSharedOpacity, expectSquareLandmarkOrder } from "./landmarks";

// Spec 052 (QA 052d): a "where is it" map card (`ask` station, `transit.map.zoom`) is drawn on 051's zoomable map once
// the network map is loaded (`study.map` = the place map's SVG, `data-value` "Zoom <n>%", `study.map.target`, names
// `study.map.label`, roundels `study.map.roundel` at the start framing only), no frame since spec 057; since spec 061
// in the map card's full-width band (340 tall at 390, the drawing fading over its outer 40 px; `mapSquare` is the SVG's
// parent). Until then, after a failure, and for the lines
// map card, 049's static map (`map_fallback_390`, `map_lines_*`). The 049 exact name sets below apply to the lines map.
//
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

/** 061 R3 N14: 049's square is min(width, H) on a side at 1 unit = 1 px with labels at their own size, so a bigger
 *  square fits more names and a smaller one fewer. Per side (rounded px), measured on int/map-place 251686bb. */
const EXPECTED_SIDE: Record<string, Record<number, { labels: string[]; places: string[]; subset?: boolean }>> = {
  Châtelet: {
    390: {
      labels: ["Hôtel de Ville", "Pont Neuf", "Cité", "Les Halles", "Pont Marie", "Pyramides"],
      places: ["SAINTE-CHAPELLE", "LOUVRE", "NOTRE-DAME"],
    },
    // 1440 × 900 (square 286): not a fixed list since 061 N5's 24 px edge rule (int/map-place 89981dd9): the names
    // that fit ≥ 24 px in depend on each engine's text box. Asserted by rule: a non-empty subset of 049's six,
    // no landmark, every name's text box ≥ 24 px in (expectLabelClearance), no overlap (expectCleanLayout).
    286: {
      labels: ["Hôtel de Ville", "Pont Neuf", "Cité", "Les Halles", "Pont Marie", "Pyramides"],
      places: [],
      subset: true,
    },
  },
};

const id = (page: Page, testid: string) => page.getByTestId(testid);

/** A measured value for the report: on the test's annotations and in the log. */
function note(type: string, description: string) {
  test.info().annotations.push({ type, description });
  console.log(`${type}: ${description}`);
}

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

/** The map's frame on screen: 049's SVG (a square), or the zoomable map's frame (its parent, spec 052; no border since
 *  057; the map card's full-width band since 061). */
async function mapSquare(page: Page): Promise<Box> {
  const map = id(page, "study.map");
  if ((await map.getAttribute("data-value")) === null) return (await map.boundingBox())!;
  return (await map.locator("xpath=..").boundingBox())!;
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
  // The frame (spec 061): 049's SVG itself (a square, as tall as the map card's band), or the zoomable map's frame
  // (spec 052 in the map card's full-width band). The band is 340 px, less on a short stage, never under 240; no
  // --card-scale (380 from lg before 061).
  const map = await mapSquare(page);
  // Glyph boxes are in the SVG's units: 049's viewBox (its side in px, R3 N14: min(width, H), 390 at 390 × 844), or
  // the zoomable map's own px.
  const zoomable = (await id(page, "study.map").getAttribute("data-value")) !== null;
  const inner = zoomable
    ? (await id(page, "study.map").boundingBox())!
    : await id(page, "study.map").evaluate((n) => {
        const vb = (n as SVGSVGElement).viewBox.baseVal;
        return { width: vb.width, height: vb.height };
      });
  const vw = page.viewportSize()!.width;
  if (!zoomable)
    expect
      .soft(Math.abs(map.width - map.height), `${what}: map ${map.width}×${map.height} not square`)
      .toBeLessThanOrEqual(0.5);
  else if (vw < 768)
    expect
      .soft(Math.abs(map.width - vw), `${what}: zoomable map ${map.width} wide, not full width`)
      .toBeLessThanOrEqual(0.5);
  // R3 N12 / N14: the band takes the stage, capped at 520 (461.9 at 390 × 844, N12 amended); 049's square is min(width, band).
  expect.soft(map.height, `${what}: map ${map.height} tall (cap 520)`).toBeLessThanOrEqual(520.5);
  expect.soft(map.height, `${what}: map ${map.height} tall (floor 240)`).toBeGreaterThanOrEqual(239.5);
  if (vw === 390) {
    const want = zoomable ? 461.9 : 390;
    expect
      .soft(Math.abs(map.height - want), `${what}: map ${map.height} tall at 390, want ${want} ± 2 (061 AC 14)`)
      .toBeLessThanOrEqual(2);
  }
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
  for (const kind of [
    "study.map.label",
    "study.map.place",
    "study.map.roundel",
    "study.map.target",
    "study.place.landmark",
  ]) {
    for (const el of await id(page, kind).all()) {
      const b = await el.evaluate((n) => {
        const r = (n as SVGGraphicsElement).getBBox();
        return { x: r.x, y: r.y, width: r.width, height: r.height };
      });
      items.push([`${kind} '${(await el.textContent())!.trim()}'`, b]);
    }
  }
  // Spec 065 decision 2: on the zoomable map labels are laid out on the map, not in the frame: one over an edge is cut
  // by it, one off it stays in the layout (drawn, clipped). Inside-the-frame holds for 049's static square only.
  for (const [name, b] of zoomable ? [] : items) {
    expect.soft(b.x >= -0.5 && b.y >= -0.5, `${what}: ${name} leaves the square ${JSON.stringify(b)}`).toBe(true);
    expect
      .soft(
        b.x + b.width <= inner.width + 0.5 && b.y + b.height <= inner.height + 0.5,
        `${what}: ${name} past the square ${JSON.stringify(b)}`,
      )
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
      // The target's bbox leaves out half its 4 px ring.
      const ring = na.startsWith("study.map.target") || nb.startsWith("study.map.target") ? 2 : 0;
      expect
        .soft(gap - ring, `${what}: ${na} ${JSON.stringify(a)} and ${nb} ${JSON.stringify(b)} overlap`)
        .toBeGreaterThan(0);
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
  const zoomable = (await id(page, "study.map").getAttribute("data-value")) !== null;
  const side = zoomable ? 0 : Math.round((await id(page, "study.map").boundingBox())!.width);
  const want =
    EXPECTED_SIDE[station]?.[side] ?? ((browser === "webkit" && EXPECTED_WEBKIT[station]) || EXPECTED[station]!);
  note(`${station} names on side ${side || "zoomable"}`, JSON.stringify(want));
  const labels = await texts(id(page, "study.map.label"));
  const places = await texts(id(page, "study.map.place"));
  if (MAC_FONTS && "subset" in want && want.subset) {
    for (const l of labels) expect.soft(want.labels, `${station}: label '${l}' not one of 049's`).toContain(l);
    expect.soft(labels.length, `${station}: no label drawn`).toBeGreaterThan(0);
    await expectLabelClearance(page, `${station} names (side ${side})`);
  } else if (MAC_FONTS) {
    expect.soft([...labels].sort(), `${station} labels`).toEqual([...want.labels].sort());
  } else {
    const offered = map.stations.slice(1).flatMap((s) => (s.name ? [s.name] : []));
    for (const l of labels) expect.soft(offered, `${station}: label '${l}' not offered`).toContain(l);
    if (want.labels.length) expect.soft(labels.length, `${station}: no label drawn`).toBeGreaterThan(0);
  }
  // Spec 066: landmarks are drawn whole (marker + name) and only clear of every dot, so the pre-066 uppercase sets
  // (`places` above, kept for the record) are no longer asserted: every drawn landmark is one the card offers, by its
  // served name (sentence case), and has its marker (AC 1, 3, 11).
  const offeredPlaces = map.base.places.map((p) => p.name);
  for (const p of places)
    expect.soft(offeredPlaces, `${station}: place '${p}' not offered as served (066 AC 1)`).toContain(p);
  note(`${station} landmarks (side ${side || "zoomable"})`, places.join(", ") || "none");
  if (!zoomable) {
    const frame = await mapSquare(page);
    const scheme = (await page.evaluate(() => matchMedia("(prefers-color-scheme: dark)").matches)) ? "dark" : "light";
    const units = await expectLandmarkUnits(page, "square", frame, scheme, `${station} square`);
    note(`${station} square landmark units`, units.lines.join("; ") || "none");
    // AC 11: markers and names 24 px inside the square (names also in expectLabelClearance).
    for (const l of units.geometry.landmarks)
      for (const [part, b] of [
        ["marker", l.marker],
        ["name", l.label],
      ] as const) {
        const inset = Math.min(
          b.x - frame.x,
          b.y - frame.y,
          frame.x + frame.width - b.x - b.width,
          frame.y + frame.height - b.y - b.height,
        );
        expect
          .soft(inset, `${station} square: ${l.name}'s ${part} ${inset.toFixed(1)} px from the edge (066 AC 11)`)
          .toBeGreaterThanOrEqual(23.5);
      }
    // AC 4 (amended): the square keeps its pre-066 order: markers in the feather mask before the dots, names after it.
    const order = await expectSquareLandmarkOrder(page, `${station} square`);
    note(
      `${station} square order`,
      `${order.markers} markers before ${order.dots} dots, ${order.labels} names after the mask`,
    );
  }
  const leaks = [...labels, ...places].filter((l) => l.toLowerCase().includes(station.toLowerCase()));
  expect.soft(leaks, `${station}: the asked station's name drawn on the map`).toEqual([]);
  return { labels, places };
}

/** Serves `name`'s card first and opens it, on its zoomable map (spec 052); returns the card. */
async function cardFor(page: Page, user: User, name: string, ask: "station" | "lines" = "station") {
  const card = await serveFirst(user, name, ask);
  await page.reload();
  await expect(id(page, "study.map")).toBeVisible();
  if (ask === "station") await expect(id(page, "study.map")).toHaveAttribute("data-value", /^Zoom \d+%$/);
  await page.mouse.move(0, 0);
  await page.waitForTimeout(400);
  return card;
}

// ---------- Spec 052: the zoomable map card ----------

type NetworkMap = { stations: { name: string; x: number; y: number }[] };
type Zoom = { network_id: string; version: string; half_width: number; hidden_places: string[] };
type MapCard = { id: string; transit: { map: TransitMap & { zoom: Zoom | null } } };

const networkMaps = new Map<string, NetworkMap>();
async function networkMap(user: User, zoom: Zoom): Promise<NetworkMap> {
  if (!networkMaps.has(zoom.version))
    networkMaps.set(zoom.version, await rest(user, "GET", `/networks/${zoom.network_id}/map`));
  return networkMaps.get(zoom.version)!;
}

const zoomOf = async (page: Page) =>
  Number((await id(page, "study.map").getAttribute("data-value"))!.match(/^Zoom (\d+)%$/)![1]);

async function centreOf(page: Page, testid: string) {
  const b = (await id(page, testid).boundingBox())!;
  return { x: b.x + b.width / 2, y: b.y + b.height / 2 };
}

/** Where the view stands: the zoom value and the target's centre on screen. */
async function view(page: Page) {
  return {
    value: await id(page, "study.map").getAttribute("data-value"),
    target: await centreOf(page, "study.map.target"),
  };
}

async function expectSameView(page: Page, before: Awaited<ReturnType<typeof view>>, what: string) {
  const after = await view(page);
  expect.soft(after.value, `${what}: the zoom changed`).toBe(before.value);
  const moved = Math.hypot(after.target.x - before.target.x, after.target.y - before.target.y);
  expect.soft(moved, `${what}: the target moved ${moved.toFixed(1)} px`).toBeLessThanOrEqual(0.5);
}

/** The zoomable card's front at its start framing (AC 5): 051's map in 049's square, z0 from the window's half-width
 *  (decision 4), the target inside (centred for a central station), only offered names beside their own dots, no
 *  name for the target, 049's roundels, "?" under the map. */
async function expectStart(page: Page, user: User, card: MapCard, name: string, opts: { centred: boolean }) {
  const map = card.transit.map;
  const zoom = map.zoom!;
  expect(zoom, `${name}: no transit.map.zoom`).toBeTruthy();
  const network = await networkMap(user, zoom);
  const frame = (await id(page, "study.map").boundingBox())!;
  const s = Math.min(frame.width, frame.height) / 2;
  const z0 = Math.min(Math.max((s - 20) / (zoom.half_width * s), 1), 16);
  const value = await zoomOf(page);
  note(`${name} start`, `value ${value}% (z0 ${(z0 * 100).toFixed(1)}%)`);
  expect
    .soft(Math.abs(value - z0 * 100), `${name}: start zoom ${value}% vs z0 ${(z0 * 100).toFixed(1)}%`)
    .toBeLessThanOrEqual(1);
  const target = await centreOf(page, "study.map.target");
  const inside =
    target.x > frame.x && target.x < frame.x + frame.width && target.y > frame.y && target.y < frame.y + frame.height;
  expect.soft(inside, `${name}: target ${JSON.stringify(target)} outside the map ${JSON.stringify(frame)}`).toBe(true);
  if (opts.centred) {
    expect
      .soft(Math.abs(target.x - (frame.x + frame.width / 2)), `${name}: target off-centre x`)
      .toBeLessThanOrEqual(2);
    expect
      .soft(Math.abs(target.y - (frame.y + frame.height / 2)), `${name}: target off-centre y`)
      .toBeLessThanOrEqual(2);
  }
  await expect(id(page, "study.map")).toHaveAttribute("aria-label", /^Map around the hidden station\. Lines /);
  await expectAnswer(page, "?");
  await expect(id(page, "study.back")).toHaveCount(0);
  await expect(id(page, "study.rate.good")).toHaveCount(0);
  expect(await id(page, "study.place.stroke").count(), `${name}: 051's strokes`).toBeGreaterThan(5);
  // Names: offered ones only, each beside its own dot (051's boxes: `PLACE_LABEL_GAP` 4 off the dot, diagonals too).
  const offered = map.stations.slice(1).flatMap((st) => (st.name ? [st.name] : []));
  const labels = await texts(id(page, "study.map.label"));
  for (const label of labels) {
    expect.soft(offered, `${name}: label '${label}' not offered`).toContain(label);
    const index = network.stations.findIndex((st) => st.name === label);
    const dot = page.locator(`[data-testid="study.place.dot"][data-index="${index}"]`);
    const d = (await dot.boundingBox())!;
    const c = { x: d.x + d.width / 2, y: d.y + d.height / 2 };
    const b = (await id(page, "study.map.label").filter({ hasText: label }).first().boundingBox())!;
    const gap = Math.hypot(
      Math.max(b.x - c.x, 0, c.x - (b.x + b.width)),
      Math.max(b.y - c.y, 0, c.y - (b.y + b.height)),
    );
    expect
      .soft(gap, `${name}: '${label}' not beside its dot (${gap.toFixed(1)} px away)`)
      .toBeLessThanOrEqual((d.width / 2 + 4) * Math.SQRT2 + 1.5);
  }
  const leaks = labels.filter((l) => l.toLowerCase().includes(name.toLowerCase()));
  expect.soft(leaks, `${name}: the asked station's name drawn on the map`).toEqual([]);
  const pageText = await page.locator("main, body").first().innerText();
  expect.soft(pageText.includes(name), `${name}: the name in the page before reveal`).toBe(false);
  await expectCleanLayout(page, `${name} start`);
  note(`${name} names`, `${labels.length}/${offered.length}: ${labels.join(", ")}`);
  return { labels, offered };
}

/** Presses `key` until the value stops changing (at most 8 times); returns the values seen. */
async function pressUntilStill(page: Page, key: string) {
  const seen: number[] = [await zoomOf(page)];
  for (let i = 0; i < 8; i++) {
    await page.keyboard.press(key);
    await page.waitForTimeout(350);
    seen.push(await zoomOf(page));
    if (seen.at(-1) === seen.at(-2)) break;
  }
  return seen;
}

/** A one-finger drag on the map (the mouse; touch pointers are Chromium CDP, below). */
async function dragOnMap(page: Page, from: { x: number; y: number }, by: { x: number; y: number }) {
  await page.mouse.move(from.x, from.y);
  await page.mouse.down();
  await page.mouse.move(from.x + by.x, from.y + by.y, { steps: 10 });
  await page.mouse.up();
  await page.waitForTimeout(300);
}

/** Chromium touch: a one-finger drag or a two-finger pinch (`scale` < 1 pinches out) at the map's centre. */
async function touchGesture(page: Page, kind: "pan" | "pinch", amount: number) {
  const cdp = await page.context().newCDPSession(page);
  const m = (await id(page, "study.map").boundingBox())!;
  const c = { x: m.x + m.width / 2, y: m.y + m.height / 2 };
  const points = (t: number) =>
    kind === "pan"
      ? [{ x: c.x + amount * t, y: c.y + (amount / 2) * t, id: 1 }]
      : [
          { x: c.x - 40 * (1 + (amount - 1) * t), y: c.y, id: 1 },
          { x: c.x + 40 * (1 + (amount - 1) * t), y: c.y, id: 2 },
        ];
  await cdp.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: points(0) });
  for (let i = 1; i <= 10; i++) {
    await cdp.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: points(i / 10) });
    await page.waitForTimeout(16);
  }
  await cdp.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  await cdp.detach();
  await page.waitForTimeout(400);
}

/** A tap on the map at a point (touch at 390, a click on desktop). */
async function tapMap(page: Page, p: { x: number; y: number }) {
  if (page.viewportSize()!.width < 768) await page.touchscreen.tap(p.x, p.y);
  else await page.mouse.click(p.x, p.y);
}

async function expectStillHidden(page: Page, what: string) {
  await expect(id(page, "study.back"), `${what}: revealed`).toHaveCount(0);
  await expect(id(page, "study.rate.good"), `${what}: rating row`).toHaveCount(0);
  await expectAnswer(page, "?");
}

/** Hidden → zoomed out (`-` twice) → revealed by a tap on the map: the three captures for a station (task scope). */
async function zoomedAndRevealed(
  page: Page,
  name: string,
  capture: (state: string) => Promise<void>,
  shotName: string,
) {
  await page.keyboard.press("-");
  await page.waitForTimeout(350);
  await page.keyboard.press("-");
  await page.waitForTimeout(500);
  await expect(id(page, "study.map.roundel"), `${name}: roundels after a zoom`).toHaveCount(0);
  await expectStillHidden(page, `${name} zoomed`);
  await capture(`${shotName}-zoomed`);
  const before = await view(page);
  const m = (await id(page, "study.map").boundingBox())!;
  await tapMap(page, { x: m.x + m.width * 0.2, y: m.y + m.height * 0.8 });
  await expect(id(page, "study.back")).toHaveText(name);
  await expect(id(page, "study.rate.good")).toBeVisible();
  await page.waitForTimeout(500);
  await expectSameView(page, before, `${name} reveal`);
  await capture(`${shotName}-revealed`);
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

      test(`map_station_${size.width}_${scheme}: zoomable front, zoom, pan, tap reveals, frozen, next card, shared 8+9 (052 AC 5-10, 14, 15)`, async ({
        page,
        browserName,
      }) => {
        test.skip(browserName === "webkit" && (scheme !== "light" || size.width !== 390), "WebKit: 390 light only");
        test.setTimeout(240_000);
        const capture = (state: string) => shot(page, browserName, `web-${state}-${size.width}-${scheme}`);
        const user = await importParis();
        const mapRequests: string[] = [];
        page.on("request", (r) => {
          if (/\/networks\/[^/]+\/map$/.test(new URL(r.url()).pathname)) mapRequests.push(r.url());
        });

        // La Défense first (teaching order): the terminus, its centre clamped inward, line 1's roundel at the edge.
        const [first] = await rest(user, "GET", "/cards/due?limit=1");
        expect(first.back).toBe("La Défense");
        await signIn(page, user);
        await expect(id(page, "study.map")).toHaveAttribute("data-value", /^Zoom \d+%$/);
        await page.mouse.move(0, 0);
        await page.waitForTimeout(400);
        await expect(id(page, "study.map")).toHaveAttribute("aria-label", /^Map around the hidden station\. Lines 1\b/);
        await expectStart(page, user, first, "La Défense", { centred: false });
        expect
          .soft(await id(page, "study.map.roundel").count(), "La Défense: line 1's roundel")
          .toBeGreaterThanOrEqual(1);
        await capture("study-map-terminus");
        await zoomedAndRevealed(page, "La Défense", capture, "study-map-terminus");

        // AC 10: the next map card starts at its own start framing (La Défense was left zoomed out).
        for (let i = 0; i < 6; i++) {
          await id(page, "study.rate.good").click();
          await expect(id(page, "study.rate.good")).toHaveCount(0);
          await page.waitForTimeout(400);
          if (
            (await id(page, "study.map")
              .getAttribute("data-value")
              .catch(() => null)) !== null
          )
            break;
          await page.keyboard.press("Space");
        }
        const [next] = await rest(user, "GET", "/cards/due?limit=1");
        note("next map card", `${next.back}`);
        await expect(id(page, "study.map")).toHaveAttribute("data-value", /^Zoom \d+%$/);
        await page.waitForTimeout(300);
        await expectStart(page, user, next, next.back, { centred: false });
        expect
          .soft(await id(page, "study.map.roundel").count(), "next card: roundels back at its start")
          .toBeGreaterThan(0);
        expect.soft(mapRequests.length, `map requests over two map cards: ${mapRequests.join(", ")}`).toBe(1);

        // Châtelet (AC 5): centred target, z0 ≈ 930 %, ≥ 5 of its 7 names (design notes' fixture bar; 057 decision b:
        // 4 on a square under 340, where N11's served badges beat names), roundels.
        const chatelet = await cardFor(page, user, "Châtelet");
        await expect(id(page, "study.strip")).toHaveCount(0);
        await expect(id(page, "study.front")).toBeVisible();
        const { labels } = await expectStart(page, user, chatelet, "Châtelet", { centred: true });
        const frame = await mapSquare(page);
        const side = Math.min(frame.width, frame.height);
        expect
          .soft(labels.length, `Châtelet: ${labels.length} of 7 names drawn (${side} px square)`)
          .toBeGreaterThanOrEqual(side >= 339.5 ? 5 : 4);
        expect(await id(page, "study.map.roundel").count(), "Châtelet: roundels at rest").toBeGreaterThan(3);
        const label = await id(page, "study.map").getAttribute("aria-label");
        expect(label).toContain("Map around the hidden station");
        expect(label).not.toContain("Châtelet");
        const start = await view(page);
        await capture("study-map-front");

        // The hidden card's long press / right-click: the app section of the Study menu (046), nothing reveals.
        const m = (await id(page, "study.map").boundingBox())!;
        await page.mouse.click(m.x + m.width * 0.8, m.y + m.height * 0.2, { button: "right" });
        await expect(id(page, "study.menu.settings")).toBeVisible();
        await expect(id(page, "study.report.reasons"), "hidden card: card rows in the menu").toHaveCount(0);
        await page.keyboard.press("Escape");
        await expect(id(page, "study.menu.settings")).toBeHidden();
        await expectStillHidden(page, "after the menu");
        await expectSameView(page, start, "right-click");

        // AC 7: roundels go on the first zoom and stay gone, even back at the start framing (`-` then `+`).
        await page.keyboard.press("-");
        await page.waitForTimeout(350);
        await page.keyboard.press("+");
        await page.waitForTimeout(500);
        await expectSameView(page, start, "- then +: back at the start framing");
        await expect(id(page, "study.map.roundel"), "roundels back at the start framing").toHaveCount(0);
        await expectStillHidden(page, "- / +");

        // AC 6: `+` up to 1600 % and no higher; `-` down to 100 % and no lower; the wheel can't pass 100 % either.
        const up = await pressUntilStill(page, "+");
        note("zoom in", up.join(" → "));
        expect(up.at(-1), `+ settles at ${up.at(-1)}%`).toBe(1600);
        expect(Math.max(...up)).toBe(1600);
        const down = await pressUntilStill(page, "-");
        note("zoom out", down.join(" → "));
        expect(down.at(-1), `- settles at ${down.at(-1)}%`).toBe(100);
        await page.mouse.move(m.x + m.width / 2, m.y + m.height / 2);
        await page.mouse.wheel(0, 600);
        await page.waitForTimeout(300);
        await expect(id(page, "study.map")).toHaveAttribute("data-value", "Zoom 100%");
        // At 100 % the whole network is in the frame: every dot inside the map; below 3× no names.
        const dots = await boxes(id(page, "study.place.dot"));
        const out = dots.filter(
          (d) =>
            d.x < m.x - 0.5 ||
            d.y < m.y - 0.5 ||
            d.x + d.width > m.x + m.width + 0.5 ||
            d.y + d.height > m.y + m.height + 0.5,
        );
        expect.soft(out.length, `${out.length} of ${dots.length} dots outside the map at 100 %`).toBe(0);
        await expect(id(page, "study.map.label"), "names at 100 %").toHaveCount(0);
        await expectStillHidden(page, "zoomed out");
        await capture("study-map-zoomedout");

        // The wheel / trackpad pinch (ctrl + wheel) zoom in at the pointer; 200 % still draws no names.
        // The wheel zooms in at the pointer; a trackpad pinch is a wheel event with ctrlKey (Chromium, Firefox):
        // dispatched as the browser does (Playwright's wheel carries no modifier).
        await page.mouse.move(m.x + m.width / 2, m.y + m.height / 2);
        await page.mouse.wheel(0, -120);
        await page.waitForTimeout(300);
        const wheeled = await zoomOf(page);
        expect(wheeled, "the wheel didn't zoom in").toBeGreaterThan(110);
        await id(page, "study.map").evaluate(
          (el, at) => {
            el.dispatchEvent(
              new WheelEvent("wheel", {
                deltaY: -40,
                ctrlKey: true,
                clientX: at.x,
                clientY: at.y,
                bubbles: true,
                cancelable: true,
              }),
            );
          },
          { x: m.x + m.width / 2, y: m.y + m.height / 2 },
        );
        await page.waitForTimeout(300);
        const pinched = await zoomOf(page);
        expect(pinched, "a trackpad pinch (ctrl + wheel) didn't zoom in").toBeGreaterThan(wheeled * 1.3);
        if (pinched < 300) await expect(id(page, "study.map.label"), `names at ${pinched} %`).toHaveCount(0);
        await expectStillHidden(page, "trackpad pinch");
        await page.keyboard.press("-");
        await page.waitForTimeout(350);
        await page.keyboard.press("-");
        await page.waitForTimeout(350);
        await page.keyboard.press("+");
        await page.waitForTimeout(350);
        await page.keyboard.press("+");
        await page.waitForTimeout(350);
        await expect(id(page, "study.map")).toHaveAttribute("data-value", "Zoom 400%");

        // AC 7: a one-finger drag moves the target with the pointer, reveals nothing, sends nothing.
        const before = await view(page);
        await dragOnMap(page, { x: m.x + m.width / 2, y: m.y + m.height / 2 }, { x: 50, y: 30 });
        const after = await view(page);
        expect.soft(after.value, "a drag zoomed").toBe(before.value);
        expect.soft(Math.abs(after.target.x - before.target.x - 50), "target dx vs the drag").toBeLessThanOrEqual(1.5);
        expect.soft(Math.abs(after.target.y - before.target.y - 30), "target dy vs the drag").toBeLessThanOrEqual(1.5);
        await expectStillHidden(page, "after a drag");
        const [still] = await rest(user, "GET", "/cards/due?limit=1");
        expect(still.id, "a drag on the hidden map sent a review").toBe(chatelet.id);
        if (browserName === "chromium" && size.width === 390) {
          // Touch: a finger pans; a two-finger pinch out zooms out, never reveals.
          const t0 = await view(page);
          await touchGesture(page, "pan", -40);
          const t1 = await view(page);
          expect
            .soft(Math.abs(t1.target.x - t0.target.x + 40), `touch pan dx ${t1.target.x - t0.target.x}`)
            .toBeLessThanOrEqual(1.5);
          await expectStillHidden(page, "after a touch pan");
          await touchGesture(page, "pinch", 2);
          const pinchedIn = await zoomOf(page);
          expect.soft(pinchedIn, "touch pinch in didn't zoom in").toBeGreaterThan(400);
          await expectStillHidden(page, "after a touch pinch");
          await touchGesture(page, "pinch", 0.5);
          expect.soft(await zoomOf(page), "touch pinch out didn't zoom out").toBeLessThan(pinchedIn);
          await expectStillHidden(page, "after a touch pinch out");
          // Back to 400 % for the capture.
          await pressUntilStill(page, "-");
          await page.keyboard.press("+");
          await page.waitForTimeout(350);
          await page.keyboard.press("+");
          await page.waitForTimeout(350);
          await dragOnMap(page, { x: m.x + m.width / 2, y: m.y + m.height / 2 }, { x: 50, y: 30 });
        }
        await expect(id(page, "study.map.roundel")).toHaveCount(0);
        await expectCleanLayout(page, "Châtelet panned");
        await capture("study-map-panned");

        // AC 8: a tap on the hidden map reveals; the map doesn't move.
        const atReveal = await view(page);
        await tapMap(page, { x: m.x + m.width * 0.25, y: m.y + m.height * 0.75 });
        await expect(id(page, "study.back")).toHaveText("Châtelet");
        await expect(id(page, "study.rate.good")).toBeVisible();
        await page.waitForTimeout(500);
        await expectSameView(page, atReveal, "Châtelet reveal");
        await expect(id(page, "study.map")).toHaveAttribute("aria-label", /^Map around Châtelet\./);
        const names = await texts(id(page, "study.map.label"));
        expect.soft(names.includes("Châtelet"), "the answer named on the map").toBe(false);
        await expectCleanLayout(page, "Châtelet revealed");
        await capture("study-map-revealed");

        // AC 9: frozen: wheel, trackpad pinch, keys and a drag change nothing.
        await page.mouse.move(m.x + m.width / 2, m.y + m.height / 2);
        await page.mouse.wheel(0, -400);
        await id(page, "study.map").evaluate(
          (el, at) => {
            el.dispatchEvent(
              new WheelEvent("wheel", {
                deltaY: 60,
                ctrlKey: true,
                clientX: at.x,
                clientY: at.y,
                bubbles: true,
                cancelable: true,
              }),
            );
          },
          { x: m.x + m.width / 2, y: m.y + m.height / 2 },
        );
        await page.keyboard.press("+");
        await page.keyboard.press("-");
        await dragOnMap(page, { x: m.x + m.width / 2, y: m.y + m.height / 2 }, { x: -60, y: 20 });
        await page.waitForTimeout(400);
        await expectSameView(page, atReveal, "revealed map: wheel / pinch / keys / drag");
        await expect(id(page, "study.back")).toHaveText("Châtelet");
        // A double-click on the map: the quick report (050); a right-click: the full menu (046).
        await page.mouse.dblclick(m.x + m.width * 0.5, m.y + m.height * 0.15);
        await expect(id(page, "study.report.wrong"), "double-click on the revealed map: no quick report").toBeVisible();
        await page.keyboard.press("Escape");
        await expect(id(page, "study.report.wrong")).toBeHidden();
        await page.waitForTimeout(300);
        await page.mouse.click(m.x + m.width * 0.5, m.y + m.height * 0.15, { button: "right" });
        await expect(
          id(page, "study.report.reasons"),
          "right-click on the revealed map: not the full menu",
        ).toBeVisible();
        await expect(id(page, "study.menu.settings")).toBeVisible();
        await page.keyboard.press("Escape");
        await expect(id(page, "study.menu.settings")).toBeHidden();
        await expectSameView(page, atReveal, "after the menus");

        // Grands Boulevards: lines 8 + 9 side by side (049 AC 23), butt caps on the shared edge, on 051's strokes.
        const boulevards = await cardFor(page, user, "Grands Boulevards");
        await expectStart(page, user, boulevards, "Grands Boulevards", { centred: true });
        const shared = await page
          .locator('[data-testid="study.place.stroke"][stroke-linecap="butt"]')
          .evaluateAll((els) => els.map((e) => e.getAttribute("stroke")?.toUpperCase()));
        expect(shared, "8 and 9 drawn as shared (butt-capped) strokes").toContain("#D282BE");
        expect(shared).toContain("#D2D200");
        await capture("study-map-shared");
        await zoomedAndRevealed(page, "Grands Boulevards", capture, "study-map-shared");

        // République: the busiest names.
        const republique = await cardFor(page, user, "République");
        await expectStart(page, user, republique, "République", { centred: true });
        await capture("study-map-republique");

        // Sentier (line 3, a thin window) needs line 3: its own user.
        const sentier = await importParis({ network: "Paris metro", angles: ["neighbours"], lines: ["3"] });
        const sentierCard = await serveFirst(sentier, "Sentier");
        await page.context().clearCookies();
        await signIn(page, sentier);
        await expect(id(page, "study.map")).toHaveAttribute("data-value", /^Zoom \d+%$/);
        await page.mouse.move(0, 0);
        await page.waitForTimeout(400);
        await expectStart(page, sentier, sentierCard, "Sentier", { centred: true });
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

      // The Study menu on a map card has the map-data row: right-click on the map (inside the card). The double-click
      // above may leave "Châtelet" selected, and a selection keeps the browser's own menu (Copy; Study.svelte): clear it.
      await page.evaluate(() => window.getSelection()?.removeAllRanges());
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
      await expect(id(page, "deck.count")).toHaveText("1 note · 2 cards"); // the 0.3 s search settled: the row stays put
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

test.describe(() => {
  test.use({
    viewport: { width: 390, height: 844 },
    deviceScaleFactor: 2,
    colorScheme: "light",
    hasTouch: true,
    // The fallback test fails the map fetch on purpose (503): the browser logs it.
    allowConsole: { patterns: [...webkitShot.patterns, /status of 503 .*\/networks\/[^/]+\/map$/] },
  });

  test("map_fallback_390: 049's static map while the network map loads and after a failure, then the zoomable one (052 AC 12)", async ({
    page,
    browserName,
  }) => {
    test.skip(browserName === "webkit", "Chromium only (route timing)");
    test.setTimeout(120_000);
    const user = await importParis();
    await serveFirst(user, "Châtelet");
    let release: () => void = () => {};
    const held = new Promise<void>((r) => (release = r));
    let fail = false;
    await page.route("**/networks/*/map", async (route) => {
      if (fail) return route.fulfill({ status: 503, body: "down" });
      await held;
      await route.continue();
    });
    await signIn(page, user);
    // Loading: 049's map at once (its own strokes, no zoom value, no spinner).
    await expect(id(page, "study.map")).toBeVisible();
    await expect(id(page, "study.map")).not.toHaveAttribute("data-value", /.*/);
    expect(await id(page, "study.map.stroke").count(), "049's strokes while loading").toBeGreaterThan(5);
    await expect(id(page, "study.place.loading")).toHaveCount(0);
    await expectAnswer(page, "?");
    const square = await mapSquare(page);
    await shot(page, browserName, "web-study-map-fallback-loading-390-light");
    // Loaded: swapped to the zoomable map, same square, nothing outside it moved.
    const answerBefore = (await id(page, "study.map.answer").boundingBox())!;
    release();
    await expect(id(page, "study.map")).toHaveAttribute("data-value", /^Zoom \d+%$/);
    await page.waitForTimeout(300);
    const swapped = await mapSquare(page);
    // Spec 061 R3 N14: the fallback square (min(width, H) = 390) sits at the band's top, the zoomable map fills the
    // band (461.9): same top and centre x, so the "?" above it stays put; only the bottom grows.
    note("fallback swap", `square ${JSON.stringify(square)} → zoomable ${JSON.stringify(swapped)}`);
    expect.soft(Math.abs(swapped.y - square.y), "swap: the map's top moved (N14)").toBeLessThanOrEqual(0.5);
    expect
      .soft(Math.abs(square.height - Math.min(390, swapped.height)), "loading: square side ≠ min(width, H)")
      .toBeLessThanOrEqual(0.5);
    expect.soft(Math.abs(swapped.height - 461.9), "swapped: band not 461.9 ± 2").toBeLessThanOrEqual(2);
    expect
      .soft(Math.abs(swapped.x + swapped.width / 2 - (square.x + square.width / 2)), "swap: the map's centre x moved")
      .toBeLessThanOrEqual(0.5);
    expect.soft(Math.abs(square.width - square.height), "loading: 049's map not square").toBeLessThanOrEqual(0.5);
    expect.soft(Math.abs(swapped.width - 390), "swapped: the zoomable map not full width").toBeLessThanOrEqual(0.5);
    const answerAfter = (await id(page, "study.map.answer").boundingBox())!;
    expect.soft(Math.abs(answerAfter.y - answerBefore.y), "swap: the answer moved").toBeLessThanOrEqual(0.5);
    await expectAnswer(page, "?");

    // Failed: 049's map stays, no retry button, and it reveals as before.
    fail = true;
    await page.reload();
    await expect(id(page, "study.map")).toBeVisible();
    await page.waitForTimeout(1500);
    await expect(id(page, "study.map")).not.toHaveAttribute("data-value", /.*/);
    await expect(id(page, "study.place.retry")).toHaveCount(0);
    expect(await id(page, "study.map.stroke").count()).toBeGreaterThan(5);
    await shot(page, browserName, "web-study-map-fallback-failed-390-light");
    const m = (await id(page, "study.map").boundingBox())!;
    await page.touchscreen.tap(m.x + m.width / 2, m.y + m.height / 2);
    await expect(id(page, "study.back")).toHaveText("Châtelet");
    await expect(id(page, "study.rate.good")).toBeVisible();
    await shot(page, browserName, "web-study-map-fallback-revealed-390-light");
  });

  test("map_forest_390: Châtelet's zoomable front in forest (052 AC 15)", async ({ page, browserName }) => {
    test.skip(browserName === "webkit", "forest: Chromium only");
    const user = await importParis();
    await serveFirst(user, "Châtelet");
    await page.addInitScript(() => localStorage.setItem("theme", "forest"));
    await signIn(page, user);
    await expect(id(page, "study.map")).toHaveAttribute("data-value", /^Zoom \d+%$/);
    await page.mouse.move(0, 0);
    await page.waitForTimeout(400);
    await expectCleanLayout(page, "forest");
    await shot(page, browserName, "web-study-map-front-390-forest");
  });
});

// ---------- Spec 057 ----------

/** Roundel texts in DOM order, their boxes (map px) and the target's centre, plus the label boxes. */
async function roundelScene(page: Page) {
  return id(page, "study.map").evaluate((svg) => {
    const own = (n: Element) => {
      const r = (n as SVGGraphicsElement).getBBox();
      return { x: r.x, y: r.y, width: r.width, height: r.height };
    };
    const q = (sel: string) => [...svg.querySelectorAll(sel)];
    const target = q('[data-testid="study.map.target"]')[0] as SVGCircleElement | undefined;
    const t = target ? own(target) : null;
    return {
      side: svg.getBoundingClientRect().width,
      target: t ? { x: t.x + t.width / 2, y: t.y + t.height / 2 } : null,
      roundels: q('[data-testid="study.map.roundel"]').map((g) => ({
        line: g.textContent!.trim(),
        box: own(g.querySelector("rect")!),
      })),
      labels: q(
        '[data-testid="study.map.label"], [data-testid="study.map.place"], [data-testid="study.place.landmark"]',
      ).map((n) => ({ text: n.textContent!.trim(), box: own(n) })),
    };
  });
}

/** N11 invariants: served lines present and first; no roundel box within 33 pt (scaled) of the target; none on a label. */
function expectRoundelRules(scene: Awaited<ReturnType<typeof roundelScene>>, served: string[], what: string) {
  const lines = scene.roundels.map((r) => r.line);
  expect.soft(lines.slice(0, served.length), `${what}: served lines first (${lines.join(", ")})`).toEqual(served);
  const scale = (scene.roundels[0]?.box.height ?? 20) / 20;
  for (const r of scene.roundels) {
    const b = r.box;
    const c = scene.target!;
    const d = Math.hypot(Math.max(b.x - c.x, 0, c.x - (b.x + b.width)), Math.max(b.y - c.y, 0, c.y - (b.y + b.height)));
    expect
      .soft(d, `${what}: roundel ${r.line} ${d.toFixed(1)} from the target (≥ 33)`)
      .toBeGreaterThanOrEqual(33 * scale - 0.5);
    for (const l of scene.labels) {
      const gap = Math.max(
        l.box.x - (b.x + b.width),
        b.x - (l.box.x + l.box.width),
        l.box.y - (b.y + b.height),
        b.y - (l.box.y + l.box.height),
      );
      expect.soft(gap, `${what}: roundel ${r.line} overlaps '${l.text}'`).toBeGreaterThan(0);
    }
  }
}

/** N12's B lists (052 start framing), placement order, keyed by the frame drawn (spec 061 N5: re-derived for the
 *  map card's bleed frames, 390 × 340 at 390 × 844 and the column's 640 × 286.1 at 1440 × 900 (061 R2; QA R5: the same
 *  lists as R3's 640 × 295.9); QA 061 R3 with every
 *  roundel inside `inner`, both browsers, macOS fonts: Châtelet drops 5 and 8 at 390, 10 at 640). Grands Boulevards keeps line 7 on both (057 AC 14, the roundel the 061 branch had lost). */
const N12: Record<"Châtelet" | "Grands Boulevards", Record<string, string[]> & { served: string[] }> = {
  Châtelet: {
    "390x340": ["1", "4", "7", "11", "14", "3", "10"],
    // 061 R3 (N12, 390 × 468 band): measured on int/map-place 251686bb, Chromium and WebKit alike.
    "390x468": ["1", "4", "7", "11", "14", "3", "8", "9", "10"],
    // N12 amended 2027-01-01 (390 × 461.9 band).
    "390x462": ["1", "4", "7", "11", "14", "3", "8", "9", "10"],
    "640x286": ["1", "4", "7", "11", "14", "3", "5", "8", "9"],
    served: ["1", "4", "7", "11", "14"],
  },
  "Grands Boulevards": {
    "390x340": ["8", "9", "1", "3", "4", "5", "7", "11", "12", "14"],
    "390x468": ["8", "9", "1", "3", "4", "5", "7", "11", "12", "14"],
    "390x462": ["8", "9", "1", "3", "4", "5", "7", "11", "12", "14"],
    "640x286": ["8", "9", "1", "3", "4", "5", "7", "11", "12", "14"],
    served: ["8", "9"],
  },
};

/** A name's own text box (no halo stroke), in page px. */
async function textBox(l: Locator): Promise<Box> {
  return l.evaluate((e) => {
    const r = e.getBoundingClientRect();
    return { x: r.x, y: r.y, width: r.width, height: r.height };
  });
}

/** 061 N5 on the lines map: every station name's and landmark's text box ≥ 24 px from the frame's edges. */
async function expectLabelClearance(page: Page, what: string) {
  const frame = (await id(page, "study.map").boundingBox())!;
  let min = Infinity;
  for (const sel of ["study.map.label", "study.map.place"])
    for (const l of await id(page, sel).all()) {
      const b = await textBox(l);
      const d = Math.min(
        b.x - frame.x,
        b.y - frame.y,
        frame.x + frame.width - (b.x + b.width),
        frame.y + frame.height - (b.y + b.height),
      );
      min = Math.min(min, d);
      const text = ((await l.textContent()) ?? "").trim();
      expect.soft(d, `${what}: ${sel} '${text}' ${d.toFixed(1)} px from the edge (≥ 24)`).toBeGreaterThanOrEqual(23.5);
    }
  note(`${what} name clearance (px, text box)`, Number.isFinite(min) ? min.toFixed(1) : "no names");
}

/** Spec 061 AC 6 / N5 on screen: every roundel box inside `inner` (the frame inset 40); since spec 065 (AC 8) the
 *  station names' 24 px rule no longer applies on the 052 zoom: their smallest distance is noted only. */
async function expectEdgeClearance(page: Page, what: string) {
  const frame = (await id(page, "study.map").boundingBox())!;
  const out: Record<string, number> = {};
  for (const sel of ["study.map.roundel", "study.map.label"])
    for (const l of await id(page, sel).all()) {
      // 061 N5 (manager decision 2027-01-01): a name is measured on its own text box, without the 4 px paper halo;
      // WebKit's boundingBox includes the stroke, getBoundingClientRect does not.
      const b = sel === "study.map.label" ? await textBox(l) : (await l.boundingBox())!;
      const d = Math.min(
        b.x - frame.x,
        b.y - frame.y,
        frame.x + frame.width - (b.x + b.width),
        frame.y + frame.height - (b.y + b.height),
      );
      out[sel] = Math.min(out[sel] ?? Infinity, Math.round(d * 10) / 10);
      const text = ((await l.textContent()) ?? "").trim();
      // Spec 065 AC 8: on the 052 zoom, 061 AC 6's check holds for the roundels only (40 px in); a station name may
      // reach the fade (decision 2), so its distance is noted, not asserted.
      if (sel === "study.map.roundel")
        expect
          .soft(d, `${what}: ${sel} '${text}' ${d.toFixed(1)} px from the edge (≥ 40)`)
          .toBeGreaterThanOrEqual(39.5);
    }
  note(`${what} edge clearance (px)`, JSON.stringify(out));
}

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

      test(`map_roundels_${size.width}_${scheme}: N12's roundels on Châtelet (14) and Grands Boulevards (7, Opéra) (057 AC 14)`, async ({
        page,
        browserName,
      }) => {
        test.setTimeout(240_000);
        const user = await importParis();
        await signIn(page, user);
        for (const name of ["Châtelet", "Grands Boulevards"] as const) {
          await cardFor(page, user, name);
          const scene = await roundelScene(page);
          const frame = (await id(page, "study.map").boundingBox())!;
          const key = `${Math.round(frame.width)}x${Math.round(frame.height)}`;
          const lines = scene.roundels.map((r) => r.line);
          note(`${name} roundels ${browserName} ${size.width} (${key} px)`, lines.join(", "));
          note(`${name} names ${browserName} ${size.width}`, scene.labels.map((l) => l.text).join(", "));
          // N12 lists per frame drawn (spec 061 N5); another frame gets the invariants only.
          const want = N12[name][key];
          expect.soft(want, `${name}: no N12 list for the ${key} frame`).toBeTruthy();
          if (MAC_FONTS && want) expect.soft(lines, `${name} on ${key}: N12's list`).toEqual(want);
          await expectEdgeClearance(page, `${name} ${browserName} ${size.width}`);
          expect
            .soft(lines, `${name}: line ${name === "Châtelet" ? "14" : "7"}`)
            .toContain(name === "Châtelet" ? "14" : "7");
          expectRoundelRules(scene, N12[name].served, name);
          if (name === "Grands Boulevards") {
            const names = scene.labels.map((l) => l.text.toLowerCase());
            expect.soft(names, "Grands Boulevards: Opéra named").toContain("opéra");
            // N12's Louvre landmark sat in the fade; spec 061 N5 drops a landmark under 24 px from an edge (QA R3).
            note(
              `Grands Boulevards landmarks ${browserName} ${size.width}`,
              names.filter((n) => n !== "opéra").join(", "),
            );
          }
          await expectCleanLayout(page, `${name} roundels`);
          await shot(
            page,
            browserName,
            `web-study-map-roundels-${name === "Châtelet" ? "chatelet" : "grandsboulevards"}-${size.width}-${scheme}`,
          );
        }
      });
    });
  }
}

/**
 * 057 AC 16 (N14) with spec 061's feather: B's and C's drawing fades over 40 px (`mapFeather`, every map, every size),
 * 25 % at half, opaque at 40, so 50 % at 26.7 px (≈ 24.7-28.7), the four edges within 2 px. Probe: a solid rect is put
 * inside the masked drawing (the masks are the app's), everything unmasked is hidden, and the screenshot's profile
 * from each edge's midpoint is read (opacity = paper → black).
 */
async function featherProfile(page: Page, paper: string) {
  const square = await id(page, "study.map").evaluate((svg) => {
    const inner = svg.querySelector('g[mask*="mask-h"]')!;
    let n: Element = inner;
    while (n !== svg) {
      for (const sib of [...n.parentElement!.children])
        if (sib !== n && sib.tagName !== "defs") (sib as SVGElement).style.visibility = "hidden";
      n = n.parentElement!;
    }
    const rect = document.createElementNS("http://www.w3.org/2000/svg", "rect");
    const vb = (svg as SVGSVGElement).viewBox.baseVal;
    const w = vb && vb.width ? vb.width : svg.getBoundingClientRect().width;
    const h = vb && vb.height ? vb.height : svg.getBoundingClientRect().height;
    rect.setAttribute("x", "0");
    rect.setAttribute("y", "0");
    rect.setAttribute("width", String(w));
    rect.setAttribute("height", String(h));
    rect.setAttribute("fill", "#000");
    inner.appendChild(rect);
    // WebKit keeps the masked layer's old tiles after a DOM insert: re-set the masks so the whole square repaints.
    for (const g of svg.querySelectorAll("g[mask]")) {
      const m = g.getAttribute("mask")!;
      g.removeAttribute("mask");
      g.getBoundingClientRect();
      g.setAttribute("mask", m);
    }
    // …and rebuild the SVG's renderer (WebKit still kept the old band tiles after the mask reset alone).
    (svg as SVGSVGElement).style.display = "none";
    svg.getBoundingClientRect();
    (svg as SVGSVGElement).style.display = "";
    const r = svg.getBoundingClientRect();
    return { x: r.x, y: r.y, width: r.width, height: r.height };
  });
  await page.waitForTimeout(600);
  const img = await grab(page, square);
  // Sanity: the probe covers the drawing everywhere: every pixel on the four mid-lines is grey (paper → black), no map
  // colour shows through (a stale repaint would leave coloured strokes in the band).
  let colour = 0;
  for (let d = 0; d < square.width; d += 0.5)
    for (const [x, y] of [
      [d, square.height / 2],
      [square.width / 2, d],
    ] as const) {
      const [r, g, b] = img.at(x, y);
      const paperish = [r! - rgbOf(paper)[0]!, g! - rgbOf(paper)[1]!, b! - rgbOf(paper)[2]!];
      // A black-over-paper mix keeps the paper's small channel offsets, scaled; a stroke colour breaks it.
      colour = Math.max(colour, Math.max(...paperish) - Math.min(...paperish));
    }
  if (colour > 8) {
    // WebKit at 1440 still repaints part of the band from old tiles after the DOM insert: no measurement then.
    note("feather probe", `stale repaint (colour ${colour}): not measured`);
    expect(test.info().project.name, "feather probe stale outside WebKit").toBe("webkit");
    return null;
  }
  const bg = rgbOf(paper)[0]!;
  const opacity = (x: number, y: number) => (bg - img.at(x, y)[0]!) / bg;
  const step = 1 / img.scale;
  const half = (walk: (d: number) => [number, number]) => {
    let prev = opacity(...walk(0));
    for (let d = step; d < square.width / 2; d += step) {
      const o = opacity(...walk(d));
      if (o >= 0.5) return d - step + (step * (0.5 - prev)) / Math.max(o - prev, 1e-6) + step / 2;
      prev = o;
    }
    return NaN;
  };
  const W = square.width;
  const H = square.height;
  return {
    side: W,
    top: half((d) => [W / 2, d]),
    bottom: half((d) => [W / 2, H - d]),
    left: half((d) => [d, H / 2]),
    right: half((d) => [W - d, H / 2]),
  };
}

function expectFeather(p: Awaited<ReturnType<typeof featherProfile>>, what: string) {
  if (!p) return;
  note(`${what} 50 % depth`, JSON.stringify(p));
  // WebKit repaints the injected probe only partly (stale band tiles on the probe shots): its numbers are information.
  if (test.info().project.name === "webkit") return;
  // 40 px whatever the frame (spec 061: not scaled with the square, as 057's 48 × side / 340 was).
  const half = 40 * (1 / 2 + (0.5 - 0.25) / (1 - 0.25) / 2);
  const edges = [p.top, p.bottom, p.left, p.right];
  for (const [i, d] of edges.entries())
    expect
      .soft(
        d,
        `${what}: ${["top", "bottom", "left", "right"][i]} 50 % at ${d.toFixed(2)} px (want ${half.toFixed(1)} ± 2)`,
      )
      .toBeGreaterThanOrEqual(half - 2);
  for (const [i, d] of edges.entries())
    expect
      .soft(
        d,
        `${what}: ${["top", "bottom", "left", "right"][i]} 50 % at ${d.toFixed(2)} px (want ${half.toFixed(1)} ± 2)`,
      )
      .toBeLessThanOrEqual(half + 2);
  expect.soft(Math.max(...edges) - Math.min(...edges), `${what}: edges differ`).toBeLessThanOrEqual(2 + 0.25);
}

for (const size of sizes) {
  test.describe(() => {
    test.use({
      viewport: size,
      deviceScaleFactor: 2,
      colorScheme: "light",
      hasTouch: size.width === 390,
      allowConsole: webkitShot,
    });

    test(`map_feather_${size.width}: B and C fade over 40 px, 50 % at ≈ 26.7 px from each edge (057 AC 16, 061 AC 6)`, async ({
      page,
      browserName,
    }) => {
      test.setTimeout(150_000);
      const paper = "rgb(249, 250, 245)";
      const user = await importParis();
      await signIn(page, user);
      await cardFor(page, user, "Châtelet");
      await shot(page, browserName, `web-study-map-feather-b-${size.width}-light`);
      const b = await featherProfile(page, paper);
      await shot(page, browserName, `web-study-map-feather-b-probe-${size.width}-light`);
      expectFeather(b, `B ${browserName} ${size.width}`);

      const lines = await importParis({ network: "Paris metro", angles: ["lines"], lines: ["1"] });
      await serveFirst(lines, "Châtelet", "lines");
      await page.context().clearCookies();
      await signIn(page, lines);
      await expect(id(page, "study.lines.station")).toHaveText("Châtelet");
      await page.mouse.move(0, 0);
      await page.waitForTimeout(400);
      const c = await featherProfile(page, paper);
      await shot(page, browserName, `web-study-map-feather-c-probe-${size.width}-light`);
      expectFeather(c, `C ${browserName} ${size.width}`);
    });
  });
}

// Spec 065: labels stay put while panning, on a 052 station map card (Anvers, Paris line 2, real API). At the start
// view (roundels, names), then the target dragged to each edge (30 px off it: right, left, centre, down, up, back):
// after each drag the same offered names and landmarks, each text box moved by exactly the target's delta (± 0.5)
// (AC 4; the start's names keep their places once the roundels go, decision 4). Then one zoom step in ("+") and the
// target dragged toward the bottom edge, so names and SACRÉ-CŒUR (north of Anvers) cross the top edge: same check
// (AC 3). Shots: web-stationmap-pan-{start,right,edge}-390-<scheme>.png.

/** Every offered name's and landmark's text box (no halo), keyed by kind and text. */
async function labelRects(page: Page): Promise<Record<string, Box>> {
  const out: Record<string, Box> = {};
  for (const sel of ["study.map.label", "study.place.landmark"])
    for (const l of await id(page, sel).all())
      out[`${sel}:${((await l.textContent()) ?? "").trim()}`] = await textBox(l);
  return out;
}

function edgesCrossed(r: Box, f: Box): string[] {
  const out: string[] = [];
  if (r.x < f.x && r.x + r.width > f.x) out.push("left");
  if (r.x < f.x + f.width && r.x + r.width > f.x + f.width) out.push("right");
  if (r.y < f.y && r.y + r.height > f.y) out.push("top");
  if (r.y < f.y + f.height && r.y + r.height > f.y + f.height) out.push("bottom");
  return out;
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

    test(`map_panLabels_390_${scheme}: Anvers's names and landmarks move exactly with every pan, to each edge and zoomed in (065 AC 3, 4)`, async ({
      page,
      browserName,
    }) => {
      test.setTimeout(180_000);
      const capture = (state: string) => shot(page, browserName, `web-${state}-390-${scheme}`);
      const user = await importParis({ network: "Paris metro", angles: ["neighbours"], lines: ["2"] });
      await signIn(page, user);
      await cardFor(page, user, "Anvers");
      const frame = await mapSquare(page);
      let before = await labelRects(page);
      let at = await centreOf(page, "study.map.target");
      note(`065 Anvers start ${browserName} ${scheme}`, `${await zoomOf(page)} %: ${Object.keys(before).join(", ")}`);
      expect(Object.keys(before).length, "Anvers start: no names").toBeGreaterThan(0);
      await capture("stationmap-pan-start");
      const crossed: string[] = [];
      async function pan(name: string, dx: number, dy: number) {
        const from = { x: frame.x + frame.width / 2 - dx / 2, y: frame.y + frame.height / 2 - dy / 2 };
        await dragOnMap(page, from, { x: dx, y: dy });
        await page.waitForTimeout(300);
        const now = await centreOf(page, "study.map.target");
        const by = { x: now.x - at.x, y: now.y - at.y };
        const after = await labelRects(page);
        note(
          `065 pan ${name} (${dx.toFixed(0)}, ${dy.toFixed(0)})`,
          `target moved (${by.x.toFixed(2)}, ${by.y.toFixed(2)}) to ${now.x.toFixed(0)},${now.y.toFixed(0)}; ` +
            Object.keys(after).join(", "),
        );
        expect(Math.hypot(by.x, by.y), `${name}: the drag didn't pan`).toBeGreaterThan(20);
        expect
          .soft(Object.keys(after).sort(), `${name}: the set of names changed on a pan`)
          .toEqual(Object.keys(before).sort());
        for (const [key, a] of Object.entries(before)) {
          const b = after[key];
          if (!b) continue;
          const ex = b.x - a.x - by.x;
          const ey = b.y - a.y - by.y;
          expect
            .soft(
              Math.max(Math.abs(ex), Math.abs(ey)),
              `${name}: ${key} off the pan by (${ex.toFixed(2)}, ${ey.toFixed(2)})`,
            )
            .toBeLessThanOrEqual(0.5);
        }
        for (const [key, r] of Object.entries(after)) {
          const edges = edgesCrossed(r, frame);
          if (edges.length) crossed.push(`${key} (${name}: ${edges.join("+")})`);
        }
        await expectStillHidden(page, `pan ${name}`);
        before = after;
        at = now;
      }
      const w = frame.width / 2 - 30;
      const h = frame.height / 2 - 30;
      await pan("right", w, 0);
      await capture("stationmap-pan-right");
      await pan("left", -2 * w, 0);
      await pan("centre", w, 0);
      await pan("down", 0, h);
      await pan("up", 0, -2 * h);
      await pan("back", 0, h);

      // One zoom step in ("+"), then the target toward the bottom edge: what is north of it crosses the top edge.
      await page.keyboard.press("+");
      await page.waitForTimeout(600);
      before = await labelRects(page);
      at = await centreOf(page, "study.map.target");
      note(`065 Anvers zoomed ${browserName} ${scheme}`, `${await zoomOf(page)} %: ${Object.keys(before).join(", ")}`);
      await pan("edge", 0, frame.y + frame.height - 70 - at.y);
      note(`065 Anvers crossing ${browserName} ${scheme}`, crossed.join("; ") || "none");
      expect.soft(crossed.length, "no name crossed an edge (AC 3 not exercised)").toBeGreaterThan(0);
      await capture("stationmap-pan-edge");
    });
  });
}

// Spec 066 AC 1 (the owner's complaint, feedback 6d284863): on Anvers's 052 map card (Paris line 2, front), Sacré-Cœur
// is an ochre sentence-case name beside an ochre columns badge on its point; every landmark on the card is a named
// marker clear of the dots with nothing in its name–badge gap (AC 9's invariant), on top and outside the edge mask
// (AC 4), at one opacity with its name (AC 14), not a tap target (AC 13). Abbesses (line 12, Sacré-Cœur ≈ 30 px from
// the ring): dropped or drawn away from the ring, either is correct; the same invariant. Lines 2 and 12 imported with
// `neighbours` only. Shots: web-stationmap-landmark{,-abbesses}-<width>-<scheme>.png.
for (const size of [{ width: 390, height: 844 }]) {
  for (const scheme of ["light", "dark"] as const) {
    test.describe(() => {
      test.use({ viewport: size, deviceScaleFactor: 2, colorScheme: scheme, allowConsole: webkitShot });

      test(`map_landmarks_${size.width}_${scheme}: Anvers's Sacré-Cœur has its badge; Abbesses; every landmark a named marker clear of dots (066 AC 1, 4, 9, 13, 14)`, async ({
        page,
        browserName,
      }) => {
        test.setTimeout(150_000);
        const user = await importParis({ network: "Paris metro", angles: ["neighbours"], lines: ["2", "12"] });
        await signIn(page, user);
        for (const [station, state] of [
          ["Anvers", "stationmap-landmark"],
          ["Abbesses", "stationmap-landmark-abbesses"],
        ] as const) {
          await cardFor(page, user, station);
          await page.waitForTimeout(600);
          const frame = await mapSquare(page);
          const units = await expectLandmarkUnits(page, "place", frame, scheme, station);
          await expectLandmarksOnTop(page, "place", false, station);
          const opacity = expectSharedOpacity(units.geometry, 40, station);
          note(`066 ${station} ${browserName} ${scheme} (${await zoomOf(page)} %)`, units.lines.join("; ") || "none");
          note(`066 ${station} opacity`, opacity.join("; ") || "none");
          const names = units.geometry.landmarks.map((l) => l.name);
          if (station === "Anvers") {
            expect(names, "Anvers: Sacré-Cœur not drawn with its marker (066 AC 1)").toContain("Sacré-Cœur");
            const sc = units.geometry.landmarks.find((l) => l.name === "Sacré-Cœur")!;
            expect.soft(sc.labelOpacity, "Anvers: Sacré-Cœur faded").toBeGreaterThan(0.99);
          } else {
            const target = (await id(page, "study.map.target").boundingBox())!;
            const sc = units.geometry.landmarks.find((l) => l.name === "Sacré-Cœur");
            if (sc) {
              const t = { x: target.x + target.width / 2, y: target.y + target.height / 2 };
              const m = { x: sc.marker.x + 8, y: sc.marker.y + 8 };
              const lc = { x: sc.label.x + sc.label.width / 2, y: sc.label.y + sc.label.height / 2 };
              const away = (lc.x - m.x) * (m.x - t.x) + (lc.y - m.y) * (m.y - t.y) >= 0;
              note(
                "066 Abbesses Sacré-Cœur",
                `drawn, marker ${Math.hypot(m.x - t.x, m.y - t.y).toFixed(1)} px from the ring centre, name ${away ? "away from" : "towards"} the ring`,
              );
              expect.soft(away, "Abbesses: Sacré-Cœur's name faces the ring").toBe(true);
            } else note("066 Abbesses Sacré-Cœur", "dropped");
          }
          await expectNoPlacesUppercased(page);
          await shot(page, browserName, `web-${state}-${size.width}-${scheme}`);
        }
      });
    });
  }
}

/** AC 1: no landmark name on the page is uppercased, by text or by CSS. */
async function expectNoPlacesUppercased(page: Page) {
  const bad = await page
    .locator('[data-testid="study.place.landmark"], [data-testid="study.map.place"]')
    .evaluateAll((nodes) =>
      nodes
        .filter(
          (n) =>
            getComputedStyle(n).textTransform === "uppercase" ||
            (n.textContent!.trim().length > 3 && n.textContent!.trim() === n.textContent!.trim().toUpperCase()),
        )
        .map((n) => n.textContent!.trim()),
    );
  expect.soft(bad, "uppercased landmark names (066 AC 1)").toEqual([]);
}
