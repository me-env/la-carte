import type { BrowserContext, Page } from "@playwright/test";
import { mkdirSync } from "node:fs";
import { join } from "node:path";
import { BASE, EMPTY, expect, test } from "./helpers";
import { events, interceptPostHog, toPostHog, type Sent } from "./posthog";

// The landing page (/) layout, docs/marketing/web-landing.md "Layout": one column up to 959 px, one 960 px frame of
// three equal columns from 960 px. Every width x scheme x store state, in both browsers: geometry measured from the
// DOM, a full-page screenshot to qa/screenshots/<run>/web/<browser>/landing-<w>-<scheme>-<state>.png.
// Phone widths run as phones (isMobile, hasTouch, DPR 3: the meta viewport applies), so the Chromium-only 0x0 widget
// at phone width (a `100%` grid track) and any wrap or off-centre drift show up in both engines.
// Store states (scripts/web-e2e.sh): `appstore` = main (fake LA_CARTE_APP_STORE_URL), `testflight` = beta
// (LA_CARTE_TESTFLIGHT_URL, analytics key), `none` = empty (neither).

const BETA = process.env.E2E_BETA_URL ?? "";
const ANALYTICS = process.env.E2E_ANALYTICS_URL ?? "";
const SHOTS = process.env.E2E_SHOTS ?? "";
const TESTFLIGHT = "https://testflight.apple.com/join/TEST1234";

const STATES = { appstore: BASE, testflight: BETA, none: EMPTY } as const;
type Size = { width: number; height: number; phone?: boolean };
const SIZES: Size[] = [
  { width: 375, height: 812, phone: true },
  { width: 390, height: 844, phone: true },
  { width: 402, height: 874, phone: true },
  { width: 440, height: 956, phone: true },
  { width: 768, height: 1024 },
  { width: 1280, height: 900 },
  { width: 1440, height: 900 },
  { width: 1512, height: 982 },
];
/** The 960 frame's column: (960 - 2 x 56 gap) / 3. */
const COLUMN = (960 - 2 * 56) / 3;

type Box = { x: number; y: number; w: number; h: number; right: number; bottom: number };

/** Document-space boxes of the landing's parts plus overflow and clipping facts. */
async function measure(page: Page) {
  return page.evaluate(() => {
    const box = (el: Element | Range | null): Box | null => {
      if (!el) return null;
      const r = el.getBoundingClientRect();
      if (r.width === 0 && r.height === 0) return null;
      const y = r.top + scrollY;
      return { x: r.left, y, w: r.width, h: r.height, right: r.right, bottom: y + r.height };
    };
    const all = (selector: string) => [...document.querySelectorAll(selector)].map(box);
    const doc = document.documentElement;
    // Clipped: a visible element past the page's left/right edge, or text wider than its own box.
    const clipped: string[] = [];
    for (const el of document.querySelectorAll("body *")) {
      const style = getComputedStyle(el);
      if (style.display === "none" || style.visibility === "hidden") continue;
      const r = el.getBoundingClientRect();
      if (r.width === 0 || el.closest("svg, picture, video")) continue;
      const name = `${el.tagName.toLowerCase()}${el.id ? "#" + el.id : ""}.${el.className}`;
      if (r.left < -0.5 || r.right > doc.clientWidth + 0.5) clipped.push(`${name} [${r.left}, ${r.right}]`);
      if (
        /^(P|H1|H2|LI|A|SPAN|SMALL|FIGCAPTION|STRONG)$/.test(el.tagName) &&
        el.scrollWidth > el.clientWidth + 1 &&
        style.overflow !== "visible"
      )
        clipped.push(`${name} text ${el.scrollWidth} > ${el.clientWidth}`);
    }
    const broken = [...document.images]
      .filter((img) => getComputedStyle(img).display !== "none" && (!img.complete || img.naturalWidth === 0))
      .map((img) => img.currentSrc || img.src);
    const cta = document.querySelector("#app-store-link, #testflight-link") ?? document.querySelector(".store-soon");
    // The h1's ink (its text), not its block box, which spans the column whatever the text does.
    const h1 = document.querySelector(".hero h1");
    const h1Range = document.createRange();
    if (h1) h1Range.selectNodeContents(h1);
    const widgetImg = document.querySelector<HTMLImageElement>(".shots img.widget");
    // How it works: the two arrows (the diagram's own paths, not the marker's) and the four labels beside them.
    const svgText = (text: string) =>
      box([...document.querySelectorAll(".how .diagram text")].find((t) => t.textContent?.trim() === text) ?? null);
    const arrows = [...document.querySelectorAll(".how .diagram > path.line")].map((el) => {
      const r = el.getBoundingClientRect();
      return { x: r.left + r.width / 2, w: r.width, h: r.height };
    });
    return {
      scrollWidth: doc.scrollWidth,
      clientWidth: doc.clientWidth,
      heroCopy: box(document.querySelector(".hero-copy")),
      h1: box(document.querySelector(".hero h1")),
      cta: box(cta),
      webApp: box(document.querySelector("#web-app-link")),
      demo: box(document.querySelector(".demo video:not([hidden]), .demo .screen")),
      demoFigure: box(document.querySelector(".demo")),
      shots: all(".shots > figure"),
      shotMedia: all(".shots > figure img"),
      captions: all(".shots .caption"),
      credit: box(document.querySelector(".shots .credit")),
      points: all(".points > li"),
      howTitle: box(document.querySelector("#how-title")),
      howLead: box(document.querySelector(".how-lead")),
      diagram: box(document.querySelector(".how .diagram")),
      appIcon: box(document.querySelector(".hero .app-icon")),
      h1Text: h1 ? box(h1Range) : null,
      widget: box(widgetImg),
      widgetNatural: widgetImg?.naturalWidth ?? 0,
      widgetCaption: box(document.querySelector(".widget-slot figcaption")),
      widgetCaptionText: box(document.querySelector(".widget-slot .caption")),
      diagramTexts: [...document.querySelectorAll(".how .diagram text")].map((t) => ({
        text: t.textContent?.trim() ?? "",
        box: box(t),
      })),
      connectRects: document.querySelector("#connect-link")?.getClientRects().length ?? -1,
      arrows,
      labels: {
        study: svgText("study"),
        api: svgText("over the API"),
        quiz: svgText("add cards, quiz"),
        mcp: svgText("over MCP"),
      },
      broken,
      clipped,
    };
  });
}

