import type { Locator, Page } from "@playwright/test";
import { addCards, addPerson, EMPTY, expect, newUser, shot, signIn, test } from "./helpers";

// Spec 034 phase 1 screenshots: every listed state at 390 × 844, 768 × 1024 and 1440 × 900 (2×), light and dark in
// Chromium; WebKit at 390 and 1440 light; forest (Study front and revealed) at the three widths. Full window, named
// web-<screen>-<state>-<width>-<scheme>.png under qa/screenshots/<run>/web/<browser>/.

const sizes = [
  { width: 390, height: 844 },
  { width: 768, height: 1024 },
  { width: 1440, height: 900 },
];
const schemes = ["light", "dark", "forest"] as const;

/** Esc closes `overlay`; a dialog's close event comes a task after it hides, so the next key waits for it. */
async function escape(page: Page, overlay: Locator) {
  await page.keyboard.press("Escape");
  await expect(overlay).toBeHidden();
  await page.waitForTimeout(100);
}

for (const size of sizes) {
  for (const scheme of schemes) {
    test.describe(() => {
      test.use({
        viewport: size,
        deviceScaleFactor: 2,
        colorScheme: scheme === "dark" ? "dark" : "light",
        hasTouch: size.width === 390,
        // The offline state aborts /cards/due: the browser logs that failed load. In WebKit, page.screenshot itself
        // injects a <style> that the CSP refuses (measured: 0 reports before a screenshot, 1 after each one); the
        // functional tests, which take no screenshots, hold AC 4 at zero in both browsers.
        allowConsole: {
          patterns: [
            /Failed to load resource|net::ERR_FAILED|Load failed|\/oauth\/session\/refresh/,
            /^style-src-elem blocked inline on \/app\/$/,
            /^Refused to apply a stylesheet because its hash, its nonce, or 'unsafe-inline' does not appear/,
          ],
        },
      });
      test(`screens_${size.width}_${scheme}`, async ({ page, context, browserName }) => {
        test.skip(
          browserName === "webkit" && (scheme !== "light" || size.width === 768),
          "WebKit: 390 and 1440 light only (spec 034)",
        );
        test.setTimeout(120_000);
        if (scheme === "forest") await context.addInitScript(() => localStorage.setItem("theme", "forest"));
        const name = (state: string) => `web-${state}-${size.width}-${scheme}`;
        // From 1024 px desktop-screens.spec.ts owns the Study renders web-app.md §14.12 lists (light and dark).
        const replaced = size.width >= 1024 && scheme !== "forest" && ["study-front", "study-revealed"];
        const capture = (page: Page, state: string) =>
          replaced && replaced.includes(state) ? Promise.resolve() : shot(page, browserName, name(state));
        const full = scheme !== "forest";

        const user = await newUser();
        await addCards(user, [
          ["greeting", "hello"],
          [
            "What is the name of the long, narrow inlet of the sea between high cliffs, typical of Norway?",
            "A fjord, carved by glaciers",
          ],
        ]);
        await addPerson(user, "Ada Lovelace", "First programmer");

        if (full) {
          await page.goto(`${user.base}/app/`);
          await expect(page.getByTestId("signIn.google")).toBeVisible();
          await capture(page, "signin-idle");
          await page.goto(`${user.base}/app/callback?code=x&state=forged`);
          await expect(page.getByTestId("signIn.error")).toHaveText("Couldn't sign in. Try again.");
          await capture(page, "signin-error");
        }

        await signIn(page, user);
        await expect(page.getByTestId("study.front")).toHaveText("greeting");
        await capture(page, "study-front");
        if (full) {
          await page.getByTestId("study.remaining").click();
          await expect(page.getByTestId("study.milestones")).toBeVisible();
          await capture(page, "study-milestones");
          await escape(page, page.getByTestId("study.milestones"));
          await page.keyboard.press("?");
          await expect(page.getByTestId("study.shortcuts")).toBeVisible();
          await capture(page, "study-shortcuts");
          await escape(page, page.getByTestId("study.shortcuts"));
          await page.keyboard.press("e");
          await expect(page.getByTestId("study.frontField")).toBeFocused();
          await capture(page, "study-edit");
          await page.keyboard.press("Escape");
        }
        await page.keyboard.press("Space");
        await expect(page.getByTestId("study.back")).toHaveText("hello");
        await capture(page, "study-revealed");
        if (!full) return;

        // The full Study menu by right-click outside the text (046), then the quick report by R (050 #16).
        const cardBox = (await page.getByTestId("study.card").boundingBox())!;
        await page.getByTestId("study.card").click({ button: "right", position: { x: 8, y: cardBox.height - 8 } });
        await expect(page.getByTestId("study.report.reasons")).toBeVisible();
        await capture(page, "study-menu");
        await escape(page, page.getByTestId("study.report.reasons"));
        await page.keyboard.press("r");
        await expect(page.getByTestId("study.report.other")).toBeVisible();
        await expect(page.getByTestId("study.report.reasons")).toHaveCount(0);
        await capture(page, "study-report");
        await page.getByTestId("study.report.other").click();
        await expect(page.getByTestId("study.report.comment")).toBeVisible();
        await capture(page, "study-report-other");
        await escape(page, page.getByTestId("study.report.comment"));

        await page.keyboard.press("3");
        await expect(page.getByTestId("study.front")).toContainText("long, narrow");
        await capture(page, "study-long");
        await page.keyboard.press("Space");
        await page.keyboard.press("3");
        await expect(page.getByTestId("study.photo")).toBeVisible();
        await capture(page, "study-person-front");
        await page.keyboard.press("Space");
        await expect(page.getByTestId("study.back")).toHaveText(["Ada Lovelace", "First programmer"]);
        await capture(page, "study-person-revealed");
        await page.keyboard.press("3");
        await expect(page.getByTestId("study.message")).toHaveText("All caught up");
        await capture(page, "study-caughtup");

        await context.route("**/cards/due**", (route) => route.abort());
        await page.reload();
        await expect(page.getByTestId("study.message")).toHaveText("Can't reach your deck");
        await capture(page, "study-offline");
        await context.unroute("**/cards/due**");

        if (EMPTY) {
          await signIn(page, undefined, EMPTY);
          await expect(page.getByTestId("study.message")).toHaveText("No cards yet");
          await capture(page, "study-empty");
        }
      });
    });
  }
}
