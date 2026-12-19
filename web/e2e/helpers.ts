import { test as base, expect, type BrowserContext, type Locator, type Page } from "@playwright/test";
import { createHash, randomBytes } from "node:crypto";
import { mkdirSync } from "node:fs";
import { join } from "node:path";

// Shared E2E helpers (spec 034). scripts/web-e2e.sh starts the APIs and sets these.
export const BASE = env("E2E_BASE_URL");
export const EMPTY = process.env.E2E_EMPTY_URL ?? "";
export const DENIED = process.env.E2E_DENIED_URL ?? "";
const SHOTS = process.env.E2E_SHOTS ?? "";

function env(name: string): string {
  const value = process.env[name];
  if (!value) throw new Error(`${name} is not set: run the tests through scripts/web-e2e.sh`);
  return value;
}

// ---------- Users and decks (through the REST API, never the UI) ----------

export interface User {
  email: string;
  /** A personal access token for seeding and checking the deck. */
  token: string;
  base: string;
  /** The first-party (`la-carte-ios`) access token, valid one hour: `POST /me/tokens` accepts only these. */
  access: string;
}

const b64url = (buffer: Buffer) => buffer.toString("base64url");

/** A fresh fake-provider user with an empty deck, so tests never share state: signs in over HTTP as the iOS app
 *  (PKCE, `la-carte-ios`, as scripts/api-fake-signin.sh) with the fake provider's code set to `email`, then mints a
 *  PAT. The fake provider's code is the email it signs in. */
export async function newUser(baseURL = BASE, email = `u-${b64url(randomBytes(6))}@example.com`): Promise<User> {
  const verifier = b64url(randomBytes(48));
  const challenge = b64url(createHash("sha256").update(verifier).digest());
  const redirect = "lacarte://oauth";
  const authorize = new URL("/authorize", baseURL);
  authorize.search = new URLSearchParams({
    response_type: "code",
    client_id: "la-carte-ios",
    redirect_uri: redirect,
    code_challenge: challenge,
    code_challenge_method: "S256",
    state: "e2e",
    scope: "deck",
  }).toString();
  const fake = new URL(await location(authorize.toString()));
  const callback = new URL("/oauth/callback", baseURL);
  callback.search = new URLSearchParams({ code: email, state: fake.searchParams.get("state") ?? "" }).toString();
  const back = new URL(await location(callback.toString()));
  const code = back.searchParams.get("code");
  if (!code) throw new Error(`fake sign-in of ${email} refused: ${back.search}`);
  const tokens = await json(
    await fetch(new URL("/token", baseURL), {
      method: "POST",
      body: new URLSearchParams({
        grant_type: "authorization_code",
        code,
        redirect_uri: redirect,
        client_id: "la-carte-ios",
        code_verifier: verifier,
      }),
    }),
  );
  const pat = await json(
    await fetch(new URL("/me/tokens", baseURL), {
      method: "POST",
      headers: { Authorization: `Bearer ${tokens.access_token}`, "Content-Type": "application/json" },
      body: JSON.stringify({ name: "e2e" }),
    }),
  );
  return { email, token: pat.token as string, base: baseURL, access: tokens.access_token as string };
}

async function location(url: string): Promise<string> {
  const response = await fetch(url, { redirect: "manual" });
  const next = response.headers.get("location");
  if (!next) throw new Error(`${url} → ${response.status}, no redirect`);
  return new URL(next, url).toString();
}

// eslint-disable-next-line @typescript-eslint/no-explicit-any
async function json(response: Response): Promise<any> {
  if (!response.ok) throw new Error(`${response.url} → ${response.status} ${await response.text()}`);
  return response.json();
}

