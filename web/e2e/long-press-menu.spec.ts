import type { BrowserContext, Locator, Page } from "@playwright/test";
import {
  addCards,
  addNote,
  addPerson,
  expect,
  expectedSignedOut401,
  newUser,
  shot,
  signIn,
  test,
  type User,
} from "./helpers";

// Spec 046 (web, 046c): a right-click on the study area opens the Study menu, now with an app section (Settings,
// Connect an AI App, Send Feedback). ACs 22–27, plus: the browser menu stays on selections, links, buttons, fields
// and during an edit; 044's click-to-edit is unchanged. Design note (2026-12-05): the card's group is "Ask about this
// card" + "Report a problem…", which swaps the sheet for the five reasons + Back; Esc there goes back.

const front = (page: Page) => page.getByTestId("study.front");
const back = (page: Page) => page.getByTestId("study.back");
const card = (page: Page) => page.getByTestId("study.card");
const sheet = (page: Page) => page.locator("dialog[aria-label='Menu']");
const feedbackField = (page: Page) => page.getByTestId("study.feedback.message");
const feedbackSend = (page: Page) => page.getByTestId("study.feedback.send");

const cardRows = ["study.report.ask", "study.report.reasons"];
// The second step ("Report a problem…", spec 046 design note): the five 015 reasons, then Back, then Cancel.
const reasonRows = [
  "study.report.wrong",
  "study.report.drop",
  "study.report.doubt",
  "study.report.rephrase",
  "study.report.other",
];
const reasonsMenu = [...reasonRows, "study.report.back", "study.report.cancel"];
const appRows = ["study.menu.settings", "study.menu.connect", "study.menu.feedback"];
const fullMenu = [...cardRows, ...appRows, "study.report.cancel"];
const appMenu = [...appRows, "study.report.cancel"];
/** Spec 050: the quick report (double-click outside the text, R): Ask, the five reasons, Cancel. */
const quickMenu = ["study.report.ask", ...reasonRows, "study.report.cancel"];

test.use({
  allowConsole: {
    patterns: [
      expectedSignedOut401,
      // WebKit reports Playwright's own screenshot <style> as a CSP refusal (as the other screenshot specs).
      /^style-src-elem blocked inline on \/app\//,
      /^Refused to apply a stylesheet because its hash, its nonce, or 'unsafe-inline' does not appear/,
    ],
  },
});

/** Records, after the app's own listeners ran, whether each `contextmenu` was prevented (true = no browser menu). */
async function watchContextMenus(context: BrowserContext) {
  await context.addInitScript(() => {
    const w = window as unknown as { contextMenus: { prevented: boolean; selection: string }[] };
    w.contextMenus = [];
    window.addEventListener("contextmenu", (event) =>
      w.contextMenus.push({ prevented: event.defaultPrevented, selection: window.getSelection()?.toString() ?? "" }),
    );
  });
}
type ContextMenu = { prevented: boolean; selection: string };
const lastEvent = (page: Page) =>
  page.evaluate(() => (window as unknown as { contextMenus: ContextMenu[] }).contextMenus.at(-1));
const lastContextMenu = async (page: Page) => (await lastEvent(page))?.prevented;

/** A right-click on study text (not editable there) must open the sheet; on failure, says what the browser selected. */
async function rightClickTextOpensSheet(page: Page, target: Locator, what: string, expected: string[]) {
  await page.evaluate(() => window.getSelection()?.removeAllRanges());
  await target.click({ button: "right" });
  await page.waitForTimeout(400);
  const event = await lastEvent(page);
  await expect(
    sheet(page),
    `${what}: sheet expected; at contextmenu the browser had selected '${event?.selection}' (prevented: ${event?.prevented})`,
  ).toBeVisible({ timeout: 1000 });
  expect(await rows(page)).toEqual(expected);
  await closeSheet(page);
}

/** The ids of the rows in each of the sheet's groups (its direct child divs), top to bottom. */
const groups = (page: Page) =>
  sheet(page)
    .locator(":scope > div")
    .evaluateAll((divs) =>
      divs.map((d) => [...d.querySelectorAll("[data-testid]")].map((n) => n.getAttribute("data-testid"))),
    );

/** Logs where the sheet's first row starts versus the answer's bottom (the design note's "card stays visible"). */
async function recordLayout(page: Page, what: string) {
  const answer = await back(page).boundingBox();
  const first = await sheet(page).locator("[data-testid]").first().boundingBox();
  const line = `${what}: answer maxY ${answer ? Math.round(answer.y + answer.height) : "-"}, first row minY ${first ? Math.round(first.y) : "-"}`;
  test.info().annotations.push({ type: "layout", description: line });
  console.log(`[layout] ${line}`);
}

