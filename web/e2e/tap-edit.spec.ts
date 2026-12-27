import type { BrowserContext, Page } from "@playwright/test";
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

// Spec 050 (web, 050b; amends 044b): no single click edits. On the revealed card a double-click on the question or
// answer edits it, a right-click on it edits it too; a double-click elsewhere on the card (or R) opens the quick report
// (Ask + the five reasons). ACs 16–23.

const front = (page: Page) => page.getByTestId("study.front");
const back = (page: Page) => page.getByTestId("study.back");
const backField = (page: Page) => page.getByTestId("study.backField");
const frontField = (page: Page) => page.getByTestId("study.frontField");
const sheet = (page: Page) => page.locator("dialog[aria-label='Menu']");
const card = (page: Page) => page.getByTestId("study.card");
const reasons: [string, string][] = [
  ["wrong", "This is wrong"],
  ["drop", "I don't want this card"],
  ["doubt", "I doubt this is correct"],
  ["rephrase", "I want it phrased differently"],
  ["other", "Other…"],
];
const quickMenu = ["study.report.ask", ...reasons.map(([id]) => `study.report.${id}`), "study.report.cancel"];
const rows = (page: Page) =>
  sheet(page)
    .locator("[data-testid]")
    .evaluateAll((nodes) => nodes.map((n) => n.getAttribute("data-testid")));
/** Double-click inside the card, bottom-left corner: below the text, away from the buttons. */
async function dblclickCard(page: Page) {
  const box = (await card(page).boundingBox())!;
  await card(page).dblclick({ position: { x: 8, y: box.height - 8 } });
}
async function closeSheet(page: Page) {
  await page.keyboard.press("Escape");
  await expect(sheet(page)).toBeHidden();
  await page.waitForTimeout(150);
}
/** Records, after the app's own listeners, whether each `contextmenu` was prevented (true = no browser menu). */
async function watchContextMenus(context: BrowserContext) {
  await context.addInitScript(() => {
    const w = window as unknown as { contextMenus: boolean[] };
    w.contextMenus = [];
    window.addEventListener("contextmenu", (event) => w.contextMenus.push(event.defaultPrevented));
  });
}
const lastContextMenu = (page: Page) =>
  page.evaluate(() => (window as unknown as { contextMenus: boolean[] }).contextMenus.at(-1));
