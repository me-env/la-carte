// Spec 066 (QA): landmark markers on the web maps, measured from the DOM. Shared by place.spec.ts (051 place card),
// station-map.spec.ts (052 map card, 049 static square) and map-card-stage.spec.ts (the fade masks).
//
// A landmark is a marker (`…landmarkMarker` / `study.map.placeMarker`: a group holding a 16 px rounded `rect` on a
// 1.5 px paper halo) and a label (`…landmark` / `study.map.place`: an SVG `text`). Everything here reads screen boxes
// (getBoundingClientRect: fill geometry, no stroke), so the numbers are CSS px on screen.
import type { Page } from "@playwright/test";
import { expect } from "./helpers";

export type Box = { x: number; y: number; width: number; height: number };

export const LANDMARK_IDS = {
  /** 051 place card and 052 zoomable map card (both drawn by PlaceMap.svelte). */
  place: {
    marker: "study.place.landmarkMarker",
    label: "study.place.landmark",
    dot: "study.place.dot",
    stroke: "study.place.stroke",
  },
  /** 049's static square (StationMap.svelte): dots and strokes found by shape. */
  square: { marker: "study.map.placeMarker", label: "study.map.place", dot: "", stroke: "study.map.stroke" },
} as const;
export type LandmarkKind = keyof typeof LANDMARK_IDS;

/** Spec 066 Design 1: `mapLandmark`, light `#8A6A2E`, dark / forest `#CFAE6E`. */
export const LANDMARK_RGB = { light: "rgb(138, 106, 46)", dark: "rgb(207, 174, 110)" } as const;

export type Landmark = {
  name: string;
  marker: Box; // the 16 px square (no halo)
  label: Box; // the text box
  markerOpacity: number; // the product of every ancestor's opacity, marker
  labelOpacity: number; // same, label
  markerFill: string;
  labelFill: string;
  markerPointer: string;
  labelPointer: string;
};

export type Geometry = {
  frame: Box;
  landmarks: Landmark[];
  /** Markers with no label paired (gap 2–8 px, the nearest), and labels with no marker. */
  loneMarkers: Box[];
  loneLabels: string[];
  /** Every station dot's outer box (ring included). */
  dots: Box[];
};

/**
 * Reads every marker and label of `kind` and pairs them: each label goes with the marker whose box is nearest (edge
 * to edge), which must be 2–8 px away (the 4 px `placeLabelGap`, ± text-box rounding).
 */