/** The ids of the sheet's rows, top to bottom. */
const rows = (page: Page) =>
  sheet(page)
    .locator("[data-testid]")
    .evaluateAll((nodes) => nodes.map((n) => n.getAttribute("data-testid")));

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

/** Right-click inside the card, bottom-left corner: below the text, away from the buttons. */
async function rightClickCard(page: Page) {
  const box = (await card(page).boundingBox())!;
  await card(page).click({ button: "right", position: { x: 8, y: box.height - 8 } });
}

async function closeSheet(page: Page) {
  await page.keyboard.press("Escape");
  await expect(sheet(page)).toBeHidden();
  await page.waitForTimeout(150); // the dialog's close event comes a task after it hides
}

/** Feedback the user sent, read back through MCP `list_feedback` (the agent's view of the same table). */
async function listFeedback(user: User): Promise<{ message: string; kind: string; status: string }[]> {
  const headers: Record<string, string> = {
    Authorization: `Bearer ${user.token}`,
    "Content-Type": "application/json",
    Accept: "application/json, text/event-stream",
  };
  const call = async (body: object) => {
    const response = await fetch(new URL("/mcp", user.base), { method: "POST", headers, body: JSON.stringify(body) });
    const session = response.headers.get("mcp-session-id");
    if (session) headers["mcp-session-id"] = session;
    const text = await response.text();
    const data = text.includes("data:")
      ? text
          .split("\n")
          .filter((l) => l.startsWith("data:"))
          .map((l) => l.slice(5))
          .at(-1)!
      : text;
    return data ? JSON.parse(data) : null;
  };
  await call({
    jsonrpc: "2.0",
    id: 1,
    method: "initialize",
    params: { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "e2e", version: "1" } },
  });
  await call({ jsonrpc: "2.0", method: "notifications/initialized" });
  const result = await call({
    jsonrpc: "2.0",
    id: 2,
    method: "tools/call",
    params: { name: "list_feedback", arguments: { status: "all" } },
  });
  const structured = result.result.structuredContent;
  return structured?.result ?? JSON.parse(result.result.content[0].text);
}

for (const [width, height] of [
  [390, 844],
  [1280, 800],
] as const) {
  for (const scheme of ["light", "dark"] as const) {
    test.describe(`${width} ${scheme}`, () => {
      test.use({ viewport: { width, height }, colorScheme: scheme, deviceScaleFactor: 2 });

      test(`menu_contextmenuRevealed_${width}_${scheme}: card rows, then the app section; browser menu prevented (AC 22)`, async ({
        page,
        context,
        browserName,
      }) => {
        await watchContextMenus(context);
        await studyDeck(page, [["greeting", "hello"]]);
        await reveal(page, "hello");
        await rightClickCard(page);
        await expect(sheet(page)).toBeVisible();
        expect(await rows(page)).toEqual(fullMenu);
        expect(await lastContextMenu(page), "browser menu prevented").toBe(true);
        for (const [id, title] of [
          ["study.menu.settings", "Settings"],
          ["study.menu.connect", "Connect an AI App"],
          ["study.menu.feedback", "Send Feedback"],
        ])
          await expect(page.getByTestId(id)).toHaveText(title);
        // The answer stays, nothing went into edit.
        await expect(page.getByTestId("study.report.ask")).toHaveText("Ask about this card");
        await expect(page.getByTestId("study.report.reasons")).toHaveText("Report a problem…");
        await expect(back(page)).toHaveText("hello");
        await expect(page.locator("textarea, input[type=text]:visible")).toHaveCount(0);
        await shot(page, browserName, `web-study-menu-contextmenu-${width}-${scheme}`);
        await recordLayout(page, `contextmenu ${width} ${scheme}`);

        // Second step: the five reasons (015 titles and order), Back in its own group, then Cancel.
        await page.getByTestId("study.report.reasons").click();
        expect(await rows(page)).toEqual(reasonsMenu);
        for (const [id, title] of [
          ["study.report.wrong", "This is wrong"],
          ["study.report.drop", "I don't want this card"],
          ["study.report.doubt", "I doubt this is correct"],
          ["study.report.rephrase", "I want it phrased differently"],
          ["study.report.other", "Other…"],
          ["study.report.back", "Back"],
          ["study.report.cancel", "Cancel"],
        ])
          await expect(page.getByTestId(id)).toHaveText(title);
        expect(await groups(page), "groups: reasons | Back | Cancel").toEqual([
          reasonRows,
          ["study.report.back"],
          ["study.report.cancel"],
        ]);
        await shot(page, browserName, `web-study-menu-reasons-${width}-${scheme}`);
        await recordLayout(page, `reasons ${width} ${scheme}`);

        // Back returns to the first step, sheet still open; Cancel closes it.
        await page.getByTestId("study.report.back").click();
        await expect(sheet(page)).toBeVisible();
        expect(await rows(page)).toEqual(fullMenu);
        await page.getByTestId("study.report.cancel").click();
        await expect(sheet(page)).toBeHidden();
      });

      test(`menu_feedbackSent_${width}_${scheme}: dialog, maxlength 2000, Send disabled while blank, POST /feedback 204, "Feedback sent" (AC 27)`, async ({
        page,
        browserName,
      }) => {
        const user = await studyDeck(page, [["greeting", "hello"]]);
        await rightClickCard(page);
        await expect(sheet(page)).toBeVisible();
        await page.getByTestId("study.menu.feedback").click();
        await expect(feedbackField(page)).toBeVisible();
        await expect(page.getByRole("heading", { name: "Send Feedback" })).toBeVisible();
        await expect(page.getByText("What's wrong or missing? It goes to the developer.")).toBeVisible();
        await expect(feedbackField(page)).toHaveAttribute("maxlength", "2000");
        await expect(feedbackSend(page)).toBeDisabled();
        await feedbackField(page).fill("   ");
        await expect(feedbackSend(page)).toBeDisabled();
        const message = `the widget shows yesterday's count ${width} ${scheme}`;
        await feedbackField(page).fill(`  ${message}  `);
        await expect(feedbackSend(page)).toBeEnabled();
        await shot(page, browserName, `web-study-feedback-dialog-${width}-${scheme}`);

        const posted = page.waitForResponse((r) => r.request().method() === "POST" && r.url().endsWith("/feedback"));
        await feedbackSend(page).click();
        const response = await posted;
        expect(response.status(), "POST /feedback").toBe(204);
        expect(response.request().postDataJSON()).toEqual({ message });
        await expect(page.getByTestId("study.reportNotice")).toHaveText("Feedback sent");
        await expect(feedbackField(page)).toBeHidden();
        await expect(sheet(page)).toBeHidden();
        await expect(front(page)).toHaveText("greeting"); // still the same card, still hidden
        await expect(back(page)).toHaveCount(0);
        await shot(page, browserName, `web-study-feedback-sent-${width}-${scheme}`);

        // It really landed: the agent's list_feedback shows it, kind "other", open.
        const items = await listFeedback(user);
        expect(items.map((i) => [i.message, i.kind, i.status])).toEqual([[message, "other", "open"]]);
      });
    });
  }
}