/** Calls the REST API as `user` (PAT). */
// eslint-disable-next-line @typescript-eslint/no-explicit-any
export async function rest(user: User, method: string, path: string, body?: unknown): Promise<any> {
  const response = await fetch(new URL(path, user.base), {
    method,
    headers: { Authorization: `Bearer ${user.token}`, "Content-Type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  if (response.status === 204) return null;
  return json(response);
}

/** Calls the REST API as `user`'s first-party app session (the only caller `POST /me/tokens` accepts). */
export async function asApp(user: User, method: string, path: string, body?: unknown): Promise<Response> {
  return fetch(new URL(path, user.base), {
    method,
    headers: { Authorization: `Bearer ${user.access}`, "Content-Type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
}

/** Basic one-direction cards, due in this order (creation order). */
export async function addCards(user: User, pairs: [string, string][]): Promise<number[]> {
  const ids: number[] = [];
  for (const [front, back] of pairs) ids.push((await rest(user, "POST", "/cards", { front, back })).id);
  return ids;
}

/** A person shown by photo (the API's own /icon.png: same origin, allowed by `img-src 'self'`). */
export async function addPerson(user: User, name: string, description: string, photo = `${user.base}/icon.png`) {
  return rest(user, "POST", "/notes", {
    type: "person",
    fields: { photo, name, description },
    directions: [{ prompt: ["photo"] }],
  });
}

// ---------- Sign-in through the UI ----------

/** Makes the fake provider sign `user.email` in (instead of its configured owner) for this context. Playwright can't
 *  route a redirect, so this routes the page's `/authorize` navigation: it asks the real server (its answer is the
 *  302 to the fake provider, with the server's state), then answers with the 302 the fake provider would give,
 *  to /oauth/callback with the email as the code. Everything else (callback, /app/callback, the exchange) is real. */
export async function useFakeIdentity(context: BrowserContext, user: User) {
  const origin = new URL(user.base).origin;
  await context.route(
    (url) => url.origin === origin && url.pathname === "/authorize",
    async (route) => {
      const response = await route.fetch({ maxRedirects: 0 });
      const fake = new URL(response.headers()["location"] ?? "", user.base);
      if (fake.pathname !== "/oauth/fake/authorize") return route.fulfill({ response });
      const callback = new URL("/oauth/callback", user.base);
      callback.search = new URLSearchParams({
        code: user.email,
        state: fake.searchParams.get("state") ?? "",
      }).toString();
      // WebKit can't fulfill a navigation with a redirect: it gets the same hop as an instant meta refresh.
      if (context.browser()?.browserType().name() === "webkit") {
        const html = `<meta http-equiv="refresh" content="0; url=${callback.toString().replaceAll("&", "&amp;")}">`;
        return route.fulfill({ status: 200, contentType: "text/html", body: html });
      }
      return route.fulfill({ status: 302, headers: { location: callback.toString() } });
    },
  );
}

/** Opens /app/ signed out, clicks `signIn.google`, goes through the fake provider and waits for Study at /app/. */
export async function signIn(page: Page, user?: User, baseURL = user?.base ?? BASE) {
  if (user) await useFakeIdentity(page.context(), user);
  await page.goto(`${baseURL}/app/`);
  await page.getByTestId("signIn.google").click();
  await page.waitForURL(`${baseURL}/app/`);
  await expect(page.getByTestId("study.card").or(page.getByTestId("study.message"))).toBeVisible();
}

// ---------- AC 4: CSP violations and console errors ----------

export interface Problems {
  csp: string[];
  console: string[];
}

/** Collects every `securitypolicyviolation` (an init-script listener on each document) and every console error or
 *  uncaught page error in `context`. A failed *network* request is logged by the browser as a console error too
 *  ("Failed to load resource"); those are recorded with their URL so a test can tell an expected 401 apart. */
export async function watch(context: BrowserContext): Promise<Problems> {
  const problems: Problems = { csp: [], console: [] };
  // The init script reports through the console (a page binding would stall Playwright's actionability checks).
  await context.addInitScript(() => {
    document.addEventListener("securitypolicyviolation", (event) => {
      console.debug(`__e2eCsp ${event.violatedDirective} blocked ${event.blockedURI} on ${location.pathname}`);
    });
  });
  context.on("console", (message) => {
    if (message.text().startsWith("__e2eCsp ")) problems.csp.push(message.text().slice(9));
    else if (message.type() === "error") problems.console.push(`${message.text()} @ ${message.location().url}`);
  });
  context.on("weberror", (error) => problems.console.push(`page error: ${error.error().message}`));
  return problems;
}

/** The browser's own log line for the signed-out start's `POST /oauth/session/refresh` → 401 (spec 034 decision 5:
 *  "401 → the sign-in screen"). Not a script error; listed in the report. */
export const expectedSignedOut401 =
  /^Failed to load resource: the server responded with a status of 401 .*@ http:\/\/[^/]+\/oauth\/session\/refresh$/;

export function unexpected(problems: Problems, allow: RegExp[] = []): Problems {
  return {
    csp: problems.csp.filter((line) => !allow.some((pattern) => pattern.test(line))),
    console: problems.console.filter((line) => !allow.some((pattern) => pattern.test(line))),
  };
}

/** `test` with an automatic AC 4 check: every test's default context must end with zero CSP violations and zero
 *  console errors (beyond `allowConsole`). */
/** Console lines and CSP reports a test expects (an object: Playwright reads an array option as a fixture tuple). */
export interface AllowConsole {
  patterns: RegExp[];
}

export const test = base.extend<{ allowConsole: AllowConsole; problems: Problems }>({
  allowConsole: [{ patterns: [expectedSignedOut401] }, { option: true }],
  problems: [
    async ({ context, allowConsole }, use) => {
      const problems = await watch(context);
      await use(problems);
      expect(unexpected(problems, allowConsole.patterns), "AC 4: CSP violations and console errors").toEqual({
        csp: [],
        console: [],
      });
    },
    { auto: true },
  ],
});
export { expect };

// ---------- Screenshots ----------

/** Full-window screenshot to qa/screenshots/<run>/web/<browser>/<name>.png (spec 034 naming). */
export async function shot(page: Page, browser: string, name: string) {
  if (!SHOTS) return;
  const dir = join(SHOTS, browser);
  mkdirSync(dir, { recursive: true });
  // Park the pointer off any control (no hover tint left from a click), let fades and the sheet rise finish.
  await page.mouse.move(0, 0);
  await page.waitForTimeout(400);
  // No `animations`/`caret` options: those inject a <style>, which the app's CSP (rightly) refuses in WebKit.
  await page.screenshot({ path: join(dir, `${name}.png`), caret: "initial" });
}

// ---------- Notes (phase 2) ----------

export type Direction = { prompt: string[] };

/** A note through `POST /notes`; no `directions` = the type's default (basic: both). */
export async function addNote(
  user: User,
  type: "basic" | "person",
  fields: Record<string, string>,
  directions?: Direction[],
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
): Promise<any> {
  return rest(user, "POST", "/notes", directions ? { type, fields, directions } : { type, fields });
}

/** The API status of `GET /notes/{id}` (404 once deleted). */
export async function noteStatus(user: User, id: string): Promise<number> {
  const response = await fetch(new URL(`/notes/${id}`, user.base), {
    headers: { Authorization: `Bearer ${user.token}` },
  });
  return response.status;
}

// ---------- Text lines (line-breaking checks) ----------

/** One rendered line: `text` is `textContent.slice(start, end + 1)` (first to last visible character), box in CSS px. */
export interface TextLine {
  text: string;
  start: number;
  end: number;
  left: number;
  right: number;
  top: number;
  width: number;
}

/**
 * The element's rendered lines, from one-character Ranges grouped by row (tops within 4 px), whitespace dropped. Unlike
 * a whole-node `getClientRects()`, right for inline markup, centred lines and trailing spaces.
 */
export async function textLines(locator: Locator): Promise<TextLine[]> {
  return locator.evaluate((element) => {
    const chars: { index: number; top: number; left: number; right: number }[] = [];
    let index = 0;
    const walker = document.createTreeWalker(element, NodeFilter.SHOW_TEXT);
    while (walker.nextNode()) {
      const node = walker.currentNode as Text;
      for (let i = 0; i < node.data.length; i++, index++) {
        if (/\s/.test(node.data[i]!)) continue;
        const range = document.createRange();
        range.setStart(node, i);
        range.setEnd(node, i + 1);
        const rects = [...range.getClientRects()].filter((r) => r.width > 0 || r.height > 0);
        const r = rects[rects.length - 1];
        if (r) chars.push({ index, top: r.top, left: r.left, right: r.right });
      }
    }
    const lines: { start: number; end: number; left: number; right: number; top: number }[] = [];
    for (const c of chars) {
      const last = lines[lines.length - 1];
      if (last && Math.abs(c.top - last.top) < 4) {
        last.end = c.index;
        last.left = Math.min(last.left, c.left);
        last.right = Math.max(last.right, c.right);
      } else lines.push({ start: c.index, end: c.index, left: c.left, right: c.right, top: c.top });
    }
    const text = element.textContent ?? "";
    return lines.map((l) => ({ ...l, text: text.slice(l.start, l.end + 1), width: l.right - l.left }));
  });
}

export interface LineStats {
  /** Line widths, rounded to whole px (what the specs print and compare). */
  widths: number[];
  last: number;
  widest: number;
}

/** Plain numbers about `lines`; thresholds stay in the specs. */
export function lineStats(lines: TextLine[]): LineStats {
  const widths = lines.map((l) => Math.round(l.width));
  return { widths, last: widths[widths.length - 1] ?? 0, widest: Math.max(0, ...widths) };
}

// ---------- Pending: Inhale (spec 051 design notes, spec 056) ----------

/** The app root's held look (051 "Pending: Inhale"). */
export async function rootState(page: Page) {
  return page.evaluate(() => {
    const app = document.getElementById("app")!;
    const s = getComputedStyle(app);
    return {
      inhale: app.classList.contains("inhale"),
      out: app.classList.contains("inhale-out"),
      scale: s.scale === "none" ? 1 : Number(s.scale),
      radius: s.borderTopLeftRadius,
      outline: s.outlineColor,
      body: getComputedStyle(document.body).backgroundColor,
      ring: !!document.querySelector("svg .inhale-ring"),
    };
  });
}

/** Held: class on, scale in the breath (0.963–0.973), black backdrop, the ring around the pick, corners per width. */
export async function expectHeld(page: Page, what: string, rim: "dark" | "light") {
  await expect.poll(async () => (await rootState(page)).inhale, { message: `${what}: #app not .inhale` }).toBe(true);
  // Poll until the whole 350 ms build is drawn, not one reading after a fixed wait: WebKit can draw 6–9 fps while held
  // (CI, 1280 @2x), so a fixed wait read a frame mid-build. Scale alone isn't enough: in light mode it lands before the corners.
  const corners = page.viewportSize()!.width < 640 ? "55px" : "16px";
  let s = await rootState(page);
  await expect(async () => {
    s = await rootState(page);
    expect(s.scale, `${what}: held scale ${s.scale}`).toBeLessThanOrEqual(0.974);
    expect(s.radius, `${what}: corners`).toBe(corners);
    if (rim === "dark") expect(s.outline.replace(/\s/g, ""), `${what}: rim`).toMatch(/0\.13\)$/);
  }).toPass({ timeout: 3000, intervals: [50] });
  expect(s.scale, `${what}: held scale ${s.scale}`).toBeGreaterThanOrEqual(0.962);
  expect(s.body, `${what}: backdrop`).toBe("rgb(0, 0, 0)");
  expect(s.ring, `${what}: no ring around the pick`).toBe(true);
  return s;
}

/** Let go: no class (after the 560 ms release / 250 ms cancel), scale 1, paper back on the body. */
export async function expectLetGo(page: Page, what: string) {
  await expect.poll(async () => (await rootState(page)).inhale, { message: `${what}: #app still .inhale` }).toBe(false);
  // Poll until the release ends (no fixed wait: a slow WebKit frame rate left .inhale-out on after 700 ms).
  let s = await rootState(page);
  await expect(async () => {
    s = await rootState(page);
    expect(s.out, `${what}: .inhale-out left on`).toBe(false);
    expect(s.scale, `${what}: scale after letting go`).toBe(1);
  }).toPass({ timeout: 3000, intervals: [50] });
  expect(s.body, `${what}: backdrop left on`).not.toBe("rgb(0, 0, 0)");
}

/** Wall time (ms) of one mouse click (down + up) at `p`: Playwright waits until the page has handled each event, so
 *  a page that is slow to process input (QA 056 web bug 1: ~400 ms per event in WebKit while held) shows here. The
 *  pages' own event timestamps don't: they read 0 ms between down and up even when each event waited ~400 ms. */
export async function clickLag(page: Page, p: { x: number; y: number }): Promise<number> {
  const t0 = performance.now();
  await page.mouse.click(p.x, p.y);
  return performance.now() - t0;
}

/** The held ring (Pending: Inhale) is drawn around the pick: its centre within 2 px of the pick's. */
export async function expectRingOn(page: Page, pickTestId: string, what: string) {
  const ring = (await page.locator(".inhale-ring").boundingBox())!;
  const pick = (await page.getByTestId(pickTestId).boundingBox())!;
  const d = Math.hypot(
    ring.x + ring.width / 2 - (pick.x + pick.width / 2),
    ring.y + ring.height / 2 - (pick.y + pick.height / 2),
  );
  expect(d, `${what}: ring ${d.toFixed(1)} px off the pick`).toBeLessThanOrEqual(2);
}
