import { addCards, asApp, expect, newUser, shot, signIn, test } from "./helpers";

// Spec 034 phase 3 screenshots: web-settings, web-settings-forest, web-settings-delete, web-settings-error,
// web-tokens-list, web-tokens-revoke, web-tokens-create, web-tokens-created at 390 × 844, 768 × 1024 and 1440 × 900
// (2×), light and dark in Chromium; WebKit at 390 and 1440 light. Full window, web-<screen>-<state>-<width>-<scheme>.png.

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
        // The forced 500 is logged by the browser; WebKit's screenshot injects a <style> the CSP refuses (phase 1
        // measured it). The functional tests (settings.spec.ts) hold AC 45 at zero.
        allowConsole: {
          patterns: [
            /Failed to load resource|\/oauth\/session\/refresh/,
            /^style-src-elem blocked inline on \/app\//,
            /^Refused to apply a stylesheet because its hash, its nonce, or 'unsafe-inline' does not appear/,
          ],
        },
      });
      test(`settingsScreens_${size.width}_${scheme}`, async ({ page, context, browserName }) => {
        test.skip(
          browserName === "webkit" && (scheme !== "light" || size.width === 768),
          "WebKit: 390 and 1440 light only (spec 034)",
        );
        test.setTimeout(120_000);
        // From 1024 px the shell (phase 4): Settings is a sidebar item; desktop-screens.spec.ts owns the renders it
        // lists (web-app.md §14.12), so those names are not written here at that width.
        const wide = size.width >= 1024;
        const capture = (state: string) =>
          wide && ["settings", "tokens-list"].includes(state)
            ? Promise.resolve()
            : shot(page, browserName, `web-${state}-${size.width}-${scheme}`);
        const user = await newUser();
        await addCards(user, [["greeting", "hello"]]);
        await asApp(user, "POST", "/me/tokens", { name: "Claude Desktop", expires_in_days: 90 });
        await asApp(user, "POST", "/me/tokens", { name: "Laptop script" });
        await asApp(user, "POST", "/me/tokens", { name: "Widget", scope: "stats" });

        await signIn(page, user);
        if (wide) {
          await page.getByTestId("nav.settings").click();
        } else {
          await page.getByTestId("study.deck").click();
          await page.getByTestId("deck.settings").click();
        }
        await expect(page.getByTestId("settings.account.email")).toHaveText(user.email.toLowerCase());
        await capture("settings");

        await page.getByTestId("settings.theme.forest").click();
        await expect(page.locator("html")).toHaveAttribute("data-theme", "forest");
        await capture("settings-forest");
        await page.getByTestId("settings.theme.system").click();

        await page.getByTestId("settings.deleteAccount").click();
        await expect(page.getByTestId("settings.deleteAccount.confirm")).toBeVisible();
        await capture("settings-delete");
        await context.route(
          (url) => url.pathname === "/me",
          (route) =>
            route.request().method() === "DELETE" ? route.fulfill({ status: 500, body: "" }) : route.fallback(),
        );
        await page.getByTestId("settings.deleteAccount.confirm").click();
        await expect(page.getByText("Couldn't delete your account. Try again.")).toBeVisible();
        await capture("settings-error");
        // The failure is an alert with one OK button (review fix) or a footnote: dismiss whichever shows.
        const ok = page.getByRole("alertdialog").getByRole("button");
        if (await ok.count()) await ok.first().click();

        await page.getByTestId("settings.tokens").click();
        await page.waitForURL(`${user.base}/app/settings/tokens`);
        const rows = page.locator('[data-testid^="tokens.row."]:not([data-testid$=".revoke"])');
        await expect(rows).toHaveCount(3);
        await capture("tokens-list");
        await page
          .getByTestId(/^tokens\.row\..*\.revoke$/)
          .first()
          .click();
        const revokeCancel = page.getByTestId("tokens.revoke.cancel");
        if (await revokeCancel.isVisible().catch(() => false)) {
          await capture("tokens-revoke");
          await revokeCancel.click();
          await expect(revokeCancel).toBeHidden();
        }

        await page.getByTestId("tokens.add").click();
        await page.getByTestId("tokens.name").fill("Raycast");
        await capture("tokens-create");
        await page.getByTestId("tokens.create").click();
        await expect(page.getByTestId("tokens.value")).toBeVisible();
        // The real value is random: mask nothing, it is a throwaway test account on a private database.
        await capture("tokens-created");
      });
    });
  }
}
