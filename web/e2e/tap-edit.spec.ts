import type { Page } from "@playwright/test";
import {
  addCards,
  addPerson,
  expect,
  expectedSignedOut401,
  newUser,
  rest,
  shot,
  signIn,
  test,
  type User,
} from "./helpers";

// Spec 044 (web, 044b): a click on the revealed card's question or answer edits it in place. ACs 15–19.

const front = (page: Page) => page.getByTestId("study.front");
const back = (page: Page) => page.getByTestId("study.back");
const backField = (page: Page) => page.getByTestId("study.backField");
const frontField = (page: Page) => page.getByTestId("study.frontField");
const menu = (page: Page) => page.getByTestId("study.report.reasons");

// WebKit reports Playwright's own screenshot <style> as a CSP refusal (same allowance as the other screenshot specs).
test.use({
  allowConsole: {
    patterns: [
      expectedSignedOut401,
      /^style-src-elem blocked inline on \/app\//,
      /^Refused to apply a stylesheet because its hash, its nonce, or 'unsafe-inline' does not appear/,
    ],
  },
});

async function studyDeck(page: Page, pairs: [string, string][]): Promise<User> {
  const user = await newUser();
  await addCards(user, pairs);
  await signIn(page, user);
  await expect(front(page)).toHaveText(pairs[0][0]);
  return user;
}

async function reveal(page: Page, answer: string) {
  await page.keyboard.press("Space");
  await expect(back(page)).toHaveText(answer);
  await page.waitForTimeout(300); // fade-in done
}

const cursor = (page: Page, testid: string) =>
  page
    .getByTestId(testid)
    .first()
    .evaluate((e) => getComputedStyle(e).cursor);

for (const [width, height, scheme] of [
  [390, 844, "light"],
  [1280, 800, "light"],
  [390, 844, "dark"],
] as const) {
  test.describe(`${width} ${scheme}`, () => {
    test.use({ viewport: { width, height }, colorScheme: scheme });

    test(`tapEdit_clickEditsBack_${width}_${scheme}: field focused, caret at the end; Enter saves, Escape cancels (AC 15)`, async ({
      page,
      browserName,
    }) => {
      const user = await studyDeck(page, [["greeting", "hello"]]);
      await reveal(page, "hello");
      await back(page).click();
      const field = backField(page);
      await expect(field).toBeFocused();
      await expect(field).toHaveValue("hello");
      const caret = await field.evaluate((e: HTMLTextAreaElement | HTMLInputElement) => [
        e.selectionStart,
        e.selectionEnd,
        e.value.length,
      ]);
      expect(caret, "caret at the end (start, end, length)").toEqual([5, 5, 5]);
      await expect(menu(page)).toBeHidden();
      await shot(page, browserName, `web-study-click-editing-back-${width}-${scheme}`);

      // Escape cancels.
      await page.keyboard.type("XYZ");
      await page.keyboard.press("Escape");
      await expect(back(page)).toHaveText("hello");
      await expect(field).toBeHidden();

      // Enter saves (PATCH answered, deck updated).
      await back(page).click();
      await expect(field).toBeFocused();
      await page.keyboard.type("!");
      const saved = page.waitForResponse((r) => r.request().method() === "PATCH");
      await page.keyboard.press("Enter");
      await expect(back(page)).toHaveText("hello!");
      const response = await saved;
      expect(response.ok()).toBe(true);
      expect(response.request().postDataJSON().back).toBe("hello!");
      const due = await rest(user, "GET", "/cards/due");
      expect(due[0].back).toBe("hello!");
      await expect(page.getByTestId("study.rate.good")).toBeVisible();
    });
  });
}

test("tapEdit_hiddenClicksOnlyReveal: a click on the hidden front reveals; a double-click on the hidden card reveals, no field, no menu (AC 16)", async ({
  page,
  browserName,
}) => {
  await studyDeck(page, [
    ["greeting", "hello"],
    ["gratitude", "thank you"],
  ]);
  const patches: string[] = [];
  page.on("request", (r) => r.method() === "PATCH" && patches.push(r.url()));
  await front(page).click();
  await expect(back(page)).toHaveText("hello");
  await page.waitForTimeout(500);
  await expect(frontField(page)).toHaveCount(0);
  await expect(backField(page)).toHaveCount(0);
  await expect(menu(page)).toBeHidden();
  await page.getByTestId("study.rate.good").click();

  // Next card, hidden: a double-click on its question.
  await expect(front(page)).toHaveText("gratitude");
  await expect(back(page)).toHaveCount(0);
  await front(page).dblclick();
  await expect(back(page)).toHaveText("thank you");
  await page.waitForTimeout(600);
  await expect(frontField(page)).toHaveCount(0);
  await expect(backField(page)).toHaveCount(0);
  await expect(menu(page)).toBeHidden();
  await shot(page, browserName, "web-study-dblclick-hidden-front");
  expect(patches).toEqual([]);
});

