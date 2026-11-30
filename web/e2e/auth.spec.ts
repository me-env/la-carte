import {
  addCards,
  BASE,
  DENIED,
  expect,
  expectedSignedOut401,
  newUser,
  signIn,
  test,
  useFakeIdentity,
  watch,
} from "./helpers";

// Spec 034 phase 0 (cookie, Origin) and phase 1 ACs 1, 2, 3, 4, 5, 6 in a real browser against the real API.

test("signIn_screen: logo, title, Apple above Google, empty error slot, privacy link, nothing else (AC 1)", async ({
  page,
}) => {
  await page.goto("/app/");
  const apple = page.getByTestId("signIn.apple");
  const google = page.getByTestId("signIn.google");
  await expect(google).toBeVisible();
  await expect(page.getByRole("heading", { name: "la carte" })).toBeVisible();
  await expect(page.getByText("Sign in to get your deck.")).toBeVisible();
  await expect(apple).toHaveText("Continue with Apple");
  await expect(google).toHaveText("Continue with Google");
  const [a, g] = [await apple.boundingBox(), await google.boundingBox()];
  expect(a!.y + a!.height).toBeLessThanOrEqual(g!.y);
  expect(Math.round(a!.height)).toBe(44);
  expect(Math.round(g!.height)).toBe(44);
  await expect(page.getByTestId("signIn.error")).toHaveText("");
  await expect(page.getByTestId("signIn.privacy")).toHaveAttribute("href", "/privacy");
  // No other control: two buttons and one link.
  await expect(page.locator("button, a, input, select, textarea")).toHaveCount(3);
});

test("signIn_googleFlow: spinner, fake provider, lands on /app/ with no code, state or token anywhere (AC 2, 5)", async ({
  page,
  context,
}) => {
  const user = await newUser();
  await addCards(user, [["greeting", "hello"]]);
  await useFakeIdentity(context, user);
  const urls: string[] = [];
  page.on("framenavigated", (frame) => frame === page.mainFrame() && urls.push(frame.url()));
  let accessToken = "";
  page.on("response", async (response) => {
    if (response.url().endsWith("/oauth/session") && response.request().method() === "POST" && response.ok())
      accessToken = (await response.json()).access_token;
  });
  await page.goto("/app/");
  await page.getByTestId("signIn.google").waitFor();
  // The pressed state lasts until the page leaves: a MutationObserver logs it as it happens.
  const pressed: string[] = [];
  page.on("console", (message) => message.text().startsWith("__pressed ") && pressed.push(message.text().slice(10)));
  await page.evaluate(() => {
    const google = document.querySelector('[data-testid="signIn.google"]')!;
    const apple = document.querySelector<HTMLButtonElement>('[data-testid="signIn.apple"]')!;
    new MutationObserver(() =>
      console.debug(
        `__pressed busy=${google.getAttribute("aria-busy")} spinner=${!!google.querySelector(".animate-spin")} appleDisabled=${apple.disabled}`,
      ),
    ).observe(google.parentElement!, { attributes: true, childList: true, subtree: true });
  });
  await page.getByTestId("signIn.google").click();
  await page.waitForURL(`${BASE}/app/`);
  await expect(page.getByTestId("study.front")).toHaveText("greeting");
  expect(pressed).toContain("busy=true spinner=true appleDisabled=true");

  // Went through the fake provider and the callback; the address bar ends clean.
  expect(urls.some((url) => url.includes("/app/callback?"))).toBe(true);
  expect(page.url()).toBe(`${BASE}/app/`);
  expect(accessToken).toMatch(/\S{20,}/);
  const refresh = (await context.cookies()).find((cookie) => cookie.name === "lc_web")!.value;

  async function storageHoldsNoToken() {
    const seen = await page.evaluate(() => ({
      session: Object.entries(sessionStorage),
      local: Object.entries(localStorage),
      cookie: document.cookie,
      url: location.href,
    }));
    expect(seen.session, "sessionStorage is empty after sign-in").toEqual([]);
    const all = JSON.stringify(seen);
    expect(all).not.toContain(refresh);
    expect(all).not.toMatch(/lc_rt_|lc_web|code=|state=/);
    return all;
  }
  expect(await storageHoldsNoToken()).not.toContain(accessToken);

  // AC 5: a reload and a second tab stay signed in, through the cookie.
  await page.reload();
  await expect(page.getByTestId("study.front")).toHaveText("greeting");
  await storageHoldsNoToken();
  const second = await context.newPage();
  await second.goto("/app/");
  await expect(second.getByTestId("study.front")).toHaveText("greeting");
  expect(await second.evaluate(() => document.cookie)).toBe("");
});

