import type { Locator, Page } from "@playwright/test";
import { addCards, addNote, expect, expectedSignedOut401, newUser, shot, signIn, test } from "./helpers";

// Line breaking (docs/design-system.md, "Line breaking"): titles, buttons and status lines balance; paragraphs and
// list items are pretty; card text hyphenates and never overflows (`card-wrap`); centred cards balance, leading cards
// are pretty; the centred deck.error balances, the left-aligned role="alert" footnotes are pretty.
// Phone (390 × 844, touch) and desktop (1440 × 900), light and dark, Chromium and WebKit; screenshots named
// web-wrap-<state>-<width>-<scheme>.png.

const sizes = [
  { width: 390, height: 844 },
  { width: 1440, height: 900 },
];
const schemes = ["light", "dark"] as const;

const compound = "Donaudampfschifffahrtsgesellschaftskapitän";
const compoundAnswer = "Kapitän der Donaudampfschifffahrtsgesellschaft";
const phrase = "to run, ran, run";
const planet =
  "Which planet in our solar system has the most confirmed moons, counting only those named by astronomers so far?";
const editorDetail =
  "The photo must be a public http or https address that points straight to an image file, not to a web page.";

interface Wrap {
  /** `text-wrap-style` where the browser has the longhand, else the `text-wrap` shorthand. */
  style: string;
  align: string;
  hyphens: string;
  overflowWrap: string;
  scrollWidth: number;
  clientWidth: number;
  /** The element's right edge and the viewport's width (no part of the box leaves the window). */
  right: number;
  viewport: number;
}

async function wrap(locator: Locator): Promise<Wrap> {
  return locator.evaluate((element) => {
    const style = getComputedStyle(element);
    const rect = element.getBoundingClientRect();
    return {
      style: style.getPropertyValue("text-wrap-style") || style.getPropertyValue("text-wrap"),
      align: style.textAlign,
      hyphens: style.hyphens || style.getPropertyValue("-webkit-hyphens"),
      overflowWrap: style.overflowWrap,
      scrollWidth: element.scrollWidth,
      clientWidth: element.clientWidth,
      right: rect.right,
      viewport: document.documentElement.clientWidth,
    };
  });
}

/** Card text (soft checks: one failing card still lets the next ones run and leave screenshots): hyphenates, breaks a too-long word rather than clip, and no overflow of its box or the window. */
async function expectCardText(locator: Locator, style: "balance" | "pretty", align: "center" | "left") {
  const w = await wrap(locator);
  expect.soft(w.style, "text-wrap").toContain(style);
  expect.soft(w.align).toBe(align);
  expect.soft(w.hyphens).toBe("auto");
  expect.soft(w.overflowWrap).toBe("break-word");
  expect.soft(w.scrollWidth, "no horizontal overflow (scrollWidth <= clientWidth)").toBeLessThanOrEqual(w.clientWidth);
  expect.soft(w.right, "inside the window").toBeLessThanOrEqual(w.viewport);
  // The study stage scrolls: a word that widens its grid track would only show up as a sideways scroll there.
  const stage = await locator
    .page()
    .locator("#study-stage")
    .evaluate((e) => [e.scrollWidth, e.clientWidth]);
  expect.soft(stage[0], "the study stage doesn't scroll sideways").toBeLessThanOrEqual(stage[1]!);
}

async function next(page: Page) {
  await page.keyboard.press("4");
}

