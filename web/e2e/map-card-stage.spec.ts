import type { Page } from "@playwright/test";
import { expect, expectedSignedOut401, newUser, rest, shot, signIn, test, type User } from "./helpers";
import { delta, grab, rgbOf } from "./pixels";

// Spec 061 Revision 1 (N1-N9) + Revision 2 (N10, N11): one fixed block on every map card. Five map cards, front and revealed, at 390 × 844
// (touch), 1280 × 800 and 1280 × 900, light and dark, Chromium and WebKit:
//   - place (051, `study.place`): La Défense, Paris line 1, `place` angle;
//   - station: hidden station (049/052 zoom, `study.map` on the network's map): Châtelet, `neighbours` angle;
//   - lines: lines map (049 `ask` lines, `study.map` = the static square, `study.lines` in the title box): Châtelet;
//   - geoPlace: location place-it (056, `study.geo`): Lyon on the France map;
//   - geoName: location name-it (056): Lyon's marker, "?" in the name row.
// The stage (`study.front`) holds three boxes: title (reserved: name row, 16, roundel row, 24; N10: its content
// bottom-aligned to the map, the badge row drawn only on cards with badges), map, answer (24, result line).
// `mapStage_*` (one test per window × scheme, all five cards so they can be compared):
//   AC 1 / 9 / 13 / 14 (N6, N7, N10-N12): map frame 461.9 ± 2 tall at 390 (R3 N12 amended; was 340), 246.1 at 1280 × 800,
//     286.1 at 1280 × 900, its top 205.1 / 284.9 / 314.9, the same top, height and width (390 / 640) on every card,
//     front and revealed; the lines card's 049 square min(width, H) on a side, at the band's bottom (N14, AC 17);
//   AC 10 / 17: place and lines: name row bottom → badge row top 16 ± 1, badge row bottom → drawn map top 24 ± 1; name
//     row top 82 / 152 / 182;
//   AC 11: hidden station, location place-it / name-it: no badge row, name row bottom → map 24 ± 1; name row top
//     142 / 212 / 242;
//   AC 12: a card has its badge row on both faces or on neither;
//   AC 13: the name's computed font-size = `--text-card-1` (34 px at 390, 42.5 at 1280), its ink = main's place title;
//   AC 3: map bottom → result line top 24 ± 1, the result line at the same y on every card;
//   AC 3a: hidden station and name-it fronts show "?" in the name row; revealed, the name in the same frame (± 0.5);
//     badge row empty;
//   AC 5: no measured frame moves on reveal (± 0.5); AC 8a: `study.front` on every map card's front;
//   AC 6 / N5 (non-destructive part): outermost device rows/columns = paper on both faces; no roundel or station-name
//     box within 24 px of the frame edge.
// `mapFade_*` (one test per window × card × scheme): AC 6 / N4 depth: a solid probe painted inside the app's own masks
//   (everything else in the masked layer hidden), opacity read from the screenshot: paper at the outermost pixel,
//   opaque at 40 px in; on the front, after a pan + zoom (place, station, location) and revealed. Also: every drawn
//   child of the map is inside its mask (N4: the mask is the last layer, over roundels, names, rings, marks).
// Measured numbers go to the annotations and the log (`mapStage …` / `mapFade …` lines) for the QA report.
// Screens: web-study-mapstage-<card>-<state>-<w>-<scheme>.png, web-study-mapfade-<card>-<state>-<w>-<scheme>.png.

type Box = { x: number; y: number; width: number; height: number };
type Kind = "place" | "station" | "lines" | "geoPlace" | "geoName";
const KINDS: Kind[] = ["place", "station", "lines", "geoPlace", "geoName"];

const PAPER = { light: "rgb(249, 250, 245)", dark: "rgb(26, 26, 26)" };
const MAP_ID: Record<Kind, string> = {
  place: "study.place",
  station: "study.map",
  lines: "study.map",
  geoPlace: "study.geo",
  geoName: "study.geo",
};
/** The name row's text id per card (AC 1a; the name-it "?" has none: measured through the stage's name row box). */
const NAME_ID: Record<Kind, string | null> = {
  place: "study.place.station",
  station: "study.map.answer",
  lines: "study.lines.station",
  geoPlace: "study.geo.name",
  geoName: null,
};
/** The place and location cards fade through CSS masks on the slot; the station maps through SVG masks. */
const CSS_MASK: Record<Kind, boolean> = { place: true, station: false, lines: false, geoPlace: true, geoName: true };

/** Cards with a badge row (N10: place, lines); the others put the name row 24 above the map. */
const BADGES: Record<Kind, boolean> = { place: true, station: false, lines: true, geoPlace: false, geoName: false };

/** Spec 061 R2 table (N10, N11): map height and top, name row top with and without badges, the name's font-size. */
const sizes = [
  {
    width: 390,
    height: 844,
    // R3 N12 amended 2027-01-01: 6 px headroom over the title box, map ≈ 461.9 ± 2 (bar ink → name ink 43).
    map: 461.9,
    mapTol: 2,
    mapWidth: 390,
    mapTop: 205.1,
    nameTop: { badges: 82, none: 142 },
    font: 34,
    tag: "390",
  },
  {
    width: 1280,
    height: 800,
    map: 246.1,
    mapTol: 1,
    mapWidth: 640,
    mapTop: 284.9,
    nameTop: { badges: 152, none: 212 },
    font: 42.5,
    tag: "1280",
  },
  {
    width: 1280,
    height: 900,
    map: 286.1,
    mapTol: 1,
    mapWidth: 640,
    mapTop: 314.9,
    nameTop: { badges: 182, none: 242 },
    font: 42.5,
    tag: "1280x900",
  },
];

const webkitShot = {
  patterns: [
    expectedSignedOut401,
    /^style-src-elem blocked inline on \/app\//,
    /^Refused to apply a stylesheet because its hash, its nonce, or 'unsafe-inline' does not appear/,
  ],
};

const id = (page: Page, testid: string) => page.getByTestId(testid);