/** No field, no keyboard sheet: nothing opened. */
async function nothingOpened(page: Page, what: string) {
  await page.waitForTimeout(400);
  await expect(frontField(page), `${what}: front field`).toHaveCount(0);
  await expect(backField(page), `${what}: back field`).toHaveCount(0);
  await expect(sheet(page), `${what}: sheet`).toBeHidden();
}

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

    test(`tapEdit_dblclickEditsBack_${width}_${scheme}: a click edits nothing; a double-click edits, caret at the end; Enter saves, Escape cancels (050 #18, #19)`, async ({
      page,
      browserName,
    }) => {
      const user = await studyDeck(page, [["greeting", "hello"]]);
      await reveal(page, "hello");
      // #18: one click on either text opens nothing.
      for (const side of [back, front]) {
        await side(page).click();
        await nothingOpened(page, "single click on the revealed text");
      }
      await expect(page.getByTestId("study.rate.good")).toBeVisible();

      // #19: a double-click on the answer edits it.
      await back(page).dblclick();
      const field = backField(page);
      await expect(field).toBeFocused();
      await expect(field).toHaveValue("hello");
      const caret = await field.evaluate((e: HTMLTextAreaElement | HTMLInputElement) => [
        e.selectionStart,
        e.selectionEnd,
        e.value.length,
      ]);
      expect(caret, "caret at the end (start, end, length)").toEqual([5, 5, 5]);
      await page.waitForTimeout(400);
      await expect(sheet(page), "double-click on the text opened the sheet").toBeHidden();
      await shot(page, browserName, `web-study-dblclick-editing-back-${width}-${scheme}`);

      // Escape cancels.
      await page.keyboard.type("XYZ");
      await page.keyboard.press("Escape");
      await expect(back(page)).toHaveText("hello");
      await expect(field).toBeHidden();

      // Enter saves (PATCH answered, deck updated).
      await back(page).dblclick();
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

      // Same for the question.
      await front(page).dblclick();
      await expect(frontField(page)).toBeFocused();
      await expect(frontField(page)).toHaveValue("greeting");
      await expect(sheet(page)).toBeHidden();
      await page.keyboard.press("Escape");
      await expect(front(page)).toHaveText("greeting");
    });

    test(`tapEdit_quickReport_${width}_${scheme}: a double-click outside the text opens Ask + the five reasons; R the same; a reason posts 'Reported' (050 #16, #17)`, async ({
      page,
      browserName,
    }) => {
      await studyDeck(page, [
        ["greeting", "hello"],
        ["gratitude", "thank you"],
      ]);
      await reveal(page, "hello");
      await dblclickCard(page);
      await expect(sheet(page)).toBeVisible();
      expect(await rows(page)).toEqual(quickMenu);
      await expect(page.getByTestId("study.report.ask")).toHaveText("Ask about this card");
      for (const [id, title] of reasons) await expect(page.getByTestId(`study.report.${id}`)).toHaveText(title);
      await expect(page.getByTestId("study.report.cancel")).toHaveText("Cancel");
      await expect(page.locator("[data-testid^='study.menu.']")).toHaveCount(0);
      await expect(backField(page)).toHaveCount(0);
      await expect(back(page)).toHaveText("hello");
      const answer = (await back(page).boundingBox())!;
      const first = (await page.getByTestId("study.report.ask").boundingBox())!;
      test.info().annotations.push({
        type: "layout",
        description: `quick report ${width} ${scheme}: answer maxY ${Math.round(answer.y + answer.height)}, first row minY ${Math.round(first.y)}`,
      });
      await shot(page, browserName, `web-study-quickreport-${width}-${scheme}`);
      await closeSheet(page);
      await expect(back(page)).toHaveText("hello");

      // R opens the same sheet.
      await page.keyboard.press("r");
      await expect(sheet(page)).toBeVisible();
      expect(await rows(page), "R").toEqual(quickMenu);
      await closeSheet(page);

      // #17: a reason from it posts the report.
      await dblclickCard(page);
      const posted = page.waitForResponse((r) => r.request().method() === "POST" && r.url().includes("/report"));
      await page.getByTestId("study.report.wrong").click();
      const response = await posted;
      expect(response.status()).toBe(201);
      expect(response.request().postDataJSON().reason).toBe("wrong");
      await expect(page.getByTestId("study.reportNotice")).toHaveText("Reported");
      await expect(front(page)).toHaveText("gratitude");

      // Other… asks "What's wrong?".
      await reveal(page, "thank you");
      await dblclickCard(page);
      await page.getByTestId("study.report.other").click();
      await expect(page.getByRole("heading", { name: "What's wrong?" })).toBeVisible();
      await expect(page.getByTestId("study.report.comment")).toBeFocused();
      await expect(page.getByTestId("study.report.send")).toBeDisabled();
      await page.getByTestId("study.report.comment").fill("Typo");
      await page.getByTestId("study.report.send").click();
      await expect(page.getByTestId("study.reportNotice")).toHaveText("Reported");
    });
  });
}

test("tapEdit_rightClickTextEdits: a right-click on the revealed answer edits it, browser menu prevented; with a selection the browser menu shows, no field (050 #20)", async ({
  page,
  context,
  browserName,
}) => {
  await watchContextMenus(context);
  await studyDeck(page, [["greeting", "a fairly long answer to select"]]);
  await reveal(page, "a fairly long answer to select");
  await page.evaluate(() => window.getSelection()?.removeAllRanges());
  await back(page).click({ button: "right" });
  await expect(backField(page)).toBeVisible();
  await expect(backField(page)).toBeFocused();
  expect(await lastContextMenu(page), "browser menu prevented").toBe(true);
  await page.waitForTimeout(300);
  await expect(sheet(page)).toBeHidden();
  await shot(page, browserName, "web-study-rightclick-editing-back-390-light");
  await page.keyboard.press("Escape");
  await expect(back(page)).toHaveText("a fairly long answer to select");

  // Same on the question.
  await page.evaluate(() => window.getSelection()?.removeAllRanges());
  await front(page).click({ button: "right" });
  await expect(frontField(page)).toBeFocused();
  expect(await lastContextMenu(page)).toBe(true);
  await page.keyboard.press("Escape");
  await expect(front(page)).toHaveText("greeting");

  // A selection at pointer-down: the browser menu, no field, no sheet.
  const box = (await back(page).boundingBox())!;
  const y = box.y + box.height / 2;
  await page.mouse.move(box.x + 3, y);
  await page.mouse.down();
  await page.mouse.move(box.x + box.width / 2, y, { steps: 5 });
  await page.mouse.move(box.x + box.width - 3, y, { steps: 5 });
  await page.mouse.up();
  expect((await page.evaluate(() => window.getSelection()?.toString() ?? "")).length).toBeGreaterThan(5);
  await back(page).click({ button: "right", position: { x: box.width / 2, y: box.height / 2 } });
  await nothingOpened(page, "right-click on selected text");
  expect(await lastContextMenu(page), "browser menu kept with a selection").toBe(false);
});