test("session_cookieFlags: lc_web is HttpOnly, SameSite=Strict, Path=/oauth/session, 90 days, not Secure on loopback (A5)", async ({
  page,
  context,
}) => {
  const user = await newUser();
  let setCookie = "";
  page.on("response", async (response) => {
    if (response.url().endsWith("/oauth/session") && response.request().method() === "POST")
      setCookie = (await response.headerValue("set-cookie")) ?? "";
  });
  await signIn(page, user);
  expect(setCookie).toMatch(/^lc_web=lc_rt_/);
  expect(setCookie).toMatch(/HttpOnly/i);
  expect(setCookie).toMatch(/SameSite=Strict/i);
  expect(setCookie).toMatch(/Path=\/oauth\/session/);
  expect(setCookie).toMatch(/Max-Age=7776000/);
  expect(setCookie).not.toMatch(/Secure/i);
  const cookies = await context.cookies();
  expect(cookies.map((cookie) => cookie.name)).toEqual(["lc_web"]);
  const [cookie] = cookies;
  expect(cookie).toMatchObject({ httpOnly: true, sameSite: "Strict", path: "/oauth/session", secure: false });
  expect(cookie!.expires - Date.now() / 1000).toBeGreaterThan(7776000 - 120);
  // The cookie never reaches other routes: the REST API is bearer-only.
  const rest = page.waitForRequest((request) => request.url().includes("/cards/due"));
  await page.reload();
  expect(await (await rest).headerValue("cookie")).toBeNull();
});

test.describe(() => {
  // The browser logs each refused (403) call made from a page.
  test.use({ allowConsole: { patterns: [expectedSignedOut401, /status of 403 .*\/oauth\/session/] } });
  test("session_originRejected: missing or foreign Origin → 403, no CORS header, nothing rotated or revoked (A8)", async ({
    page,
    context,
  }) => {
    const user = await newUser();
    await addCards(user, [["greeting", "hello"]]);
    await signIn(page, user);
    const cookie = async () => (await context.cookies()).find((c) => c.name === "lc_web")?.value;
    const before = await cookie();

    // page.request shares the context's cookie jar, so the lc_web cookie goes with each call.
    for (const origin of [undefined, "http://evil.example", BASE.replace("127.0.0.1", "localhost"), `${BASE}/`]) {
      const headers = origin ? { Origin: origin } : undefined;
      for (const [method, path] of [
        ["POST", "/oauth/session/refresh"],
        ["DELETE", "/oauth/session"],
        ["POST", "/oauth/session"],
      ] as const) {
        const response = await page.request.fetch(`${BASE}${path}`, {
          method,
          headers,
          data: path === "/oauth/session" && method === "POST" ? { code: "x", code_verifier: "y" } : undefined,
        });
        expect(response.status(), `${method} ${path} with Origin ${origin}`).toBe(403);
        expect(response.headers()["access-control-allow-origin"]).toBeUndefined();
      }
    }
    expect(await cookie(), "the cookie was not rotated").toBe(before);

    // A real cross-origin page (another port of 127.0.0.1: same site, so SameSite=Strict lets the cookie through and
    // the Origin check is the only guard) posts a refresh: refused, nothing rotated.
    const other = await context.newPage();
    await other.goto(`${DENIED}/health`);
    const status = await other.evaluate(
      (url) =>
        fetch(url, { method: "POST", credentials: "include", mode: "no-cors" }).then(
          (response) => response.type,
          () => "error",
        ),
      `${BASE}/oauth/session/refresh`,
    );
    expect(status).toBe("opaque");
    expect(await cookie(), "a cross-origin POST did not rotate the cookie").toBe(before);

    // Still signed in: the family is alive.
    await page.reload();
    await expect(page.getByTestId("study.front")).toHaveText("greeting");
  });
});