function note(type: string, description: string) {
  test.info().annotations.push({ type, description });
  console.log(`${type}: ${description}`);
}

/** A tap (touch at 390) or a click at a point. */
async function tapAt(page: Page, p: { x: number; y: number }) {
  if (page.viewportSize()!.width < 768) await page.touchscreen.tap(p.x, p.y);
  else await page.mouse.click(p.x, p.y);
}

const r1 = (n: number) => Math.round(n * 10) / 10;

async function boxOf(page: Page, testid: string): Promise<Box | null> {
  const l = id(page, testid);
  return (await l.count()) ? (await l.first().boundingBox())! : null;
}

async function boxesOf(page: Page, testid: string): Promise<Box[]> {
  return Promise.all((await id(page, testid).all()).map(async (l) => (await l.boundingBox())!));
}

type DueCard = {
  back?: string;
  fields?: { name?: string };
  transit?: { place?: { station: string }; map?: { ask: string } };
};

/** Rates Good over REST every card due before the one `match` picks, so it is served first. */
async function serve(user: User, what: string, match: (card: DueCard) => boolean) {
  for (let i = 0; i < 400; i++) {
    const [card] = await rest(user, "GET", "/cards/due?limit=1");
    expect(card, `ran out of due cards before ${what}`).toBeTruthy();
    if (match(card)) return card;
    await rest(user, "POST", `/cards/${card.id}/review`, { rating: "good" });
  }
  throw new Error(`${what} never came first`);
}

/** Waits for `kind`'s card front to be drawn and still. */
async function settle(page: Page, kind: Kind) {
  await expect(id(page, MAP_ID[kind])).toBeVisible();
  if (kind === "place" || kind === "station")
    await expect(id(page, MAP_ID[kind])).toHaveAttribute("data-value", /^Zoom \d+%$/);
  if (kind === "lines") await expect(id(page, "study.lines.station")).toHaveText("Châtelet");
  if (kind === "geoPlace") await expect(id(page, "study.geo.name")).toHaveText("Lyon");
  await page.mouse.move(0, 0);
  await page.waitForTimeout(700);
}

/** A fresh user whose first due card is `kind`'s card; signs the page in as them and waits for the map. */
async function open(page: Page, kind: Kind) {
  const user = await newUser();
  if (kind === "place") {
    await rest(user, "POST", "/networks", { network: "Paris metro", angles: ["place"], lines: ["1"] });
    await serve(user, "La Défense place", (c) => c.transit?.place?.station === "La Défense");
  } else if (kind === "station" || kind === "lines") {
    const angle = kind === "station" ? "neighbours" : "lines";
    await rest(user, "POST", "/networks", { network: "Paris metro", angles: [angle], lines: ["1"] });
    await serve(
      user,
      `Châtelet ${kind} map`,
      (c) => (c.back === "Châtelet" || c.fields?.name === "Châtelet") && c.transit?.map?.ask === kind,
    );
  } else {
    await rest(user, "POST", "/notes", {
      type: "location",
      fields: { name: "Lyon", position: "45.7640, 4.8357", map: "france" },
      directions: [{ prompt: [kind === "geoPlace" ? "name" : "position"] }],
    });
  }
  await page.context().clearCookies();
  await signIn(page, user);
  await settle(page, kind);
}

/** Reveals `kind`'s card: a pinned answer on place-it (a pin at the map's centre, then the confirming tap on it, so
 *  the result line has text), "Show answer" elsewhere. */
async function reveal(page: Page, kind: Kind) {
  if (kind === "geoPlace") {
    const m = (await boxOf(page, MAP_ID[kind]))!;
    await tapAt(page, { x: m.x + m.width / 2, y: m.y + m.height / 2 });
    await expect(id(page, "study.geo.pin")).toBeVisible();
    await page.waitForTimeout(600);
    const pin = (await boxOf(page, "study.geo.pin"))!;
    await tapAt(page, { x: pin.x + pin.width / 2, y: pin.y + pin.height / 2 });
    await expect(id(page, "study.geo.result")).toHaveText(/km|Right/);
  } else await id(page, "study.reveal").click();
  await expect(id(page, "study.rate.good")).toBeVisible();
  if (kind !== "lines") await expect(id(page, "study.back")).toBeVisible();
  await page.mouse.move(0, 0);
  await page.waitForTimeout(kind.startsWith("geo") ? 1200 : 900);
}

/** The stage's boxes (`study.front`: title box [name row, badge row if the card has badges], map slot, answer box) and
 *  its texts. N10: a card without badges draws no badge row (`badgeRow` null). */
async function stageOf(page: Page) {
  return id(page, "study.front")
    .first()
    .evaluate((s) => {
      const r = (e: Element) => {
        const b = e.getBoundingClientRect();
        return { x: b.x, y: b.y, width: b.width, height: b.height };
      };
      // R3 N14: a lines map puts its title box inside the band, on the bottom-aligned square (`map-band`, then the
      // answer box); every other card stacks title box, map slot (a band on a station ask's fallback), answer box.
      const kids = [...s.children];
      const inBand = kids[0]!.classList.contains("map-band");
      const [title, slot, answer] = inBand
        ? [kids[0]!.firstElementChild!.firstElementChild!, kids[0]!, kids[1]!]
        : [kids[0]!, kids[1]!, kids[2]!];
      const [nameRow, badgeRow] = [...title!.children];
      const nameEl = nameRow!.querySelector("p, span, [data-testid]") ?? nameRow!;
      const cs = getComputedStyle(nameEl);
      const a = answer!.getBoundingClientRect();
      return {
        nameRow: r(nameRow!),
        badgeRow: badgeRow ? r(badgeRow) : null,
        titleKids: title!.childElementCount,
        fontSize: parseFloat(cs.fontSize),
        slot: r(slot!),
        answerBox: r(answer!),
        // The result line's frame top: the answer box's content top (the reserved slot, AC 3).
        resultTop: a.y + parseFloat(getComputedStyle(answer!).paddingTop),
        nameText: (nameRow!.textContent ?? "").replace(/\s+/g, " ").trim(),
        badgeKids: badgeRow?.childElementCount ?? 0,
        badgeText: (badgeRow?.textContent ?? "").trim(),
        children: s.childElementCount,
      };
    });
}

