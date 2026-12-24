import type { BrowserContext, Page, Request } from "@playwright/test";
import { gunzipSync } from "node:zlib";
import { addNote, BASE, expect, newUser, signIn, test } from "./helpers";

// Spec 036 ACs 16 and 17 in a real browser. scripts/web-e2e.sh starts an `analytics` API with
// LA_CARTE_POSTHOG_KEY=phc_test and LA_CARTE_POSTHOG_HOST=https://posthog.invalid (E2E_ANALYTICS_URL); the main API
// has no key. Every request to the PostHog host is intercepted here and answered 200, so nothing leaves the Mac.
// helpers.ts's automatic guard fails any test with a CSP violation or console error.

const ANALYTICS = process.env.E2E_ANALYTICS_URL ?? "";
const POSTHOG = "https://posthog.invalid";
const toPostHog = (url: URL) => /posthog/i.test(url.hostname);
/** posthog-js's event endpoints. Anything else (`/flags`, `/decide`, `/array/<key>/config`, surveys…) is a request
 *  that bypasses `before_send` (review of 036: `/flags` carried the initial URL), so none may be sent. */
const ingestion = /^\/(e|i\/v0\/e|batch|s)\/?$/;

// Sentinels: the deck's card text, the search query and the edited text. None may reach PostHog.
const FRONT = "ZEBRAFRONT7";
const BACK = "ZEBRABACK7";
const QUERY = "QUOKKA9";
const EDITED = "OKAPIEDIT3";

interface Sent {
  url: string;
  body: string;
}

/** The body posthog-js sent: plain JSON, gzip (`compression=gzip-js`) or a base64 `data=` form. */
function decode(request: Request): string {
  const raw = request.postDataBuffer();
  if (!raw) return "";
  const compression = new URL(request.url()).searchParams.get("compression");
  if (compression === "gzip-js" || (raw[0] === 0x1f && raw[1] === 0x8b)) return gunzipSync(raw).toString("utf8");
  const text = raw.toString("utf8");
  if (compression === "base64" || text.startsWith("data=")) {
    const data = new URLSearchParams(text).get("data") ?? "";
    return Buffer.from(data, "base64").toString("utf8");
  }
  return text;
}

/** Every event object (`{event, properties}`) in a decoded body, however batched. */
// eslint-disable-next-line @typescript-eslint/no-explicit-any
function eventsIn(body: string): any[] {
  let parsed: unknown;
  try {
    parsed = JSON.parse(body);
  } catch {
    return [];
  }
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  const found: any[] = [];
  const walk = (value: unknown) => {
    if (Array.isArray(value)) value.forEach(walk);
    else if (value && typeof value === "object") {
      if ("event" in value && "properties" in value) found.push(value);
      else Object.values(value).forEach(walk);
    }
  };
  walk(parsed);
  return found;
}

/** Intercepts every request to a PostHog-like host in `context`, answers 200 and records it. posthog-js drops every
 *  event of an automated browser (`navigator.webdriver`, its bot filter), so the context hides that flag: a test-only
 *  change that lets the real capture path run. */
async function interceptPostHog(context: BrowserContext): Promise<Sent[]> {
  const sent: Sent[] = [];
  await context.addInitScript(() => Object.defineProperty(Navigator.prototype, "webdriver", { get: () => false }));
  await context.route(
    (url) => toPostHog(url),
    async (route) => {
      sent.push({ url: route.request().url(), body: decode(route.request()) });
      await route.fulfill({
        status: 200,
        contentType: "application/json",
        headers: { "Access-Control-Allow-Origin": "*" },
        body: '{"status":1}',
      });
    },
  );
  return sent;
}

/** Every JS file the page loaded from the app's assets. */
function recordScripts(page: Page): string[] {
  const scripts: string[] = [];
  page.on("request", (request) => {
    const url = new URL(request.url());
    if (url.pathname.startsWith("/app/assets/") && url.pathname.endsWith(".js")) scripts.push(url.pathname);
  });
  return scripts;
}

async function storageKeys(page: Page): Promise<string[]> {
  return page.evaluate(() => [
    ...Object.keys(localStorage).map((key) => `local:${key}`),
    ...Object.keys(sessionStorage).map((key) => `session:${key}`),
  ]);
}