/** Loads every lazy image: scroll to the end and back, then wait for the images. */
async function loadAll(page: Page) {
  await page.evaluate(async () => {
    for (let y = 0; y < document.body.scrollHeight; y += innerHeight / 2) {
      scrollTo(0, y);
      await new Promise((resolve) => requestAnimationFrame(resolve));
    }
    scrollTo(0, 0);
    await Promise.all(
      [...document.images].map((img) =>
        img.complete ? null : new Promise((done) => (img.onload = img.onerror = done)),
      ),
    );
    await document.fonts.ready;
  });
}

/** Off-site requests answer 204 locally; a click on an off-site link never leaves the page (nothing opens on the Mac). */
async function stayHome(context: BrowserContext) {
  await context.route(
    (url) => url.hostname !== "127.0.0.1" && !toPostHog(url),
    (route) => route.fulfill({ status: 204 }),
  );
  await context.addInitScript(() =>
    window.addEventListener(
      "click",
      (event) => {
        const link = event.target instanceof Element && event.target.closest("a[href]");
        if (link && new URL((link as HTMLAnchorElement).href).origin !== location.origin) event.preventDefault();
      },
      true,
    ),
  );
}

const near = (a: number, b: number, tolerance = 1.5) => Math.abs(a - b) <= tolerance;

