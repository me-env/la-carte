import type { Locator, Page } from "@playwright/test";
import {
  addCards,
  addPerson,
  EMPTY,
  expect,
  expectedSignedOut401,
  newUser,
  rest,
  shot,
  signIn,
  test,
  type User,
} from "./helpers";

// Spec 034 phase 1 Study in a real browser: ACs 8–19, 21, 22 (the browser-only parts).

/** Ratings posted by the page, in order. */
function recordRatings(page: Page): string[] {
  const ratings: string[] = [];
  page.on("request", (request) => {
    if (/\/cards\/[^/]+\/review$/.test(request.url())) ratings.push(request.postDataJSON().rating);
  });
  return ratings;
}

const front = (page: Page) => page.getByTestId("study.front");
const back = (page: Page) => page.getByTestId("study.back");

/** After a sheet hides: its close event comes a task later, and its Close button had focus (Space on a focused
 *  button is the button's own). Linux WebKit keeps focus on the hidden button for 100–500 ms (CI run 46462521511
 *  measured it), so also wait for focus to leave the closed sheet. */
async function sheetClosed(page: Page) {
  await page.waitForTimeout(100);
  await expect.poll(() => page.evaluate(() => !document.activeElement?.closest("dialog"))).toBe(true);
}

async function studyDeck(page: Page, pairs: [string, string][]): Promise<User> {
  const user = await newUser();
  await addCards(user, pairs);
  await signIn(page, user);
  return user;
}

test("study_fullFlow: Space/Enter/click reveal, keys 1–4 and arrows, buttons, all caught up with no '15 new done' over it (AC 8–12, 19)", async ({
  page,
}) => {
  test.setTimeout(90_000);
  const words = Array.from({ length: 15 }, (_, i) => [`word ${i + 1}`, `answer ${i + 1}`] as [string, string]);
  const user = await studyDeck(page, words);
  const ratings = recordRatings(page);
  await expect(page.getByTestId("study.remaining")).toHaveText("15 new");
  // The counter's number only is in accent.
  await expect(page.getByTestId("study.remaining").locator(".text-accent")).toHaveText("15");

  // [how to reveal, how to rate, expected rating]. "again" last: an again card is due again a minute later.
  const steps: [string, string, string][] = [
    ["Space", "Digit3", "good"],
    ["Enter", "Digit4", "easy"],
    ["Space", "Digit2", "hard"],
    ["click", "ArrowRight", "good"],
    ["button", "ArrowUp", "easy"],
    ["Space", "ArrowDown", "hard"],
    ["Space", "button:good", "good"],
    ["Space", "button:easy", "easy"],
    ["Space", "button:hard", "hard"],
    ["Space", "3", "good"],
    ["Space", "4", "easy"],
    ["Space", "2", "hard"],
    ["Space", "button:again", "again"],
    ["Space", "1", "again"],
    ["Space", "ArrowLeft", "again"],
  ];
  for (const [index, [reveal, rate]] of steps.entries()) {
    await expect(front(page)).toHaveText(`word ${index + 1}`);
    await expect(back(page)).toHaveCount(0);
    if (index > 0) await expect(page.getByTestId("study.remaining")).toHaveText(`${15 - index} new`);
    if (reveal === "click") await page.getByTestId("study.card").click({ position: { x: 10, y: 10 } });
    else if (reveal === "button") await page.getByTestId("study.reveal").click();
    else await page.keyboard.press(reveal);
    await expect(back(page)).toHaveText(`answer ${index + 1}`);
    if (rate.startsWith("button:")) await page.getByTestId(`study.rate.${rate.slice(7)}`).click();
    else await page.keyboard.press(rate);
    await expect.poll(() => ratings.length).toBe(index + 1);
  }
  expect(ratings).toEqual(steps.map((step) => step[2]));
  // The last rating ends the 15-card step and the deck: All caught up already says so, no "15 new done" over it.
  await expect(page.getByTestId("study.message")).toHaveText("All caught up");
  await expectNoStepNotice(page);
  await expect(page.getByTestId("study.logo")).toBeVisible();
  await expect(page.getByTestId("study.nextDue")).toHaveText(/^Next card in /);
  // The server agrees: nothing left to study now.
  expect(await rest(user, "GET", "/cards/due")).toEqual([]);
});

