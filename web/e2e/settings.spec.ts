import type { Page } from "@playwright/test";
import { addCards, asApp, BASE, expect, expectedSignedOut401, newUser, rest, signIn, test, type User } from "./helpers";

// Spec 034 phase 3: Settings and access tokens (ACs 36–45) in a real browser against the real API (fake provider).
// Every test's default context ends with zero CSP violations and zero console errors (AC 45, helpers.test).

/** Signs `user` in (a deck with one card) and opens Settings by way of Cards (at 1280 px, the desktop sidebar: spec 034 AC 49). */
async function openSettings(page: Page, user: User) {
  await signIn(page, user);
  await page.getByTestId("nav.cards").click();
  await page.waitForURL(`${user.base}/app/cards`);
  await page.getByTestId("nav.settings").click();
  await page.waitForURL(`${user.base}/app/settings`);
  await expect(page.getByTestId("settings.account.email")).toHaveText(user.email.toLowerCase());
}

async function deckUser(): Promise<User> {
  const user = await newUser();
  await addCards(user, [["greeting", "hello"]]);
  return user;
}

const cookie = async (page: Page) => (await page.context().cookies()).find((c) => c.name === "lc_web")?.value;

/** A refresh presenting `value` as the lc_web cookie, from the app's origin (passes the Origin check). */
async function refreshWith(value: string, base = BASE): Promise<number> {
  const response = await fetch(new URL("/oauth/session/refresh", base), {
    method: "POST",
    headers: { Cookie: `lc_web=${value}`, Origin: new URL(base).origin },
  });
  return response.status;
}

test("settings_groups: the gear opens Settings, groups in iOS order, the account line, Back returns to Cards (AC 36)", async ({
  page,
}) => {
  const user = await deckUser();
  await openSettings(page, user);
  // The fake provider is neither Google nor Apple: /me answers provider "fake", the line says "Signed in".
  expect((await rest(user, "GET", "/me")).email).toBe(user.email.toLowerCase());
  await expect(page.getByText(/^Signed in( with (Google|Apple))?$/)).toBeVisible();

  const order = [
    "settings.account.email",
    "settings.tokens",
    "settings.signOut",
    "settings.connect",
    "settings.import",
    "settings.theme",
    "settings.aiApp",
    "settings.privacy",
    "settings.deleteAccount",
  ];
  const tops: number[] = [];
  for (const id of order) {
    const box = await page.getByTestId(id).boundingBox();
    expect(box, `${id} is laid out`).not.toBeNull();
    tops.push(box!.y);
  }
  expect(
    [...tops].sort((a, b) => a - b),
    "groups in web-app.md §5's order",
  ).toEqual(tops);
  const headings = await page.locator("h3").allTextContents();
  expect(headings).toEqual(["Account", "Connect an AI App", "Import", "Appearance", "Ask AI"]); // Import: spec 053
  await expect(page.getByText("Let Claude, ChatGPT or Vibe read and add cards in your deck.")).toBeVisible();
  await expect(page.getByText("Deletes your account and all its data from the server.")).toBeVisible();
  await expect(page.getByTestId("settings.privacy")).toHaveAttribute("href", "/privacy");
  for (const id of ["system", "light", "dark", "forest"])
    await expect(page.getByTestId(`settings.theme.${id}`)).toBeVisible();

  await page.getByTestId("nav.cards").click();
  await page.waitForURL(`${user.base}/app/cards`);
  await expect(page.getByTestId("nav.settings")).toBeVisible();
  // The browser's Back from Cards' Settings also closes it.
  await page.getByTestId("nav.settings").click();
  await page.waitForURL(`${user.base}/app/settings`);
  await page.goBack();
  await page.waitForURL(`${user.base}/app/cards`);
  await expect(page.getByTestId("settings.account.email")).toBeHidden();
});

test("settings_connect: Connect opens /connect in the same tab; Back returns to Settings, signed in (AC 37)", async ({
  page,
  context,
}) => {
  const user = await deckUser();
  await openSettings(page, user);
  const pages = context.pages().length;
  await page.getByTestId("settings.connect").click();
  await page.waitForURL(`${user.base}/connect`);
  expect(context.pages().length, "same tab").toBe(pages);
  await page.goBack();
  await page.waitForURL(`${user.base}/app/settings`);
  await expect(page.getByTestId("settings.account.email")).toHaveText(user.email.toLowerCase());
  await expect(page.getByTestId("signIn.google")).toHaveCount(0);
});