export async function landmarkGeometry(page: Page, kind: LandmarkKind, frame: Box): Promise<Geometry> {
  const ids = LANDMARK_IDS[kind];
  const raw = await page.evaluate((ids) => {
    const box = (r: DOMRect) => ({ x: r.x, y: r.y, width: r.width, height: r.height });
    const opacityOf = (el: Element | null) => {
      let o = 1;
      for (let e = el; e && e instanceof SVGElement; e = e.parentElement) {
        const a = e.getAttribute("opacity");
        o *= (a === null ? 1 : Number(a)) * Number(getComputedStyle(e).opacity);
      }
      return o;
    };
    const markers = [...document.querySelectorAll(`[data-testid="${ids.marker}"]`)].map((g) => {
      const rect = g.querySelector("rect") ?? g;
      return {
        box: box(rect.getBoundingClientRect()),
        opacity: opacityOf(rect),
        fill: getComputedStyle(rect).fill,
        pointer: getComputedStyle(g).pointerEvents,
      };
    });
    const labels = [...document.querySelectorAll(`[data-testid="${ids.label}"]`)].map((t) => ({
      name: t.textContent!.trim(),
      box: box(t.getBoundingClientRect()),
      opacity: opacityOf(t),
      fill: getComputedStyle(t).fill,
      pointer: getComputedStyle(t).pointerEvents,
    }));
    const dotEls = ids.dot
      ? [...document.querySelectorAll(`[data-testid="${ids.dot}"]`)]
      : [...(document.querySelector('[data-testid="study.map"]')?.querySelectorAll("circle") ?? [])];
    const dots = dotEls.map((c) => {
      const r = c.getBoundingClientRect();
      const ctm = (c as SVGGraphicsElement).getScreenCTM();
      const half = (Number(c.getAttribute("stroke-width") ?? 0) / 2) * (ctm?.a ?? 1);
      return { x: r.x - half, y: r.y - half, width: r.width + 2 * half, height: r.height + 2 * half };
    });
    return { markers, labels, dots };
  }, ids);

  const gapOf = (a: Box, b: Box) => {
    const dx = Math.max(a.x - (b.x + b.width), b.x - (a.x + a.width), 0);
    const dy = Math.max(a.y - (b.y + b.height), b.y - (a.y + a.height), 0);
    return Math.hypot(dx, dy);
  };
  const used = new Set<number>();
  const landmarks: Landmark[] = [];
  const loneLabels: string[] = [];
  for (const l of raw.labels) {
    let best = -1;
    let bestGap = Infinity;
    raw.markers.forEach((m, i) => {
      const g = gapOf(m.box, l.box);
      if (!used.has(i) && g < bestGap) [best, bestGap] = [i, g];
    });
    if (best < 0 || bestGap < 2 || bestGap > 8) {
      loneLabels.push(`${l.name} (nearest marker ${bestGap.toFixed(2)} px)`);
      continue;
    }
    used.add(best);
    const m = raw.markers[best]!;
    landmarks.push({
      name: l.name,
      marker: m.box,
      label: l.box,
      markerOpacity: m.opacity,
      labelOpacity: l.opacity,
      markerFill: m.fill,
      labelFill: l.fill,
      markerPointer: m.pointer,
      labelPointer: l.pointer,
    });
  }
  const loneMarkers = raw.markers.filter((_, i) => !used.has(i)).map((m) => m.box);
  return { frame, landmarks, loneMarkers, loneLabels, dots: raw.dots };
}

const intersects = (a: Box, b: Box) =>
  a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height;
const grow = (b: Box, d: number): Box => ({ x: b.x - d, y: b.y - d, width: b.width + 2 * d, height: b.height + 2 * d });
const onScreen = (b: Box, f: Box) => intersects(b, f);

/** Spec 066 decision 6: the 4 px strip between the marker's box and its label, by side. */
export function gapStrip(marker: Box, label: Box): { side: string; strip: Box } {
  const mr = marker.x + marker.width;
  const mb = marker.y + marker.height;
  const lr = label.x + label.width;
  const lb = label.y + label.height;
  const x0 = Math.min(marker.x, label.x);
  const x1 = Math.max(mr, lr);
  if (label.y + 0.5 >= mb)
    return {
      side: label.x > mr ? "lower right" : lr < marker.x ? "lower left" : "below",
      strip: { x: x0, y: mb, width: x1 - x0, height: label.y - mb },
    };
  if (lb - 0.5 <= marker.y)
    return {
      side: label.x > mr ? "upper right" : lr < marker.x ? "upper left" : "above",
      strip: { x: x0, y: lb, width: x1 - x0, height: marker.y - lb },
    };
  if (label.x >= mr)
    return { side: "right", strip: { x: mr, y: marker.y, width: label.x - mr, height: marker.height } };
  return { side: "left", strip: { x: lr, y: marker.y, width: marker.x - lr, height: marker.height } };
}