/** The step notice is absent at every sample over the next 3 s (it would last 2 s). Plain counts, no retrying
 *  `expect`: that would wait for a notice to fade and pass. */
async function expectNoStepNotice(page: Page) {
  for (let i = 0; i < 30; i++) {
    expect(await page.getByTestId("study.milestoneNotice").count(), "a step notice over All caught up").toBe(0);
    await page.waitForTimeout(100);
  }
}

for (const scheme of ["light", "dark"] as const) {
  test.describe(() => {
    test.use({
      colorScheme: scheme,
      // In WebKit, page.screenshot injects a <style> the CSP refuses (as in screens.spec.ts); study_fullFlow, which
      // takes no screenshot, holds AC 4 at zero.
      allowConsole: {
        patterns: [
          expectedSignedOut401,
          /^style-src-elem blocked inline on \/app\/$/,
          /^Refused to apply a stylesheet because its hash, its nonce, or 'unsafe-inline' does not appear/,
        ],
      },
    });
    test(`study_stepNotice_${scheme}: a step that ends with cards left shows '15 new done'; the deck's end shows none (AC 14)`, async ({
      page,
      browserName,
    }) => {
      test.setTimeout(90_000);
      const words = Array.from({ length: 16 }, (_, i) => [`word ${i + 1}`, `answer ${i + 1}`] as [string, string]);
      await studyDeck(page, words);
      const ratings = recordRatings(page);
      for (let index = 0; index < 15; index++) {
        await expect(front(page)).toHaveText(`word ${index + 1}`);
        await page.keyboard.press("Space");
        await expect(back(page)).toHaveText(`answer ${index + 1}`);
        await page.keyboard.press("3");
        await expect.poll(() => ratings.length).toBe(index + 1);
      }
      await expect(page.getByTestId("study.milestoneNotice")).toHaveText("15 new done");
      await expect(front(page)).toHaveText("word 16");
      await shot(page, browserName, `study-step-notice-${scheme}`);
      await page.keyboard.press("Space");
      await page.keyboard.press("3");
      await expect(page.getByTestId("study.message")).toHaveText("All caught up");
      await expectNoStepNotice(page);
      await shot(page, browserName, `study-caughtup-no-notice-${scheme}`);
    });
  });
}

test("study_ratingBeforeRevealDoesNothing (AC 11)", async ({ page }) => {
  await studyDeck(page, [["greeting", "hello"]]);
  const ratings = recordRatings(page);
  for (const key of ["1", "2", "3", "4", "ArrowLeft", "ArrowDown", "ArrowRight", "ArrowUp"])
    await page.keyboard.press(key);
  await page.keyboard.press("Space");
  await expect(back(page)).toHaveText("hello");
  await page.waitForTimeout(300);
  expect(ratings).toEqual([]);
  // A modifier makes it no shortcut.
  await page.keyboard.press("Control+3");
  await page.waitForTimeout(300);
  expect(ratings).toEqual([]);
});

test("study_doubleClickBeforeReveal: reveals, never opens the report menu (regression)", async ({ page }) => {
  await studyDeck(page, [["greeting", "hello"]]);
  const card = page.getByTestId("study.card");
  const box = (await card.boundingBox())!;
  // Outside the text: the card's bottom-left corner.
  await card.dblclick({ position: { x: 8, y: box.height - 8 } });
  await expect(back(page)).toHaveText("hello");
  await page.waitForTimeout(400);
  await expect(page.getByTestId("study.report.reasons")).toBeHidden();
  // Once revealed, the same double-click opens the quick report (050 #16): the reasons themselves, no "Report a problem…".
  await card.dblclick({ position: { x: 8, y: box.height - 8 } });
  await expect(page.getByTestId("study.report.wrong")).toBeVisible();
  await expect(page.getByTestId("study.report.reasons")).toHaveCount(0);
});

