import type { BrowserContext, Page, TestInfo } from "@playwright/test";
import { addNote, BASE, expect, newUser, test, useFakeIdentity } from "./helpers";
import { events, ingestion, interceptPostHog, POSTHOG, toPostHog, type PostHogEvent, type Sent } from "./posthog";

// Spec 043 ACs 10–15: the site funnel in real browsers. scripts/web-e2e.sh's `analytics` API has
// LA_CARTE_POSTHOG_KEY=phc_test, host https://posthog.invalid, a fake App Store URL and a placeholder support email;
// the main API has no key. Every PostHog request is intercepted (posthog.ts) and every off-site page is a local stub,
// so nothing leaves the Mac. helpers.ts's guard fails any test with a CSP violation or a console error.

const ANALYTICS = process.env.E2E_ANALYTICS_URL ?? "";
const ORIGIN = ANALYTICS && new URL(ANALYTICS).origin;
const COOKIELESS = "$posthog_cookieless";

/** Decision 5: each named event and the only custom properties it may carry (besides `app`). */
const NAMED: Record<string, string[]> = {
  app_store_clicked: [],
  web_app_opened: [],
  connect_clicked: ["placement"],
  connect_client_chosen: ["client", "setup"],
  connector_copied: ["client", "what", "setup"],
  connector_opened: ["client", "setup"],
  connect_page_shared: ["client", "setup"],
  web_signed_in: [],
};
const KEPT = new Set(["$pageview", "$autocapture", ...Object.keys(NAMED)]);
/** Properties posthog-js itself adds without a `$`. */
const LIBRARY = new Set(["token", "distinct_id", "title"]);

/** The fake App Store URL scripts/web-e2e.sh gives the APIs. Never apps.apple.com / itms-apps: macOS hands those to
 *  the App Store app. */
const STORE = "https://example.invalid/app-store";

/** Interception, plus: a click on any link that leaves the site (App Store badge, claude.ai, chatgpt.com, app
 *  schemes, mailto) never leaves the page: an init-script listener cancels its default action before the page's own
 *  listeners run (posthog-js still sees the click), so no test opens another app on the Mac. Belt and braces: any
 *  off-site request that still happens answers 204 locally. */
async function setUp(context: BrowserContext): Promise<Sent[]> {
  const sent = await interceptPostHog(context);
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
  return sent;
}

const named = (sent: Sent[], name: string) => events(sent).filter((event) => event.event === name);
const time = (event: PostHogEvent) => Date.parse(event.timestamp ?? event.properties.$time);

/** Waits for `name` (optionally with `props`) to arrive. */
async function arrives(sent: Sent[], name: string, props: Record<string, string> = {}) {
  const match = (event: PostHogEvent) =>
    event.event === name && Object.entries(props).every(([key, value]) => event.properties[key] === value);
  await expect
    .poll(() => events(sent).some(match), { timeout: 20_000, message: `${name} ${JSON.stringify(props)}` })
    .toBe(true);
}

/** The checks every funnel test ends with: allowed events and properties, cookieless id, ingestion only, no leak,
 *  no device storage. `secrets` are page-specific strings (the MCP URL, card text…). */