test("settings_theme: segments set data-theme at once, persist in localStorage and survive a reload (AC 38)", async ({
  page,
}) => {
  const user = await deckUser();
  await openSettings(page, user);
  const html = page.locator("html");
  const stored = () => page.evaluate(() => localStorage.getItem("theme"));
  await expect(page.getByTestId("settings.theme.system")).toHaveAttribute("aria-pressed", "true");
  await expect(html).not.toHaveAttribute("data-theme");
  for (const theme of ["light", "dark", "forest"]) {
    await page.getByTestId(`settings.theme.${theme}`).click();
    await expect(html).toHaveAttribute("data-theme", theme);
    await expect(page.getByTestId(`settings.theme.${theme}`)).toHaveAttribute("aria-pressed", "true");
    expect(await stored()).toBe(theme);
  }
  await page.getByTestId("settings.theme.system").click();
  await expect(html).not.toHaveAttribute("data-theme");
  expect(await stored()).toBe("system");

  // Dark survives a reload, and the theme is on <html> before the first stylesheet applies: theme.js is a classic,
  // blocking script ahead of the CSS link in the served page, and an init-script observer sees the attribute before
  // any stylesheet exists.
  await page.getByTestId("settings.theme.dark").click();
  const served = await (await page.request.get(`${user.base}/app/settings`)).text();
  const script = served.indexOf('src="/app/theme.js"');
  const css = served.search(/<link[^>]+rel="stylesheet"/);
  expect(script, "theme.js is in the page").toBeGreaterThan(0);
  expect(css, "the CSS link is in the page").toBeGreaterThan(0);
  expect(script, "theme.js comes before the CSS").toBeLessThan(css);
  expect(served.slice(served.lastIndexOf("<script", script), script)).not.toMatch(/async|defer|module/);
  await page.context().addInitScript(() => {
    new MutationObserver((_, observer) => {
      if (document.styleSheets.length > 0 || document.querySelector('link[rel="stylesheet"]')) {
        (window as unknown as { __themeAtCss: string }).__themeAtCss = document.documentElement.dataset.theme ?? "";
        observer.disconnect();
      }
    }).observe(document, { childList: true, subtree: true });
  });
  await page.reload();
  await expect(page.getByTestId("settings.account.email")).toHaveText(user.email.toLowerCase());
  await expect(html).toHaveAttribute("data-theme", "dark");
  await expect(page.getByTestId("settings.theme.dark")).toHaveAttribute("aria-pressed", "true");
  expect(await page.evaluate(() => (window as unknown as { __themeAtCss: string }).__themeAtCss)).toBe("dark");
  const background = await page.evaluate(() => getComputedStyle(document.body).backgroundColor);
  expect(background, "dark paints a dark background").not.toBe("rgb(255, 255, 255)");
});

test("settings_aiApp: the picker lists the six apps, defaults to Vibe and persists in localStorage (AC 39)", async ({
  page,
}) => {
  const user = await deckUser();
  await openSettings(page, user);
  const picker = page.getByTestId("settings.aiApp");
  await expect(picker).toHaveValue("vibe");
  expect(await picker.locator("option").allTextContents()).toEqual([
    "Vibe",
    "Claude",
    "ChatGPT",
    "Perplexity",
    "Grok",
    "Copy only",
  ]);
  await picker.selectOption({ label: "ChatGPT" });
  expect(await page.evaluate(() => localStorage.getItem("aiApp"))).toBe("chatgpt");
  await page.reload();
  await expect(page.getByTestId("settings.aiApp")).toHaveValue("chatgpt");
});