for (const width of [390, 1440]) {
  test(`study_revealKeepsQuestionInPlace_${width}: the question's box doesn't move on reveal (AC 9)`, async ({
    page,
  }) => {
    await page.setViewportSize({ width, height: width === 390 ? 844 : 900 });
    await studyDeck(page, [
      ["greeting", "hello"],
      [
        "What is the name of the long, narrow inlet of the sea between high cliffs, typical of Norway?",
        "A fjord, carved by glaciers during the ice ages",
      ],
    ]);
    for (const reveal of ["Space", "Enter"]) {
      const before = await front(page).boundingBox();
      await page.keyboard.press(reveal);
      await expect(back(page)).toBeVisible();
      await page.waitForTimeout(400);
      const after = await front(page).boundingBox();
      expect(after, `question box after ${reveal}`).toEqual(before);
      await expect(front(page)).toHaveCSS("color", await receded(page));
      await page.keyboard.press("3");
      await expect(back(page)).toHaveCount(0);
    }
  });
}

/** A button's label as rendered (invisible and hidden spans left out; key caps dropped). */
const label = (button: Locator) =>
  button.evaluate((node) =>
    [...node.querySelectorAll<HTMLElement>("span:not([aria-hidden])")]
      .filter((span) => span.checkVisibility({ visibilityProperty: true }) && !span.querySelector("span"))
      .map((span) => span.textContent?.trim())
      .join(""),
  );

/** The colour of `text-ink-receded` in this theme. */
async function receded(page: Page): Promise<string> {
  return page.evaluate(() => {
    const probe = document.createElement("span");
    probe.className = "text-ink-receded";
    document.body.append(probe);
    const color = getComputedStyle(probe).color;
    probe.remove();
    return color;
  });
}

test("study_buttons_390: Forgot · Got it only; holding ↓ / ↑ relabels them Hard / Easy (AC 10, 11)", async ({
  page,
}) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await studyDeck(page, [
    ["greeting", "hello"],
    ["gratitude", "thank you"],
  ]);
  const ratings = recordRatings(page);
  await page.keyboard.press("Space");
  const again = page.getByTestId("study.rate.again");
  const good = page.getByTestId("study.rate.good");
  await expect.poll(() => label(again)).toBe("Forgot");
  await expect.poll(() => label(good)).toBe("Got it");
  await expect(page.getByTestId("study.rate.hard")).toBeHidden();
  await expect(page.getByTestId("study.rate.easy")).toBeHidden();
  const [againBox, goodBox] = [await again.boundingBox(), await good.boundingBox()];
  await page.keyboard.down("ArrowDown");
  await expect.poll(() => label(again)).toBe("Hard");
  // web-app.md §11 fix 12: the relabel moves nothing.
  expect(await again.boundingBox(), "Forgot → Hard moves nothing").toEqual(againBox);
  expect(await good.boundingBox(), "Forgot → Hard moves nothing").toEqual(goodBox);
  await page.keyboard.up("ArrowDown");
  await expect.poll(() => ratings).toEqual(["hard"]);
  await expect(front(page)).toHaveText("gratitude");
  await page.keyboard.press("Space");
  await page.keyboard.down("ArrowUp");
  await expect.poll(() => label(good)).toBe("Easy");
  expect(await good.boundingBox(), "Got it → Easy moves nothing").toEqual(goodBox);
  await page.keyboard.up("ArrowUp");
  await expect.poll(() => ratings).toEqual(["hard", "easy"]);
});

for (const width of [720, 768, 1440]) {
  test(`study_buttons_${width}: Forgot · Hard · Got it · Easy in that order (AC 10)`, async ({ page }) => {
    await page.setViewportSize({ width, height: 900 });
    await studyDeck(page, [["greeting", "hello"]]);
    await page.keyboard.press("Space");
    const ids = ["again", "hard", "good", "easy"];
    const labels = ["Forgot", "Hard", "Got it", "Easy"];
    let x = -1;
    for (const [i, id] of ids.entries()) {
      const button = page.getByTestId(`study.rate.${id}`);
      await expect(button).toBeVisible();
      await expect(button).toContainText(labels[i]!);
      const box = (await button.boundingBox())!;
      expect(box.x).toBeGreaterThan(x);
      x = box.x;
    }
  });
}