test("signIn_notAllowed: an account the server doesn't allow shows the iOS copy (AC 3)", async ({ page }) => {
  await page.goto(`${DENIED}/app/`);
  await page.getByTestId("signIn.google").click();
  await page.waitForURL(`${DENIED}/app/`);
  await expect(page.getByTestId("signIn.error")).toHaveText("This account can't be used yet.");
  expect(await page.evaluate(() => sessionStorage.length)).toBe(0);
});

test("signIn_stateMismatch: a callback with a foreign state fails with no request sent (AC 3)", async ({ page }) => {
  const exchanges: string[] = [];
  page.on("request", (request) => request.url().endsWith("/oauth/session") && exchanges.push(request.method()));
  await page.goto(`/app/callback?code=abc&state=forged&iss=${encodeURIComponent(BASE)}`);
  await expect(page.getByTestId("signIn.error")).toHaveText("Couldn't sign in. Try again.");
  expect(page.url()).toBe(`${BASE}/app/`);
  expect(exchanges).toEqual([]);
});

test("session_twoTabsRefreshAtOnce: expired tokens in two tabs both refresh, both stay signed in (AC 6)", async ({
  context,
}) => {
  const user = await newUser();
  await addCards(user, [
    ["greeting", "hello"],
    ["gratitude", "thank you"],
  ]);
  const first = await context.newPage();
  await first.clock.install();
  await signIn(first, user);
  const second = await context.newPage();
  await second.clock.install();
  await second.goto("/app/");
  await expect(second.getByTestId("study.front")).toHaveText("greeting");

  const refreshes: number[] = [];
  context.on("response", (response) => {
    if (response.url().endsWith("/oauth/session/refresh")) refreshes.push(response.status());
  });
  // An hour later both access tokens are expired; both tabs reload their queue at the same moment.
  await Promise.all([first.clock.fastForward("01:01:00"), second.clock.fastForward("01:01:00")]);
  const reloads = [first, second].map((page) => page.waitForResponse((r) => r.url().includes("/cards/due")));
  await Promise.all(
    [first, second].map((page) => page.evaluate(() => document.dispatchEvent(new Event("visibilitychange")))),
  );
  const due = await Promise.all(reloads);
  expect(due.map((response) => response.status())).toEqual([200, 200]);
  expect(refreshes).toEqual([200, 200]);
  for (const page of [first, second]) {
    await expect(page.getByTestId("study.front")).toHaveText("greeting");
    await expect(page.getByTestId("signIn.google")).toHaveCount(0);
  }
  // The family is alive: both tabs reload signed in.
  await Promise.all([first.reload(), second.reload()]);
  for (const page of [first, second]) await expect(page.getByTestId("study.front")).toHaveText("greeting");
});

test("guard_sanity: the CSP listener does catch a violation (so AC 4's zero means something)", async ({
  browser,
  baseURL,
}) => {
  const context = await browser.newContext();
  const problems = await watch(context);
  const page = await context.newPage();
  await page.goto(`${baseURL}/app/`);
  await page.getByTestId("signIn.google").waitFor();
  await page.evaluate(() => {
    const img = document.createElement("img");
    img.src = "data:image/gif;base64,R0lGODlhAQABAAAAACw="; // img-src has no data:
    document.body.append(img);
  });
  await expect.poll(() => problems.csp.length).toBeGreaterThan(0);
  await context.close();
});