test.describe(() => {
  test.use({ viewport: { width: 390, height: 844 } });

  test("menu_contextmenuHidden: hidden card outside text, the three app rows only; the card stays hidden (AC 23)", async ({
    page,
    context,
    browserName,
  }) => {
    await watchContextMenus(context);
    await studyDeck(page, [["greeting", "hello"]]);
    await rightClickCard(page);
    await expect(sheet(page)).toBeVisible();
    expect(await rows(page)).toEqual(appMenu);
    expect(await lastContextMenu(page)).toBe(true);
    await shot(page, browserName, "web-study-menu-hidden-390-light");
    await closeSheet(page);
    await expect(back(page)).toHaveCount(0);
    await expect(front(page)).toHaveText("greeting");
  });

  test("menu_contextmenuHiddenQuestion: a right-click on the hidden question's words opens the app rows, still hidden (AC 23)", async ({
    page,
    context,
  }) => {
    await watchContextMenus(context);
    await studyDeck(page, [["greeting", "hello"]]);
    await rightClickTextOpensSheet(page, front(page), "hidden question text", appMenu);
    await expect(back(page)).toHaveCount(0);
  });

  test("menu_contextmenuCaughtUp: beside All caught up, the three app rows (AC 23)", async ({
    page,
    context,
    browserName,
  }) => {
    await watchContextMenus(context);
    await studyDeck(page, [["greeting", "hello"]]);
    await reveal(page, "hello");
    await page.getByTestId("study.rate.good").click();
    await expect(page.getByTestId("study.message")).toHaveText("All caught up");
    await page.waitForTimeout(300);
    const stage = page.locator("#study-stage");
    const box = (await stage.boundingBox())!;
    await stage.click({ button: "right", position: { x: 12, y: box.height - 12 } });
    await expect(sheet(page)).toBeVisible();
    expect(await rows(page)).toEqual(appMenu);
    await shot(page, browserName, "web-study-menu-caughtup-390-light");
    await closeSheet(page);
  });

  test("menu_contextmenuCaughtUpText: on the words All caught up, the three app rows (AC 23)", async ({
    page,
    context,
  }) => {
    await watchContextMenus(context);
    await studyDeck(page, [["greeting", "hello"]]);
    await reveal(page, "hello");
    await page.getByTestId("study.rate.good").click();
    await expect(page.getByTestId("study.message")).toHaveText("All caught up");
    await page.waitForTimeout(300);
    await rightClickTextOpensSheet(page, page.getByTestId("study.message"), "All caught up", appMenu);
  });

  test("menu_contextmenuEmpty: No cards yet, beside and on the message, the three app rows (AC 23)", async ({
    page,
    context,
  }) => {
    await watchContextMenus(context);
    await signIn(page, await newUser());
    await expect(page.getByTestId("study.message")).toHaveText("No cards yet");
    const stage = page.locator("#study-stage");
    const box = (await stage.boundingBox())!;
    await stage.click({ button: "right", position: { x: 12, y: box.height - 12 } });
    await expect(sheet(page)).toBeVisible();
    expect(await rows(page)).toEqual(appMenu);
    await closeSheet(page);
    await rightClickTextOpensSheet(page, page.getByTestId("study.message"), "No cards yet", appMenu);
  });
});