async function checkAll(page: Page, context: BrowserContext, sent: Sent[], testInfo: TestInfo, secrets: string[] = []) {
  await page.waitForTimeout(4_000); // one more batch window: anything still queued goes out too
  const all = events(sent);
  await testInfo.attach("posthog-requests.json", {
    body: JSON.stringify(
      sent.map((request) => ({ url: request.url, body: request.body.slice(0, 50_000) })),
      null,
      2,
    ),
    contentType: "application/json",
  });
  console.log(
    `043 ${testInfo.title} [${testInfo.project.name}]: ${sent.length} requests, events ` +
      JSON.stringify(all.map((event) => [event.event, event.properties.$pathname, pick(event)])),
  );
  expect(all.length).toBeGreaterThan(0);

  for (const request of sent) {
    expect(new URL(request.url).origin).toBe(POSTHOG);
    expect(new URL(request.url).pathname, "only event ingestion").toMatch(ingestion);
    const text = request.body;
    const lower = text.toLowerCase();
    for (const secret of [
      "/mcp",
      "LA_CARTE_TOKEN",
      "claude.ai/",
      "chatgpt.com",
      "vscode:",
      "apps.apple.com",
      "example.invalid",
      ...secrets,
    ])
      expect(lower, `${secret} sent to ${request.url}`).not.toContain(secret.toLowerCase());
    expect(text, "a #phone / #computer fragment").not.toMatch(/#(phone|computer)/);
    expect(text, "a query on a site URL").not.toMatch(new RegExp(`${ORIGIN.replaceAll(".", "\\.")}[^"]*\\?`));
    expect(text, "an email address").not.toMatch(/[\w.+-]+@[\w-]+\.[a-z]{2,}/i);
  }

  for (const event of all) {
    // /app keeps 036's $web_vitals (036 decision 5); the site drops it (043 decision 4).
    const appVitals = event.event === "$web_vitals" && String(event.properties.$pathname).startsWith("/app/");
    if (!appVitals) expect(KEPT, `event ${event.event} on ${event.properties.$pathname}`).toContain(event.event);
    expect(event.properties.app).toBe("la-carte");
    expect(event.properties.distinct_id, `${event.event}'s distinct_id`).toBe(COOKIELESS);
    expect(event.properties.$external_click_url).toBeUndefined();
    for (const value of Object.values(event.properties))
      if (typeof value === "string" && /^https?:\/\//.test(value) && value.startsWith(ORIGIN))
        expect(value, "site URLs are origin + path").not.toMatch(/[?#]/);
    if (event.event in NAMED) expect(Object.keys(pick(event)).sort()).toEqual([...NAMED[event.event]!].sort());
  }

  await checkStorage(page, context, ORIGIN);
}

/** The custom (non-`$`, non-library) properties of an event, minus `app`. */
function pick(event: PostHogEvent): Record<string, unknown> {
  return Object.fromEntries(
    Object.entries(event.properties as Record<string, unknown>).filter(
      ([key]) => !key.startsWith("$") && !LIBRARY.has(key) && key !== "app",
    ),
  );
}

/** AC 14: no cookie but `lc_web`, no ph_/posthog key in local/session storage, no IndexedDB database. Read on the
 *  site's origin in the same tab (session storage is per tab). A page already on the origin is read in place: leaving
 *  it while posthog-js gzips a batch makes WebKit throw "Cannot load blob:… due to access control checks" (an uncaught
 *  posthog-js rejection, CI 47547091973). Only a test that ended off-site (a stub, no posthog) moves to a static file. */
async function checkStorage(page: Page, context: BrowserContext, origin: string) {
  if (new URL(page.url()).origin !== origin) await page.goto(`${origin}/site/site.css`);
  const cookies = (await context.cookies()).map((cookie) => cookie.name);
  for (const name of cookies) expect(name, "cookie").toBe("lc_web");
  const stored = await page.evaluate(async () => ({
    keys: [
      ...Object.keys(localStorage).map((key) => `local:${key}`),
      ...Object.keys(sessionStorage).map((key) => `session:${key}`),
    ],
    databases: (await indexedDB.databases()).map((db) => db.name),
  }));
  for (const key of stored.keys) expect(key).not.toMatch(/^(local|session):(ph_|__ph)|posthog/i);
  expect(stored.databases, "IndexedDB databases").toEqual([]);
}

test.describe("key set", () => {
  test.skip(!ANALYTICS, "E2E_ANALYTICS_URL is not set: run through scripts/web-e2e.sh");

  test("siteFunnel_landingAppStore: $pageview of / and app_store_clicked (AC 10, 13, 14)", async ({
    page,
    context,
  }, testInfo) => {
    const sent = await setUp(context);
    await page.goto(`${ANALYTICS}/`);
    await arrives(sent, "$pageview", { $pathname: "/" });
    const view = named(sent, "$pageview").find((event) => event.properties.$pathname === "/");
    expect(view.properties.$current_url).toBe(`${ORIGIN}/`);
    expect(view.properties.app).toBe("la-carte");

    const badge = page.locator("#app-store-link");
    await expect(badge).toHaveAttribute("data-attr", "app_store_clicked");
    await expect(badge).toHaveAttribute("href", STORE); // never click a real store link
    await badge.click();
    await expect(page).toHaveURL(`${ANALYTICS}/`); // the click never leaves the page (setUp)
    await arrives(sent, "app_store_clicked");
    expect(named(sent, "app_store_clicked")).toHaveLength(1);
    await checkAll(page, context, sent, testInfo);
  });

  test("siteFunnel_connectClaude: connect_clicked → tile → copy → Add to Claude, in order (AC 11, 13, 14)", async ({
    page,
    context,
    browserName,
  }, testInfo) => {
    if (browserName === "chromium") await context.grantPermissions(["clipboard-read", "clipboard-write"]);
    const sent = await setUp(context);
    await page.goto(`${ANALYTICS}/`);
    await arrives(sent, "$pageview", { $pathname: "/" });
    await page.locator("#connect-link").click();
    await expect(page).toHaveURL(`${ANALYTICS}/connect`);
    await page.locator("#tile-claude").click();
    await expect(page).toHaveURL(`${ANALYTICS}/connect/claude#computer`);
    const mcp = (await page.locator("#claude-url").textContent()) ?? "";
    expect(mcp).toMatch(/\/mcp$/);
    await page.locator('button.copy[data-copy="claude-url"]').click();
    await page.locator("#claude-add-link").click(); // stays on the page (setUp)
    await arrives(sent, "connector_opened", { client: "claude" });
    await arrives(sent, "$pageview", { $pathname: "/connect/claude" });

    // The funnel steps, in the order they happened (each event's own timestamp: batches may arrive out of order).
    const steps = events(sent)
      .filter((event) => event.event !== "$autocapture")
      .sort((a, b) => time(a) - time(b))
      .map((event) =>
        event.event === "$pageview"
          ? `$pageview ${event.properties.$pathname}`
          : `${event.event} ${JSON.stringify(pick(event))}`,
      );
    expect(steps).toEqual([
      "$pageview /",
      'connect_clicked {"placement":"features"}',
      "$pageview /connect",
      'connect_client_chosen {"client":"claude","setup":"computer"}',
      "$pageview /connect/claude",
      'connector_copied {"client":"claude","what":"url","setup":"computer"}',
      'connector_opened {"client":"claude","setup":"computer"}',
    ]);
    await checkAll(page, context, sent, testInfo, [mcp]);
  });

  test("siteFunnel_webSignIn: web_app_opened, $pageview /app/, web_signed_in, no card text (AC 12, 13, 14)", async ({
    page,
    context,
  }, testInfo) => {
    const sent = await setUp(context);
    const user = await newUser(ANALYTICS);
    const FRONT = "PANGOLINFRONT4";
    const BACK = "PANGOLINBACK4";
    await addNote(user, "basic", { front: FRONT, back: BACK }, [{ prompt: ["front"] }]);
    await useFakeIdentity(context, user);

    await page.goto(`${ANALYTICS}/`);
    await page.locator("#web-app-link").click();
    await expect(page).toHaveURL(`${ANALYTICS}/app/`);
    await page.getByTestId("signIn.google").click();
    await page.waitForURL(`${ANALYTICS}/app/`);
    await expect(page.getByTestId("study.front")).toHaveText(FRONT);
    await page.keyboard.press("Space");
    await expect(page.getByTestId("study.back")).toHaveText(BACK);

    await arrives(sent, "web_app_opened");
    await arrives(sent, "$pageview", { $pathname: "/app/" });
    await arrives(sent, "web_signed_in");
    expect(named(sent, "web_signed_in"), "one web_signed_in per sign-in").toHaveLength(1);
    await checkAll(page, context, sent, testInfo, [FRONT, BACK, user.email, user.token, user.access]);
  });

  test("siteFunnel_privacySupport: mailto links send no email, no cookie or storage (AC 13, 14)", async ({
    page,
    context,
  }, testInfo) => {
    const sent = await setUp(context);
    for (const path of ["/privacy", "/support"]) {
      await page.goto(`${ANALYTICS}${path}`);
      const mail = page.locator('a[href^="mailto:"]').first();
      await expect(mail).toHaveClass(/ph-no-capture/);
      await mail.click();
      await arrives(sent, "$pageview", { $pathname: path });
    }
    await page.locator("#footer-connect").click();
    await arrives(sent, "connect_clicked", { placement: "footer" });
    await checkAll(page, context, sent, testInfo);
  });

  // AC 13: every Copy / Share / primary control, both setups.
  for (const path of ["/connect", "/connect/claude", "/connect/chatgpt", "/connect/claude-code"]) {
    for (const setup of ["phone", "computer"] as const) {
      test(`siteFunnel_controls ${path}#${setup}: named events, no leak (AC 13, 14)`, async ({
        page,
        context,
        browserName,
      }, testInfo) => {
        if (browserName === "chromium") await context.grantPermissions(["clipboard-read", "clipboard-write"]);
        const sent = await setUp(context);
        const url = `${ANALYTICS}${path}#${setup}`;
        const open = async () => {
          await page.goto(url);
          await page.evaluate(() => document.querySelectorAll("details").forEach((details) => (details.open = true)));
        };
        await open();
        const mcp = (await page.content()).match(/https?:\/\/[^\s"<>]+\/mcp\b/)?.[0] ?? "";
        expect(mcp, "the page shows its MCP URL").not.toBe("");
        const controls = page.locator(`.setup-${setup} [data-attr]`);
        const count = await controls.count();
        const clicked: { attr: string; data: Record<string, string> }[] = [];
        for (let index = 0; index < count; index++) {
          await open();
          const control = controls.nth(index);
          if (!(await control.isVisible())) continue;
          const info = await control.evaluate((element) => ({
            attr: (element as HTMLElement).dataset.attr ?? "",
            data: Object.fromEntries(
              ["client", "what", "setup", "placement"]
                .filter((key) => (element as HTMLElement).dataset[key])
                .map((key) => [key, (element as HTMLElement).dataset[key]!]),
            ),
          }));
          if (info.attr === "connect_clicked") continue; // footer link: covered by the landing and privacy tests
          const before = named(sent, info.attr).length;
          await control.click(); // an off-site link stays on the page (setUp)
          await expect
            .poll(() => named(sent, info.attr).length, { timeout: 20_000, message: `${info.attr} sent` })
            .toBeGreaterThan(before);
          expect(pick(named(sent, info.attr).at(-1))).toEqual(info.data);
          clicked.push(info);
        }
        console.log(`043 controls ${path}#${setup} [${testInfo.project.name}]: ${JSON.stringify(clicked)}`);
        expect(clicked.length, "controls clicked").toBeGreaterThan(0);
        await checkAll(page, context, sent, testInfo, [mcp]);
      });
    }
  }
});

test("siteFunnel_keyUnset: no PostHog host, no /site/vendor/ or /site/analytics.js request (AC 15)", async ({
  page,
  context,
  browserName,
}) => {
  if (browserName === "chromium") await context.grantPermissions(["clipboard-read", "clipboard-write"]);
  const sent = await setUp(context);
  const requested: string[] = [];
  context.on("request", (request) => requested.push(request.url()));
  for (const path of ["/", "/privacy", "/support", "/connect", "/connect/claude"]) {
    await page.goto(`${BASE}${path}`);
    expect(await page.locator("script").evaluateAll((all) => all.map((s) => s.getAttribute("src")))).not.toContain(
      "/site/analytics.js",
    );
  }
  await page.goto(`${BASE}/`);
  await expect(page.locator("#app-store-link")).toHaveAttribute("href", STORE); // never click a real store link
  await page.locator("#app-store-link").click();
  await expect(page).toHaveURL(`${BASE}/`); // the click never leaves the page (setUp)
  await page.goto(`${BASE}/connect`);
  await page.locator("#tile-claude").click();
  await expect(page).toHaveURL(`${BASE}/connect/claude#computer`);
  await page.locator('button.copy[data-copy="claude-url"]').click();
  await page.waitForTimeout(4_000);

  expect(sent, "requests to a PostHog host").toEqual([]);
  const ours = requested.filter((url) => new URL(url).origin === new URL(BASE).origin);
  expect(ours.filter((url) => /\/site\/(vendor\/|analytics\.js)/.test(url))).toEqual([]);
  expect(requested.filter((url) => /posthog/i.test(url))).toEqual([]);
  await checkStorage(page, context, new URL(BASE).origin);
});