type Measured = Awaited<ReturnType<typeof stageOf>> & { boxes: Record<string, Box> };

/** Every frame the ACs read: the stage's boxes plus the id'd elements, by name. */
async function measure(page: Page, kind: Kind): Promise<Measured> {
  const st = await stageOf(page);
  const boxes: Record<string, Box> = {
    map: (await boxOf(page, MAP_ID[kind]))!,
    nameRow: st.nameRow,
    ...(st.badgeRow ? { badgeRow: st.badgeRow } : {}),
    slot: st.slot,
    answerBox: st.answerBox,
  };
  const nameId = NAME_ID[kind];
  if (nameId) {
    const b = await boxOf(page, nameId);
    if (b) boxes.name = b;
  }
  if (kind === "place" || kind === "lines")
    for (const [i, b] of (await boxesOf(page, "study.lines.roundel")).entries()) boxes[`roundel${i}`] = b;
  return { ...st, boxes };
}

/** The gaps and frames a card's face reports (AC 1-3). */
function numbers(m: Measured) {
  const map = m.boxes.map!;
  return {
    nameTop: r1(m.boxes.name?.y ?? m.nameRow.y),
    nameRowTop: r1(m.nameRow.y),
    nameRowH: r1(m.nameRow.height),
    badgeTop: m.badgeRow ? r1(m.badgeRow.y) : null,
    badgeH: m.badgeRow ? r1(m.badgeRow.height) : null,
    mapTop: r1(map.y),
    mapH: r1(map.height),
    mapW: r1(map.width),
    slotTop: r1(m.slot.y),
    slotH: r1(m.slot.height),
    slotW: r1(m.slot.width),
    resultTop: r1(m.resultTop),
    nameToBadges: m.badgeRow ? r1(m.badgeRow.y - (m.nameRow.y + m.nameRow.height)) : null,
    // To the drawn frame's top (the lines card's square sits at the band's bottom, R3 N14 / AC 17).
    badgesToMap: m.badgeRow ? r1(map.y - (m.badgeRow.y + m.badgeRow.height)) : null,
    nameToMap: r1(map.y - (m.nameRow.y + m.nameRow.height)),
    fontSize: m.fontSize,
    mapToResult: r1(m.resultTop - (m.slot.y + m.slot.height)),
  };
}

/** The ink box (CSS px) of the dark pixels in `clip`: everything more than 60 levels off the paper. */
async function inkOf(page: Page, clip: Box, paper: string) {
  const px = await grab(page, clip);
  const bg = rgbOf(paper);
  let [x0, y0, x1, y1] = [Infinity, Infinity, -Infinity, -Infinity];
  for (let y = 0; y < px.height; y++)
    for (let x = 0; x < px.width; x++)
      if (delta(px.at(x / px.scale, y / px.scale), bg) > 60) {
        x0 = Math.min(x0, x);
        y0 = Math.min(y0, y);
        x1 = Math.max(x1, x);
        y1 = Math.max(y1, y);
      }
  return { width: r1((x1 - x0 + 1) / px.scale), height: r1((y1 - y0 + 1) / px.scale) };
}

/** AC 13 (N11): the map-card name's ink box vs main's place title (`text-card-1 font-medium tracking-title`, the
 *  classes of main's `TransitCard` place title) for the same text, drawn on the paper in the same page. */
async function nameInkVsMain(page: Page, testid: string, paper: string) {
  const el = id(page, testid).first();
  const text = ((await el.textContent()) ?? "").trim();
  const box = (await el.boundingBox())!;
  const card = await inkOf(page, { x: box.x - 4, y: box.y - 4, width: box.width + 8, height: box.height + 8 }, paper);
  await page.evaluate(
    ({ text, paper }) => {
      const p = document.createElement("p");
      p.id = "qa-main-title";
      p.className = "text-card-1 font-medium tracking-title text-ink";
      p.textContent = text;
      Object.assign(p.style, {
        position: "fixed",
        left: "0",
        top: "0",
        zIndex: "99999",
        padding: "12px",
        whiteSpace: "nowrap",
        background: paper,
      });
      document.body.append(p);
    },
    { text, paper },
  );
  const ref = (await page.locator("#qa-main-title").boundingBox())!;
  const fontRef = await page.locator("#qa-main-title").evaluate((e) => parseFloat(getComputedStyle(e).fontSize));
  const main = await inkOf(page, ref, paper);
  await page.evaluate(() => document.getElementById("qa-main-title")?.remove());
  return { text, card, main, fontRef };
}

/** AC 6 / N5: every roundel box inside `inner` (40 px in), every station-name / landmark box ≥ 24 px from the map
 *  frame's edges; returns the smallest distance. */
async function edgeClearance(page: Page, kind: Kind, what: string) {
  const frame = (await boxOf(page, MAP_ID[kind]))!;
  const prefix = MAP_ID[kind];
  const items: { what: string; box: Box }[] = [];
  for (const sel of [
    `${prefix}.roundel`,
    `${prefix}.label`,
    "study.map.place",
    "study.place.roundel",
    "study.place.label",
  ])
    for (const l of await id(page, sel).all()) {
      if (!(await l.isVisible())) continue;
      // 061 N5 (manager decision 2027-01-01): names / landmarks on their own text box, without the 4 px paper halo
      // (WebKit's boundingBox includes the stroke; getBoundingClientRect does not). Roundels: their whole box.
      const box = sel.endsWith(".roundel")
        ? (await l.boundingBox())!
        : await l.evaluate((e) => {
            const r = e.getBoundingClientRect();
            return { x: r.x, y: r.y, width: r.width, height: r.height };
          });
      items.push({ what: `${sel} '${((await l.textContent()) ?? "").trim()}'`, box });
    }
  let min = Infinity;
  for (const it of items) {
    const b = it.box;
    // Only boxes that reach into the frame (a label panned out of view is clipped, not drawn).
    if (
      b.x + b.width < frame.x ||
      b.x > frame.x + frame.width ||
      b.y + b.height < frame.y ||
      b.y > frame.y + frame.height
    )
      continue;
    const d = Math.min(
      b.x - frame.x,
      b.y - frame.y,
      frame.x + frame.width - (b.x + b.width),
      frame.y + frame.height - (b.y + b.height),
    );
    min = Math.min(min, d);
    // N5 (QA 061 R3): a roundel's whole box inside `inner` (frame inset 40); a name / landmark box ≥ 24 in.
    const need = it.what.includes(".roundel") ? 40 : 24;
    expect
      .soft(d, `${what}: ${it.what} ${r1(d)} px from the frame edge (≥ ${need})`)
      .toBeGreaterThanOrEqual(need - 0.5);
  }
  return { count: items.length, min: Number.isFinite(min) ? r1(min) : null };
}