test.describe(() => {
  test.use({
    allowConsole: { patterns: [expectedSignedOut401, /Failed to load resource|net::ERR_FAILED|Load failed/] },
  });
  test("menu_contextmenuOffline: Can't reach your deck opens the app rows; Retry keeps the browser menu (decision 2, AC 24)", async ({
    page,
    context,
  }) => {
    await watchContextMenus(context);
    const user = await newUser();
    await addCards(user, [["greeting", "hello"]]);
    await context.route("**/cards/due**", (route) => route.abort());
    await signIn(page, user);
    await expect(page.getByTestId("study.message")).toHaveText("Can't reach your deck");
    const stage = page.locator("#study-stage");
    const box = (await stage.boundingBox())!;
    await stage.click({ button: "right", position: { x: 12, y: box.height - 12 } });
    await expect(sheet(page)).toBeVisible();
    expect(await rows(page)).toEqual(appMenu);
    await closeSheet(page);
    await page.getByTestId("study.retry").click({ button: "right" });
    await page.waitForTimeout(300);
    await expect(sheet(page)).toBeHidden();
    expect(await lastContextMenu(page), "Retry: browser menu kept").toBe(false);
  });
});

test.describe(() => {
  test.use({ viewport: { width: 390, height: 844 } });
  test("menu_browserMenuKept: selected text, buttons, a link, the edit field and an open edit open no sheet (AC 24)", async ({
    page,
    context,
    browserName,
  }) => {
    await watchContextMenus(context);
    await studyDeck(page, [["greeting", "a fairly long answer to select"]]);
    await reveal(page, "a fairly long answer to select");
    const noSheet = async (what: string) => {
      await page.waitForTimeout(300);
      await expect(sheet(page), what).toBeHidden();
      expect(await lastContextMenu(page), `${what}: browser menu kept`).toBe(false);
    };

    // Text selected (mouse drag over the answer), then a right-click on the card outside the text.
    const box = (await back(page).boundingBox())!;
    const y = box.y + box.height / 2;
    await page.mouse.move(box.x + 3, y);
    await page.mouse.down();
    await page.mouse.move(box.x + box.width / 2, y, { steps: 5 });
    await page.mouse.move(box.x + box.width - 3, y, { steps: 5 });
    await page.mouse.up();
    expect((await page.evaluate(() => window.getSelection()?.toString() ?? "")).length).toBeGreaterThan(5);
    await rightClickCard(page);
    await noSheet("selection, outside the text");
    // And right on the selected text.
    await back(page).click({ button: "right", position: { x: box.width / 2, y: box.height / 2 } });
    await noSheet("selection, on the text");
    // 050 #20: with a selection at pointer-down, the right-click on editable text opens no field either.
    await expect(page.getByTestId("study.backField"), "selection, on the text: no field").toHaveCount(0);
    await page.evaluate(() => window.getSelection()?.removeAllRanges());

    // Buttons: top bar and rating row.
    for (const id of ["study.deck", "study.add", "study.rate.good", "study.rate.again"]) {
      await page.getByTestId(id).click({ button: "right" });
      await noSheet(id);
    }

    // A link inside the study area (Study renders none today; injected to hold the rule for card content).
    await card(page).evaluate((node) => {
      const a = document.createElement("a");
      a.href = "#qa-link";
      a.textContent = "a link";
      a.dataset.testid = "qa.link";
      a.style.cssText = "position:absolute;left:16px;bottom:16px";
      node.append(a);
    });
    await page.getByTestId("qa.link").click({ button: "right" });
    await noSheet("link");
    await page.getByTestId("qa.link").evaluate((node) => node.remove());

    // The open edit field (044, opened by a double-click since 050), and the card around it while editing.
    await back(page).dblclick();
    const field = page.getByTestId("study.backField");
    await expect(field).toBeFocused();
    await field.click({ button: "right" });
    await noSheet("edit field");
    await expect(field).toBeVisible();
    await page.keyboard.type(" edited");
    await rightClickCard(page);
    await page.waitForTimeout(400);
    const fieldOpen = await field.isVisible();
    const answer = fieldOpen ? await field.inputValue() : await back(page).textContent();
    await shot(page, browserName, "web-study-rightclick-beside-edit-390-light");
    await expect(
      sheet(page),
      `right-click beside the open edit (edit field still open: ${fieldOpen}, answer now '${answer}')`,
    ).toBeHidden({ timeout: 1000 });
    expect(fieldOpen, "the edit stays open after a right-click beside it").toBe(true);
    await page.keyboard.press("Escape");
    await expect(back(page)).toBeVisible();

    // Afterwards the area opens the menu again.
    await rightClickCard(page);
    await expect(sheet(page)).toBeVisible();
    expect(await rows(page)).toEqual(fullMenu);
  });
});