for (const size of SIZES)
  test.describe(`${size.width}${size.phone ? " phone" : ""}`, () => {
    const viewport = { width: size.width, height: size.height };
    if (size.phone) test.use({ viewport, isMobile: true, hasTouch: true, deviceScaleFactor: 3 });
    else test.use({ viewport });
    for (const [state, url] of Object.entries(STATES))
      for (const scheme of ["light", "dark"] as const)
        test(`landingLayout_${state}_${size.width}_${scheme}`, async ({ page, context, browserName, problems }) => {
          test.skip(!url, `the ${state} API is not set: run through scripts/web-e2e.sh`);
          await stayHome(context);
          await page.emulateMedia({ colorScheme: scheme });
          await page.goto(`${url}/`);
          await loadAll(page);
          const m = await measure(page);

          if (SHOTS) {
            const dir = join(SHOTS, browserName);
            mkdirSync(dir, { recursive: true });
            await page.mouse.move(0, 0);
            // WebKit's full-page capture injects a <style> the site's CSP refuses (a console line and a CSP report):
            // only those, logged during the capture, are dropped; every other error still fails the test.
            const before = { console: problems.console.length, csp: problems.csp.length };
            await page.screenshot({
              path: join(dir, `landing-${size.width}-${scheme}-${state}.png`),
              fullPage: true,
              caret: "initial",
            });
            await page.waitForTimeout(300); // the CSP report comes through the console, a beat later
            const consoleLines = problems.console.splice(before.console);
            problems.console.push(...consoleLines.filter((line) => !/^Refused to apply a stylesheet/.test(line)));
            const cspLines = problems.csp.splice(before.csp);
            problems.csp.push(...cspLines.filter((line) => line !== "style-src-elem blocked inline on /"));
          }

          // Store state: exactly the expected action, the browser link always.
          await expect(page.locator("#app-store-link")).toHaveCount(state === "appstore" ? 1 : 0);
          await expect(page.locator("#testflight-link")).toHaveCount(state === "testflight" ? 1 : 0);
          if (state === "testflight")
            await expect(page.locator("#testflight-link")).toHaveAttribute("href", TESTFLIGHT);
          if (state === "none")
            await expect(page.locator(".store-soon").first()).toHaveText("Coming soon to the App Store");
          await expect(page.locator("#web-app-link")).toHaveAttribute("href", "/app/");
          await expect(page.locator("#osm-credit-link")).toHaveAttribute(
            "href",
            "https://www.openstreetmap.org/copyright",
          );

          // No horizontal overflow, nothing clipped, every image loaded.
          expect(m.scrollWidth, "horizontal overflow").toBeLessThanOrEqual(m.clientWidth);
          expect(m.clipped, "clipped elements").toEqual([]);
          expect(m.broken, "broken images").toEqual([]);
          expect(m.shots).toHaveLength(3);
          expect(m.points).toHaveLength(3);
          expect(m.clientWidth, "the page laid out at the device width").toBe(size.width);

          // The widget: drawn, loaded, at its size (Chromium once collapsed it to 0x0 at phone width).
          const widgetBox = m.widget;
          expect(widgetBox, "the widget image has a box").not.toBeNull();
          expect(m.widgetNatural, "the widget image loaded").toBeGreaterThan(0);
          if (size.width < 960) {
            expect(widgetBox!.w, `widget width ${widgetBox!.w}`).toBeGreaterThanOrEqual(160);
            expect(widgetBox!.h, `widget height ${widgetBox!.h}`).toBeGreaterThanOrEqual(160);
          } else {
            expect(near(widgetBox!.w, COLUMN, 1), `widget width ${widgetBox!.w} vs ${COLUMN}`).toBe(true);
            expect(near(widgetBox!.h, COLUMN, 1), `widget height ${widgetBox!.h} vs ${COLUMN}`).toBe(true);
          }

          // "How to connect" never wraps.
          expect(m.connectRects, "#connect-link on one line").toBe(1);

          // How it works: each arrow's labels on its outer side, the two groups well apart.
          expect(m.arrows, "two arrows").toHaveLength(2);
          const [leftArrow, rightArrow] = [...m.arrows].sort((a, b) => a.x - b.x);
          const { study, api, quiz, mcp } = m.labels;
          for (const [name, label] of Object.entries(m.labels)) expect(label, `diagram label ${name}`).not.toBeNull();
          const leftGroupRight = Math.max(study!.right, api!.right);
          const rightGroupLeft = Math.min(quiz!.x, mcp!.x);
          expect(api!.right, "'over the API' left of its arrow").toBeLessThan(leftArrow.x);
          expect(study!.right, "'study' left of its arrow").toBeLessThan(leftArrow.x);
          expect(leftArrow.x).toBeLessThan(rightArrow.x);
          expect(mcp!.x, "'over MCP' right of its arrow").toBeGreaterThan(rightArrow.x);
          expect(quiz!.x, "'add cards, quiz' right of its arrow").toBeGreaterThan(rightArrow.x);
          expect(rightGroupLeft - leftGroupRight, "gap between the label groups").toBeGreaterThanOrEqual(40);
          // Every diagram text fully inside the SVG's own box (nothing clipped at its edges).
          const svg = m.diagram!;
          const outside = m.diagramTexts
            .filter(
              ({ box: b }) =>
                !b ||
                b.x < svg.x - 0.5 ||
                b.right > svg.right + 0.5 ||
                b.y < svg.y - 0.5 ||
                b.bottom > svg.bottom + 0.5,
            )
            .map(
              ({ text, box: b }) =>
                `${text} ${b ? `[${b.x}, ${b.right}] x [${b.y}, ${b.bottom}]` : "no box"} vs svg [${svg.x}, ${svg.right}]`,
            );
          expect(m.diagramTexts.length, "diagram texts").toBeGreaterThanOrEqual(10);
          expect(outside, "diagram texts outside the SVG").toEqual([]);

          if (size.phone) {
            // One centred column: icon, title ink, widget and its caption on the viewport's centre line.
            const mid = m.clientWidth / 2;
            const centre = (b: Box | null) => (b ? b.x + b.w / 2 : NaN);
            for (const [name, b] of [
              ["app icon", m.appIcon],
              ["h1 text", m.h1Text],
              ["widget", m.widget],
              ["widget caption", m.widgetCaption],
              ["widget caption text", m.widgetCaptionText],
            ] as const)
              expect(near(centre(b), mid, 1), `${name} centre ${centre(b)} vs ${mid}`).toBe(true);
          }

          const [person, metro, widget] = m.shots as Box[];
          const captions = m.captions as Box[];
          const points = m.points as Box[];
          if (size.width >= 960) {
            // One 960 frame, centred.
            const left = (m.clientWidth - 960) / 2;
            expect(near(person.x, left), `frame left ${person.x} vs ${left}`).toBe(true);
            expect(near(widget.right, left + 960), `frame right ${widget.right}`).toBe(true);
            const column = COLUMN;
            // Hero: copy over columns 1-2, demo phone in column 3, both (with the action) in the first 900 px.
            const copy = m.heroCopy!;
            const demo = m.demoFigure!;
            expect(near(copy.x, left)).toBe(true);
            expect(near(demo.x, left + 2 * (column + 56)), `demo x ${demo.x}`).toBe(true);
            expect(near(demo.w, column), `demo width ${demo.w}`).toBe(true);
            expect(demo.bottom, "demo phone in the first screen").toBeLessThanOrEqual(size.height);
            expect(copy.bottom, "hero copy in the first screen").toBeLessThanOrEqual(size.height);
            expect(m.cta!.bottom, "CTA in the first screen").toBeLessThanOrEqual(size.height);
            expect(m.webApp!.bottom).toBeLessThanOrEqual(size.height);
            // The copy centred vertically on the phone.
            expect(near(copy.y + copy.h / 2, demo.y + demo.h / 2, 3), "copy centred on the phone").toBe(true);
            // The action row: the browser link beside the CTA.
            expect(m.webApp!.x).toBeGreaterThan(m.cta!.right);
            expect(
              near(m.webApp!.y + m.webApp!.h / 2, m.cta!.y + m.cta!.h / 2, 4),
              "CTA and browser link on one row",
            ).toBe(true);
            // Gallery: three across at the column width, captions on one baseline.
            for (const [i, shot] of [person, metro, widget].entries()) {
              expect(near(shot.x, left + i * (column + 56)), `shot ${i} x ${shot.x}`).toBe(true);
              expect(near(shot.w, column), `shot ${i} width ${shot.w}`).toBe(true);
            }
            const media = m.shotMedia as Box[];
            expect(near(media[2].bottom, media[0].bottom), "widget on the phones' bottom line").toBe(true);
            expect(near(media[0].bottom, media[1].bottom)).toBe(true);
            expect(captions.map((c) => Math.round(c.bottom))).toEqual(Array(3).fill(Math.round(captions[0].bottom)));
            for (const caption of captions) expect(caption.h, "one-line caption").toBeLessThan(26);
            // Feature lines three across.
            for (const [i, point] of points.entries()) {
              expect(near(point.x, left + i * (column + 56)), `line ${i} x ${point.x}`).toBe(true);
              expect(near(point.y, points[0].y)).toBe(true);
            }
            // How it works: heading + lead in column 1, the diagram on columns 2-3, tops aligned.
            expect(near(m.howTitle!.x, left)).toBe(true);
            expect(m.howLead, "the How it works lead line").not.toBeNull();
            expect(m.diagram!.x).toBeGreaterThanOrEqual(left + column + 56 - 1);
            const centre = left + column + 56 + (2 * column + 56) / 2;
            expect(near(m.diagram!.x + m.diagram!.w / 2, centre, 2), "diagram centred on columns 2-3").toBe(true);
            expect(near(m.diagram!.y, m.howTitle!.y, 3), "diagram top on the heading's").toBe(true);
          } else {
            // One centred column: copy, then the phone; person and metro side by side, the widget under them.
            expect(m.demoFigure!.y).toBeGreaterThanOrEqual(m.heroCopy!.bottom);
            expect(near(m.demoFigure!.x + m.demoFigure!.w / 2, m.clientWidth / 2, 2)).toBe(true);
            expect(near(person.y, metro.y)).toBe(true);
            expect(metro.x).toBeGreaterThan(person.right);
            expect(widget.y).toBeGreaterThan(Math.max(person.bottom, metro.bottom) - 1);
            expect(near(captions[0].bottom, captions[1].bottom), "person and metro captions on one line").toBe(true);
            expect(captions[2].h, "widget caption on one line").toBeLessThan(22);
            for (let i = 1; i < 3; i++) expect(points[i].y).toBeGreaterThanOrEqual(points[i - 1].bottom);
            expect(m.howLead, "no lead line below 960").toBeNull();
            if (size.width === 768) expect(m.heroCopy!.w).toBeLessThanOrEqual(640.5);
            // The CTA reachable: scrolled to, visible, in the viewport.
            const cta = page.locator("#app-store-link, #testflight-link").or(page.locator(".store-soon").first());
            await cta.first().scrollIntoViewIfNeeded();
            await expect(cta.first()).toBeInViewport();
            await expect(page.locator("#web-app-link")).toBeInViewport();
          }
        });
  });

