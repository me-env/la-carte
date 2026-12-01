import { randomUUID } from "node:crypto";
import { addNote, expect, newUser, shot, signIn, test } from "./helpers";

// Spec 034 phase 2 screenshots: every listed state at 390 × 844, 768 × 1024 and 1440 × 900 (2×), light and dark in
// Chromium; WebKit at 390 and 1440 light. Full window, web-<screen>-<state>-<width>-<scheme>.png.

const sizes = [
  { width: 390, height: 844 },
  { width: 768, height: 1024 },
  { width: 1440, height: 900 },
];

for (const size of sizes) {
  for (const scheme of ["light", "dark"] as const) {
    test.describe(() => {
      test.use({
        viewport: size,
        deviceScaleFactor: 2,
        colorScheme: scheme,
        hasTouch: size.width === 390,
        // The not-found note's 404 and the 422 are logged by the browser; WebKit's screenshot injects a <style> the
        // CSP refuses (phase 1 measured it). The functional tests hold AC 35 at zero.
        allowConsole: {
          patterns: [
            /Failed to load resource|\/oauth\/session\/refresh/,
            /^style-src-elem blocked inline on \/app\//,
            /^Refused to apply a stylesheet because its hash, its nonce, or 'unsafe-inline' does not appear/,
          ],
        },
      });
      test(`cardsScreens_${size.width}_${scheme}`, async ({ page, browserName }) => {
        test.skip(
          browserName === "webkit" && (scheme !== "light" || size.width === 768),
          "WebKit: 390 and 1440 light only (spec 034)",
        );
        test.setTimeout(120_000);
        // From 1024 px the shell (phase 4): the sidebar replaces study.deck, editor.close and deck.menu.cancel
        // (spec 034 AC 49); desktop-screens.spec.ts owns the renders web-app.md §14.12 lists, not written here then.
        const wide = size.width >= 1024;
        const capture = (state: string) =>
          wide && ["deck-menu", "editor-new-basic"].includes(state)
            ? Promise.resolve()
            : shot(page, browserName, `web-${state}-${size.width}-${scheme}`);
        const closeEditor = () => page.getByTestId(wide ? "nav.cards" : "editor.close").click();
        const user = await newUser();
        const base = user.base;
        await addNote(user, "basic", { front: "greeting", back: "hello" });
        await addNote(user, "basic", { front: "Capital of France?", back: "Paris" }, [{ prompt: ["front"] }]);
        await addNote(
          user,
          "basic",
          {
            front: "What is the name of the long, narrow inlet of the sea between high cliffs, typical of Norway?",
            back: "A fjord, carved by glaciers during the last ice age",
          },
          [{ prompt: ["front"] }],
        );
        await addNote(user, "basic", { front: "gratitude", back: "thank you" });
        const ada = await addNote(
          user,
          "person",
          { photo: `${base}/icon.png`, name: "Ada Lovelace", description: "First programmer" },
          [{ prompt: ["photo"] }, { prompt: ["name"] }],
        );

        await signIn(page, user);
        await page.getByTestId(wide ? "nav.cards" : "study.deck").click();
        await expect(page.getByTestId("deck.count")).toBeVisible();
        await capture("deck-list");

        await page.getByTestId("deck.search").fill("gr");
        await expect.poll(() => page.locator('[data-testid^="deck.row."][data-testid$=".due"]').count()).toBe(3); // greeting, gratitude, "programmer"
        await capture("deck-search");
        await page.getByTestId("deck.search").fill("zzz");
        await expect(page.getByTestId("deck.message")).toHaveText("No matches");
        await capture("deck-nomatch");
        await page.getByTestId("deck.search").fill("");
        await expect(page.getByTestId("deck.count")).toBeVisible();
        await page.getByTestId("deck.search").blur();

        await page.getByTestId(`deck.row.${ada.id}`).click({ button: "right" });
        await expect(page.getByTestId(`deck.row.${ada.id}.delete`)).toBeVisible();
        await capture("deck-menu");
        if (wide) await page.keyboard.press("Escape");
        else await page.getByTestId("deck.menu.cancel").click();
        await expect(page.getByTestId(`deck.row.${ada.id}.delete`)).toBeHidden();

        await page.getByTestId("deck.add").click();
        await expect(page.getByTestId("editor.front")).toBeVisible();
        await capture("editor-new-basic");
        await page.getByTestId("editor.front").fill("bonjour");
        await page.getByTestId("editor.direction.front-back").click();
        await page.getByTestId("editor.direction.back-front").click();
        await expect(page.getByTestId("editor.directionsHint")).toBeVisible();
        await capture("editor-invalid");
        await closeEditor();
        await expect(page.getByTestId("editor.discard")).toBeVisible();
        await capture("editor-discard");
        await page.getByTestId("editor.discard").click();
        await expect(page).toHaveURL(/\/app\/cards$/);

        await page.waitForTimeout(100);
        await page.getByTestId("deck.add").click();
        await page.getByTestId("editor.type.person").click();
        await page.getByTestId("editor.photo").fill(`${base}/icon.png`);
        await page.getByTestId("editor.name").fill("Grace Hopper");
        await page.getByTestId("editor.direction.name-photo+description").click();
        await expect(page.getByTestId("editor.photoPreview")).toBeVisible();
        await capture("editor-new-person");
        await closeEditor();
        await page.getByTestId("editor.discard").click();
        await expect(page).toHaveURL(/\/app\/cards$/);

        await page.getByTestId(`deck.row.${ada.id}`).click();
        await expect(page.getByTestId("editor.photoPreview")).toBeVisible();
        await expect(page.getByTestId("editor.name")).toHaveValue("Ada Lovelace");
        await capture("editor-edit-person");

        await page.goto(`${base}/app/cards/${randomUUID()}`);
        await expect(page.getByTestId("editor.message")).toBeVisible();
        await capture("editor-notfound");
      });
    });
  }
}