test.describe(() => {
  test.skip(({ browserName }) => browserName !== "chromium", "clipboard permission is granted in Chromium only");
  test.use({ permissions: ["clipboard-read", "clipboard-write"] });
  test("settings_aiAppDrivesAsk: the app picked in Settings is the one Ask opens (AC 39 → AC 17)", async ({
    page,
    context,
  }) => {
    await context.route(
      (url) => url.hostname !== "127.0.0.1",
      (route) => route.fulfill({ status: 200, contentType: "text/html", body: "" }),
    );
    const user = await deckUser();
    await openSettings(page, user);
    await page.getByTestId("settings.aiApp").selectOption("chatgpt");
    await page.getByTestId("nav.cards").click();
    await page.getByTestId("nav.study").click();
    await page.waitForURL(`${user.base}/app/`);
    await expect(page.getByTestId("study.front")).toHaveText("greeting");
    await page.keyboard.press("Space");
    await page.keyboard.press("r");
    const [tab] = await Promise.all([context.waitForEvent("page"), page.getByTestId("study.report.ask").click()]);
    expect(tab.url()).toMatch(/^https:\/\/chatgpt\.com\/\?q=/);
  });
});

test("settings_signOut: DELETE /oauth/session, cookie cleared, refresh refused, a reload and a second tab end signed out; preferences kept (AC 40)", async ({
  page,
  context,
}) => {
  const user = await deckUser();
  await page.clock.install();
  await openSettings(page, user);
  await page.getByTestId("settings.theme.forest").click();
  await page.getByTestId("settings.aiApp").selectOption("claude");

  // A second tab, signed in through the shared cookie, its access token in its own memory.
  const second = await context.newPage();
  await second.clock.install();
  await second.goto(`${user.base}/app/`);
  await expect(second.getByTestId("study.front")).toHaveText("greeting");

  const before = await cookie(page);
  expect(before).toBeTruthy();
  const calls: string[] = [];
  page.on("request", (request) => calls.push(`${request.method()} ${new URL(request.url()).pathname}`));
  const signOut = page.waitForResponse((r) => r.url().endsWith("/oauth/session") && r.request().method() === "DELETE");
  await page.getByTestId("settings.signOut").click(); // no confirmation
  expect((await signOut).status()).toBe(204);
  await expect(page.getByTestId("signIn.google")).toBeVisible();
  expect(calls).toContain("DELETE /oauth/session");
  expect(await cookie(page), "the cookie is cleared").toBeUndefined();
  expect(await refreshWith(before!, user.base), "the old refresh token is revoked").toBe(401);
  // Study (mounted under Cards) stops fetching once signed out: an hour on and a tab switch load nothing.
  calls.length = 0;
  await page.clock.fastForward("01:01:00");
  await page.evaluate(() => document.dispatchEvent(new Event("visibilitychange")));
  await page.waitForTimeout(500);
  expect(
    calls.filter((call) => !call.startsWith("DELETE /oauth/session")),
    "nothing fetched after sign out",
  ).toEqual([]);

  await page.reload();
  await expect(page.getByTestId("signIn.google")).toBeVisible();
  // Device preferences stay (decision 9).
  expect(await page.evaluate(() => [localStorage.getItem("theme"), localStorage.getItem("aiApp")])).toEqual([
    "forest",
    "claude",
  ]);
  await expect(page.locator("html")).toHaveAttribute("data-theme", "forest");

  // The second tab's token expires; its next refresh is refused and it ends on the sign-in screen.
  await second.clock.fastForward("01:01:00");
  const refused = second.waitForResponse((r) => r.url().endsWith("/oauth/session/refresh"));
  await second.evaluate(() => document.dispatchEvent(new Event("visibilitychange")));
  expect((await refused).status()).toBe(401);
  await expect(second.getByTestId("signIn.google")).toBeVisible();
  await expect(second.getByTestId("signIn.error")).toHaveText("You were signed out. Sign in again.");
});

