import { addNote, expect, newUser, shot, signIn, test } from "./helpers";

// Spec 034 phase 4 screenshots (web-app.md §14.12): at 1440 × 900 and 1280 × 800 (2×), light and dark in Chromium,
// WebKit at 1440 light. Also web-deck-basic-1440-light-touch (AC 59) and web-deck-basic-1024-light (the boundary).
// These replace the phase 1–3 1440 renders of the same names. Full window, web-<screen>-<state>-<width>-<scheme>.png.

const sizes = [
  { width: 1440, height: 900 },
  { width: 1280, height: 800 },
];
const allowConsole = {
  patterns: [
    /Failed to load resource|\/oauth\/session\/refresh/,
    /^style-src-elem blocked inline on \/app\//,
    /^Refused to apply a stylesheet because its hash, its nonce, or 'unsafe-inline' does not appear/,
  ],
};

async function seed() {
  const user = await newUser();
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
  const gratitude = await addNote(user, "basic", { front: "gratitude", back: "thank you" });
  const ada = await addNote(
    user,
    "person",
    { photo: `${user.base}/icon.png`, name: "Ada Lovelace", description: "First programmer" },
    [{ prompt: ["photo"] }, { prompt: ["name"] }],
  );
  return { user, gratitude, ada };
}

for (const size of sizes) {
  for (const scheme of ["light", "dark"] as const) {
    test.describe(() => {
      test.use({ viewport: size, deviceScaleFactor: 2, colorScheme: scheme, allowConsole });
      test(`desktopScreens_${size.width}_${scheme}`, async ({ page, browserName }) => {
        test.skip(
          browserName === "webkit" && (scheme !== "light" || size.width !== 1440),
          "WebKit: 1440 light only (spec 034 phase 4)",
        );
        test.setTimeout(120_000);
        const capture = (state: string) => shot(page, browserName, `web-${state}-${size.width}-${scheme}`);
        const { user, gratitude, ada } = await seed();

        await signIn(page, user);
        await expect(page.getByTestId("nav.cards.count")).toHaveText("5");
        await capture("study-front");
        await page.getByTestId("study.reveal").click();
        await expect(page.getByTestId("study.rate.good")).toBeVisible();
        await capture("study-revealed");

        await page.getByTestId("nav.cards").click();
        await expect(page.getByTestId("deck.detail.empty")).toBeVisible();
        await capture("deck-noselection");

        await page.getByTestId(`deck.row.${gratitude.id}`).click();
        await expect(page.getByTestId("editor.front")).toHaveValue("gratitude");
        await capture("deck-basic");
        await page.getByTestId("editor.back").fill("thank you very much");
        await expect(page.getByTestId("editor.revert")).toBeVisible();
        await page.getByTestId("editor.back").blur();
        await capture("editor-dirty");
        await page.getByTestId("editor.revert").click();

        await page.getByTestId(`deck.row.${ada.id}`).click();
        await expect(page.getByTestId("editor.photoPreview")).toBeVisible();
        await expect(page.getByTestId("editor.name")).toHaveValue("Ada Lovelace");
        await capture("deck-person");

        await page.getByTestId("nav.add").click();
        await expect(page.getByTestId("editor.front")).toBeFocused();
        await capture("editor-new-basic");

        await page.getByTestId("nav.cards").click();
        const target = (await page.getByTestId(`deck.row.${gratitude.id}`).boundingBox())!;
        await page.mouse.click(target.x + 140, target.y + 24, { button: "right" });
        await expect(page.getByTestId(`deck.row.${gratitude.id}.delete`)).toBeVisible();
        // The menu is at the pointer: take the shot without parking the pointer.
        await page.waitForTimeout(300);
        if (process.env.E2E_SHOTS) {
          await page.screenshot({
            path: `${process.env.E2E_SHOTS}/${browserName}/web-deck-menu-${size.width}-${scheme}.png`,
            caret: "initial",
          });
        }
        await page.keyboard.press("Escape");

        await page.getByTestId("nav.settings").click();
        await expect(page.getByTestId("settings.account.email")).toContainText(user.email.toLowerCase());
        await capture("settings");
        await page.getByTestId("settings.tokens").click();
        await expect(page.getByTestId("tokens.add")).toBeVisible();
        await expect(page.locator('[data-testid^="tokens.row."]').first()).toBeVisible();
        await capture("tokens-list");
      });
    });
  }
}

for (const variant of ["touch", "boundary"] as const) {
  test.describe(() => {
    test.use({
      viewport: variant === "touch" ? { width: 1440, height: 900 } : { width: 1024, height: 768 },
      hasTouch: variant === "touch",
      deviceScaleFactor: 2,
      colorScheme: "light",
      allowConsole,
    });
    test(`desktopScreens_${variant}`, async ({ page, browserName }) => {
      test.skip(browserName === "webkit", "Chromium only");
      const { user, gratitude } = await seed();
      await signIn(page, user);
      await page.getByTestId("nav.cards").click();
      await page.getByTestId(`deck.row.${gratitude.id}`).click();
      await expect(page.getByTestId("editor.front")).toHaveValue("gratitude");
      await shot(
        page,
        browserName,
        variant === "touch" ? "web-deck-basic-1440-light-touch" : "web-deck-basic-1024-light",
      );
    });
  });
}