test("study_buttons_719: still two buttons just below 720 px (AC 10)", async ({ page }) => {
  await page.setViewportSize({ width: 719, height: 900 });
  await studyDeck(page, [["greeting", "hello"]]);
  await page.keyboard.press("Space");
  await expect(page.getByTestId("study.rate.again")).toBeVisible();
  await expect(page.getByTestId("study.rate.hard")).toBeHidden();
  await expect(page.getByTestId("study.rate.easy")).toBeHidden();
});

/** The visible key caps (`<kbd>`) on Study (from 1024 px the sidebar's own N cap is not Study's, spec 034 AC 58). */
const caps = (page: Page) =>
  page
    .locator("kbd")
    .filter({ visible: true })
    .evaluateAll((nodes) =>
      nodes.filter((node) => !node.closest("aside")).map((node) => (node as HTMLElement).innerText.trim()),
    );

test("study_keyHints_mouse: Space, then 1 2 3 4 at 1440; ← → at 640 (AC 13)", async ({ page }) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await studyDeck(page, [
    ["greeting", "hello"],
    ["gratitude", "thank you"],
  ]);
  await expect.poll(() => caps(page)).toEqual(["Space"]);
  await page.keyboard.press("Space");
  await expect.poll(() => caps(page)).toEqual(["1", "2", "3", "4"]);
  await page.setViewportSize({ width: 640, height: 900 });
  await expect.poll(() => caps(page)).toEqual(["←", "→"]);
  await page.setViewportSize({ width: 599, height: 900 });
  await expect.poll(() => caps(page)).toEqual([]);
});

for (const width of [390, 768]) {
  test.describe(() => {
    test.use({ hasTouch: true, isMobile: false });
    test(`study_keyHints_touch_${width}: no key caps on a touch page (AC 13)`, async ({ page }) => {
      await page.setViewportSize({ width, height: 900 });
      await studyDeck(page, [["greeting", "hello"]]);
      expect(await page.evaluate(() => matchMedia("(pointer: fine)").matches), "touch emulation").toBe(false);
      expect(await caps(page)).toEqual([]);
      await page.getByTestId("study.reveal").tap();
      await expect(back(page)).toBeVisible();
      expect(await caps(page)).toEqual([]);
    });
  });
}

test("study_milestones: the counter opens the 021 rows; Esc and an outside click close it (AC 14)", async ({
  page,
}) => {
  await studyDeck(page, [
    ["greeting", "hello"],
    ["gratitude", "thank you"],
  ]);
  const popover = page.getByTestId("study.milestones");
  await page.getByTestId("study.remaining").click();
  await expect(popover).toBeVisible();
  await expect(page.getByTestId("study.milestone.new")).toContainText("15 new");
  await expect(page.getByTestId("study.milestone.new")).toContainText("0/15");
  await page.keyboard.press("Escape");
  await expect(popover).toBeHidden();
  await page.getByTestId("study.remaining").click();
  await expect(popover).toBeVisible();
  await page.mouse.click(5, 5);
  await expect(popover).toBeHidden();
  // The outside click and Esc did nothing else.
  await expect(back(page)).toHaveCount(0);
});