test("settings_deleteAlert: the alert's copy, Cancel focused, Cancel keeps everything (AC 41)", async ({ page }) => {
  const user = await deckUser();
  await openSettings(page, user);
  const deletes: string[] = [];
  page.on("request", (r) => r.method() === "DELETE" && deletes.push(new URL(r.url()).pathname));
  await page.getByTestId("settings.deleteAccount").click();
  const alert = page.getByRole("alertdialog").or(page.getByRole("dialog").filter({ hasText: "Delete your account?" }));
  await expect(alert).toBeVisible();
  await expect(alert).toContainText("Delete your account?");
  await expect(alert).toContainText(
    "Your deck, reviews, activity and feedback are deleted from the server. This can't be undone.",
  );
  await expect(page.getByTestId("settings.deleteAccount.cancel")).toBeFocused();
  await expect(page.getByTestId("settings.deleteAccount.cancel")).toHaveText("Cancel");
  await expect(page.getByTestId("settings.deleteAccount.confirm")).toHaveText("Delete Account");
  await page.getByTestId("settings.deleteAccount.cancel").click();
  await expect(page.getByTestId("settings.deleteAccount.confirm")).toBeHidden();
  expect(deletes).toEqual([]);
  expect((await rest(user, "GET", "/notes")).length).toBe(1);
});

test.describe(() => {
  test.use({ allowConsole: { patterns: [expectedSignedOut401, /status of 500 .*\/me$/] } });
  test("settings_deleteFailure: a failed DELETE /me says so and nothing changes (AC 41)", async ({ page, context }) => {
    const user = await deckUser();
    await openSettings(page, user);
    await context.route(
      (url) => url.pathname === "/me",
      (route) => (route.request().method() === "DELETE" ? route.fulfill({ status: 500, body: "" }) : route.fallback()),
    );
    await page.getByTestId("settings.deleteAccount").click();
    await page.getByTestId("settings.deleteAccount.confirm").click();
    // An alert as iOS (design §13 item 1), its one button OK.
    const error = page.getByTestId("settings.error");
    await expect(error).toBeVisible();
    await expect(error).toContainText("Couldn't delete your account. Try again.");
    const ok = error.getByRole("button");
    await expect(ok).toHaveCount(1);
    await expect(ok).toHaveText("OK");
    await ok.click();
    await expect(error).toBeHidden();
    await expect(page.getByTestId("settings.account.email")).toHaveText(user.email.toLowerCase());
    await expect(page.getByTestId("signIn.google")).toHaveCount(0);
    expect(await cookie(page)).toBeTruthy();
    expect((await rest(user, "GET", "/notes")).length).toBe(1);
  });
});

test.describe(() => {
  test("settings_deleteAccount: confirm → DELETE /me → cookie cleared → sign-in; signing in again is a fresh, empty account; preferences kept (AC 41)", async ({
    page,
  }) => {
    const user = await deckUser();
    const before = await rest(user, "GET", "/me");
    await openSettings(page, user);
    await page.getByTestId("settings.theme.dark").click();
    await page.getByTestId("settings.aiApp").selectOption("grok");
    const oldCookie = await cookie(page);

    const order: string[] = [];
    page.on("response", (r) => {
      const path = new URL(r.url()).pathname;
      if (r.request().method() === "DELETE") order.push(`DELETE ${path} ${r.status()}`);
    });
    await page.getByTestId("settings.deleteAccount").click();
    await page.getByTestId("settings.deleteAccount.confirm").click();
    await expect(page.getByTestId("signIn.google")).toBeVisible();
    await expect.poll(() => order).toEqual(["DELETE /me 204", "DELETE /oauth/session 204"]);
    expect(await cookie(page), "the cookie is cleared").toBeUndefined();
    expect(await refreshWith(oldCookie!, user.base)).toBe(401);

    // The account really is gone: its PAT no longer works.
    const gone = await fetch(new URL("/notes", user.base), { headers: { Authorization: `Bearer ${user.token}` } });
    expect(gone.status).toBe(401);

    // The same fake email signs in to a new, empty account.
    await page.getByTestId("signIn.google").click();
    await page.waitForURL(`${user.base}/app/`);
    await expect(page.getByTestId("study.message")).toHaveText("No cards yet");
    await page.getByTestId("nav.cards").click();
    await page.getByTestId("nav.settings").click();
    await expect(page.getByTestId("settings.account.email")).toHaveText(user.email.toLowerCase());
    const fresh = await newUser(user.base, user.email);
    expect((await rest(fresh, "GET", "/me")).id, "a new account id").not.toBe(before.id);
    expect(await rest(fresh, "GET", "/notes")).toEqual([]);

    // Device preferences stay (decision 9).
    expect(await page.evaluate(() => [localStorage.getItem("theme"), localStorage.getItem("aiApp")])).toEqual([
      "dark",
      "grok",
    ]);
    await expect(page.getByTestId("settings.aiApp")).toHaveValue("grok");
    await expect(page.locator("html")).toHaveAttribute("data-theme", "dark");
  });
});