test("menu_doubleClick: on the revealed card outside text, the quick report; on a hidden card only the reveal (050 #16, #22)", async ({
  page,
  browserName,
}) => {
  await studyDeck(page, [
    ["greeting", "hello"],
    ["gratitude", "thank you"],
  ]);
  await reveal(page, "hello");
  const box = (await card(page).boundingBox())!;
  await card(page).dblclick({ position: { x: 8, y: box.height - 8 } });
  await expect(sheet(page)).toBeVisible();
  expect(await rows(page)).toEqual(quickMenu);
  await expect(back(page)).toHaveText("hello");
  await expect(page.getByTestId("study.backField")).toHaveCount(0);
  await shot(page, browserName, "web-study-menu-dblclick");
  await closeSheet(page);
  await page.getByTestId("study.rate.good").click();
  await expect(front(page)).toHaveText("gratitude");
  await expect(back(page)).toHaveCount(0);
  const hidden = (await card(page).boundingBox())!;
  await card(page).dblclick({ position: { x: 8, y: hidden.height - 8 } });
  await expect(back(page)).toHaveText("thank you");
  await page.waitForTimeout(500);
  await expect(sheet(page)).toBeHidden();
});

test("menu_dblclickEditStillWorks: a double-click on the revealed answer edits it, Enter saves (050 #19)", async ({
  page,
}) => {
  await studyDeck(page, [["greeting", "hello"]]);
  await reveal(page, "hello");
  await back(page).dblclick();
  const field = page.getByTestId("study.backField");
  await expect(field).toBeFocused();
  await expect(sheet(page)).toBeHidden();
  await page.keyboard.type("!");
  const saved = page.waitForResponse((r) => r.request().method() === "PATCH");
  await page.keyboard.press("Enter");
  expect((await saved).ok()).toBe(true);
  await expect(back(page)).toHaveText("hello!");
});

test("menu_personPhoto: a right-click on a revealed person's photo opens the full menu (decision 3)", async ({
  page,
}) => {
  const user = await newUser();
  await addPerson(user, "Ada Lovelace", "First programmer");
  await signIn(page, user);
  await expect(page.getByTestId("study.photo")).toBeVisible();
  await page.keyboard.press("Space");
  await expect(back(page)).toHaveText(["Ada Lovelace", "First programmer"]);
  await page.getByTestId("study.photo").click({ button: "right" });
  await expect(sheet(page)).toBeVisible();
  expect(await rows(page)).toEqual(fullMenu);
});

for (const [width, height] of [
  [390, 844],
  [1280, 800],
] as const) {
  test(`menu_settingsAndConnect_${width}: Settings closes the sheet, goes to /app/settings; Connect goes to /connect, same tab (AC 26)`, async ({
    page,
    context,
    browserName,
  }) => {
    await page.setViewportSize({ width, height });
    // Never reach a real site from the /connect page.
    await context.route(
      (url) => url.hostname !== "127.0.0.1",
      (route) => route.fulfill({ status: 200, contentType: "text/html", body: "" }),
    );
    const user = await studyDeck(page, [["greeting", "hello"]]);
    await rightClickCard(page);
    await expect(sheet(page)).toBeVisible();
    await page.getByTestId("study.menu.settings").click();
    await page.waitForURL(`${user.base}/app/settings`);
    await expect(sheet(page)).toBeHidden();
    await expect(page.getByTestId("settings.connect")).toBeVisible();
    await shot(page, browserName, `web-settings-from-menu-${width}-light`);

    await page.goto(`${user.base}/app/`);
    await expect(front(page)).toHaveText("greeting");
    await rightClickCard(page);
    await expect(sheet(page)).toBeVisible();
    const pages = context.pages().length;
    await page.getByTestId("study.menu.connect").click();
    await page.waitForURL(`${user.base}/connect`);
    expect(context.pages().length, "same tab").toBe(pages);
  });
}