test("study_report: R opens the quick report (050 #16); Drop posts it, the card leaves, 'Reported'; Other needs a comment (050 #17)", async ({
  page,
}) => {
  const user = await studyDeck(page, [
    ["greeting", "hello"],
    ["gratitude", "thank you"],
  ]);
  await page.keyboard.press("r");
  await expect(page.getByTestId("study.report.ask")).toBeHidden(); // before reveal: nothing
  await page.keyboard.press("Space");
  await page.keyboard.press("r");
  for (const [id, title] of [
    ["ask", "Ask about this card"],
    ["wrong", "This is wrong"],
    ["drop", "I don't want this card"],
    ["doubt", "I doubt this is correct"],
    ["rephrase", "I want it phrased differently"],
    ["other", "Other…"],
    ["cancel", "Cancel"],
  ])
    await expect(page.getByTestId(`study.report.${id}`)).toHaveText(title!);
  await expect(page.getByTestId("study.report.reasons")).toHaveCount(0);
  await expect(page.getByTestId("study.report.back")).toHaveCount(0);
  await page.getByTestId("study.report.drop").click();
  await expect(page.getByTestId("study.reportNotice")).toHaveText("Reported");
  await expect(front(page)).toHaveText("gratitude");
  const reports = await rest(user, "GET", "/cards/due");
  expect(reports.map((card: { front: string }) => card.front)).toEqual(["gratitude"]);

  await page.keyboard.press("Space");
  await page.keyboard.press("r");
  await page.getByTestId("study.report.other").click();
  const comment = page.getByTestId("study.report.comment");
  await expect(comment).toBeFocused();
  await expect(page.getByTestId("study.report.send")).toBeDisabled();
  await comment.fill("   ");
  await expect(page.getByTestId("study.report.send")).toBeDisabled();
  await comment.fill("Typo in the answer");
  await page.getByTestId("study.report.send").click();
  await expect(page.getByTestId("study.reportNotice")).toHaveText("Reported");
});

test("study_inlineEdit: E edits the question in place, Enter saves, Esc cancels (AC 18)", async ({ page }) => {
  const user = await studyDeck(page, [["greeting", "hello"]]);
  const before = await front(page).boundingBox();
  await page.keyboard.press("e");
  const field = page.getByTestId("study.frontField");
  await expect(field).toBeFocused();
  const box = await field.boundingBox();
  expect(Math.abs(box!.y - before!.y)).toBeLessThanOrEqual(2);
  await page.keyboard.type("s");
  await page.keyboard.press("Escape");
  await expect(front(page)).toHaveText("greeting");
  await page.keyboard.press("e");
  await page.keyboard.type("s");
  // The card shows the edit before the server has it: read the deck only once the PATCH has answered.
  const saved = page.waitForResponse((response) => response.request().method() === "PATCH");
  await page.keyboard.press("Enter");
  await expect(front(page)).toHaveText("greetings");
  expect((await saved).ok()).toBe(true);
  const due = await rest(user, "GET", "/cards/due");
  expect(due[0].front).toBe("greetings");
  // After reveal, E edits the answer; a double-click on the answer too (spec 050).
  await page.keyboard.press("Space");
  await page.waitForTimeout(300);
  await back(page).dblclick();
  await expect(page.getByTestId("study.backField")).toBeFocused();
  await page.keyboard.press("Escape");
  await expect(back(page)).toHaveText("hello");
});

test("study_person: photo + hint, then name and description; both above the rating row at 1440×800 (AC 15)", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1440, height: 800 });
  const user = await newUser();
  await addPerson(user, "Ada Lovelace", "First programmer");
  await signIn(page, user);
  await expect(page.getByTestId("study.photo")).toBeVisible();
  await expect(page.getByTestId("study.answerHint")).toBeVisible();
  expect(await page.getByTestId("study.photo").evaluate((img: HTMLImageElement) => img.naturalWidth)).toBeGreaterThan(
    0,
  );
  const photo = await page.getByTestId("study.photo").boundingBox();
  await page.keyboard.press("Space");
  const answers = page.getByTestId("study.back");
  await page.waitForTimeout(400);
  // 017 rule 8 / web-app.md §11 fix 3: the photo prompt doesn't move on reveal.
  expect(await page.getByTestId("study.photo").boundingBox(), "photo box after reveal").toEqual(photo);
  await expect(answers).toHaveText(["Ada Lovelace", "First programmer"]);
  const row = (await page.getByTestId("study.rate.again").boundingBox())!;
  for (const answer of await answers.all()) {
    const box = (await answer.boundingBox())!;
    expect(box.y + box.height, "answer text sits above the rating row").toBeLessThanOrEqual(row.y);
  }
});

test("study_emptyDeck: No cards yet / Ask your agent to add some (AC 19)", async ({ page }) => {
  test.skip(!EMPTY, "E2E_EMPTY_URL not set");
  await signIn(page, undefined, EMPTY);
  await expect(page.getByTestId("study.message")).toHaveText("No cards yet");
  await expect(page.getByText("Ask your agent to add some")).toBeVisible();
});

