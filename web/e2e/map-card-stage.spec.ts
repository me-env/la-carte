import type { Page } from "@playwright/test";
import { expect, expectedSignedOut401, newUser, rest, shot, signIn, test, type User } from "./helpers";
import { delta, grab, rgbOf } from "./pixels";

// Spec 061: one stage for every map card. The four map cards, front and revealed, at 390 × 844 (touch), 1280 × 800 and
// 1280 × 900, light and dark, Chromium and WebKit:
//   - place (051, `study.place`): La Défense, Paris line 1, `place` angle;
//   - station map hidden (049/052 zoom, `study.map` on the network's map): Châtelet, `neighbours` angle;
//   - lines map (049 `ask` lines, `study.map` = the static square, `study.lines` above it): Châtelet, `lines` angle;
//   - location place-it (056, `study.geo`): Lyon on the France map.
// AC 1: map frame 340 tall at 390 (≈ 240 at 1280 × 800, ≈ 278 at 1280 × 900: "Addition: web stage"), the same height
// and vertical centre ± 1 on all four. AC 2: name → first roundel 16 ± 1, last roundel → map 24 ± 1, location name →
// map 24 ± 1. AC 3: map → answer text 24 ± 1. AC 4: the lines block above the map. AC 5: nothing moves on reveal
// (± 0.5). AC 6: every map's outermost device-pixel rows / columns are the paper, and at 40 px in the drawing is
// opaque (a probe painted inside the app's own masks, read from the screenshot). Measured numbers go to the test's
// annotations and the log (`mapStage …` lines) for the QA report. Screens: web-study-mapstage-<card>-<state>-<w>-<scheme>.

type Box = { x: number; y: number; width: number; height: number };
type Kind = "place" | "station" | "lines" | "geo";

const PAPER = { light: "rgb(249, 250, 245)", dark: "rgb(26, 26, 26)" };
const MAP_ID: Record<Kind, string> = {
  place: "study.place",
  station: "study.map",
  lines: "study.map",
  geo: "study.geo",
};