test("tapEdit_hiddenOnlyReveals: a click on the hidden front reveals; a double-click on the hidden card (text or not) only reveals (050 #22)", async ({
  page,
  browserName,
}) => {
  await studyDeck(page, [
    ["greeting", "hello"],
    ["gratitude", "thank you"],
    ["serendipity", "a happy accident"],
  ]);
  const patches: string[] = [];
  page.on("request", (r) => r.method() === "PATCH" && patches.push(r.url()));
  await front(page).click();
  await expect(back(page)).toHaveText("hello");
  await nothingOpened(page, "click on the hidden front");
  await page.getByTestId("study.rate.good").click();

  // Next card, hidden: a double-click on its question.
  await expect(front(page)).toHaveText("gratitude");
  await expect(back(page)).toHaveCount(0);
  await front(page).dblclick();
  await expect(back(page)).toHaveText("thank you");
  await page.waitForTimeout(600);
  await nothingOpened(page, "double-click on the hidden front");
  await shot(page, browserName, "web-study-dblclick-hidden-front");
  await page.getByTestId("study.rate.good").click();

  // Next card, hidden: a double-click outside its text.
  await expect(front(page)).toHaveText("serendipity");
  await dblclickCard(page);
  await expect(back(page)).toHaveText("a happy accident");
  await page.waitForTimeout(600);
  await nothingOpened(page, "double-click on the hidden card area");
  expect(patches).toEqual([]);
});

test("tapEdit_selectDragNoEdit: a mouse drag over the revealed answer selects text and opens nothing; short drags open nothing either (050 #18, #23)", async ({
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
  await nothingOpened(page, "drag-select over the answer");
  const selected = await page.evaluate(() => window.getSelection()?.toString() ?? "");
  expect(selected.length, `selection after the drag: '${selected}'`).toBeGreaterThan(5);
  await shot(page, browserName, "web-study-select-drag-no-edit");

  // Each next gesture starts off a selection (a press on selected text can start a native drag in WebKit).
  const clearSelection = () => page.evaluate(() => window.getSelection()?.removeAllRanges());
  for (const dx of [8, 3]) {
    await clearSelection();
    await page.mouse.move(box.x + box.width / 2, y);
    await page.mouse.down();
    await page.mouse.move(box.x + box.width / 2 + dx, y, { steps: 3 });
    await page.mouse.up();
    await nothingOpened(page, `${dx} px drag on the answer`);
  }
});

test("tapEdit_keyAndCursor: E edits the front when hidden and the back when revealed; cursor: text only on revealed basic text (050 #23)", async ({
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

test("tapEdit_personNotEditable: revealed person text has no text cursor; a click opens nothing; a double-click on the name or photo opens the quick report (050 #22)", async ({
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
    await expect(sheet(page)).toBeHidden();
  }
  await page.getByTestId("study.photo").click();
  await page.waitForTimeout(300);
  await expect(page.locator("textarea, input[type=text]")).toHaveCount(0);
  await shot(page, browserName, "web-study-person-click-no-edit");

  for (const [what, target] of [
    ["name", back(page).first()],
    ["photo", page.getByTestId("study.photo")],
  ] as const) {
    await target.dblclick();
    await expect(sheet(page), `double-click on the person ${what}`).toBeVisible();
    expect(await rows(page), `double-click on the person ${what}`).toEqual(quickMenu);
    await expect(page.locator("textarea, input[type=text]")).toHaveCount(0);
    if (what === "name") await shot(page, browserName, "web-study-quickreport-person-390-light");
    await closeSheet(page);
  }
});

test("tapEdit_stationNotEditable: a revealed station card's text has no text cursor, a click opens nothing, a double-click opens the quick report (050 #22)", async ({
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
    await expect(sheet(page)).toBeHidden();
  }
  for (const el of [answer, front(page)]) {
    // Spec 061 N9: a map card's `study.front` is the whole stage, map included, and a double-click on the map zooms
    // (052): double-click its title box (the top 20 px), off the map.
    const box = (await el.boundingBox())!;
    await el.dblclick({ force: true, position: el === answer ? undefined : { x: box.width / 2, y: 10 } });
    await expect(
      sheet(page),
      `double-click on ${await el.getAttribute("data-testid")} (${await el.innerText()})`,
    ).toBeVisible();
    expect(await rows(page)).toEqual(quickMenu);
    await expect(page.locator("textarea, input[type=text]")).toHaveCount(0);
    await closeSheet(page);
  }
});
