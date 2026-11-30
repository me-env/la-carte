import { test, expect, devices, type Page } from "@playwright/test";
import { BASE } from "./helpers";

// Spec 033f: every /connect* page holds a Phone and a Computer setup. CSS picks one (a touch phone media query, else
// the computer); the Phone | Computer switch is a fragment (#phone / #computer), works without JS, and in-site links
// carry it. "Send this page to your computer" shares the page address (navigator.share), else copies it.

const OFFSITE = /^https:\/\/(chatgpt\.com|chat\.mistral\.ai|claude\.ai|vscode\.dev)\//;

test.beforeEach(async ({ context }) => {
  await context.route(OFFSITE, (route) =>
    route.fulfill({ status: 200, contentType: "text/html", body: "<p>stub</p>" }),
  );
});

/** Which setup is on screen: exactly one must be visible. */
async function expectSetup(page: Page, setup: "phone" | "computer") {
  const other = setup === "phone" ? "computer" : "phone";
  await expect(page.locator(`.setup-${setup}`)).toBeVisible();
  await expect(page.locator(`.setup-${other}`)).toBeHidden();
}

test("testConnectSetups_switchTogglesWithoutReload", async ({ page }) => {
  await page.goto(`${BASE}/connect`);
  await expectSetup(page, "computer"); // desktop browser, no fragment: detected as computer
  await page.evaluate(() => ((window as unknown as { marker: number }).marker = 1));
  await page.locator("#seg-in-computer a", { hasText: "Phone" }).click();
  await expect(page).toHaveURL(`${BASE}/connect#phone`);
  await expectSetup(page, "phone");
  await expect(page.locator('#seg-in-phone a[aria-current="true"]')).toHaveText("Phone");
  await page.locator("#seg-in-phone a", { hasText: "Computer" }).click();
  await expect(page).toHaveURL(`${BASE}/connect#computer`);
  await expectSetup(page, "computer");
  await page.goBack();
  await expect(page).toHaveURL(`${BASE}/connect#phone`);
  await expectSetup(page, "phone");
  // Same document all along: no reload.
  expect(await page.evaluate(() => (window as unknown as { marker?: number }).marker)).toBe(1);
  // The switch scrolls to the top (the targets sit at the top of .page).
  expect(await page.evaluate(() => window.scrollY)).toBeLessThan(5);
});

test("testConnectSetups_appPageSwitch", async ({ page }) => {
  await page.goto(`${BASE}/connect/codex#computer`);
  await expectSetup(page, "computer");
  await expect(page.locator("#codex-command")).toBeVisible();
  await page.locator("#seg-in-computer a", { hasText: "Phone" }).click();
  await expectSetup(page, "phone");
  await expect(page.locator("#codex-remote-phone")).toHaveText("Runs on your computer. Set it up there.");
  await expect(page.locator("#codex-send-phone")).toBeVisible();
});

test.describe("without JavaScript", () => {
  test.use({ javaScriptEnabled: false });

  test("testConnectSetups_switchWorksWithoutJS", async ({ page }) => {
    await page.goto(`${BASE}/connect`);
    await expectSetup(page, "computer");
    await page.locator("#seg-in-computer a", { hasText: "Phone" }).click();
    await expect(page).toHaveURL(`${BASE}/connect#phone`);
    await expectSetup(page, "phone");
    await expect(page.locator("#send-phone")).toBeHidden(); // no script: the button stays hidden
    await expect(page.locator("#address-phone")).toBeVisible(); // the address line is the fallback
    await page.locator("#seg-in-phone a", { hasText: "Computer" }).click();
    await expectSetup(page, "computer");
  });
});

test("testConnectSetups_phoneLinksKeepFragment", async ({ page }) => {
  await page.goto(`${BASE}/connect#phone`);
  await expect(page.locator(".setup-phone a.tile")).toHaveCount(3);
  await page.locator("#tile-chatgpt-phone").click();
  await expect(page).toHaveURL(`${BASE}/connect/chatgpt#phone`);
  await expectSetup(page, "phone");
  await expect(page.locator("#chatgpt-next-phone")).toBeVisible();
  await page.locator("#chatgpt-note-phone a", { hasText: "Vibe" }).click();
  await expect(page).toHaveURL(`${BASE}/connect/vibe#phone`);
  await expectSetup(page, "phone");
  await page.locator("#back-phone").click();
  await expect(page).toHaveURL(`${BASE}/connect#phone`);
  await expectSetup(page, "phone");
});

test("testConnectSetups_computerLinksKeepFragment", async ({ page }) => {
  await page.goto(`${BASE}/connect#computer`);
  await page.locator("#tile-t3-code").click();
  await expect(page).toHaveURL(`${BASE}/connect/t3-code#computer`);
  await page.locator("#t3-code-link").click();
  await expect(page).toHaveURL(`${BASE}/connect/claude-code#computer`);
  await expectSetup(page, "computer");
  await page.locator("#back").click();
  await expect(page).toHaveURL(`${BASE}/connect#computer`);
});

// ---------- Send this page to your computer ----------

/** Replace navigator.share / navigator.clipboard before copy.js runs; calls land in window.__calls. */
async function stubNavigator(page: Page, opts: { share: "ok" | "reject" | "none"; clipboard: boolean }) {
  await page.addInitScript((o) => {
    const w = window as unknown as { __calls: unknown[] };
    w.__calls = [];
    const nav = Navigator.prototype as unknown as Record<string, unknown>;
    Object.defineProperty(nav, "share", {
      configurable: true,
      get: () =>
        o.share === "none"
          ? undefined
          : (data: unknown) => {
              w.__calls.push(["share", data]);
              return o.share === "ok" ? Promise.resolve() : Promise.reject(new DOMException("cancel", "AbortError"));
            },
    });
    const clipboard = {
      writeText: (text: string) => {
        w.__calls.push(["clipboard", text]);
        return Promise.resolve();
      },
    };
    Object.defineProperty(nav, "clipboard", { configurable: true, get: () => (o.clipboard ? clipboard : undefined) });
  }, opts);
}