// The named click events through analytics.js's allow-list (spec 043 decision 5, plus testflight_clicked).
test.describe("landing click events", () => {
  test.skip(!BETA || !ANALYTICS, "E2E_BETA_URL / E2E_ANALYTICS_URL not set: run through scripts/web-e2e.sh");

  async function setUp(context: BrowserContext): Promise<Sent[]> {
    const sent = await interceptPostHog(context);
    await stayHome(context);
    return sent;
  }
  async function arrives(sent: Sent[], name: string) {
    await expect
      .poll(() => events(sent).some((event) => event.event === name), { timeout: 20_000, message: name })
      .toBe(true);
  }

  for (const size of [SIZES[1], SIZES[5]])
    test(`landingClicks_testflight_${size.width}: testflight_clicked, OSM credit autocapture, web_app_opened`, async ({
      page,
      context,
    }) => {
      const sent = await setUp(context);
      await page.setViewportSize(size);
      await page.goto(`${BETA}/`);
      await arrives(sent, "$pageview");

      const beta = page.locator("#testflight-link");
      await expect(beta).toHaveAttribute("data-attr", "testflight_clicked");
      await beta.click();
      await expect(page).toHaveURL(`${BETA}/`); // stays (stayHome)
      await arrives(sent, "testflight_clicked");

      await page.locator("#osm-credit-link").click();
      await expect(page).toHaveURL(`${BETA}/`);
      await expect
        .poll(() => events(sent).some((e) => e.event === "$autocapture" && /OpenStreetMap/.test(JSON.stringify(e))), {
          timeout: 20_000,
          message: "OSM credit $autocapture",
        })
        .toBe(true);

      const web = page.locator("#web-app-link");
      await expect(web).toHaveAttribute("data-attr", "web_app_opened");
      await web.click();
      await expect(page).toHaveURL(/\/app\/?/);
      await arrives(sent, "web_app_opened");
      for (const name of ["testflight_clicked", "web_app_opened"])
        expect(
          events(sent).filter((e) => e.event === name),
          name,
        ).toHaveLength(1);
    });

  test("landingClicks_appstore_1280: app_store_clicked from the hero row", async ({ page, context }) => {
    const sent = await setUp(context);
    await page.setViewportSize(SIZES[5]);
    await page.goto(`${ANALYTICS}/`);
    await arrives(sent, "$pageview");
    const badge = page.locator("#app-store-link");
    await expect(badge).toHaveAttribute("data-attr", "app_store_clicked");
    await expect(badge).toBeInViewport();
    await badge.click();
    await expect(page).toHaveURL(`${ANALYTICS}/`);
    await arrives(sent, "app_store_clicked");
  });
});