/** Screen points (px) of `strokeTestId` paths' coloured strokes inside `box`, sampled every 0.5 px. */
async function strokeHits(page: Page, strokeTestId: string, box: Box): Promise<number> {
  return page.evaluate(
    ({ strokeTestId, box }) => {
      let hits = 0;
      for (const p of document.querySelectorAll<SVGPathElement>(`[data-testid="${strokeTestId}"]`)) {
        const r = p.getBoundingClientRect();
        const sw = Number(p.getAttribute("stroke-width") ?? 0) * (p.getScreenCTM()?.a ?? 1);
        if (r.x - sw > box.x + box.width || r.x + r.width + sw < box.x) continue;
        if (r.y - sw > box.y + box.height || r.y + r.height + sw < box.y) continue;
        const inv = p.getScreenCTM()!.inverse();
        const pt = p.ownerSVGElement!.createSVGPoint();
        for (let x = box.x + 0.25; x < box.x + box.width; x += 0.5)
          for (let y = box.y + 0.25; y < box.y + box.height; y += 0.5) {
            pt.x = x;
            pt.y = y;
            if (p.isPointInStroke(pt.matrixTransform(inv))) hits++;
          }
      }
      return hits;
    },
    { strokeTestId, box },
  );
}

/**
 * AC 9's UI invariant (and AC 1, 2, 13 on the way), for every landmark with any part on screen: it has both marker
 * and label; the marker is 16 px; its badge (box + 1.5 halo) keeps ≥ 3 px from every dot's outer box; the label
 * overlaps no dot; no dot box and no coloured stroke lies in its name–badge gap; the name is sentence case (as
 * served, not uppercased) and not centred on its point; marker and name are ochre and not tap targets.
 * Returns one line per landmark for the report.
 */
export async function expectLandmarkUnits(
  page: Page,
  kind: LandmarkKind,
  frame: Box,
  scheme: "light" | "dark",
  what: string,
) {
  const g = await landmarkGeometry(page, kind, frame);
  const ids = LANDMARK_IDS[kind];
  const lone = g.loneMarkers.filter((m) => onScreen(m, frame));
  expect
    .soft(
      lone.map((m) => `(${m.x.toFixed(1)}, ${m.y.toFixed(1)})`),
      `${what}: a marker with no name`,
    )
    .toEqual([]);
  expect.soft(g.loneLabels, `${what}: a name with no marker`).toEqual([]);
  const lines: string[] = [];
  for (const l of g.landmarks) {
    if (!onScreen(l.marker, frame) && !onScreen(l.label, frame)) continue;
    const badge = grow(l.marker, 1.5);
    const dotGap = Math.min(
      ...g.dots.map((d) => {
        const dx = Math.max(badge.x - (d.x + d.width), d.x - (badge.x + badge.width), 0);
        const dy = Math.max(badge.y - (d.y + d.height), d.y - (badge.y + badge.height), 0);
        return Math.hypot(dx, dy);
      }),
    );
    const { side, strip } = gapStrip(l.marker, l.label);
    const dotsInGap = g.dots.filter((d) => intersects(d, strip)).length;
    const dotsUnderLabel = g.dots.filter((d) => intersects(grow(d, 0), l.label)).length;
    const hits = ids.stroke ? await strokeHits(page, ids.stroke, strip) : 0;
    const cx = l.marker.x + l.marker.width / 2;
    const cy = l.marker.y + l.marker.height / 2;
    lines.push(
      `${l.name} [${side}] marker ${l.marker.width.toFixed(2)}×${l.marker.height.toFixed(2)} at (${cx.toFixed(1)}, ${cy.toFixed(1)}), ` +
        `badge–dot ${dotGap.toFixed(2)} px, gap ${strip.width.toFixed(1)}×${strip.height.toFixed(1)} (dots ${dotsInGap}, stroke px ${hits}), ` +
        `opacity ${l.markerOpacity.toFixed(3)}/${l.labelOpacity.toFixed(3)}`,
    );
    expect
      .soft(
        Math.abs(l.marker.width - 16) < 0.6 && Math.abs(l.marker.height - 16) < 0.6,
        `${what}: ${l.name} marker not 16 px (AC 2)`,
      )
      .toBe(true);
    if (g.dots.length)
      expect.soft(dotGap, `${what}: ${l.name}'s badge within 3 px of a dot (AC 9)`).toBeGreaterThanOrEqual(2.9);
    expect.soft(dotsUnderLabel, `${what}: ${l.name}'s name over a dot (AC 9)`).toBe(0);
    expect.soft(dotsInGap, `${what}: a dot in ${l.name}'s name–badge gap (AC 9)`).toBe(0);
    expect.soft(hits, `${what}: a line in ${l.name}'s name–badge gap (AC 9)`).toBe(0);
    const gapSize = side === "right" || side === "left" ? strip.width : strip.height;
    expect.soft(gapSize, `${what}: ${l.name}'s name not ≈ 4 px from its badge`).toBeGreaterThan(2);
    const upper = l.name === l.name.toUpperCase() && l.name !== l.name.toLowerCase() && l.name.length > 3;
    expect.soft(upper, `${what}: ${l.name} uppercased (AC 1)`).toBe(false);
    const centred =
      l.label.x < cx && cx < l.label.x + l.label.width && l.label.y < cy && cy < l.label.y + l.label.height;
    expect.soft(centred, `${what}: ${l.name}'s name on its point (AC 1)`).toBe(false);
    expect.soft(l.markerFill, `${what}: ${l.name} marker not ochre`).toBe(LANDMARK_RGB[scheme]);
    expect.soft(l.labelFill, `${what}: ${l.name} name not ochre`).toBe(LANDMARK_RGB[scheme]);
    // AC 13 on the maps that take taps (place map, 052 card). 049's square takes none: a tap anywhere on the card
    // reveals, so its texts keep the default pointer-events, as its station names do.
    if (kind === "place")
      expect
        .soft([l.markerPointer, l.labelPointer], `${what}: ${l.name} is a tap target (AC 13)`)
        .toEqual(["none", "none"]);
  }
  return { geometry: g, lines };
}