test.describe(() => {
  // The aborted /cards/due request is logged by the browser as a failed load: expected here.
  test.use({ allowConsole: { patterns: [expectedSignedOut401, /cards\/due|net::ERR_FAILED|Load failed/i] } });
  test("study_offline: Can't reach your deck + retry, still signed in (AC 7, 19)", async ({ page, context }) => {
    const user = await newUser();
    await addCards(user, [["greeting", "hello"]]);
    await context.route("**/cards/due**", (route) => route.abort());
    await signIn(page, user);
    await expect(page.getByTestId("study.message")).toHaveText("Can't reach your deck");
    await expect(page.getByTestId("signIn.google")).toHaveCount(0);
    await context.unroute("**/cards/due**");
    await page.getByTestId("study.retry").click();
    await expect(front(page)).toHaveText("greeting");
  });
});

test("study_keys: D opens Cards, N the editor (phase 2, AC 25/28); ? opens the shortcuts, Esc closes (AC 21)", async ({
  page,
}) => {
  await studyDeck(page, [["greeting", "hello"]]);
  await expect(page.getByTestId("nav.cards")).toBeVisible();
  await expect(page.getByTestId("nav.add")).toBeVisible();
  // At 1280 px the shell: Cards and the editor are panes, left by the sidebar (spec 034 AC 49: deck.close → nav.study).
  await page.keyboard.press("d");
  await expect(page).toHaveURL(/\/app\/cards$/);
  await page.getByTestId("nav.study").click();
  await expect(page).toHaveURL(/\/app\/$/);
  await page.waitForTimeout(100); // the dialog's close event comes a task after it hides
  await page.keyboard.press("n");
  await expect(page).toHaveURL(/\/app\/cards\/new$/);
  await page.getByTestId("nav.study").click();
  await expect(page).toHaveURL(/\/app\/$/);
  await page.waitForTimeout(100);
  await page.keyboard.press("?");
  const sheet = page.getByTestId("study.shortcuts");
  await expect(sheet).toBeVisible();
  for (const action of [
    "Show answer",
    "Forgot",
    "Hard",
    "Got it",
    "Easy",
    "Edit the card's text",
    "Keyboard shortcuts",
  ])
    await expect(sheet.getByRole("listitem").getByText(action, { exact: true })).toBeVisible();
  await page.keyboard.press("Escape");
  await expect(sheet).toBeHidden();
  await sheetClosed(page);
  // Keys work again after the sheet closed.
  await page.keyboard.press("Space");
  await expect(back(page)).toHaveText("hello");
});

for (const reduce of [true, false]) {
  test.describe(() => {
    test.use({ reducedMotion: reduce ? "reduce" : "no-preference" });
    test(`study_motion_${reduce ? "reduced" : "full"}: sheets ${reduce ? "fade, no rise; finished logo" : "rise"} (AC 22)`, async ({
      page,
    }) => {
      await studyDeck(page, [["greeting", "hello"]]);
      const animation = (testid: string) =>
        page.getByTestId(testid).evaluate((node) => getComputedStyle(node).animationName);
      await page.keyboard.press("?");
      expect(await animation("study.shortcuts")).toBe(reduce ? "fade-in" : "sheet-in");
      await page.keyboard.press("Escape");
      await expect(page.getByTestId("study.shortcuts")).toBeHidden();
      await sheetClosed(page);
      await page.keyboard.press("Space");
      // The answer fade and the colour crossfade stay.
      expect(await animation("study.back")).toBe("fade-in");
      expect(await front(page).evaluate((node) => getComputedStyle(node).transitionProperty)).toContain("color");
      await page.keyboard.press("r");
      const menu = page.locator("dialog[aria-label='Menu']");
      expect(await menu.evaluate((node) => getComputedStyle(node).animationName)).toBe(reduce ? "fade-in" : "sheet-in");
      await page.getByTestId("study.report.cancel").click();
      await page.keyboard.press("4");
      await expect(page.getByTestId("study.logo")).toBeVisible();
      const logo = await page
        .getByTestId("study.logo")
        .locator("svg")
        .evaluate((node) => getComputedStyle(node).animationName);
      expect(logo).toBe(reduce ? "none" : "fade-in");
    });
  });
}