test.describe(() => {
  test.use({
    allowConsole: {
      patterns: [
        expectedSignedOut401,
        /Failed to load resource|status of 500/,
        /^style-src-elem blocked inline on \/app\//,
        /^Refused to apply a stylesheet because its hash, its nonce, or 'unsafe-inline' does not appear/,
      ],
    },
  });
  test("menu_feedbackFails: a failed post shows Couldn't send the feedback and keeps the text (AC 27)", async ({
    page,
    context,
    browserName,
  }) => {
    await studyDeck(page, [["greeting", "hello"]]);
    await context.route("**/feedback", (route) =>
      route.request().method() === "POST" ? route.fulfill({ status: 500, body: "" }) : route.fallback(),
    );
    await rightClickCard(page);
    await page.getByTestId("study.menu.feedback").click();
    await feedbackField(page).fill("Widget is late");
    await feedbackSend(page).click();
    await expect(page.getByTestId("study.reportNotice")).toHaveText("Couldn't send the feedback");
    await shot(page, browserName, "web-study-feedback-failed");
    await rightClickCard(page);
    await page.getByTestId("study.menu.feedback").click();
    await expect(feedbackField(page)).toHaveValue("Widget is late");

    // The retry goes through once the server answers.
    await context.unroute("**/feedback");
    const posted = page.waitForResponse((r) => r.request().method() === "POST" && r.url().endsWith("/feedback"));
    await feedbackSend(page).click();
    expect((await posted).status()).toBe(204);
    await expect(page.getByTestId("study.reportNotice")).toHaveText("Feedback sent");
  });
});

// Bug 3 re-validation: the focus ring on the sheet's first row shows for a key opening (R), not a pointer one.
const ringOn = (page: Page, id: string) =>
  page.getByTestId(id).evaluate((el) => el.matches(":focus-visible") && document.activeElement === el);
const sheetFocused = (page: Page) => page.evaluate(() => document.activeElement?.tagName === "DIALOG");

for (const [width, height] of [
  [390, 844],
  [1280, 800],
] as const) {
  for (const scheme of ["light", "dark"] as const) {
    test(`menu_focusRing_${width}_${scheme}: right-click and double-click open with no ring, R keeps it on the first row (bug 3)`, async ({
      page,
      browserName,
    }) => {
      await page.setViewportSize({ width, height });
      await page.emulateMedia({ colorScheme: scheme });
      await studyDeck(page, [
        ["greeting", "hello"],
        ["gratitude", "thank you"],
      ]);
      await reveal(page, "hello");
      await rightClickCard(page);
      await expect(sheet(page)).toBeVisible();
      await page.waitForTimeout(300);
      expect(await ringOn(page, "study.report.ask"), "pointer open: no ring on the first row").toBe(false);
      expect(await sheetFocused(page), "pointer open: the sheet holds the focus").toBe(true);
      await shot(page, browserName, `web-study-menu-pointer-focus-${width}-${scheme}`);
      await closeSheet(page);

      const box = (await card(page).boundingBox())!;
      await card(page).dblclick({ position: { x: 8, y: box.height - 8 } });
      await expect(sheet(page)).toBeVisible();
      await page.waitForTimeout(300);
      expect(await rows(page), "double-click: the quick report (050 #16)").toEqual(quickMenu);
      expect(await ringOn(page, "study.report.ask"), "double-click open: no ring").toBe(false);
      await closeSheet(page);

      await page.keyboard.press("r");
      await expect(sheet(page)).toBeVisible();
      await page.waitForTimeout(300);
      expect(await rows(page), "R: the quick report (050 #16)").toEqual(quickMenu);
      expect(await ringOn(page, "study.report.ask"), "R: the ring is on the first row").toBe(true);
      await shot(page, browserName, `web-study-menu-key-focus-${width}-${scheme}`);
      // Keyboard still works from the pointer-opened sheet: Esc closes it (checked above), Tab reaches a row.
      await closeSheet(page);
      await rightClickCard(page);
      await expect(sheet(page)).toBeVisible();
      await page.keyboard.press(browserName === "webkit" ? "Alt+Tab" : "Tab"); // Safari: Tab skips buttons by default
      const active = await page.evaluate(() => document.activeElement?.getAttribute("data-testid") ?? "");
      expect(active, "Tab from a pointer-opened sheet lands on a row").toMatch(/^study\.(report|menu)\./);
      await closeSheet(page);
    });
  }
}