/** The address the button must share: the page's own address span (the API's public base, no fragment). */
async function address(page: Page, id: string): Promise<string> {
  const text = (await page.locator(`#${id}`).textContent()) ?? "";
  expect(text).toMatch(/^https?:\/\/[^#?]+\/connect(\/[a-z0-9-]+)?$/);
  return text;
}

const calls = (page: Page) => page.evaluate(() => (window as unknown as { __calls: unknown[] }).__calls);

test("testConnectSend_sharesAddress", async ({ page }) => {
  const errors: string[] = [];
  page.on("pageerror", (e) => errors.push(e.message));
  await stubNavigator(page, { share: "ok", clipboard: true });
  await page.goto(`${BASE}/connect#phone`);
  const send = page.locator("#send-phone");
  await expect(send).toBeVisible();
  await send.click();
  await expect.poll(() => calls(page)).toEqual([["share", { url: await address(page, "address-phone") }]]);
  await expect(send).toHaveText("Send this page to your computer");
  // App page: the page's own address, no fragment.
  await page.goto(`${BASE}/connect/opencode#phone`);
  await page.locator("#opencode-send-phone").click();
  await expect.poll(() => calls(page)).toEqual([["share", { url: await address(page, "opencode-address-phone") }]]);
  expect(errors).toEqual([]);
});

test("testConnectSend_rejectedShareThrowsNothing", async ({ page }) => {
  const errors: string[] = [];
  page.on("pageerror", (e) => errors.push(e.message));
  await stubNavigator(page, { share: "reject", clipboard: true });
  await page.goto(`${BASE}/connect/codex#phone`);
  await page.locator("#codex-send-phone").click();
  await expect.poll(() => calls(page)).toEqual([["share", { url: await address(page, "codex-address-phone") }]]);
  await page.waitForTimeout(300);
  expect(errors).toEqual([]);
  await expect(page.locator("#codex-send-phone")).toHaveText("Send this page to your computer");
});

test("testConnectSend_clipboardFallback", async ({ page }) => {
  await stubNavigator(page, { share: "none", clipboard: true });
  await page.goto(`${BASE}/connect/pi#phone`);
  const send = page.locator("#pi-send-phone");
  await expect(send).toBeVisible();
  await send.click();
  await expect(send).toHaveText("Link copied");
  expect(await calls(page)).toEqual([["clipboard", await address(page, "pi-address-phone")]]);
  await expect(send).toHaveText("Send this page to your computer", { timeout: 4_000 });
});

test("testConnectSend_noAPIStaysHidden", async ({ page }) => {
  await stubNavigator(page, { share: "none", clipboard: false });
  await page.goto(`${BASE}/connect#phone`);
  await expect(page.locator("#address-phone")).toBeVisible();
  await expect(page.locator("#send-phone")).toBeHidden();
});

// ---------- Detection by the media query (device emulation) ----------

// Drop defaultBrowserType so the device can run in either browser project.
const withoutBrowser = (d: (typeof devices)[string]) => {
  const copy = { ...d } as Partial<typeof d>;
  delete copy.defaultBrowserType;
  return copy;
};
const iPhone = withoutBrowser(devices["iPhone 15"]);
const iPhoneLandscape = withoutBrowser(devices["iPhone 15 landscape"]);
const iPad = withoutBrowser(devices["iPad (gen 7)"]);

for (const [name, device, setup] of [
  ["iPhone", iPhone, "phone"],
  ["iPhoneLandscape", iPhoneLandscape, "phone"],
  ["iPad", iPad, "computer"],
] as const) {
  test.describe(`device ${name}`, () => {
    test.skip(({ browserName }) => browserName === "firefox", "isMobile is not supported in Firefox");
    test.use({ ...device });

    test(`testConnectDetect_${name}_noFragment`, async ({ page, browserName }) => {
      await page.goto(`${BASE}/connect`);
      await expectSetup(page, setup);
      await page.goto(`${BASE}/connect/claude`);
      await expectSetup(page, setup);
      // The fragment still overrides detection.
      const other = setup === "phone" ? "computer" : "phone";
      await page.goto(`${BASE}/connect#${other}`);
      await expectSetup(page, other);
      if (process.env.E2E_SHOTS) {
        await page.goto(`${BASE}/connect`);
        await page.screenshot({
          path: `${process.env.E2E_SHOTS}/connect-detect-${name}-${browserName}.png`,
          fullPage: false,
        });
      }
    });
  });
}

// ---------- Copy on "Using another tool?" (Chromium: clipboard permissions) ----------

test.describe("chromium clipboard", () => {
  test.skip(({ browserName }) => browserName !== "chromium", "clipboard permissions are Chromium-only in Playwright");
  test.beforeEach(async ({ context }) => {
    await context.grantPermissions(["clipboard-read", "clipboard-write"]);
  });

  test("testConnectOther_copyConfig", async ({ page }) => {
    await page.goto(`${BASE}/connect#computer`);
    const copy = page.locator('button.copy[data-copy="other-config"]');
    await copy.click();
    await expect(copy).toHaveText("Copied");
    const reader = await page.context().newPage();
    await reader.goto("https://chatgpt.com/plugins");
    const text = await reader.evaluate(() => navigator.clipboard.readText());
    await reader.close();
    expect(JSON.parse(text)).toEqual({ mcpServers: { "la-carte": { url: expect.stringMatching(/\/mcp$/) } } });
    expect(text).toBe((await page.locator("#other-config").textContent()) ?? "");
  });
});