test("analytics_on: page views with route templates only, no card text, no query, no cookie or storage (AC 16)", async ({
  page,
  context,
}, testInfo) => {
  test.skip(!ANALYTICS, "E2E_ANALYTICS_URL is not set: run through scripts/web-e2e.sh");
  const config = await (await fetch(`${ANALYTICS}/analytics/config`)).json();
  expect(config).toEqual({ posthog: { key: "phc_test", host: POSTHOG } });

  const sent = await interceptPostHog(context);
  const scripts = recordScripts(page);
  const user = await newUser(ANALYTICS);
  const studied = await addNote(user, "basic", { front: FRONT, back: BACK }, [{ prompt: ["front"] }]);
  const edited = await addNote(user, "basic", { front: `${QUERY} word`, back: "answer" }, [{ prompt: ["front"] }]);
  const ids = [studied.id, edited.id, ...[...studied.cards, ...edited.cards].map((card: { id: string }) => card.id)];

  // Open /app (sign-in goes through /app/callback?code=…), study one card.
  await signIn(page, user);
  const csp = (await page.request.get(`${ANALYTICS}/app/`)).headers()["content-security-policy"];
  expect(csp).toContain(`connect-src 'self' ${POSTHOG}`);
  await expect(page.getByTestId("study.front")).toHaveText(FRONT);
  await page.keyboard.press("Space");
  await expect(page.getByTestId("study.back")).toHaveText(BACK);
  await page.getByTestId("study.rate.good").click();

  // Search, open the result, edit and save it.
  await page.keyboard.press("d");
  await expect(page).toHaveURL(/\/app\/cards$/);
  await page.getByTestId("deck.search").fill(QUERY);
  await expect(page.getByTestId(`deck.row.${edited.id}`)).toBeVisible();
  await expect(page.getByTestId(`deck.row.${studied.id}`)).toHaveCount(0);
  await page.getByTestId(`deck.row.${edited.id}`).click();
  await expect(page).toHaveURL(new RegExp(`/app/cards/${edited.id}$`));
  await page.getByTestId("editor.back").fill(EDITED);
  // Wait for the save itself, not for the editor to close: the desktop layout (≥ 1024 px, Playwright's Desktop
  // Chrome/Safari are 1280 wide) keeps the saved note open (034 AC 54); the phone layout closes it (AC 30).
  const saved = page.waitForResponse(
    (response) => response.request().method() === "PATCH" && response.url().endsWith(`/notes/${edited.id}`),
  );
  await page.getByTestId("editor.save").click();
  expect((await saved).ok()).toBe(true);

  // posthog-js batches: wait for the editor's page view to be sent.
  const events = () => sent.flatMap((request) => eventsIn(request.body));
  const pathnames = () => events().map((event) => event.properties?.$pathname);
  await expect.poll(pathnames, { timeout: 20_000 }).toContain("/app/cards/:id");
  await page.waitForTimeout(4_000); // one more batch window: anything else queued goes out too

  const all = events();
  await testInfo.attach("posthog-requests.json", {
    body: JSON.stringify(
      sent.map((request) => ({ url: request.url, body: request.body.slice(0, 20_000) })),
      null,
      2,
    ),
    contentType: "application/json",
  });
  console.log(`AC16 ${testInfo.project.name}: ${sent.length} requests to PostHog:`);
  for (const request of sent) console.log(`  ${new URL(request.url).pathname}`);
  console.log(
    `AC16 ${testInfo.project.name}: events ${JSON.stringify(all.map((event) => [event.event, event.properties?.$current_url]))}`,
  );

  // posthog-js was loaded (the lazy chunks) and every request went to the configured host only.
  expect(scripts.length, "posthog-js chunks loaded with a key").toBeGreaterThan(1);
  for (const request of sent) {
    expect(new URL(request.url).origin).toBe(POSTHOG);
    expect(new URL(request.url).pathname, "only event ingestion: no /flags, /decide or remote config").toMatch(
      ingestion,
    );
  }

  // Only $pageview / $web_vitals, tagged app.
  expect(all.length).toBeGreaterThan(0);
  for (const event of all) {
    expect(["$pageview", "$web_vitals", "web_signed_in"]).toContain(event.event); // 043 AC 16 (amended)
    expect(event.properties.app).toBe("la-carte");
  }

  // URLs are route templates: no query, no hash, no ids, no `code=`.
  const views = all.filter((event) => event.event === "$pageview");
  const origin = new URL(ANALYTICS).origin;
  const allowed = ["/app/", "/app/callback", "/app/cards", "/app/cards/:id", "/app/cards/new"];
  for (const view of views) {
    expect(allowed).toContain(view.properties.$pathname);
    expect(view.properties.$current_url).toBe(origin + view.properties.$pathname);
  }
  expect(pathnames()).toEqual(expect.arrayContaining(["/app/", "/app/cards", "/app/cards/:id"]));

  // No request body (events or anything else) holds card text, the query, the edit, an id, a code or a token.
  for (const request of sent) {
    const text = request.body;
    for (const secret of [FRONT, BACK, QUERY, EDITED, user.email, user.token, user.access, ...ids])
      expect(text.toLowerCase(), `${secret} sent to ${request.url}`).not.toContain(secret.toLowerCase());
    expect(text).not.toContain("code=");
    expect(text).not.toContain("state=");
    expect(text).not.toMatch(/\/app\/[^"]*\?/);
  }

  // No cookie but the session's, no ph_ key in localStorage / sessionStorage.
  const cookies = (await context.cookies()).map((cookie) => cookie.name);
  console.log(
    `AC16 ${testInfo.project.name}: cookies ${JSON.stringify(cookies)}, storage ${JSON.stringify(await storageKeys(page))}`,
  );
  for (const name of cookies) expect(name).toBe("lc_web");
  for (const key of await storageKeys(page)) expect(key).not.toMatch(/^(local|session):(ph_|__ph|posthog)/i);
});

test("analytics_off: with no key, no request to any PostHog host and posthog-js never loads (AC 17)", async ({
  page,
  context,
}) => {
  const config = await (await fetch(`${BASE}/analytics/config`)).json();
  expect(config).toEqual({ posthog: null });

  const sent = await interceptPostHog(context);
  const hosts = new Set<string>();
  context.on("request", (request) => hosts.add(new URL(request.url()).origin));
  const scripts = recordScripts(page);
  const user = await newUser();
  const note = await addNote(user, "basic", { front: FRONT, back: BACK }, [{ prompt: ["front"] }]);

  await signIn(page, user);
  const csp = (await page.request.get(`${BASE}/app/`)).headers()["content-security-policy"];
  expect(csp).toContain("connect-src 'self';");
  await page.keyboard.press("Space");
  await page.getByTestId("study.rate.good").click();
  await page.keyboard.press("d");
  // A one-note deck: the count can't tell the search settled, so wait for its answer before clicking the row.
  const searched = page.waitForResponse((response) => response.url().includes("&query="));
  await page.getByTestId("deck.search").fill(FRONT);
  await searched;
  await page.getByTestId(`deck.row.${note.id}`).click();
  await expect(page).toHaveURL(new RegExp(`/app/cards/${note.id}$`));
  await page.getByTestId("editor.back").fill(EDITED);
  await page.getByTestId("editor.save").click();
  await page.waitForTimeout(4_000);

  expect(sent, "requests to a PostHog host").toEqual([]);
  expect([...hosts]).toEqual([new URL(BASE).origin]);
  // Only the entry bundle: the lazy posthog-js / web-vitals chunks are never fetched.
  expect(new Set(scripts).size).toBe(1);
  expect(scripts[0]).toMatch(/^\/app\/assets\/index-[^/]+\.js$/);
  for (const name of (await context.cookies()).map((cookie) => cookie.name)) expect(name).toBe("lc_web");
  for (const key of await storageKeys(page)) expect(key).not.toMatch(/^(local|session):(ph_|__ph|posthog)/i);
});

test("analytics_callbackStart: a start on /app/callback?code=…&state=… sends neither to PostHog (AC 16)", async ({
  page,
  context,
}, testInfo) => {
  test.skip(!ANALYTICS, "E2E_ANALYTICS_URL is not set: run through scripts/web-e2e.sh");
  const sent = await interceptPostHog(context);
  const code = "CODESENTINEL42";
  const state = "STATESENTINEL42";
  await page.goto(`${ANALYTICS}/app/callback?code=${code}&state=${state}&iss=${encodeURIComponent(ANALYTICS)}`);
  await expect(page.getByTestId("signIn.error")).toHaveText("Couldn't sign in. Try again.");
  await expect
    .poll(() => sent.flatMap((request) => eventsIn(request.body)).length, { timeout: 20_000 })
    .toBeGreaterThan(0);
  await page.waitForTimeout(4_000);
  console.log(`AC16 callback ${testInfo.project.name}: ${JSON.stringify(sent.map((r) => new URL(r.url).pathname))}`);
  for (const request of sent) {
    for (const secret of [code, state, "code=", "state=", "iss="])
      expect(request.body.toLowerCase(), `${secret} sent to ${request.url}`).not.toContain(secret.toLowerCase());
    expect(request.url).not.toContain(code);
    expect(new URL(request.url).pathname, "only event ingestion").toMatch(ingestion);
  }
  for (const event of sent.flatMap((request) => eventsIn(request.body))) {
    expect(["$pageview", "$web_vitals"]).toContain(event.event);
    if (event.event === "$pageview") expect(["/app/", "/app/callback"]).toContain(event.properties.$pathname);
  }
});