test("menu_focusRing_cardsSheet_390: the narrow Cards row sheet opens with no ring from a right-click (bug 3, shared sheet)", async ({
  page,
  browserName,
}) => {
  await page.setViewportSize({ width: 390, height: 844 });
  const user = await newUser();
  const note = await addNote(user, "basic", { front: "greeting", back: "hello" });
  await signIn(page, user);
  await page.goto(`${user.base}/app/cards`);
  await page.getByTestId(`deck.row.${note.id}`).click({ button: "right" });
  await expect(page.getByTestId("deck.menu.cancel")).toBeVisible();
  await page.waitForTimeout(300);
  const ring = await page.evaluate(() => {
    const el = document.activeElement;
    return {
      id: el?.getAttribute("data-testid") ?? el?.tagName,
      ring: !!el?.matches(":focus-visible") && el?.tagName !== "DIALOG",
    };
  });
  expect(ring.ring, `focused ${ring.id}`).toBe(false);
  await shot(page, browserName, "web-cards-row-sheet-pointer-focus-390-light");
});

test("note_deckPopoverFocusRing_1280: the wide row-menu popover after a right-click (recorded, not asserted)", async ({
  page,
  browserName,
}) => {
  await page.setViewportSize({ width: 1280, height: 800 });
  const user = await newUser();
  const note = await addNote(user, "basic", { front: "greeting", back: "hello" });
  await signIn(page, user);
  await page.goto(`${user.base}/app/cards`);
  await page.getByTestId(`deck.row.${note.id}`).click({ button: "right" });
  await expect(page.getByTestId(`deck.row.${note.id}.delete`)).toBeVisible();
  await page.waitForTimeout(300);
  const state = await page.evaluate(() => {
    const el = document.activeElement;
    return `${el?.getAttribute("data-testid") ?? el?.tagName} focus-visible=${!!el?.matches(":focus-visible")}`;
  });
  test.info().annotations.push({ type: "deckPopoverFocus", description: state });
  console.log(`[deckPopoverFocus ${browserName}] ${state}`);
  await shot(page, browserName, "web-cards-row-popover-pointer-focus-1280-light");
});

// Design note (2026-12-05) re-validation: the reasons step's Esc, reopening, and focus by key versus pointer.
const activeId = (page: Page) =>
  page.evaluate(() => {
    const el = document.activeElement;
    return { id: el?.getAttribute("data-testid") ?? el?.tagName ?? "", ring: !!el?.matches(":focus-visible") };
  });
/** The sheet holds the focus and draws no outline (WebKit marks a focused dialog :focus-visible; it is outline-none). */
const sheetFocusedNoOutline = (page: Page) =>
  page.evaluate(() => {
    const el = document.activeElement;
    return el?.tagName === "DIALOG" && getComputedStyle(el).outlineStyle === "none";
  });
const anyRowRinged = (page: Page) =>
  sheet(page)
    .locator("[data-testid]")
    .evaluateAll((nodes) => nodes.some((n) => n.matches(":focus-visible")));