const sizes = [
  { width: 390, height: 844, map: 340, tag: "390" },
  { width: 1280, height: 800, map: 240, tag: "1280" },
  { width: 1280, height: 900, map: 278, tag: "1280x900" },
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

/** A fresh user whose first due card is `kind`'s card; signs the page in as them and waits for the map. */
async function open(page: Page, kind: Kind) {
  const user = await newUser();
  if (kind === "place") {
    await rest(user, "POST", "/networks", { network: "Paris metro", angles: ["place"], lines: ["1"] });
    await serve(user, "La Défense place", (c) => c.transit?.place?.station === "La Défense");
  } else if (kind === "station" || kind === "lines") {
    const angle = kind === "station" ? "neighbours" : "lines";
    await rest(user, "POST", "/networks", { network: "Paris metro", angles: [angle], lines: ["1"] });
    const ask = kind;
    await serve(
      user,
      `Châtelet ${ask} map`,
      (c) => (c.back === "Châtelet" || c.fields?.name === "Châtelet") && c.transit?.map?.ask === ask,
    );
  } else {
    await rest(user, "POST", "/notes", {
      type: "location",
      fields: { name: "Lyon", position: "45.7640, 4.8357", map: "france" },
      directions: [{ prompt: ["name"] }],
    });
  }
  await page.context().clearCookies();
  await signIn(page, user);
  await expect(id(page, MAP_ID[kind])).toBeVisible();
  if (kind === "place" || kind === "station")
    await expect(id(page, MAP_ID[kind])).toHaveAttribute("data-value", /^Zoom \d+%$/);
  if (kind === "lines") await expect(id(page, "study.lines.station")).toHaveText("Châtelet");
  if (kind === "geo") await expect(id(page, "study.geo.name")).toHaveText("Lyon");
  await page.mouse.move(0, 0);
  await page.waitForTimeout(700);
}

/** The map's slot: the stage's middle row (MapCardStage's `-mx-6` box around the map). */
async function slotOf(page: Page, kind: Kind): Promise<Box> {
  return id(page, MAP_ID[kind])
    .first()
    .evaluate((n) => {
      let el: Element = n;
      while (el.parentElement && !String(el.className).split(/\s+/).includes("-mx-6")) el = el.parentElement;
      const r = el.getBoundingClientRect();
      return { x: r.x, y: r.y, width: r.width, height: r.height };
    });
}

/** Every frame the ACs read, by name. */
async function measure(page: Page, kind: Kind) {
  const out: Record<string, Box> = {
    map: (await boxOf(page, MAP_ID[kind]))!,
    slot: await slotOf(page, kind),
    front: (await boxOf(page, "study.front"))!,
  };
  const name = { place: "study.place.station", lines: "study.lines.station", geo: "study.geo.name", station: null }[
    kind
  ];
  if (name) out.name = (await boxOf(page, name))!;
  if (kind === "place" || kind === "lines")
    for (const [i, b] of (await boxesOf(page, "study.lines.roundel")).entries()) out[`roundel${i}`] = b;
  if (kind === "station") out.answerSlot = (await boxOf(page, "study.map.answer"))!;
  const back = await boxOf(page, "study.back");
  if (back && kind !== "lines") out.back = back;
  return out;
}

/** AC 2 / 3 gaps, and the map's numbers. */
function gaps(kind: Kind, m: Record<string, Box>) {
  const map = m.map!;
  const out: Record<string, number> = {
    height: r1(map.height),
    width: r1(map.width),
    centreY: r1(map.y + map.height / 2),
    slotH: r1(m.slot!.height),
    slotCentreY: r1(m.slot!.y + m.slot!.height / 2),
  };
  const roundels = Object.keys(m)
    .filter((k) => k.startsWith("roundel"))
    .map((k) => m[k]!);
  if (m.name && roundels.length) {
    const firstTop = Math.min(...roundels.map((r) => r.y));
    const lastBottom = Math.max(...roundels.map((r) => r.y + r.height));
    out.nameToRoundels = r1(firstTop - (m.name.y + m.name.height));
    out.roundelsToMap = r1(map.y - lastBottom);
  } else if (m.name) out.nameToMap = r1(map.y - (m.name.y + m.name.height));
  // The answer text's frame: the result / name row (`study.back`), or the hidden station's reserved "?" → name cell
  // (`study.map.answer`, sized for the larger of the two; the revealed name is centred in it: `mapToBack`).
  const answer = m.answerSlot ?? m.back;
  if (answer) out.mapToAnswer = r1(answer.y - (map.y + map.height));
  if (m.answerSlot && m.back) out.mapToBack = r1(m.back.y - (map.y + map.height));
  return out;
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
      [ink, kind === "place" || kind === "geo"] as const,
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

      test(`mapStage_${size.tag}_${scheme}: place, station map, lines map, location share one map frame and centre; gaps; still on reveal; 40 px fades (061 AC 1-6)`, async ({
        page,
        browserName,
      }) => {
        test.setTimeout(300_000);
        const paper = PAPER[scheme];
        const centres: Record<string, number> = {};
        const heights: Record<string, number> = {};
        for (const kind of ["place", "station", "lines", "geo"] as const) {
          await open(page, kind);
          const what = `mapStage ${browserName} ${size.tag} ${scheme} ${kind}`;
          const front = await measure(page, kind);
          await shot(page, browserName, `web-study-mapstage-${kind}-front-${size.tag}-${scheme}`);
          if (kind === "geo") {
            // A pinned answer, so the result row has text: a pin at the map's centre, then the confirming tap on it
            // (056; "Show answer" alone leaves the result line empty).
            const m = front.map!;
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
          await page.waitForTimeout(kind === "geo" ? 1200 : 800);
          const revealed = await measure(page, kind);
          await shot(page, browserName, `web-study-mapstage-${kind}-revealed-${size.tag}-${scheme}`);

          const g = { front: gaps(kind, front), revealed: gaps(kind, revealed) };
          note(`${what} front`, JSON.stringify(g.front));
          note(`${what} revealed`, JSON.stringify(g.revealed));

          // AC 1: the map frame's height; its centre is compared across the cards below.
          for (const [face, m] of Object.entries(g)) {
            expect
              .soft(Math.abs(m.height - size.map), `${what} ${face}: map ${m.height} tall, want ${size.map} ± 1`)
              .toBeLessThanOrEqual(1);
            centres[`${kind} ${face}`] = m.centreY;
            heights[`${kind} ${face}`] = m.height;
          }
          // Full width (place, 052 zoom, location); the 049 static square: side = the band's height, centred.
          if (kind === "lines") {
            expect.soft(Math.abs(front.map!.width - front.map!.height), `${what}: square`).toBeLessThanOrEqual(0.5);
            expect
              .soft(Math.abs(front.map!.height - front.slot!.height), `${what}: square side = band`)
              .toBeLessThanOrEqual(0.5);
            const dx = front.map!.x + front.map!.width / 2 - (front.slot!.x + front.slot!.width / 2);
            expect.soft(Math.abs(dx), `${what}: square off-centre by ${dx}`).toBeLessThanOrEqual(0.5);
          } else {
            expect
              .soft(Math.abs(front.map!.width - front.slot!.width), `${what}: map not the slot's width`)
              .toBeLessThanOrEqual(0.5);
            expect
              .soft(Math.abs(front.map!.height - front.slot!.height), `${what}: map not the slot's height`)
              .toBeLessThanOrEqual(0.5);
            if (size.width === 390)
              expect.soft(Math.abs(front.map!.width - 390), `${what}: 390 map not full width`).toBeLessThanOrEqual(0.5);
          }

          // AC 2 / 3 / 4.
          for (const [face, m] of Object.entries(g)) {
            if (m.nameToRoundels !== undefined) {
              expect
                .soft(Math.abs(m.nameToRoundels - 16), `${what} ${face}: name → roundels ${m.nameToRoundels}`)
                .toBeLessThanOrEqual(1);
              expect
                .soft(Math.abs(m.roundelsToMap! - 24), `${what} ${face}: roundels → map ${m.roundelsToMap}`)
                .toBeLessThanOrEqual(1);
            }
            if (m.nameToMap !== undefined)
              expect
                .soft(Math.abs(m.nameToMap - 24), `${what} ${face}: name → map ${m.nameToMap}`)
                .toBeLessThanOrEqual(1);
            if (m.mapToAnswer !== undefined)
              expect
                .soft(Math.abs(m.mapToAnswer - 24), `${what} ${face}: map → answer ${m.mapToAnswer}`)
                .toBeLessThanOrEqual(1);
          }
          if (kind !== "station")
            expect(g.revealed.nameToRoundels ?? g.revealed.nameToMap, `${what}: title`).toBeDefined();
          if (kind !== "lines") expect(g.revealed.mapToAnswer, `${what}: revealed answer`).toBeDefined();
          if (kind === "lines") {
            const order = await page.evaluate(() => {
              const lines = document.querySelector('[data-testid="study.lines"]')!;
              const map = document.querySelector('[data-testid="study.map"]')!;
              return lines.compareDocumentPosition(map) & Node.DOCUMENT_POSITION_FOLLOWING;
            });
            expect.soft(order, `${what}: study.lines not before study.map in the DOM`).toBeTruthy();
            await expect(id(page, "study.lines.roundel").first()).toHaveAccessibleName(/\S/);
          }

          // AC 5: nothing moves on reveal.
          for (const key of Object.keys(front)) {
            if (key === "back") continue;
            const a = front[key]!;
            const b = revealed[key];
            expect.soft(b, `${what}: ${key} gone on reveal`).toBeTruthy();
            if (!b) continue;
            for (const k of ["x", "y", "width", "height"] as const)
              expect
                .soft(Math.abs(b[k] - a[k]), `${what}: ${key}.${k} moved ${a[k]} → ${b[k]}`)
                .toBeLessThanOrEqual(0.5);
          }

          // AC 6 (revealed face, then the probe, which changes the DOM).
          const edges = await edgesVsPaper(page, kind, paper);
          note(`${what} edges vs paper`, JSON.stringify(edges));
          // ≤ 4 of 255 (place.spec.ts's tolerance). A frame ending mid-device-pixel (277.8 px at 1280 × 900) has its last
          // whole device row half a pixel in from the edge, already 1-2 % into the fade: ≤ 10 there (invisible).
          const whole = (n: number) => Math.abs(n * 2 - Math.round(n * 2)) < 0.01;
          for (const [side, d] of Object.entries(edges)) {
            const n = side === "top" || side === "bottom" ? front.map!.height : front.map!.width;
            // WebKit draws a station map's SVG-masked track a few levels off the paper on those rows (≤ 6 on whole
            // rows, ≤ 16 on a mid-pixel one); the probe below shows its mask itself at ≤ 2 % on the edge.
            const webkit = browserName === "webkit" && kind !== "place" && kind !== "geo";
            const tol = side === "top" || side === "left" || whole(n) ? (webkit ? 6 : 4) : webkit ? 16 : 10;
            expect.soft(d, `${what}: ${side} edge not the paper (${d} off, ≤ ${tol})`).toBeLessThanOrEqual(tol);
          }
          const p = await featherProbe(page, kind, paper, scheme);
          note(`${what} feather probe`, JSON.stringify(p));
          await shot(page, browserName, `web-study-mapstage-${kind}-probe-${size.tag}-${scheme}`);
          if (p.colour > 8) {
            note(`${what} feather probe`, `stale repaint (colour ${p.colour}): not measured`);
            expect(browserName, "feather probe stale outside WebKit").toBe("webkit");
          } else
            for (const side of ["top", "bottom", "left", "right"] as const) {
              const s = p[side];
              expect
                .soft(s.edge, `${what}: ${side} outermost pixel ${s.edge} opaque, want paper`)
                .toBeLessThanOrEqual(0.03);
              expect.soft(s.at40, `${what}: ${side} at 40 px ${s.at40} opaque, want 1`).toBeGreaterThanOrEqual(0.98);
              expect
                .soft(s.opaqueAt, `${what}: ${side} opaque from ${s.opaqueAt} px, want ≈ 40`)
                .toBeGreaterThanOrEqual(38);
            }
        }

        // AC 1: one height and one centre across the four cards and both faces.
        note(`mapStage ${browserName} ${size.tag} ${scheme} centres`, JSON.stringify(centres));
        const ys = Object.values(centres);
        const hs = Object.values(heights);
        expect
          .soft(Math.max(...ys) - Math.min(...ys), `map centres differ: ${JSON.stringify(centres)}`)
          .toBeLessThanOrEqual(1);
        expect
          .soft(Math.max(...hs) - Math.min(...hs), `map heights differ: ${JSON.stringify(heights)}`)
          .toBeLessThanOrEqual(1);
      });
    });
  }
}