/**
 * AC 4 on the web: every landmark marker and label comes after the dots, the marks (target, answer, pick) and the
 * names in document order (drawn on top). `masked`: whether they must sit inside the edge mask; the maps with edge
 * fades (the place card, the 052 card) pass false. 049's static square: `expectSquareLandmarkOrder`.
 */
export async function expectLandmarksOnTop(page: Page, kind: LandmarkKind, masked: boolean, what: string) {
  const ids = LANDMARK_IDS[kind];
  const problems = await page.evaluate(
    ({ ids, masked }) => {
      const out: string[] = [];
      const lm = [...document.querySelectorAll(`[data-testid="${ids.marker}"], [data-testid="${ids.label}"]`)];
      const map =
        document.querySelector('[data-testid="study.map"]') ?? document.querySelector('[data-testid="study.place"]');
      const under = [
        ...document.querySelectorAll(
          ids.dot
            ? `[data-testid="${ids.dot}"], [data-testid$=".target"], [data-testid="study.place.answer"], [data-testid="study.place.pick"], [data-testid$=".label"]`
            : '[data-testid="study.map"] circle, [data-testid="study.map.label"]',
        ),
      ].filter((e) => !lm.some((l) => l.contains(e)));
      for (const l of lm) {
        const name = l.textContent?.trim() || l.getAttribute("data-testid");
        const before = under.filter((u) => l.compareDocumentPosition(u) & Node.DOCUMENT_POSITION_FOLLOWING);
        if (before.length) out.push(`${name}: ${before.length} dots/marks/names drawn after it`);
        const inMask = !!l.closest("[mask], .map-fade-x, .map-fade-y");
        if (inMask !== masked) out.push(`${name}: ${inMask ? "inside" : "outside"} the edge mask`);
      }
      if (!map) out.push("no map");
      return { out, count: lm.length, under: under.length };
    },
    { ids, masked },
  );
  console.log(`${what}: ${problems.count} landmark elements vs ${problems.under} dots/marks/names`);
  expect.soft(problems.out, `${what}: layer order (AC 4)`).toEqual([]);
}