// ---------- Access tokens (ACs 42–44) ----------

async function openTokens(page: Page, user: User) {
  await openSettings(page, user);
  await page.getByTestId("settings.tokens").click();
  await page.waitForURL(`${user.base}/app/settings/tokens`);
}

async function tokenList(
  user: User,
): Promise<{ id: string; name: string; scope: string; expires_at: string | null }[]> {
  return rest(user, "GET", "/me/tokens");
}

test("tokens_list: rows with name and detail, stats tokens hidden, Back returns to Settings (AC 42)", async ({
  page,
}) => {
  const user = await deckUser();
  const widget = await (await asApp(user, "POST", "/me/tokens", { name: "Widget", scope: "stats" })).json();
  const expiring = await (await asApp(user, "POST", "/me/tokens", { name: "Laptop", expires_in_days: 30 })).json();
  const yearly = await (await asApp(user, "POST", "/me/tokens", { name: "Server", expires_in_days: 365 })).json();
  const all = await tokenList(user);
  const e2e = all.find((t) => t.name === "e2e")!;
  await openTokens(page, user);
  await expect(page.getByTestId(`tokens.row.${e2e.id}`)).toBeVisible();
  await expect(page.getByTestId(`tokens.row.${widget.id}`)).toHaveCount(0);
  await expect(page.locator('[data-testid^="tokens.row."]:not([data-testid$=".revoke"])')).toHaveCount(3);
  // The e2e PAT was used to seed the deck; the new one never was.
  await expect(page.getByTestId(`tokens.row.${e2e.id}`)).toContainText("e2e");
  // Design §13 item 3: no "Never expires"; dates of the current year drop the year, others keep it.
  const year = String(new Date().getFullYear());
  const detail = async (id: string) =>
    ((await page.getByTestId(`tokens.row.${id}`).locator("small").textContent()) ?? "").replace(/\s+/g, " ").trim();
  expect(await detail(e2e.id)).toMatch(/^Created \d{1,2} \w{3} · Last used .+$/);
  expect(await detail(e2e.id)).not.toContain("xpires");
  const expiringDetail = await detail(expiring.id);
  const expiresYear = String(new Date(expiring.expires_at).getFullYear());
  expect(expiringDetail).toMatch(/^Created \d{1,2} \w{3} · Never used · Expires \d{1,2} \w{3}( \d{4})?$/);
  // 30 days on: the year shows only when it isn't this year (from 2 Dec, the expiry is next year).
  expect(expiringDetail.endsWith(` ${expiresYear}`), "30 days on").toBe(expiresYear !== year);
  expect(await detail(yearly.id)).toMatch(new RegExp(`· Expires \\d{1,2} \\w{3} ${Number(year) + 1}$`));
  // Each part stays on one line (no break inside "Last used 2 hours ago").
  for (const part of await page.getByTestId(`tokens.row.${e2e.id}`).locator("small span").all())
    expect(await part.evaluate((n) => getComputedStyle(n).whiteSpace)).toBe("nowrap");
  await expect(page.getByTestId(`tokens.row.${e2e.id}.revoke`)).toHaveText("Revoke");
  const red = await page.getByTestId(`tokens.row.${e2e.id}.revoke`).evaluate((n) => getComputedStyle(n).color);
  expect(red, "Revoke is destructive red").toMatch(/^rgb\((2[0-5]\d|1[5-9]\d), \d{1,2}, \d{1,2}\)$/);
  await page.getByTestId("tokens.back").click();
  await page.waitForURL(`${user.base}/app/settings`);
  await expect(page.getByTestId("settings.tokens")).toBeVisible();
});