/** N4: every drawn child of the map sits inside its mask layer (nothing over it). Returns what is outside. */
async function outsideMask(page: Page, kind: Kind) {
  return id(page, MAP_ID[kind])
    .first()
    .evaluate((node, css) => {
      const out: string[] = [];
      const visible = (e: Element) => {
        const cs = getComputedStyle(e);
        const r = e.getBoundingClientRect();
        return cs.display !== "none" && cs.visibility !== "hidden" && cs.opacity !== "0" && r.width > 0 && r.height > 0;
      };
      const label = (e: Element) => e.getAttribute("data-testid") ?? e.tagName.toLowerCase();
      // Spec 066 decision 8: landmarks (marker + name) are drawn outside the edge mask on purpose, at their own
      // opacity (checked in place.spec.ts / station-map.spec.ts, AC 14). A sibling holding only landmarks is exempt.
      const LM = '[data-testid="study.place.landmark"], [data-testid="study.place.landmarkMarker"]';
      // The landmark overlay SVG: every shape it draws belongs to a landmark (none when no landmark is laid out).
      const landmarksOnly = (e: Element) =>
        e.matches(LM) ||
        (e.tagName.toLowerCase() === "svg" &&
          [...e.querySelectorAll("rect, text, path, circle, use, image, line, polyline, polygon")]
            .filter((d) => !d.closest("defs") && visible(d))
            .every((d) => d.closest(LM)));
      if (css) {
        let slot: Element = node;
        while (slot.parentElement && !String(slot.className).split(/\s+/).includes("-mx-6")) slot = slot.parentElement;
        const inner = slot.querySelector(".map-fade-x");
        if (!inner) return ["no .map-fade-x mask"];
        for (let n: Element = inner; n !== slot && n.parentElement; n = n.parentElement)
          for (const sib of [...n.parentElement.children])
            if (sib !== n && visible(sib) && !landmarksOnly(sib)) out.push(label(sib));
        return out;
      }
      const inner = node.querySelector('g[mask*="mask-h"]');
      if (!inner) return ["no mask-h group"];
      for (let n: Element = inner; n !== node && n.parentElement; n = n.parentElement)
        for (const sib of [...n.parentElement.children])
          if (sib !== n && sib.tagName !== "defs" && sib.tagName !== "mask" && visible(sib) && !landmarksOnly(sib))
            out.push(label(sib));
      return out;
    }, CSS_MASK[kind]);
}

/** AC 6, outer edge: the map's outermost device-pixel rows and columns against the paper (max channel difference). */
async function edgesVsPaper(page: Page, kind: Kind, paper: string) {
  const b = (await boxOf(page, MAP_ID[kind]))!;
  const want = rgbOf(paper);
  const img = await grab(page, b);
  // The last device pixel wholly inside the frame (a 277.8 px frame ends mid-pixel).
  const last = (n: number) => (Math.floor(n * img.scale) - 0.5) / img.scale;
  const worst = { top: 0, bottom: 0, left: 0, right: 0 };
  for (let x = 0; x < b.width; x += 0.5) {
    worst.top = Math.max(worst.top, delta(img.at(x, 0), want));
    worst.bottom = Math.max(worst.bottom, delta(img.at(x, last(b.height)), want));
  }
  for (let y = 0; y < b.height; y += 0.5) {
    worst.left = Math.max(worst.left, delta(img.at(0, y), want));
    worst.right = Math.max(worst.right, delta(img.at(last(b.width), y), want));
  }
  return worst;
}

/**
 * AC 6, depth: a solid probe painted inside the app's masks (the CSS `map-fade-x` wrapper of the place and location
 * cards, the SVG `mask-h` group of the station maps), everything else in the masked layer hidden; the screenshot's
 * opacity (paper → probe) is read from each edge's midpoint inward: at the outermost device pixel, and at 40 px in.
 * Also the depth where it first reaches 98 %. Run last on a face: it changes the DOM.
 */