for (const size of sizes) {
  for (const scheme of schemes) {
    test.describe(() => {
      test.use({
        viewport: size,
        deviceScaleFactor: 2,
        colorScheme: scheme,
        hasTouch: size.width === 390,
        // Failed requests on purpose (422, 500), and WebKit's page.screenshot <style> CSP report (screens.spec.ts).
        allowConsole: {
          patterns: [
            expectedSignedOut401,
            /Failed to load resource/,
            /^style-src-elem blocked inline on \/app\//,
            /^Refused to apply a stylesheet because its hash, its nonce, or 'unsafe-inline' does not appear/,
          ],
        },
      });
      const name = (state: string) => `web-wrap-${state}-${size.width}-${scheme}`;

      test(`wrap_cards_${size.width}_${scheme}: long compound, short centred phrase, long leading question`, async ({
        page,
        browserName,
      }) => {
        const user = await newUser();
        await addCards(user, [
          [compound, compoundAnswer],
          [phrase, "courir"],
          [planet, "Saturn"],
        ]);
        await signIn(page, user);
        const front = page.getByTestId("study.front");
        const back = page.getByTestId("study.back");
        expect(await page.locator("html").getAttribute("lang")).toBe("en");

        // 1. The compound word and its answer stay in their box.
        await expect(front).toHaveText(compound);
        // Shot first: a failure here must still leave its picture.
        await shot(page, browserName, name("compound-front"));
        await expectCardText(front, "balance", "center");
        await page.keyboard.press("Space");
        await expect(back).toHaveText(compoundAnswer);
        await expectCardText(front, "balance", "center");
        await expectCardText(back, "balance", "center");
        await shot(page, browserName, name("compound-revealed"));
        await next(page);

        // 2. A short centred phrase balances.
        await expect(front).toHaveText(phrase);
        await expectCardText(front, "balance", "center");
        await page.keyboard.press("Space");
        await expect(back).toHaveText("courir");
        await expectCardText(back, "balance", "center");
        await shot(page, browserName, name("phrase-revealed"));
        await next(page);

        // 3. A long question leads (left) and is pretty; its short answer leads too (one axis per card).
        await expect(front).toHaveText(planet);
        await expectCardText(front, "pretty", "left");
        await shot(page, browserName, name("planet-front"));
        await page.keyboard.press("Space");
        await expect(back).toHaveText("Saturn");
        await expectCardText(front, "pretty", "left");
        await expectCardText(back, "pretty", "left");
        await shot(page, browserName, name("planet-revealed"));
        await next(page);

        // Base rule: the caught-up title (h1) and its status line balance.
        await expect(page.getByTestId("study.message")).toHaveText("All caught up");
        expect((await wrap(page.getByTestId("study.message"))).style).toContain("balance");
      });

      test(`wrap_errors_${size.width}_${scheme}: left-aligned alerts are pretty, the centred deck.error balances`, async ({
        page,
        browserName,
      }) => {
        const user = await newUser();
        const note = await addNote(user, "basic", { front: "keep me", back: "here" }, [{ prompt: ["front"] }]);
        await signIn(page, user);

        // 4a. The note editor's 422 detail: a left-aligned role="alert" footnote, pretty (not balance).
        await page.goto(`${user.base}/app/cards/new`);
        await page.getByTestId("editor.front").fill("le chat");
        await page.getByTestId("editor.back").fill("the cat");
        await page.route(
          (url) => url.pathname === "/notes",
          (route) =>
            route.request().method() === "POST"
              ? route.fulfill({
                  status: 422,
                  contentType: "application/json",
                  body: JSON.stringify({ detail: editorDetail }),
                })
              : route.continue(),
        );
        await page.getByTestId("editor.save").click();
        const editorError = page.getByTestId("editor.error");
        await expect(editorError).toHaveText(editorDetail);
        await expect(editorError).toHaveAttribute("role", "alert");
        let w = await wrap(editorError);
        expect(w.style).toContain("pretty");
        expect(w.style).not.toContain("balance");
        expect(w.align).not.toBe("center");
        expect(w.scrollWidth).toBeLessThanOrEqual(w.clientWidth);
        await shot(page, browserName, name("editor-error"));
        await page.unroute((url) => url.pathname === "/notes");

        // 4b. The token page's create error: same kind of footnote, pretty.
        await page.goto(`${user.base}/app/settings/tokens`);
        await page.getByTestId("tokens.add").click();
        await page.getByTestId("tokens.name").fill("Laptop");
        await page.route(
          (url) => url.pathname === "/me/tokens",
          (route) =>
            route.request().method() === "POST" ? route.fulfill({ status: 500, body: "" }) : route.fallback(),
        );
        await page.getByTestId("tokens.create").click();
        const tokensError = page.getByTestId("tokens.error");
        await expect(tokensError).toHaveText("Couldn't create the token. Try again.");
        w = await wrap(tokensError);
        expect(w.style).toContain("pretty");
        expect(w.style).not.toContain("balance");
        expect(w.align).not.toBe("center");
        await shot(page, browserName, name("tokens-error"));

        // 4c. The centred deck.error balances.
        await page.goto(`${user.base}/app/cards`);
        const row = page.getByTestId(`deck.row.${note.id}`);
        await expect(row).toBeVisible();
        await page.route(
          (url) => url.pathname === `/notes/${note.id}`,
          (route) =>
            route.request().method() === "DELETE"
              ? route.fulfill({ status: 500, contentType: "application/json", body: '{"detail":"boom"}' })
              : route.continue(),
        );
        await row.focus();
        await page.keyboard.press("Delete");
        const deckError = page.getByTestId("deck.error");
        await expect(deckError).toHaveText("Couldn't delete the card. Try again.");
        w = await wrap(deckError);
        expect(w.style).toContain("balance");
        expect(w.align).toBe("center");
        await shot(page, browserName, name("deck-error"));
      });
    });
  }
}
