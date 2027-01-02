import type { BrowserContext, Page, Route } from "@playwright/test";
import { addCards, addPerson, expect, expectedSignedOut401, newUser, shot, signIn, test } from "./helpers";

// Spec 067 (offline launch) in a real browser: ACs 5–10 and the browser side of 14–15 (vitest owns their logic).

const schemes = ["light", "dark"] as const;
const name = (state: string, scheme: string) => `web-${state}-390-${scheme}`;

// Stalled and aborted API calls are logged by the browser; WebKit's page.screenshot injects a <style> the CSP refuses.
const allowConsole = {
  patterns: [
    expectedSignedOut401,
    /Failed to load resource|net::ERR_|Load failed|cancelled|The network connection was lost|aborted|status of 500/i,
    /^style-src-elem blocked inline on \/app\/$/,
    /^Refused to apply a stylesheet because its hash, its nonce, or 'unsafe-inline' does not appear/,
  ],
};

/** Holds every matching request until `release()`, which drops them (a stalled network never delivered them) and
 *  lets later ones through. */
async function stall(context: BrowserContext, patterns: string[]) {
  const held: Route[] = [];
  let released = false;
  const handler = (route: Route) => {
    if (released) return route.continue();
    held.push(route);
  };
  for (const pattern of patterns) await context.route(pattern, handler);
  return async () => {
    released = true;
    for (const pattern of patterns) await context.unroute(pattern, handler);
    await Promise.all(held.map((route) => route.abort().catch(() => undefined)));
  };
}

/** Delays every matching request by `ms`, then lets it through. */
async function delay(context: BrowserContext, pattern: string, ms: number) {
  await context.route(pattern, async (route) => {
    await new Promise((resolve) => setTimeout(resolve, ms));
    await route.continue().catch(() => undefined);
  });
}

/** When the page's next `GET /cards/due` leaves. */
function queueRequest(page: Page): Promise<number> {
  return new Promise((resolve) =>
    page.on("request", (request) => {
      if (/\/cards\/due/.test(request.url())) resolve(Date.now());
    }),
  );
}

const until = (page: Page, at: number) => page.waitForTimeout(Math.max(0, at - Date.now()));

/** AC 5: the logo at rest (64 px, centred) above the message, the retry below. */
async function expectOfflineLayout(page: Page, message: string) {
  await expect(page.getByTestId("study.message")).toHaveText(message);
  const logo = page.getByTestId("study.offlineLogo");
  await expect(logo).toBeVisible();
  await expect(logo).toHaveAttribute("aria-label", "Alfred la Carte");
  const logoBox = (await logo.boundingBox())!;
  const messageBox = (await page.getByTestId("study.message").boundingBox())!;
  const retryBox = (await page.getByTestId("study.retry").boundingBox())!;
  expect(Math.round(logoBox.width), "logo width").toBe(64);
  expect(Math.round(logoBox.height), "logo height").toBe(64);
  const centre = (box: { x: number; width: number }) => box.x + box.width / 2;
  expect(Math.abs(centre(logoBox) - centre(messageBox)), "logo centred over the message").toBeLessThanOrEqual(1);
  expect(Math.abs(centre(retryBox) - centre(messageBox)), "retry centred under the message").toBeLessThanOrEqual(1);
  expect(logoBox.y + logoBox.height, "logo above the message").toBeLessThanOrEqual(messageBox.y + 1);
  expect(retryBox.y, "retry below the message").toBeGreaterThanOrEqual(messageBox.y + messageBox.height - 1);
  await expect(page.getByTestId("study.loading")).toHaveCount(0);
  await expect(page.getByTestId("study.card")).toHaveCount(0);
}

for (const scheme of schemes) {
  test.describe(() => {
    test.use({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 2, colorScheme: scheme, allowConsole });

    test(`offline_stalledLaunch_${scheme}: loading mark from 2 s, "No internet connection" by 12 s, retry recovers (AC 5–7, 10)`, async ({
      page,
      context,
      browserName,
    }) => {
      test.setTimeout(90_000);
      const user = await newUser();
      await addCards(user, [["greeting", "hello"]]);
      await signIn(page, user);
      await expect(page.getByTestId("study.front")).toHaveText("greeting");

      const release = await stall(context, ["**/oauth/session/refresh", "**/cards/due**", "**/stats**"]);
      const launched = Date.now();
      await page.reload();
      const loading = page.getByTestId("study.loading");
      expect(Date.now() - launched, "reload returned too late for the 1.5 s check").toBeLessThan(1_500);
      await until(page, launched + 1_500);
      await expect(loading, "no loading mark before 2 s").toHaveCount(0);
      await until(page, launched + 2_500);
      await expect(loading, "loading mark from 2 s").toBeVisible();
      await expect(loading.locator("svg"), "the loading mark is the logo").toHaveCount(1);
      await shot(page, browserName, name("study-loading-slow", scheme));
      await until(page, launched + 9_000);
      await expect(loading, "loading mark until the offline screen").toBeVisible();

      await expect(page.getByTestId("study.message")).toHaveText("No internet connection", {
        timeout: Math.max(100, launched + 12_000 - Date.now()),
      });
      test.info().annotations.push({ type: "AC 6", description: `offline after ${Date.now() - launched} ms` });
      await expectOfflineLayout(page, "No internet connection");
      await expect(page.getByTestId("signIn.google")).toHaveCount(0);
      await shot(page, browserName, name("study-offline-no-connection", scheme));

      await release();
      await page.waitForTimeout(1_500); // a retry within 1 s of the failure is bug-checked in offline_quickRetry
      await page.getByTestId("study.retry").click();
      await expect(page.getByTestId("study.front")).toHaveText("greeting");
    });

    test(`offline_server_${scheme}: a 500 says "Can't reach your deck" with the same layout (AC 5)`, async ({
      page,
      context,
      browserName,
    }) => {
      const user = await newUser();
      await addCards(user, [["greeting", "hello"]]);
      await context.route("**/cards/due**", (route) => route.fulfill({ status: 500, body: '{"detail":"boom"}' }));
      await signIn(page, user);
      await expectOfflineLayout(page, "Can't reach your deck");
      await shot(page, browserName, name("study-offline-server", scheme));
      await context.unroute("**/cards/due**");
      await page.getByTestId("study.retry").click();
      await expect(page.getByTestId("study.front")).toHaveText("greeting");
    });
  });
}

