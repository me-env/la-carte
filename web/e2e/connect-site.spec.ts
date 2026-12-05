import { test, expect, type Page } from "@playwright/test";
import { BASE } from "./helpers";

// Spec 033e (/connect v2) in real browsers: the primaries copy the right text and the links still navigate. Since
// 033f these run on the computer setup (desktop browsers detect it); the setups are connect-setups.spec.ts.
// The API pages are served by the same API as the web app (scripts/web-e2e.sh), so the connector URL here is that
// server's default (`http://127.0.0.1:8000/mcp`, no LA_CARTE_PUBLIC_URL): each test reads the expected text from the
// page's own copy target and checks it is the connector URL / command shape. The exact strings are pytest's job.

const OFFSITE = /^https:\/\/(chatgpt\.com|chat\.mistral\.ai|claude\.ai|vscode\.dev)\//;

test.beforeEach(async ({ context }) => {
  // Never reach the real apps: off-site https pages answer with a stub.
  await context.route(OFFSITE, (route) =>
    route.fulfill({ status: 200, contentType: "text/html", body: "<p>stub</p>" }),
  );
});

/** The clipboard, read from a separate stub origin: the /connect pages' Permissions-Policy forbids clipboard-read. */
async function clipboard(page: Page): Promise<string> {
  const reader = await page.context().newPage();
  await reader.goto("https://chatgpt.com/plugins");
  await reader.bringToFront();
  const text = await reader.evaluate(() => navigator.clipboard.readText());
  await reader.close();
  return text;
}

test.describe("chromium clipboard", () => {
  test.skip(({ browserName }) => browserName !== "chromium", "clipboard permissions are Chromium-only in Playwright");
  test.beforeEach(async ({ context }) => {
    await context.grantPermissions(["clipboard-read", "clipboard-write"]);
  });

  test("testConnectChatGPT_copyURLAndOpen", async ({ page }) => {
    await page.goto(`${BASE}/connect/chatgpt`);
    await expect(page.locator("html")).toHaveClass(/can-copy/);
    const primary = page.locator("#chatgpt-link");
    // innerText = what is rendered (the hidden .no-copy span is display:none); textContent holds both spans.
    expect(await primary.innerText()).toBe("Copy URL and open ChatGPT");
    await expect(primary).toBeVisible();
    const url = (await page.locator("#chatgpt-url").textContent()) ?? "";
    expect(url).toMatch(/^https?:\/\/.+\/mcp$/);
    const [popup] = await Promise.all([page.waitForEvent("popup"), primary.click()]);
    await expect(popup).toHaveURL("https://chatgpt.com/plugins");
    expect(await clipboard(page)).toBe(url);
  });

  test("testConnectVibe_copyURLAndOpenApp", async ({ page }) => {
    // lechat:// could open the Le Chat app on the Mac: cancel the link's navigation (copy.js's click still runs).
    await page.addInitScript(() =>
      window.addEventListener(
        "click",
        (event) => {
          if (event.target instanceof Element && event.target.closest('a[href^="lechat:"]')) event.preventDefault();
        },
        true,
      ),
    );
    await page.goto(`${BASE}/connect/vibe`);
    const app = page.locator("#vibe-app-link");
    await expect(app).toBeVisible(); // pointer device: the app link, not the web link
    await expect(page.locator("#vibe-web-link")).toHaveCount(0); // 033f: one primary
    expect(await app.innerText()).toBe("Copy URL and open Vibe");
    const url = (await page.locator("#vibe-url").textContent()) ?? "";
    // The click must still copy and not throw (its navigation is cancelled above).
    await app.click();
    expect(await clipboard(page)).toBe(url);
  });

  for (const slug of ["codex", "opencode", "claude-code", "pi", "vibe-cli"]) {
    test(`testConnectCLI_copyCommand_${slug}`, async ({ page }) => {
      await page.goto(`${BASE}/connect/${slug}`);
      const primary = page.locator(`#${slug}-copy`);
      await expect(primary).toBeVisible();
      await expect(primary).toHaveText("Copy command");
      const command = (await page.locator(`#${slug}-command`).textContent()) ?? "";
      expect(command).not.toContain("\n");
      await primary.click();
      await expect(primary).toHaveText("Copied");
      expect(await clipboard(page)).toBe(command);
      await expect(primary).toHaveText("Copy command", { timeout: 4_000 });
    });
  }

  test("testConnectCodex_tokenCopyButton", async ({ page }) => {
    await page.goto(`${BASE}/connect/codex`);
    await page.locator("#codex-token summary").click();
    const copy = page.locator('button.copy[data-copy="codex-token-command"]');
    await copy.click();
    await expect(copy).toHaveText("Copied");
    expect(await clipboard(page)).toBe((await page.locator("#codex-token-command").textContent()) ?? "");
    await expect(copy).toHaveText("Copy", { timeout: 4_000 });
  });
});

test("testConnectHome_tilesNavigate", async ({ page }) => {
  await page.goto(`${BASE}/connect`);
  await expect(page.locator(".setup-computer a.tile")).toHaveCount(11);
  await page.locator("#tile-opencode").click();
  // 033f: the computer setup's tiles and back link carry #computer.
  await expect(page).toHaveURL(`${BASE}/connect/opencode#computer`);
  await expect(page.locator(".setup-computer h1")).toHaveText("OpenCode");
  await page.locator("#back").click();
  await expect(page).toHaveURL(`${BASE}/connect#computer`);
});

test("testConnectT3Code_pointerNavigates", async ({ page }) => {
  await page.goto(`${BASE}/connect/t3-code`);
  await page.locator("#t3-code-link").click();
  await expect(page).toHaveURL(`${BASE}/connect/claude-code#computer`);
  await expect(page.locator(".setup-computer h1")).toHaveText("Claude Code");
});

test("testConnectClaude_addLinkOpensPrefilledURL", async ({ page }) => {
  await page.goto(`${BASE}/connect/claude`);
  const url = (await page.locator("#claude-url").textContent()) ?? "";
  const [popup] = await Promise.all([page.waitForEvent("popup"), page.locator("#claude-add-link").click()]);
  const opened = new URL(popup.url());
  expect(opened.origin + opened.pathname).toBe("https://claude.ai/customize/connectors");
  expect(opened.searchParams.get("modal")).toBe("add-custom-connector");
  expect(opened.searchParams.get("connectorName")).toBe("La Carte");
  expect(opened.searchParams.get("connectorUrl")).toBe(url);
});

test("testConnectVSCode_addLinkOpensRedirect", async ({ page }) => {
  await page.goto(`${BASE}/connect/vscode`);
  await expect(page.locator("#vscode-mac-only")).toHaveCount(0); // 033f: removed
  await expect(page.locator("#vscode-next")).toBeVisible();
  const [popup] = await Promise.all([page.waitForEvent("popup"), page.locator("#vscode-link").click()]);
  expect(popup.url()).toMatch(/^https:\/\/vscode\.dev\/redirect\?url=vscode%3Amcp%2Finstall/);
});

test.describe("without copy.js", () => {
  test.use({ javaScriptEnabled: false });

  test("testConnectNoScript_labelsNeverLie", async ({ page }) => {
    await page.goto(`${BASE}/connect/chatgpt`);
    expect(await page.locator("#chatgpt-link").innerText()).toBe("Open ChatGPT");
    await page.goto(`${BASE}/connect/codex`);
    await expect(page.locator("#codex-copy")).toBeHidden(); // the command block is the fallback
    await expect(page.locator("#codex-command")).toBeVisible();
  });
});