async function featherProbe(page: Page, kind: Kind, paper: string, scheme: "light" | "dark") {
  const ink = scheme === "light" ? "#000" : "#fff";
  const square = await id(page, MAP_ID[kind])
    .first()
    .evaluate(
      (node, [ink, css]) => {
        // Spec 066 decision 8: the landmark overlay (a sibling SVG outside the masks) would leak into the probe.
        for (const lm of document.querySelectorAll(
          '[data-testid="study.place.landmark"], [data-testid="study.place.landmarkMarker"], [data-testid="study.map.place"], [data-testid="study.map.placeMarker"]',
        ))
          (lm as SVGElement).style.visibility = "hidden";
        const hideOthers = (inner: Element, top: Element) => {
          for (let n: Element = inner; n !== top && n.parentElement; n = n.parentElement)
            for (const sib of [...n.parentElement.children])
              if (sib !== n && sib.tagName !== "defs") (sib as HTMLElement).style.visibility = "hidden";
        };
        if (css) {
          let slot: Element = node;
          while (slot.parentElement && !String(slot.className).split(/\s+/).includes("-mx-6"))
            slot = slot.parentElement;
          const inner = slot.querySelector(".map-fade-x")!;
          for (const kid of [...inner.children]) (kid as HTMLElement).style.visibility = "hidden";
          hideOthers(inner, slot);
          const probe = document.createElement("div");
          probe.style.cssText = `position:absolute;inset:0;background:${ink};visibility:visible`;
          inner.appendChild(probe);
          const r = inner.getBoundingClientRect();
          return { x: r.x, y: r.y, width: r.width, height: r.height };
        }
        const svg = node as SVGSVGElement;
        const inner = svg.querySelector('g[mask*="mask-h"]')!;
        for (const kid of [...inner.children]) (kid as SVGElement).style.visibility = "hidden";
        hideOthers(inner, svg);
        const rect = document.createElementNS("http://www.w3.org/2000/svg", "rect");
        const vb = svg.viewBox.baseVal;
        const w = vb && vb.width ? vb.width : svg.getBoundingClientRect().width;
        const h = vb && vb.height ? vb.height : svg.getBoundingClientRect().height;
        for (const [k, v] of Object.entries({ x: "0", y: "0", width: String(w), height: String(h), fill: ink }))
          rect.setAttribute(k, v);
        rect.style.visibility = "visible";
        inner.appendChild(rect);
        // WebKit keeps the masked layer's old tiles after a DOM insert: re-set the masks and rebuild the renderer.
        for (const g of svg.querySelectorAll("g[mask]")) {
          const m = g.getAttribute("mask")!;
          g.removeAttribute("mask");
          g.getBoundingClientRect();
          g.setAttribute("mask", m);
        }
        svg.style.display = "none";
        svg.getBoundingClientRect();
        svg.style.display = "";
        const r = svg.getBoundingClientRect();
        return { x: r.x, y: r.y, width: r.width, height: r.height };
      },
      [ink, CSS_MASK[kind]] as const,
    );
  await page.mouse.move(0, 0);
  await page.waitForTimeout(600);
  const img = await grab(page, square);
  const bg = rgbOf(paper)[0]!;
  const probe = scheme === "light" ? 0 : 255;
  const opacity = (x: number, y: number) => (img.at(x, y)[0]! - bg) / (probe - bg);
  const W = square.width;
  const H = square.height;
  const step = 1 / img.scale;
  const walks: Record<string, (d: number) => [number, number]> = {
    top: (d) => [W / 2, d],
    bottom: (d) => [W / 2, H - step - d],
    left: (d) => [d, H / 2],
    right: (d) => [W - step - d, H / 2],
  };
  const out: Record<string, { edge: number; at40: number; opaqueAt: number }> = {};
  for (const [side, walk] of Object.entries(walks)) {
    let opaqueAt = NaN;
    for (let d = 0; d < Math.min(W, H) / 2; d += step)
      if (opacity(...walk(d)) >= 0.98) {
        opaqueAt = d;
        break;
      }
    out[side] = {
      edge: Math.round(opacity(...walk(0)) * 100) / 100,
      at40: Math.round(opacity(...walk(40)) * 100) / 100,
      opaqueAt: r1(opaqueAt),
    };
  }
  // A stale repaint (WebKit) leaves map colours in the probe: every mid-line pixel must be a paper → probe grey.
  let colour = 0;
  for (let d = 0; d < Math.min(W, H); d += 0.5)
    for (const [x, y] of [
      [Math.min(d, W - step), H / 2],
      [W / 2, Math.min(d, H - step)],
    ] as const) {
      const [r, g, b] = img.at(x, y);
      const p = rgbOf(paper);
      const off = [r! - p[0]!, g! - p[1]!, b! - p[2]!];
      colour = Math.max(colour, Math.max(...off) - Math.min(...off));
    }
  return { side: { width: r1(W), height: r1(H) }, colour, ...out };
}

/** AC 6 outer edge, asserted: ≤ 4 of 255 (place.spec.ts's tolerance); a frame ending mid-device-pixel (255.9 / 295.9)
 *  has its last whole device row half a pixel in, already 1-2 % into the fade: ≤ 10 there. WebKit draws an SVG-masked
 *  station map a few levels off the paper on those rows (≤ 6 whole, ≤ 16 mid-pixel). */
async function expectEdgesPaper(page: Page, kind: Kind, paper: string, browserName: string, what: string) {
  const edges = await edgesVsPaper(page, kind, paper);
  note(`${what} edges vs paper`, JSON.stringify(edges));
  const b = (await boxOf(page, MAP_ID[kind]))!;
  const whole = (n: number) => Math.abs(n * 2 - Math.round(n * 2)) < 0.01;
  const webkit = browserName === "webkit" && !CSS_MASK[kind];
  for (const [side, d] of Object.entries(edges)) {
    const n = side === "top" || side === "bottom" ? b.height : b.width;
    const tol = side === "top" || side === "left" || whole(n) ? (webkit ? 6 : 4) : webkit ? 16 : 10;
    expect.soft(d, `${what}: ${side} edge not the paper (${d} off, ≤ ${tol})`).toBeLessThanOrEqual(tol);
  }
  return edges;
}

