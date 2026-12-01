import type { Page, Route } from "@playwright/test";
import { addCards, EMPTY, expect, newUser, shot, signIn, test } from "./helpers";

// Backlog fix (branch search-clear-web): clearing a search that matched nothing brings the loaded deck back at once.
// "No cards yet" flashed until the unfiltered GET /notes answered. Here that reload is held open while the tests look:
// the rows must already be there, and a MutationObserver (installed before the app loads) records every DOM state in
// which deck.message reads "No cards yet", so even a frame-long flash fails the test. "No cards yet" stays for a
// truly empty deck. Phone layout (390, touch) and the desktop shell (1440).

/** Records, from the first script on, every deck.message text the DOM ever held (deduplicated in order). */
async function recordMessages(page: Page) {
  await page.addInitScript(() => {
    const seen: string[] = [];
    (window as unknown as { __deckMessages: string[] }).__deckMessages = seen;
    const check = () => {
      const text = document.querySelector('[data-testid="deck.message"]')?.textContent?.trim();
      if (text && seen[seen.length - 1] !== text) seen.push(text);
      if (!text && seen[seen.length - 1] !== "") seen.push("");
    };
    new MutationObserver(check).observe(document, { subtree: true, childList: true, characterData: true });
  });
}
const messages = (page: Page) =>
  page.evaluate(() => [...(window as unknown as { __deckMessages: string[] }).__deckMessages]);

/** Holds every unfiltered GET /notes (the list reload) until `release()`; counts them. */
async function holdReload(page: Page) {
  const held: Route[] = [];
  let open = true;
  await page.route(
    (url) => url.pathname === "/notes" && !url.searchParams.get("query"),
    async (route) => {
      if (route.request().method() !== "GET" || !open) return route.continue();
      held.push(route);
    },
  );
  return {
    count: () => held.length,
    release: async () => {
      open = false;
      for (const route of held.splice(0)) await route.continue();
    },
  };
}

const rowCount = (page: Page) =>
  page
    .locator('[data-testid^="deck.row."]')
    .evaluateAll((elements) => elements.filter((e) => /^deck\.row\.[^.]+$/.test(e.dataset.testid ?? "")).length);

const layouts = [
  { name: "phone", viewport: { width: 390, height: 844 }, hasTouch: true },
  { name: "desktop", viewport: { width: 1440, height: 900 }, hasTouch: false },
];

for (const layout of layouts) {
  for (const how of ["clearButton", "backspace"] as const) {
    test.describe(() => {
      test.use({
        viewport: layout.viewport,
        hasTouch: layout.hasTouch,
        deviceScaleFactor: 2,
        // WebKit's page screenshot injects a <style> the CSP refuses (as in cards-screens.spec.ts).
        allowConsole: {
          patterns: [
            /\/oauth\/session\/refresh/,
            /^style-src-elem blocked inline on \/app\//,
            /^Refused to apply a stylesheet because its hash, its nonce, or 'unsafe-inline' does not appear/,
          ],
        },
      });
      test(`searchClear_${how}_${layout.name}: the deck is back at once, no "No cards yet" while the reload is held`, async ({
        page,
        browserName,
      }) => {
        const user = await newUser();
        await addCards(user, [
          ["greeting", "hello"],
          ["grape", "fruit"],
          ["gift", "present"],
        ]);
        await recordMessages(page);
        await signIn(page, user);
        await page.goto(`${user.base}/app/cards`);
        await expect.poll(() => rowCount(page)).toBe(3);
        const search = page.getByTestId("deck.search");

        await search.click();
        await search.pressSequentially("zzz");
        await expect(page.getByTestId("deck.message")).toHaveText("No matches");
        expect(await rowCount(page)).toBe(0);
        await shot(page, browserName, `web-searchClear-noMatches-${layout.name}-${how}`);

        const reload = await holdReload(page);
        const before = (await messages(page)).length;
        if (how === "clearButton") await page.getByTestId("deck.search.clear").click();
        else for (let i = 0; i < 3; i++) await search.press("Backspace");
        await expect(search).toHaveValue("");

        // Immediately (well inside the debounce + a held reload): all three rows, no message at all.
        await expect.poll(() => rowCount(page), { timeout: 250 }).toBe(3);
        await expect(page.getByTestId("deck.message")).toHaveCount(0);
        // Keep the reload held past the 0.3 s debounce and a slow network; the screen must not change.
        await page.waitForTimeout(1500);
        expect(await rowCount(page)).toBe(3);
        await expect(page.getByTestId("deck.message")).toHaveCount(0);
        await expect(page.locator('[data-testid^="deck.row."]').first()).toBeVisible();
        await shot(page, browserName, `web-searchClear-held-${layout.name}-${how}`);
        console.log(`held-reloads ${browserName} ${layout.name} ${how}: ${reload.count()}`);

        await reload.release();
        await page.waitForTimeout(500);
        expect(await rowCount(page)).toBe(3);
        await expect(page.getByTestId("deck.message")).toHaveCount(0);

        const after = (await messages(page)).slice(before);
        expect(after, "deck.message texts after clearing").not.toContain("No cards yet");
        expect(await messages(page), "deck.message texts over the whole test").not.toContain("No cards yet");
      });
    });
  }
}

test.describe(() => {
  test.use({
    viewport: { width: 390, height: 844 },
    hasTouch: true,
    deviceScaleFactor: 2,
    allowConsole: {
      patterns: [
        /\/oauth\/session\/refresh/,
        /^style-src-elem blocked inline on \/app\//,
        /^Refused to apply a stylesheet because its hash, its nonce, or 'unsafe-inline' does not appear/,
      ],
    },
  });
  test("searchClear_emptyDeck: a truly empty deck says No cards yet, also after a search is cleared", async ({
    page,
    browserName,
  }) => {
    test.skip(!EMPTY, "needs the empty API");
    await signIn(page, undefined, EMPTY);
    await page.goto(`${EMPTY}/app/cards`);
    await expect(page.getByTestId("deck.message")).toHaveText("No cards yet");
    await shot(page, browserName, "web-searchClear-emptyDeck-phone");
    const search = page.getByTestId("deck.search");
    await search.click();
    await search.pressSequentially("zzz");
    await expect(page.getByTestId("deck.message")).toHaveText("No matches");
    await page.getByTestId("deck.search.clear").click();
    await expect(page.getByTestId("deck.message")).toHaveText("No cards yet");
    expect(await rowCount(page)).toBe(0);
    await shot(page, browserName, "web-searchClear-emptyDeck-afterClear-phone");
  });
});