test.describe(() => {
  // Before any fixture: WebKit doesn't know the clipboard permissions.
  test.skip(
    ({ browserName }) => browserName !== "chromium",
    "clipboard permission is granted in Chromium only (AC 17)",
  );
  test.use({ permissions: ["clipboard-read", "clipboard-write"] });
  test("study_ask: copies the prompt, opens Claude's web URL in a noopener tab, 'Copied' (AC 17)", async ({
    page,
    context,
  }) => {
    // Never reach the real AI site: answer every external URL with an empty page.
    await context.route(
      (url) => url.hostname !== "127.0.0.1",
      (route) => route.fulfill({ status: 200, contentType: "text/html", body: "" }),
    );
    await context.addInitScript(() => {
      if (location.hostname === "127.0.0.1") localStorage.setItem("aiApp", "claude");
    });
    await studyDeck(page, [["greeting", "hello"]]);
    await page.keyboard.press("Space");
    await page.keyboard.press("r");
    const [tab] = await Promise.all([context.waitForEvent("page"), page.getByTestId("study.report.ask").click()]);
    expect(tab.url()).toMatch(/^https:\/\/claude\.ai\/new\?q=/);
    expect(decodeURIComponent(new URL(tab.url()).searchParams.get("q") ?? "")).toContain("greeting");
    expect(await tab.evaluate(() => window.opener)).toBeNull();
    await expect(page.getByTestId("study.reportNotice")).toHaveText("Copied");
    const copied = await page.evaluate(() => navigator.clipboard.readText());
    expect(copied).toContain("greeting");
    expect(copied).toContain("hello");
    // Asking is not reporting: the card stays.
    await expect(front(page)).toHaveText("greeting");
  });
});

test.describe(() => {
  // The missing photo is a 404 the browser logs.
  test.use({ allowConsole: { patterns: [expectedSignedOut401, /status of 404 .*missing-photo/] } });
  test("study_brokenPhoto: a photo prompt that fails is skipped and reported once, silently (AC 15)", async ({
    page,
  }) => {
    const user = await newUser();
    await addPerson(user, "Grace Hopper", "Admiral", `${user.base}/missing-photo.png`);
    await addCards(user, [["greeting", "hello"]]);
    const reports: string[] = [];
    page.on("request", (request) => {
      const card = /\/cards\/([^/]+)\/report$/.exec(request.url())?.[1];
      if (card) reports.push(`${card} ${request.postDataJSON().reason}`);
    });
    await signIn(page, user);
    await expect(front(page)).toHaveText("greeting");
    type Note = { fields: { name?: string }; cards: { id: string }[]; next: unknown };
    const grace = async () =>
      ((await rest(user, "GET", "/notes")) as Note[]).find((n) => n.fields.name === "Grace Hopper")!;
    const photoCard = (await grace()).cards[0].id;
    await expect.poll(() => reports).toEqual([`${photoCard} broken_photo`]);
    // `reports` fills when the request leaves the browser: wait for the server to hold the card.
    await expect.poll(async () => (await grace()).next).toBeNull();
    expect(reports, "reported once").toHaveLength(1);
  });
});

test("signIn_tabOrder: Tab reaches Apple, Google, Privacy in visual order with a focus ring (AC 23)", async ({
  page,
  browserName,
}) => {
  await page.goto("/app/");
  await page.getByTestId("signIn.google").waitFor();
  for (const id of ["signIn.apple", "signIn.google", "signIn.privacy"]) {
    // Safari's Tab skips buttons and links unless the user turned that on; Option+Tab always reaches them.
    await page.keyboard.press(browserName === "webkit" ? "Alt+Tab" : "Tab");
    await expect(page.getByTestId(id)).toBeFocused();
    const ring = await page
      .getByTestId(id)
      .evaluate((node) => [getComputedStyle(node).outlineStyle, getComputedStyle(node).boxShadow].join(" "));
    expect(ring, `${id} shows a focus ring`).not.toBe("none none");
  }
});