test.describe(() => {
  test.use({ allowConsole: { patterns: [expectedSignedOut401, /status of 500 .*\/me\/tokens\//] } });
  test("tokens_revoke: Revoke asks first; a failure restores the row with its message; then revoke removes it (AC 42)", async ({
    page,
    context,
  }) => {
    const user = await deckUser();
    const spare = await (await asApp(user, "POST", "/me/tokens", { name: "Spare" })).json();
    await openTokens(page, user);
    const row = page.getByTestId(`tokens.row.${spare.id}`);
    await expect(row).toBeVisible();
    const deletes: string[] = [];
    page.on("request", (r) => r.method() === "DELETE" && deletes.push(r.url()));

    // Design §13 item 5: an alert first, Cancel focused; Cancel sends nothing.
    await page.getByTestId(`tokens.row.${spare.id}.revoke`).click();
    const alert = page.getByRole("alertdialog");
    await expect(alert).toContainText("Revoke “Spare”?");
    await expect(alert).toContainText("Scripts and agents using it stop working.");
    await expect(page.getByTestId("tokens.revoke.cancel")).toBeFocused();
    await expect(page.getByTestId("tokens.revoke.confirm")).toHaveText("Revoke");
    await page.getByTestId("tokens.revoke.cancel").click();
    await expect(alert).toBeHidden();
    await expect(row).toBeVisible();
    expect(deletes).toEqual([]);
    const revoke = async () => {
      await page.getByTestId(`tokens.row.${spare.id}.revoke`).click();
      await page.getByTestId("tokens.revoke.confirm").click();
    };

    let fail = true;
    await context.route(`**/me/tokens/${spare.id}`, (route) =>
      fail && route.request().method() === "DELETE" ? route.fulfill({ status: 500, body: "" }) : route.fallback(),
    );
    await revoke();
    await expect(page.getByTestId("tokens.error")).toHaveText("Couldn't revoke the token. Try again.");
    await expect(row).toBeVisible();
    expect((await tokenList(user)).some((t) => t.id === spare.id)).toBe(true);

    fail = false;
    const revoked = page.waitForResponse((r) => r.url().endsWith(`/me/tokens/${spare.id}`));
    await revoke();
    expect((await revoked).status()).toBe(204);
    await expect(row).toHaveCount(0);
    await expect(page.getByTestId("tokens.error")).toHaveCount(0);
    expect((await tokenList(user)).some((t) => t.id === spare.id)).toBe(false);
    await page.reload();
    await expect(page.locator('[data-testid^="tokens.row."]:not([data-testid$=".revoke"])')).toHaveCount(1);
  });
});

for (const variant of [
  { expiry: null, label: "Never" },
  { expiry: "30", label: "30 days" },
] as const) {
  test.describe(() => {
    test.use({ permissions: [] });
    test(`tokens_create_${variant.label.replace(" ", "")}: name, expiry (default Never), value once, Copy, Done, gone; works as a PAT (AC 43, 44)`, async ({
      page,
      context,
      browserName,
    }) => {
      if (browserName === "chromium") await context.grantPermissions(["clipboard-read", "clipboard-write"]);
      const user = await deckUser();
      await openTokens(page, user);
      await page.getByTestId("tokens.add").click();
      const name = page.getByTestId("tokens.name");
      await expect(name).toBeFocused();
      await expect(page.getByTestId("tokens.expiry")).toHaveValue("never"); // user, 2026-11-30: default Never
      expect(await page.getByTestId("tokens.expiry").locator("option").allTextContents()).toEqual([
        "Never",
        "30 days",
        "90 days",
        "1 year",
      ]);
      await expect(page.getByTestId("tokens.create")).toBeDisabled();
      await name.fill("   ");
      await expect(page.getByTestId("tokens.create")).toBeDisabled();
      await name.fill("x".repeat(70));
      await expect(name).toHaveValue("x".repeat(60));
      await name.fill(`Laptop ${variant.label}`);
      await expect(page.getByTestId("tokens.create")).toBeEnabled();
      if (variant.expiry) await page.getByTestId("tokens.expiry").selectOption(variant.expiry);

      const request = page.waitForRequest((r) => r.url().endsWith("/me/tokens") && r.method() === "POST");
      await page.getByTestId("tokens.create").click();
      expect((await request).postDataJSON()).toEqual({
        name: `Laptop ${variant.label}`,
        scope: "deck",
        expires_in_days: variant.expiry ? Number(variant.expiry) : null,
      });
      const value = page.getByTestId("tokens.value");
      await expect(value).toHaveText(/^\S{20,}$/);
      const token = (await value.textContent())!.trim();
      expect(await value.evaluate((n) => getComputedStyle(n).fontFamily)).toMatch(/mono|Menlo|Courier|SF Mono/i);
      await expect(page.getByText("You won't see this token again.")).toBeVisible();
      if (browserName === "chromium") {
        await page.getByTestId("tokens.copy").click();
        await expect(page.getByTestId("tokens.copy")).toHaveText("Copied");
        expect(await page.evaluate(() => navigator.clipboard.readText())).toBe(token);
      }

      // AC 44: the new token works as a PAT.
      const notes = await fetch(new URL("/notes", user.base), { headers: { Authorization: `Bearer ${token}` } });
      expect(notes.status).toBe(200);
      expect((await notes.json()).length).toBe(1);
      const listed = (await tokenList(user)).find((t) => t.name === `Laptop ${variant.label}`)!;
      if (variant.expiry) {
        const days = (Date.parse(listed.expires_at!) - Date.now()) / 86_400_000;
        expect(days).toBeGreaterThan(29.9);
        expect(days).toBeLessThan(30.1);
      } else expect(listed.expires_at).toBeNull();

      // The browser's Back can't lose the value: it stays shown until Done.
      await page.goBack().catch(() => {});
      await page.waitForTimeout(300);
      await expect(page.getByTestId("tokens.value")).toHaveText(token);
      await page.keyboard.press("Escape");
      await expect(page.getByTestId("tokens.value")).toHaveText(token);
      await page.getByTestId("tokens.done").click();
      await expect(page.getByTestId("tokens.value")).toHaveCount(0);
      await expect(page.getByTestId(`tokens.row.${listed.id}`)).toBeVisible();
      if (variant.expiry) await expect(page.getByTestId(`tokens.row.${listed.id}`)).toContainText("Expires ");
      else await expect(page.getByTestId(`tokens.row.${listed.id}`)).not.toContainText("xpires");
      expect(await page.content(), "the value is gone from the DOM").not.toContain(token);
      await page.reload();
      await expect(page.getByTestId(`tokens.row.${listed.id}`)).toBeVisible();
      expect(await page.content()).not.toContain(token);
    });
  });
}

test("tokens_cancel: Cancel closes the form and creates nothing (AC 43)", async ({ page }) => {
  const user = await deckUser();
  await openTokens(page, user);
  await page.getByTestId("tokens.add").click();
  await page.getByTestId("tokens.name").fill("Never made");
  await page.getByTestId("tokens.cancel").click();
  await expect(page.getByTestId("tokens.name")).toHaveCount(0);
  expect((await tokenList(user)).map((t) => t.name)).toEqual(["e2e"]);
});

test.describe(() => {
  test.use({ allowConsole: { patterns: [expectedSignedOut401, /status of (422|500) .*\/me\/tokens$/] } });
  test("tokens_limit: the 21st token is refused with the 20-token message; other errors say so (AC 43)", async ({
    page,
    context,
  }) => {
    const user = await deckUser();
    for (let i = 2; i <= 20; i++) expect((await asApp(user, "POST", "/me/tokens", { name: `t${i}` })).status).toBe(201);
    await openTokens(page, user);
    await expect(page.locator('[data-testid^="tokens.row."]:not([data-testid$=".revoke"])')).toHaveCount(20);
    await page.getByTestId("tokens.add").click();
    await page.getByTestId("tokens.name").fill("One too many");
    const refused = page.waitForResponse((r) => r.url().endsWith("/me/tokens") && r.request().method() === "POST");
    await page.getByTestId("tokens.create").click();
    expect((await refused).status()).toBe(422);
    await expect(page.getByTestId("tokens.error")).toHaveText("You have 20 tokens. Revoke one first.");
    await expect(page.getByTestId("tokens.value")).toHaveCount(0);

    await context.route(
      (url) => url.pathname === "/me/tokens",
      (route) => (route.request().method() === "POST" ? route.fulfill({ status: 500, body: "" }) : route.fallback()),
    );
    await page.getByTestId("tokens.create").click();
    await expect(page.getByTestId("tokens.error")).toHaveText("Couldn't create the token. Try again.");
    expect((await tokenList(user)).length).toBe(20);
  });
});