test.describe(() => {
  test.use({ allowConsole });

  test("offline_browserOffline: no network says 'No internet connection'; an aborted request online says 'Can't reach your deck' (AC 5, 14)", async ({
    page,
    context,
  }) => {
    const user = await newUser();
    await addCards(user, [["greeting", "hello"]]);
    await context.route("**/cards/due**", (route) => route.abort("failed"));
    await signIn(page, user);
    await expectOfflineLayout(page, "Can't reach your deck");
    await context.setOffline(true);
    await page.getByTestId("study.retry").click();
    await expectOfflineLayout(page, "No internet connection");
    await context.setOffline(false);
    await context.unroute("**/cards/due**");
    await page.getByTestId("study.retry").click();
    await expect(page.getByTestId("study.front")).toHaveText("greeting");
  });

  test("offline_quickRetry: after a stalled launch, retry tapped at once with the API back shows the card (AC 7)", async ({
    page,
    context,
  }) => {
    test.setTimeout(60_000);
    const user = await newUser();
    await addCards(user, [["greeting", "hello"]]);
    await signIn(page, user);
    const release = await stall(context, ["**/oauth/session/refresh", "**/cards/due**", "**/stats**"]);
    await page.reload();
    await expect(page.getByTestId("study.retry")).toBeVisible({ timeout: 15_000 });
    await release();
    await page.getByTestId("study.retry").click();
    await expect(page.getByTestId("study.front")).toHaveText("greeting");
  });

  test("loading_fastQueue: a 1 s queue never shows the loading mark (AC 8)", async ({ page, context }) => {
    const user = await newUser();
    await addCards(user, [["greeting", "hello"]]);
    await signIn(page, user);
    await delay(context, "**/cards/due**", 1_000);
    await page.reload();
    let sawLoading = false;
    const front = page.getByTestId("study.front");
    const started = Date.now();
    while (!(await front.isVisible())) {
      if (await page.getByTestId("study.loading").isVisible()) sawLoading = true;
      expect(Date.now() - started, "no card 10 s after a 1 s load").toBeLessThan(10_000);
      await page.waitForTimeout(100);
    }
    expect(sawLoading, "study.loading during a 1 s load").toBe(false);
  });

  test("loading_slowQueue: a 3.5 s queue shows the mark at 2.5 s, not at 1.5 s, and drops it with the card (AC 9, 10)", async ({
    page,
    context,
  }) => {
    const user = await newUser();
    await addCards(user, [["greeting", "hello"]]);
    await signIn(page, user);
    await delay(context, "**/cards/due**", 3_500);
    const sent = queueRequest(page);
    await page.reload();
    const at = await sent;
    const loading = page.getByTestId("study.loading");
    expect(Date.now() - at, "reload returned too late for the 1.5 s check").toBeLessThan(1_500);
    await until(page, at + 1_500);
    await expect(loading, "loading mark at 1.5 s").toHaveCount(0);
    await until(page, at + 2_500);
    await expect(loading, "loading mark at 2.5 s").toBeVisible();
    await expect(page.getByTestId("study.front")).toHaveText("greeting");
    await expect(loading, "loading mark with the card").toHaveCount(0);
  });

  test("offline_photoWithoutNetwork: a photo prompt failing offline stays, unreported (AC 15)", async ({
    page,
    context,
  }) => {
    const user = await newUser();
    await addPerson(user, "Grace Hopper", "Admiral", `${user.base}/qa-offline-photo.png`);
    const reports: string[] = [];
    page.on("request", (request) => {
      if (/\/cards\/[^/]+\/report$/.test(request.url())) reports.push(request.url());
    });
    await context.route("**/qa-offline-photo.png", async (route) => {
      await context.setOffline(true);
      await route.abort("internetdisconnected");
    });
    await signIn(page, user);
    // The failed photo prompt is drawn as the placeholder, which carries `study.front`.
    const placeholder = page.getByTestId("study.front");
    await expect(placeholder).toHaveAttribute("aria-label", "Photo unavailable");
    await expect.poll(() => page.evaluate(() => navigator.onLine)).toBe(false);
    await page.waitForTimeout(2_000);
    await expect(placeholder, "the card stays").toHaveAttribute("aria-label", "Photo unavailable");
    await expect(page.getByTestId("study.message")).toHaveCount(0);
    expect(reports, "no broken_photo report offline").toEqual([]);
    await context.setOffline(false);
  });
});