test.describe(() => {
  test.use({ viewport: { width: 390, height: 844 } });

  test("menu_reasonsEscGoesBack: Esc on the reasons step shows the first step, sheet open; a second Esc closes it", async ({
    page,
  }) => {
    await studyDeck(page, [["greeting", "hello"]]);
    await reveal(page, "hello");
    // Pointer-opened.
    await rightClickCard(page);
    await page.getByTestId("study.report.reasons").click();
    expect(await rows(page)).toEqual(reasonsMenu);
    await page.keyboard.press("Escape");
    await page.waitForTimeout(300);
    await expect(sheet(page), "Esc on the reasons: the sheet stays open").toBeVisible();
    expect(await rows(page)).toEqual(fullMenu);
    await expect(back(page)).toHaveText("hello");
    await closeSheet(page);
    await expect(back(page)).toHaveText("hello"); // closing the menu doesn't change the card

    // R opens the quick report (050): one step, so Esc closes it.
    await page.keyboard.press("r");
    await expect(sheet(page)).toBeVisible();
    expect(await rows(page)).toEqual(quickMenu);
    await closeSheet(page);
    await expect(back(page)).toHaveText("hello");
  });

  test("menu_reasonsReopenFirstStep: closed on the reasons (Cancel, backdrop), the menu reopens on its first step", async ({
    page,
  }) => {
    await studyDeck(page, [["greeting", "hello"]]);
    await reveal(page, "hello");
    await rightClickCard(page);
    await page.getByTestId("study.report.reasons").click();
    await page.getByTestId("study.report.cancel").click();
    await expect(sheet(page)).toBeHidden();
    await page.waitForTimeout(150);
    await rightClickCard(page);
    await expect(sheet(page)).toBeVisible();
    expect(await rows(page), "after Cancel on the reasons").toEqual(fullMenu);

    await page.getByTestId("study.report.reasons").click();
    expect(await rows(page)).toEqual(reasonsMenu);
    await page.mouse.click(195, 30); // backdrop, above the sheet
    await expect(sheet(page)).toBeHidden();
    await page.waitForTimeout(150);
    await rightClickCard(page);
    await expect(sheet(page)).toBeVisible();
    expect(await rows(page), "after a backdrop click on the reasons").toEqual(fullMenu);
    await closeSheet(page);
  });

  test("menu_reasonsReport: a reason picked from the second step still files the report (Drop: 'Reported', the card leaves)", async ({
    page,
  }) => {
    await studyDeck(page, [
      ["greeting", "hello"],
      ["gratitude", "thank you"],
    ]);
    await reveal(page, "hello");
    await rightClickCard(page);
    await page.getByTestId("study.report.reasons").click();
    const posted = page.waitForResponse((r) => r.request().method() === "POST" && r.url().includes("/report"));
    await page.getByTestId("study.report.drop").click();
    expect((await posted).status()).toBe(201);
    await expect(page.getByTestId("study.reportNotice")).toHaveText("Reported");
    await expect(sheet(page)).toBeHidden();
    await expect(front(page)).toHaveText("gratitude");
  });

  test("menu_reasonsFocusKeyboard: by key, R lands (with ring) on Ask then the first reason; in the full menu, Enter on Report a problem… lands on the first reason, Esc back on it", async ({
    page,
    browserName,
  }) => {
    const tab = browserName === "webkit" ? "Alt+Tab" : "Tab"; // Safari: Tab skips buttons by default
    await studyDeck(page, [["greeting", "hello"]]);
    await reveal(page, "hello");
    // R: the quick report (050 #16), ring on Ask, Tab to the first reason.
    await page.keyboard.press("r");
    await expect(sheet(page)).toBeVisible();
    await page.waitForTimeout(300);
    expect(await rows(page)).toEqual(quickMenu);
    expect(await activeId(page)).toEqual({ id: "study.report.ask", ring: true });
    await page.keyboard.press(tab);
    expect(await activeId(page)).toEqual({ id: "study.report.wrong", ring: true });
    await shot(page, browserName, "web-study-quickreport-key-focus-390-light");
    await closeSheet(page);

    // The full menu (right-click), then by key: Tab to Report a problem…, Enter.
    await rightClickCard(page);
    await expect(sheet(page)).toBeVisible();
    for (let i = 0; i < 4 && (await activeId(page)).id !== "study.report.reasons"; i++) await page.keyboard.press(tab);
    expect(await activeId(page)).toEqual({ id: "study.report.reasons", ring: true });
    await page.keyboard.press("Enter");
    await page.waitForTimeout(200);
    expect(await rows(page)).toEqual(reasonsMenu);
    expect(await activeId(page), "Enter: the first reason").toEqual({ id: "study.report.wrong", ring: true });
    await shot(page, browserName, "web-study-menu-reasons-key-focus-390-light");
    await page.keyboard.press("Escape");
    await page.waitForTimeout(200);
    expect(await rows(page)).toEqual(fullMenu);
    expect(await activeId(page), "Esc: back on Report a problem…").toEqual({ id: "study.report.reasons", ring: true });

    // Back by key (Space on the focused Back): same landing.
    await page.keyboard.press("Enter");
    await page.waitForTimeout(200);
    await page.getByTestId("study.report.back").focus();
    await page.keyboard.press("Space");
    await page.waitForTimeout(200);
    expect(await rows(page)).toEqual(fullMenu);
    expect(await activeId(page), "Back by key: on Report a problem…").toEqual({
      id: "study.report.reasons",
      ring: true,
    });
    await closeSheet(page);
  });

  test("menu_reasonsFocusPointer: by the pointer, the sheet takes the focus on both steps, no ring on any row", async ({
    page,
    browserName,
  }) => {
    await studyDeck(page, [["greeting", "hello"]]);
    await reveal(page, "hello");
    await rightClickCard(page);
    await expect(sheet(page)).toBeVisible();
    await page.getByTestId("study.report.reasons").click();
    await page.waitForTimeout(300);
    expect(await rows(page)).toEqual(reasonsMenu);
    expect(await sheetFocusedNoOutline(page), "click Report a problem…: the sheet has the focus").toBe(true);
    expect(await anyRowRinged(page)).toBe(false);
    await shot(page, browserName, "web-study-menu-reasons-pointer-focus-390-light");
    await page.getByTestId("study.report.back").click();
    await page.waitForTimeout(300);
    expect(await rows(page)).toEqual(fullMenu);
    expect(await sheetFocusedNoOutline(page), "click Back: the sheet has the focus").toBe(true);
    expect(await anyRowRinged(page)).toBe(false);
    // The keyboard still works from there: Tab reaches a row.
    await page.keyboard.press(browserName === "webkit" ? "Alt+Tab" : "Tab");
    expect((await activeId(page)).id).toMatch(/^study\.(report|menu)\./);
    await closeSheet(page);
  });
});