test("tapEdit_selectDragNoEdit: a mouse drag over the revealed answer (> 6 px) selects text and opens no field; a 3 px drift still edits (AC 17)", async ({
  page,
  browserName,
}) => {
  await studyDeck(page, [["greeting", "a fairly long answer to select"]]);
  await reveal(page, "a fairly long answer to select");
  const box = (await back(page).boundingBox())!;
  const y = box.y + box.height / 2;
  await page.mouse.move(box.x + 3, y);
  await page.mouse.down();
  await page.mouse.move(box.x + box.width / 3, y, { steps: 5 });
  await page.mouse.move(box.x + box.width - 3, y, { steps: 5 });
  await page.mouse.up();
  await page.waitForTimeout(400);
  await expect(backField(page)).toHaveCount(0);
  await expect(frontField(page)).toHaveCount(0);
  const selected = await page.evaluate(() => window.getSelection()?.toString() ?? "");
  expect(selected.length, `selection after the drag: '${selected}'`).toBeGreaterThan(5);
  await shot(page, browserName, "web-study-select-drag-no-edit");

  // Each next gesture starts off a selection: a press on selected text and a move past WebKit's 3 px text-drag
  // hysteresis starts a native drag of that text (Linux WebKit in CI), which fires no click at all.
  const clearSelection = () => page.evaluate(() => window.getSelection()?.removeAllRanges());

  // A short (8 px) drag is not a click either.
  await clearSelection();
  await page.mouse.move(box.x + box.width / 2, y);
  await page.mouse.down();
  await page.mouse.move(box.x + box.width / 2 + 8, y, { steps: 4 });
  await page.mouse.up();
  await page.waitForTimeout(400);
  await expect(backField(page)).toHaveCount(0);

  // A 3 px drift is still a click: it edits.
  await clearSelection();
  await page.mouse.move(box.x + box.width / 2, y);
  await page.mouse.down();
  await page.mouse.move(box.x + box.width / 2 + 3, y, { steps: 3 });
  await page.mouse.up();
  await expect(backField(page)).toBeFocused();
});

test("tapEdit_doubleClickRevealed: outside the text opens the menu; on the answer it edits, no menu (AC 18)", async ({
  page,
  browserName,
}) => {
  await studyDeck(page, [["greeting", "hello"]]);
  await reveal(page, "hello");
  const card = page.getByTestId("study.card");
  const box = (await card.boundingBox())!;
  await card.dblclick({ position: { x: 8, y: box.height - 8 } });
  await expect(menu(page)).toBeVisible();
  await expect(backField(page)).toHaveCount(0);
  await expect(frontField(page)).toHaveCount(0);
  await shot(page, browserName, "web-study-dblclick-card-menu");
  await page.keyboard.press("Escape");
  await expect(menu(page)).toBeHidden();
  await page.waitForTimeout(300);

  await back(page).dblclick();
  await expect(backField(page)).toBeVisible();
  await page.waitForTimeout(500);
  await expect(menu(page)).toBeHidden();
  await expect(backField(page)).toBeFocused();
  await shot(page, browserName, "web-study-dblclick-answer-edits");
});

test("tapEdit_keyAndCursor: E edits the front when hidden and the back when revealed; cursor: text only on revealed basic text (AC 19)", async ({
  page,
}) => {
  await studyDeck(page, [["greeting", "hello"]]);
  expect(await cursor(page, "study.front"), "hidden front cursor").not.toBe("text");
  await page.keyboard.press("e");
  await expect(frontField(page)).toBeFocused();
  await page.keyboard.press("Escape");
  await expect(front(page)).toHaveText("greeting");
  await reveal(page, "hello");
  expect(await cursor(page, "study.front"), "revealed front cursor").toBe("text");
  expect(await cursor(page, "study.back"), "revealed back cursor").toBe("text");
  await page.keyboard.press("e");
  await expect(backField(page)).toBeFocused();
  await page.keyboard.press("Escape");
  await expect(back(page)).toHaveText("hello");
});

test("tapEdit_personNotEditable: revealed person text has no text cursor and a click opens no field (AC 19, 044 #1)", async ({
  page,
  browserName,
}) => {
  const user = await newUser();
  await addPerson(user, "Ada Lovelace", "First programmer");
  await signIn(page, user);
  await expect(page.getByTestId("study.photo")).toBeVisible();
  await page.keyboard.press("Space");
  await expect(back(page)).toHaveText(["Ada Lovelace", "First programmer"]);
  await page.waitForTimeout(400);
  for (const answer of await back(page).all()) {
    expect(await answer.evaluate((e) => getComputedStyle(e).cursor), "person answer cursor").not.toBe("text");
    await answer.click();
    await page.waitForTimeout(300);
    await expect(page.locator("textarea, input[type=text]")).toHaveCount(0);
  }
  await page.getByTestId("study.photo").click();
  await page.waitForTimeout(300);
  await expect(page.locator("textarea, input[type=text]")).toHaveCount(0);
  await shot(page, browserName, "web-study-person-click-no-edit");
});

test("tapEdit_stationNotEditable: a revealed station card's text has no text cursor and a click opens no field (AC 19, 044 #1)", async ({
  page,
}) => {
  const user = await newUser();
  const imported = await rest(user, "POST", "/networks", {
    network: "Paris metro",
    angles: ["neighbours", "lines"],
    lines: ["1"],
  });
  expect(imported.warnings).toEqual([]);
  await signIn(page, user);
  await expect(front(page)).toBeVisible();
  await page.keyboard.press("Space");
  const answer = back(page).locator("visible=true").first();
  await expect(answer).toBeVisible();
  await page.waitForTimeout(400);
  for (const el of [answer, front(page)]) {
    const testid = (await el.getAttribute("data-testid")) ?? "?";
    expect(await el.evaluate((e) => getComputedStyle(e).cursor), `${testid} cursor`).not.toBe("text");
    // force: the strip's revealed name never reports "stable" to Playwright (its slot keeps animating).
    await el.click({ force: true });
    await page.waitForTimeout(300);
    await expect(page.locator("textarea, input[type=text]")).toHaveCount(0);
  }
});