/**
 * AC 4 (amended 245c0f97) on 049's static square, which keeps its pre-066 structure: every landmark marker sits inside
 * the feather mask and comes before every station dot (drawn under them); every landmark name sits outside the mask
 * and comes after the masked group (so after every dot).
 */
export async function expectSquareLandmarkOrder(page: Page, what: string) {
  const ids = LANDMARK_IDS.square;
  const r = await page.evaluate((ids) => {
    const out: string[] = [];
    const markers = [...document.querySelectorAll(`[data-testid="${ids.marker}"]`)];
    const labels = [...document.querySelectorAll(`[data-testid="${ids.label}"]`)];
    const lm = [...markers, ...labels];
    const dots = [...document.querySelectorAll('[data-testid="study.map"] circle')].filter(
      (e) => !lm.some((l) => l.contains(e)),
    );
    const masked = document.querySelector('[data-testid="study.map"] [mask]');
    if (!masked) out.push("no masked group");
    if (!dots.length) out.push("no dots");
    for (const m of markers) {
      if (!m.closest("[mask]")) out.push("marker outside the feather mask");
      const before = dots.filter((d) => m.compareDocumentPosition(d) & Node.DOCUMENT_POSITION_PRECEDING);
      if (before.length) out.push(`marker after ${before.length} dots`);
    }
    for (const l of labels) {
      const name = l.textContent?.trim() ?? "?";
      if (l.closest("[mask]")) out.push(`${name}: inside the feather mask`);
      if (masked && !(masked.compareDocumentPosition(l) & Node.DOCUMENT_POSITION_FOLLOWING))
        out.push(`${name}: not after the masked group`);
      const after = dots.filter((d) => l.compareDocumentPosition(d) & Node.DOCUMENT_POSITION_FOLLOWING);
      if (after.length) out.push(`${name}: ${after.length} dots drawn after it`);
    }
    return { out, markers: markers.length, labels: labels.length, dots: dots.length };
  }, ids);
  console.log(`${what}: ${r.markers} markers, ${r.labels} names vs ${r.dots} dots (square order)`);
  expect.soft(r.out, `${what}: pre-066 layer order (AC 4, amended)`).toEqual([]);
  return r;
}

/** Spec 066 AC 14: a landmark's marker and its name share one opacity; 1 when both lie in the clear area (the frame
 *  inset by `fade`), < 1 when either reaches into a fade, 0 when either touches or crosses the frame edge. */
export function expectSharedOpacity(g: Geometry, fade: number, what: string) {
  const f = g.frame;
  const lines: string[] = [];
  for (const l of g.landmarks) {
    const u = {
      x: Math.min(l.marker.x, l.label.x),
      y: Math.min(l.marker.y, l.label.y),
      r: Math.max(l.marker.x + l.marker.width, l.label.x + l.label.width),
      b: Math.max(l.marker.y + l.marker.height, l.label.y + l.label.height),
    };
    const inset = Math.min(u.x - f.x, u.y - f.y, f.x + f.width - u.r, f.y + f.height - u.b);
    lines.push(
      `${l.name}: ${l.markerOpacity.toFixed(3)} / ${l.labelOpacity.toFixed(3)}, ${inset.toFixed(1)} px from the nearest edge`,
    );
    expect
      .soft(Math.abs(l.markerOpacity - l.labelOpacity), `${what}: ${l.name} marker and name at different opacities`)
      .toBeLessThan(0.002);
    if (inset >= fade + 0.5)
      expect.soft(l.labelOpacity, `${what}: ${l.name} in the clear area but faded`).toBeGreaterThan(0.998);
    else if (inset > 0.5 && inset < fade - 0.5)
      expect.soft(l.labelOpacity, `${what}: ${l.name} in the fade at full strength`).toBeLessThan(0.999);
    else if (inset <= 0)
      expect.soft(l.labelOpacity, `${what}: ${l.name} across the edge but drawn`).toBeLessThan(0.002);
  }
  return lines;
}