for (const size of sizes) {
  for (const scheme of ["light", "dark"] as const) {
    test.describe(() => {
      test.use({
        viewport: { width: size.width, height: size.height },
        deviceScaleFactor: 2,
        colorScheme: scheme,
        hasTouch: size.width === 390,
        allowConsole: webkitShot,
      });

      test(`mapStage_${size.tag}_${scheme}: five map cards, one fixed block (map and result at the same y), the title hugging the map, "?" in the name row, still on reveal, paper edges (061 AC 1, 3, 3a, 5, 6, 8a, R2 AC 9-13)`, async ({
        page,
        browserName,
      }) => {
        test.setTimeout(360_000);
        const paper = PAPER[scheme];
        const all: Record<string, ReturnType<typeof numbers>> = {};
        for (const kind of KINDS) {
          await open(page, kind);
          const what = `mapStage ${browserName} ${size.tag} ${scheme} ${kind}`;
          // AC 8a: the front carries study.front, one stage of three boxes.
          await expect(id(page, "study.front"), `${what}: study.front on the front`).toHaveCount(1);
          const front = await measure(page, kind);
          // R3 N14: the lines card's title box rides in the band on its bottom-aligned square: band + answer box.
          expect.soft(front.children, `${what}: the stage's boxes`).toBe(kind === "lines" ? 2 : 3);
          await expectEdgesPaper(page, kind, paper, browserName, `${what} front`);
          note(`${what} front clearance`, JSON.stringify(await edgeClearance(page, kind, `${what} front`)));
          await shot(page, browserName, `web-study-mapstage-${kind}-front-${size.tag}-${scheme}`);

          // AC 13 (N11): the place name at the card scale, its ink = main's place title for the same name ± 1.
          if (kind === "place") {
            const ink = await nameInkVsMain(page, "study.place.station", paper);
            note(`${what} name ink vs main`, JSON.stringify(ink));
            expect
              .soft(Math.abs(ink.fontRef - size.font), `${what}: --text-card-1 ${ink.fontRef}`)
              .toBeLessThanOrEqual(0.05);
            for (const k of ["width", "height"] as const)
              expect
                .soft(
                  Math.abs(ink.card[k] - ink.main[k]),
                  `${what}: name ink ${k} ${ink.card[k]} vs main ${ink.main[k]}`,
                )
                .toBeLessThanOrEqual(1);
          }

          // AC 3a: "?" in the name row on the hidden station and name-it fronts.
          if (kind === "station" || kind === "geoName") {
            expect.soft(front.nameText, `${what}: front name row`).toBe("?");
            await expect(id(page, "study.back"), `${what}: no answer on the front`).toHaveCount(0);
          }
          if (kind === "station") await expect(id(page, "study.map.answer")).toHaveText("?");

          await reveal(page, kind);
          const revealed = await measure(page, kind);
          await expectEdgesPaper(page, kind, paper, browserName, `${what} revealed`);
          note(`${what} revealed clearance`, JSON.stringify(await edgeClearance(page, kind, `${what} revealed`)));
          await shot(page, browserName, `web-study-mapstage-${kind}-revealed-${size.tag}-${scheme}`);

          const n = { front: numbers(front), revealed: numbers(revealed) };
          note(`${what} front`, JSON.stringify(n.front));
          note(`${what} revealed`, JSON.stringify(n.revealed));
          all[`${kind} front`] = n.front;
          all[`${kind} revealed`] = n.revealed;

          // AC 3a revealed: the name replaces "?" in the same frame, in the name row; the badge row stays empty.
          if (kind === "station" || kind === "geoName") {
            const back = (await boxOf(page, "study.back"))!;
            const row = revealed.nameRow;
            expect
              .soft(revealed.nameText, `${what}: revealed name row`)
              .toContain(kind === "station" ? "Châtelet" : "Lyon");
            await expect(id(page, "study.back")).toHaveText(kind === "station" ? "Châtelet" : "Lyon");
            const inRow = back.y >= row.y - 0.5 && back.y + back.height <= row.y + row.height + 0.5;
            expect
              .soft(inRow, `${what}: study.back ${JSON.stringify(back)} not in the name row ${JSON.stringify(row)}`)
              .toBe(true);
            expect
              .soft(Math.abs(back.y + back.height - (row.y + row.height)), `${what}: the name's bottom ≠ the row's`)
              .toBeLessThanOrEqual(0.5);
            for (const m of [front, revealed])
              expect.soft(m.badgeKids + m.badgeText.length, `${what}: badge row not empty`).toBe(0);
          }
          // Place / location place-it: the revealed result line is the reserved slot (AC 3).
          if (kind === "place" || kind === "geoPlace") {
            const back = (await boxOf(page, "study.back"))!;
            expect
              .soft(
                Math.abs(back.y - revealed.resultTop),
                `${what}: result ${back.y} vs reserved ${revealed.resultTop}`,
              )
              .toBeLessThanOrEqual(0.5);
            const mapBottom = revealed.slot.y + revealed.slot.height;
            note(`${what} map → study.back`, String(r1(back.y - mapBottom)));
          }
          // Name texts bottom-aligned in the name row.
          if (front.boxes.name) {
            const nm = front.boxes.name;
            expect
              .soft(
                Math.abs(nm.y + nm.height - (front.nameRow.y + front.nameRow.height)),
                `${what}: name not at the row's bottom`,
              )
              .toBeLessThanOrEqual(1);
          }

          // AC 1: map height and width for this window; the frame fills the slot (the lines square: side = band).
          for (const [face, m] of Object.entries(n)) {
            expect
              .soft(
                Math.abs(m.slotH - size.map),
                `${what} ${face}: map ${m.slotH} tall, want ${size.map} ± ${size.mapTol} (AC 1 / 14)`,
              )
              .toBeLessThanOrEqual(size.mapTol);
            expect
              .soft(Math.abs(m.slotW - size.mapWidth), `${what} ${face}: map ${m.slotW} wide, want ${size.mapWidth}`)
              .toBeLessThanOrEqual(1);
          }
          const fm = front.boxes.map!;
          if (kind === "lines") {
            expect.soft(Math.abs(fm.width - fm.height), `${what}: square`).toBeLessThanOrEqual(0.5);
            // R3 N14: side min(frame width, H), bottom-aligned in the band.
            const side = Math.min(front.slot.width, front.slot.height);
            expect
              .soft(Math.abs(fm.height - side), `${what}: square side ${fm.height}, want min(width, H) ${side}`)
              .toBeLessThanOrEqual(0.5);
            const dy = fm.y + fm.height - (front.slot.y + front.slot.height);
            expect.soft(Math.abs(dy), `${what}: square bottom ${dy} px off the band's (N14)`).toBeLessThanOrEqual(0.5);
            const dx = fm.x + fm.width / 2 - (front.slot.x + front.slot.width / 2);
            expect.soft(Math.abs(dx), `${what}: square off-centre by ${dx}`).toBeLessThanOrEqual(0.5);
          } else
            for (const k of ["x", "y", "width", "height"] as const)
              expect.soft(Math.abs(fm[k] - front.slot[k]), `${what}: map ${k} ≠ the slot's`).toBeLessThanOrEqual(0.5);

          // AC 3, 9-13: the block's gaps and frames per card type.
          for (const [face, m] of Object.entries(n)) {
            if (kind !== "lines")
              expect
                .soft(Math.abs(m.mapToResult - 24), `${what} ${face}: map → result ${m.mapToResult}`)
                .toBeLessThanOrEqual(1);
            else note(`${what} ${face}: lines answer box (empty) top`, String(m.resultTop));
            expect
              .soft(
                Math.abs(m.slotTop - size.mapTop),
                `${what} ${face}: map top ${m.slotTop}, want ${size.mapTop} ± 1 (AC 9)`,
              )
              .toBeLessThanOrEqual(1);
            // R3 N14: the lines card's title hugs its square (side min(width, H)) at the band's bottom, so it sits
            // band − side lower than the place card's (77.9 px at 390, 0 on desktop where the square fills the band).
            const lift = kind === "lines" ? m.slotH - Math.min(m.slotW, m.slotH) : 0;
            const wantName = (BADGES[kind] ? size.nameTop.badges : size.nameTop.none) + lift;
            expect
              .soft(
                Math.abs(m.nameRowTop - wantName),
                `${what} ${face}: name row top ${m.nameRowTop}, want ${wantName} ± 1`,
              )
              .toBeLessThanOrEqual(1);
            expect
              .soft(
                Math.abs(m.fontSize - size.font),
                `${what} ${face}: name font-size ${m.fontSize}, want ${size.font} (AC 13)`,
              )
              .toBeLessThanOrEqual(0.05);
            if (BADGES[kind]) {
              // AC 10: name → badges 16, badges → map 24.
              expect.soft(m.badgeTop, `${what} ${face}: no badge row on a card with badges`).not.toBeNull();
              expect
                .soft(Math.abs((m.nameToBadges ?? NaN) - 16), `${what} ${face}: name row → badge row ${m.nameToBadges}`)
                .toBeLessThanOrEqual(1);
              expect
                .soft(Math.abs((m.badgesToMap ?? NaN) - 24), `${what} ${face}: badge row → map ${m.badgesToMap}`)
                .toBeLessThanOrEqual(1);
              expect
                .soft(
                  Math.abs((m.badgeH ?? NaN) - 44),
                  `${what} ${face}: badge row ${m.badgeH} tall (one 44 px roundel row)`,
                )
                .toBeLessThanOrEqual(1);
            } else {
              // AC 11: no badge row in the layout; name row → map 24.
              expect.soft(m.badgeTop, `${what} ${face}: a badge row on a card without badges (N10)`).toBeNull();
              expect
                .soft(Math.abs(m.nameToMap - 24), `${what} ${face}: name row → map ${m.nameToMap}, want 24 (AC 11)`)
                .toBeLessThanOrEqual(1);
            }
          }
          // AC 12: badges on both faces or on neither.
          expect.soft(revealed.titleKids, `${what}: title box rows change on reveal (AC 12)`).toBe(front.titleKids);
          // Roundels in the badge row (place, lines).
          for (const [face, m] of Object.entries({ front, revealed })) {
            const rs = Object.entries(m.boxes).filter(([k]) => k.startsWith("roundel"));
            if (kind === "place" || kind === "lines")
              expect.soft(rs.length, `${what} ${face}: roundels in the badge row`).toBeGreaterThan(0);
            for (const [k, b] of rs)
              expect
                .soft(
                  !!m.badgeRow && b.y >= m.badgeRow.y - 0.5 && b.y + b.height <= m.badgeRow.y + m.badgeRow.height + 0.5,
                  `${what} ${face}: ${k} outside the badge row`,
                )
                .toBe(true);
          }
          if (kind === "lines") {
            const order = await page.evaluate(() => {
              const lines = document.querySelector('[data-testid="study.lines"]')!;
              const map = document.querySelector('[data-testid="study.map"]')!;
              return lines.compareDocumentPosition(map) & Node.DOCUMENT_POSITION_FOLLOWING;
            });
            expect.soft(order, `${what}: study.lines not before study.map in the DOM`).toBeTruthy();
          }

          // AC 5: nothing moves on reveal.
          for (const key of Object.keys(front.boxes)) {
            const a = front.boxes[key]!;
            const b = revealed.boxes[key];
            expect.soft(b, `${what}: ${key} gone on reveal`).toBeTruthy();
            if (!b) continue;
            for (const k of ["x", "y", "width", "height"] as const)
              expect
                .soft(Math.abs(b[k] - a[k]), `${what}: ${key}.${k} moved ${a[k]} → ${b[k]}`)
                .toBeLessThanOrEqual(0.5);
          }
          expect
            .soft(Math.abs(revealed.resultTop - front.resultTop), `${what}: result slot moved`)
            .toBeLessThanOrEqual(0.5);
        }

        // AC 1 / 3 / 9: one block on every card and both faces (the map and the result line); AC 10 / 11: the name row
        // at one y per group (with badges / without).
        note(`mapStage ${browserName} ${size.tag} ${scheme} all`, JSON.stringify(all));
        const groups: [string, (k: string) => boolean, readonly (keyof ReturnType<typeof numbers>)[]][] = [
          ["all", () => true, ["slotTop", "slotH", "slotW"]],
          // R3 N14: the lines card's answer box is empty and (its band placed in row 2) lands in the grid's first row;
          // the result line is compared on the four other cards.
          ["result line", (k) => !k.startsWith("lines"), ["resultTop"]],
          // R3 N14: lines is checked on its own (its title hugs the bottom-aligned square), so "with badges" is the
          // place card's two faces.
          ["with badges", (k) => k.startsWith("place"), ["nameTop", "nameRowTop", "badgeTop"]],
          ["without badges", (k) => !BADGES[k.split(" ")[0] as Kind], ["nameTop", "nameRowTop"]],
        ];
        for (const [group, pick, keys] of groups)
          for (const key of keys) {
            const vals = Object.fromEntries(
              Object.entries(all)
                .filter(([k]) => pick(k))
                .map(([k, v]) => [k, v[key] as number]),
            );
            const vs = Object.values(vals);
            expect
              .soft(
                Math.max(...vs) - Math.min(...vs),
                `${key} differs across cards (${group}): ${JSON.stringify(vals)}`,
              )
              .toBeLessThanOrEqual(1);
          }
        const tops = Object.fromEntries(
          Object.entries(all)
            .filter(([k]) => !k.startsWith("lines"))
            .map(([k, v]) => [k, [v.mapTop, v.mapH, v.mapW]]),
        );
        const t = Object.values(tops);
        for (const [i, key] of ["map top", "map height", "map width"].entries()) {
          const vs = t.map((v) => v[i]!);
          expect
            .soft(Math.max(...vs) - Math.min(...vs), `${key} differs across cards: ${JSON.stringify(tops)}`)
            .toBeLessThanOrEqual(1);
        }
      });
    });

    for (const kind of KINDS) {
      test.describe(() => {
        test.use({
          viewport: { width: size.width, height: size.height },
          deviceScaleFactor: 2,
          colorScheme: scheme,
          hasTouch: size.width === 390,
          allowConsole: webkitShot,
        });

        test(`mapFade_${size.tag}_${kind}_${scheme}: 40 px fades on every layer, front, after a pan + zoom, revealed (061 AC 6, N4)`, async ({
          page,
          browserName,
        }) => {
          test.setTimeout(180_000);
          const paper = PAPER[scheme];
          const what = `mapFade ${browserName} ${size.tag} ${scheme} ${kind}`;
          const probe = async (state: string) => {
            const outside = await outsideMask(page, kind);
            note(`${what} ${state} outside the mask`, JSON.stringify(outside));
            // Manager decision 2026-12-25: the 049 static square (lines map) keeps its feather on the drawing only; its
            // roundels and labels stay unmasked on both platforms. Logged, not asserted.
            if (kind !== "lines") {
              expect
                .soft(outside, `${what} ${state}: drawn over the mask (N4: the mask is the last layer)`)
                .toEqual([]);
            }
            const p = await featherProbe(page, kind, paper, scheme);
            note(`${what} ${state} probe`, JSON.stringify(p));
            await shot(page, browserName, `web-study-mapfade-${kind}-${state}-probe-${size.tag}-${scheme}`);
            if (p.colour > 8) {
              note(`${what} ${state} probe`, `stale repaint (colour ${p.colour}): not measured`);
              expect(browserName, "feather probe stale outside WebKit").toBe("webkit");
              return;
            }
            // QA 061 R5: WebKit draws an SVG mask on a frame with a fractional origin or size (061 R2: 284.9 / 246.1)
            // shifted by up to ≈ 1.5 px (0.95 at 40 px, opaque from 37.5); with a whole-px frame it is exact (checked
            // by setting --spacing-map-name to 49px). Not visible; the fix is noted in qa/reports/061 (R5 bug 1).
            // Tolerance for that case only: 0.93 at 40 px, opaque from ≥ 37.
            const svgWebkit = browserName === "webkit" && !CSS_MASK[kind];
            for (const side of ["top", "bottom", "left", "right"] as const) {
              const s = p[side];
              expect
                .soft(s.edge, `${what} ${state}: ${side} outermost pixel ${s.edge} opaque, want paper`)
                .toBeLessThanOrEqual(0.03);
              expect
                .soft(s.at40, `${what} ${state}: ${side} at 40 px ${s.at40} opaque, want 1`)
                .toBeGreaterThanOrEqual(svgWebkit ? 0.93 : 0.98);
              expect
                .soft(s.opaqueAt, `${what} ${state}: ${side} opaque from ${s.opaqueAt} px, want ≈ 40`)
                .toBeGreaterThanOrEqual(svgWebkit ? 37 : 38);
            }
          };
          await open(page, kind);
          await probe("front");

          if (kind !== "lines") {
            await page.reload();
            await settle(page, kind);
            const m = (await boxOf(page, MAP_ID[kind]))!;
            const c = { x: m.x + m.width / 2, y: m.y + m.height / 2 };
            const before = await id(page, MAP_ID[kind]).getAttribute("data-value");
            // A pan (a drag; Chromium touch at 390) and a zoom (+ key; a two-finger pinch in Chromium at 390).
            if (size.width === 390 && browserName === "chromium") {
              const cdp = await page.context().newCDPSession(page);
              const gesture = async (points: (t: number) => { x: number; y: number; id: number }[]) => {
                await cdp.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: points(0) });
                for (let i = 1; i <= 10; i++) {
                  await cdp.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: points(i / 10) });
                  await page.waitForTimeout(16);
                }
                await cdp.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
                await page.waitForTimeout(400);
              };
              await gesture((t) => [
                { x: c.x - 40 * (1 + t), y: c.y, id: 1 },
                { x: c.x + 40 * (1 + t), y: c.y, id: 2 },
              ]);
              await gesture((t) => [{ x: c.x + 70 * t, y: c.y + 35 * t, id: 1 }]);
              await cdp.detach();
            } else {
              await page.keyboard.press("+");
              await page.waitForTimeout(400);
              await page.mouse.move(c.x - 40, c.y);
              await page.mouse.down();
              await page.mouse.move(c.x + 40, c.y + 30, { steps: 10 });
              await page.mouse.up();
            }
            await page.mouse.move(0, 0);
            await page.waitForTimeout(700);
            const after = await id(page, MAP_ID[kind]).getAttribute("data-value");
            note(`${what} zoom`, `${before} → ${after}`);
            await expectEdgesPaper(page, kind, paper, browserName, `${what} panned`);
            await shot(page, browserName, `web-study-mapfade-${kind}-panned-${size.tag}-${scheme}`);
            await probe("panned");
          }

          await page.reload();
          await settle(page, kind);
          await reveal(page, kind);
          await shot(page, browserName, `web-study-mapfade-${kind}-revealed-${size.tag}-${scheme}`);
          await probe("revealed");
        });
      });
    }
  }
}
