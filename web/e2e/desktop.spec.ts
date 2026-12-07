import type { Locator, Page } from "@playwright/test";
import { addNote, expect, newUser, noteStatus, rest, signIn, test, type User } from "./helpers";

// Spec 034 phase 4 in a real browser: the desktop shell from 1024 px (ACs 46–59, 61; web-app.md §14).
// "Mouse" = Playwright's default pointer (the `keys:` variant matches); "touch" = a context with `hasTouch`.
// Every test runs under helpers.ts's automatic AC 61 guard (zero CSP violations, zero console errors).

const desktop = { width: 1440, height: 900 };
test.use({ viewport: desktop });

const aside = (page: Page) => page.locator("aside");
const content = (page: Page) => page.locator("aside + div");
const row = (page: Page, id: string) => page.getByTestId(`deck.row.${id}`);
const box = async (locator: Locator) => (await locator.boundingBox())!;

/** The ids AC 49 removes when wide. */
const phoneOnly = [
  "study.deck",
  "study.add",
  "deck.close",
  "deck.settings",
  "deck.menu.cancel",
  "editor.close",
  "settings.back",
];

/** A user with two basic notes (the first with both directions) and a person; returns the notes newest first. */
/** The part of `POST /notes`'s answer these tests read. */
type Note = { id: string };

async function deckUser(): Promise<{ user: User; both: Note; one: Note; ada: Note }> {
  const user = await newUser();
  const both = await addNote(user, "basic", { front: "greeting", back: "hello" });
  const one = await addNote(user, "basic", { front: "Capital of France?", back: "Paris" }, [{ prompt: ["front"] }]);
  const ada = await addNote(
    user,
    "person",
    { photo: `${user.base}/icon.png`, name: "Ada Lovelace", description: "First programmer" },
    [{ prompt: ["photo"] }, { prompt: ["name"] }],
  );
  return { user, both, one, ada };
}

/** Goes to `path` inside the app as a reload would (a cold load). */
async function cold(page: Page, user: User, path: string) {
  await page.goto(`${user.base}${path}`);
}

/** The one nav item with aria-current="page". */
async function current(page: Page): Promise<string[]> {
  return page
    .locator('aside [aria-current="page"]')
    .evaluateAll((elements) => elements.map((element) => element.getAttribute("data-testid") ?? ""));
}

const path = (page: Page) => new URL(page.url()).pathname;

// ---------- AC 46 + 49: the layout and its boundary ----------

test("desktop_layout: shell at 1024/1280/1440, phone layout at 1023, phone-only ids absent when wide (AC 46, 49)", async ({
  page,
}) => {
  test.setTimeout(120_000);
  const { user, both, ada } = await deckUser();
  await signIn(page, user);
  const routes = [
    "/app/",
    "/app/cards",
    `/app/cards/${both.id}`,
    "/app/cards/new",
    "/app/settings",
    "/app/settings/tokens",
  ];

  for (const width of [1024, 1280, 1440]) {
    await page.setViewportSize({ width, height: 800 });
    for (const route of routes) {
      await cold(page, user, route);
      await expect(aside(page)).toBeVisible();
      const sidebar = await box(aside(page));
      expect(Math.round(sidebar.x), route).toBe(0);
      expect(Math.round(sidebar.width), `${width} ${route}: sidebar`).toBe(232);
      const border = await aside(page).evaluate((element) => {
        const style = getComputedStyle(element);
        return { width: style.borderRightWidth, style: style.borderRightStyle, left: style.borderLeftWidth };
      });
      expect(border).toEqual({ width: "1px", style: "solid", left: "0px" });
      const area = await box(content(page));
      expect(Math.round(area.x)).toBe(232);
      expect(Math.round(area.width), `${width} ${route}: content fills the rest`).toBe(width - 232);
      // No modal dialog, no scrim, nothing of Study behind a pane.
      expect(await page.locator("dialog[open]").count(), `${width} ${route}`).toBe(0);
      if (route === "/app/") {
        await expect(page.getByTestId("study.card")).toBeVisible();
      } else {
        await expect(content(page).locator("section").first()).toBeVisible();
        await expect(page.getByTestId("study.card")).toHaveCount(0);
        await expect(page.getByTestId("study.remaining")).toHaveCount(0);
      }
      for (const id of phoneOnly) await expect(page.getByTestId(id), `${width} ${route}: ${id}`).toHaveCount(0);
      await expect(page.getByTestId(`deck.row.${both.id}.state`)).toHaveCount(0);
    }
  }
  // The row menu when wide has no Cancel.
  await cold(page, user, "/app/cards");
  await row(page, ada.id).click({ button: "right" });
  await expect(page.getByTestId(`deck.row.${ada.id}.delete`)).toBeVisible();
  await expect(page.getByTestId("deck.menu.cancel")).toHaveCount(0);
  await page.keyboard.press("Escape");

  // 1023: the phase 1–3 layout, every removed id back.
  await page.setViewportSize({ width: 1023, height: 800 });
  await cold(page, user, "/app/");
  await expect(page.getByTestId("study.card")).toBeVisible();
  await expect(aside(page)).toHaveCount(0);
  for (const id of ["study.deck", "study.add"]) await expect(page.getByTestId(id)).toBeVisible();
  await cold(page, user, "/app/cards");
  await expect(page.getByRole("dialog", { name: "Cards" })).toBeVisible();
  for (const id of ["deck.close", "deck.settings"]) await expect(page.getByTestId(id)).toBeVisible();
  await expect(page.getByTestId(`deck.row.${both.id}.state`)).toHaveText("2 directions");
  await expect(page.getByTestId("deck.detail.empty")).toHaveCount(0);
  await row(page, ada.id).click({ button: "right" });
  await expect(page.getByTestId("deck.menu.cancel")).toBeVisible();
  await page.getByTestId("deck.menu.cancel").click();
  await cold(page, user, `/app/cards/${both.id}`);
  await expect(page.getByTestId("editor.close")).toBeVisible();
  await expect(page.getByTestId("editor.revert")).toHaveCount(0);
  await cold(page, user, "/app/settings");
  await expect(page.getByTestId("settings.back")).toBeVisible();
  for (const id of ["nav.study", "nav.cards", "nav.add", "nav.settings", "nav.account"]) {
    await expect(page.getByTestId(id)).toHaveCount(0);
  }
});

test("desktop_resize: crossing 1024 swaps layouts without a reload; a dirty editor keeps its values (AC 46)", async ({
  page,
}) => {
  const { user, both } = await deckUser();
  await signIn(page, user);
  await page.setViewportSize({ width: 1024, height: 768 });
  await cold(page, user, `/app/cards/${both.id}`);
  await expect(page.getByTestId("editor.front")).toHaveValue("greeting");
  await page.evaluate(() => ((window as unknown as { __noReload: boolean }).__noReload = true));
  await page.getByTestId("editor.front").fill("greeting, edited");
  await expect(page.getByTestId("editor.revert")).toBeVisible();

  await page.setViewportSize({ width: 1023, height: 768 });
  await expect(aside(page)).toHaveCount(0);
  await expect(page.getByTestId("editor.close")).toBeVisible();
  await expect(page.getByTestId("editor.front")).toHaveValue("greeting, edited");
  await expect(page.getByTestId("editor.save")).toBeEnabled();
  expect(path(page)).toBe(`/app/cards/${both.id}`);

  await page.setViewportSize({ width: 1024, height: 768 });
  await expect(aside(page)).toBeVisible();
  await expect(page.getByTestId("editor.close")).toHaveCount(0);
  await expect(page.getByTestId("editor.front")).toHaveValue("greeting, edited");
  await expect(page.getByTestId("editor.revert")).toBeVisible();
  await expect(row(page, both.id)).toHaveAttribute("aria-current", "true");
  expect(await page.evaluate(() => (window as unknown as { __noReload?: boolean }).__noReload)).toBe(true);

  // Study and Settings swap too.
  for (const route of ["/app/", "/app/settings"]) {
    await page.getByTestId(route === "/app/" ? "nav.study" : "nav.settings").click();
    if (await page.getByTestId("editor.discard").isVisible()) await page.getByTestId("editor.discard").click();
    await expect(page).toHaveURL(new RegExp(`${route.replaceAll("/", "\\/")}$`));
    await page.setViewportSize({ width: 1023, height: 768 });
    await expect(aside(page)).toHaveCount(0);
    await page.setViewportSize({ width: 1024, height: 768 });
    await expect(aside(page)).toBeVisible();
  }
  expect(await page.evaluate(() => (window as unknown as { __noReload?: boolean }).__noReload)).toBe(true);
});

// ---------- AC 47: the sidebar ----------

test("desktop_sidebar: brand, nav, count once loaded, New card, Settings and account at the bottom, 18 px glyphs (AC 47)", async ({
  page,
}) => {
  const { user } = await deckUser();
  // Hold GET /notes so the count is observed before the list loads.
  let release = () => {};
  const held = new Promise<void>((resolve) => (release = resolve));
  await page.route(
    (url) => url.pathname === "/notes",
    async (route) => {
      await held;
      await route.continue();
    },
  );
  await signIn(page, user);
  await expect(page.getByTestId("nav.cards")).toBeVisible();
  await expect(page.getByTestId("nav.cards.count")).toHaveCount(0);
  release();
  await expect(page.getByTestId("nav.cards.count")).toHaveText("3");

  // Top to bottom: brand, nav (Study, Cards), New card, …, Settings, account.
  const brand = aside(page).locator("> div").first();
  await expect(brand).toHaveText("la carte");
  expect(Math.round((await box(brand)).height)).toBe(52);
  expect(await brand.locator("xpath=ancestor-or-self::a").count()).toBe(0);
  expect(await brand.locator("a").count()).toBe(0);
  const nav = page.getByRole("navigation", { name: "la carte" });
  await expect(nav).toBeVisible();
  await expect(nav.getByTestId("nav.study")).toContainText("Study");
  await expect(nav.getByTestId("nav.cards")).toContainText("Cards");
  await expect(page.getByTestId("nav.add")).toHaveText(/New card/);
  await expect(page.getByTestId("nav.settings")).toContainText("Settings");
  await expect(page.getByTestId("nav.account")).toHaveText(user.email.toLowerCase());
  const ys = [];
  for (const id of ["nav.study", "nav.cards", "nav.add", "nav.settings", "nav.account"]) {
    ys.push((await box(page.getByTestId(id))).y);
  }
  expect(ys).toEqual([...ys].sort((a, b) => a - b));
  expect((await box(brand)).y).toBeLessThan(ys[0]!);
  // Settings and the account sit at the bottom of the window.
  const account = await box(page.getByTestId("nav.account"));
  expect(account.y + account.height).toBeGreaterThan(900 - 40);
  // The account truncates.
  const truncation = await page
    .getByTestId("nav.account")
    .evaluate((element) => [getComputedStyle(element).textOverflow, getComputedStyle(element).whiteSpace]);
  expect(truncation).toEqual(["ellipsis", "nowrap"]);

  // No due count: apart from the account's email, the only number in the sidebar is the Cards count.
  const chrome = (await aside(page).innerText()).replace(user.email.toLowerCase(), "");
  const numbers = chrome.match(/\d+/g) ?? [];
  expect(numbers).toEqual(["3"]);

  // Every chrome glyph and the logo: 18 px.
  const glyphs = await aside(page)
    .locator("svg")
    .evaluateAll((elements) =>
      elements.map((element) => element.getBoundingClientRect()).map((r) => [r.width, r.height]),
    );
  expect(glyphs.length).toBeGreaterThanOrEqual(5);
  for (const [w, h] of glyphs) {
    expect(Math.round(w!)).toBe(18);
    expect(Math.round(h!)).toBe(18);
  }
});

// ---------- AC 48: nav state, routes, Back and Forward ----------

test("desktop_nav: one aria-current item per route; items push routes; Back/Forward walk them (AC 48)", async ({
  page,
}) => {
  const { user, both } = await deckUser();
  await signIn(page, user);
  const expected: Record<string, string> = {
    "/app/": "nav.study",
    "/app/cards": "nav.cards",
    [`/app/cards/${both.id}`]: "nav.cards",
    "/app/cards/new": "nav.cards",
    "/app/settings": "nav.settings",
    "/app/settings/tokens": "nav.settings",
  };
  for (const [route, id] of Object.entries(expected)) {
    await cold(page, user, route);
    await expect(aside(page)).toBeVisible();
    await expect.poll(() => current(page), route).toEqual([id]);
    await expect(page.getByTestId(id)).toHaveAttribute("aria-current", "page");
  }

  await cold(page, user, "/app/");
  await expect(page.getByTestId("study.card")).toBeVisible();
  const start = await page.evaluate(() => history.length);
  await page.getByTestId("nav.cards").click();
  await expect(page).toHaveURL(/\/app\/cards$/);
  await page.getByTestId("nav.settings").click();
  await expect(page).toHaveURL(/\/app\/settings$/);
  await page.getByTestId("nav.add").click();
  await expect(page).toHaveURL(/\/app\/cards\/new$/);
  await expect.poll(() => current(page)).toEqual(["nav.cards"]);
  await page.getByTestId("nav.study").click();
  await expect(page).toHaveURL(/\/app\/$/);
  expect(await page.evaluate(() => history.length)).toBe(start + 4);

  const walk = [
    ["/app/cards/new", "nav.cards"],
    ["/app/settings", "nav.settings"],
    ["/app/cards", "nav.cards"],
    ["/app/", "nav.study"],
  ] as const;
  for (const [route, id] of walk) {
    await page.goBack();
    await expect.poll(() => path(page)).toBe(route);
    await expect.poll(() => current(page)).toEqual([id]);
  }
  for (const [route, id] of [...walk].reverse().slice(1)) {
    await page.goForward();
    await expect.poll(() => path(page)).toBe(route);
    await expect.poll(() => current(page)).toEqual([id]);
  }
  await page.goForward();
  await expect.poll(() => path(page)).toBe("/app/");
  await expect.poll(() => current(page)).toEqual(["nav.study"]);
});

// ---------- AC 50: Study ----------

test("desktop_study: column centred in the content area, card top unchanged, 96 px rating columns (AC 50)", async ({
  page,
}) => {
  const { user } = await deckUser();
  await signIn(page, user);
  for (const width of [1440, 1280, 1024]) {
    await page.setViewportSize({ width, height: 900 });
    const card = await box(page.getByTestId("study.card"));
    const area = await box(content(page));
    expect(Math.abs(card.x + card.width / 2 - (area.x + area.width / 2)), `${width}: card centre`).toBeLessThanOrEqual(
      1,
    );
  }
  // The card's top doesn't move with the bar's buttons gone: the bar keeps its phase 1–3 height at lg (the 44 px
  // slot + lg:py-6) and the card starts right under it, as it does with the buttons (1023 px, py-4).
  await page.setViewportSize({ width: 1024, height: 900 });
  const wideBar = await box(page.locator("#study-bar"));
  const wideTop = (await box(page.getByTestId("study.card"))).y;
  const slot = await box(page.getByTestId("study.remaining").locator(".."));
  expect(Math.round(wideBar.height)).toBe(44 + 48);
  await page.setViewportSize({ width: 1023, height: 900 });
  await expect(page.getByTestId("study.deck")).toBeVisible();
  const narrowBar = await box(page.locator("#study-bar"));
  const narrowTop = (await box(page.getByTestId("study.card"))).y;
  expect(Math.round(narrowBar.height)).toBe(44 + 32);
  expect(Math.round(wideTop - (wideBar.y + wideBar.height))).toBe(
    Math.round(narrowTop - (narrowBar.y + narrowBar.height)),
  );
  expect(Math.round(slot.height)).toBe(44);

  await page.setViewportSize(desktop);
  await page.getByTestId("study.reveal").click();
  const buttons = [];
  for (const rating of ["again", "hard", "good", "easy"])
    buttons.push(await box(page.getByTestId(`study.rate.${rating}`)));
  for (const b of buttons) expect(Math.round(b.width)).toBe(96);
  for (let i = 1; i < buttons.length; i++) {
    expect(Math.round(buttons[i]!.x - (buttons[i - 1]!.x + buttons[i - 1]!.width))).toBe(8);
  }
  // The 1 2 3 4 caps align on one grid: same offset inside each column.
  const caps = await page.evaluate(() =>
    ["again", "hard", "good", "easy"].map((rating) => {
      const button = document.querySelector(`[data-testid="study.rate.${rating}"]`)!;
      const cap = button.querySelector("kbd")!.getBoundingClientRect();
      const b = button.getBoundingClientRect();
      return [Math.round(cap.x + cap.width / 2 - b.x), Math.round(cap.y)];
    }),
  );
  expect(new Set(caps.map(([x]) => x)).size).toBe(1);
  expect(new Set(caps.map(([, y]) => y)).size).toBe(1);

  // Shortcuts and milestones behave as in phase 1.
  await page.keyboard.press("?");
  await expect(page.getByTestId("study.shortcuts")).toBeVisible();
  await page.keyboard.press("Escape");
  await expect(page.getByTestId("study.shortcuts")).toBeHidden();
  await page.getByTestId("study.remaining").click();
  await expect(page.getByTestId("study.milestones")).toBeVisible();
  await page.keyboard.press("Escape");
  await expect(page.getByTestId("study.milestones")).toBeHidden();
  // The report menu stays centred.
  await page.keyboard.press("r");
  await expect(page.getByTestId("study.report.reasons")).toBeVisible();
  await page.getByTestId("study.report.reasons").click();
  await expect(page.getByTestId("study.report.wrong")).toBeVisible();
  await page.getByTestId("study.report.cancel").click();
  await expect(page.getByTestId("study.report.wrong")).toBeHidden();
});

// ---------- AC 51: Cards ----------

test("desktop_cards: 360 px list pane, toolbar, rows, person photo 36 px, empty detail, shared hairline (AC 51)", async ({
  page,
}) => {
  const { user, both, one, ada } = await deckUser();
  await signIn(page, user);
  await page.getByTestId("nav.cards").click();
  await expect(page.getByTestId("deck.detail.empty")).toHaveText("No card selected");

  const title = page.locator("#deck-title");
  await expect(title).toHaveText("Cards");
  const toolbar = title.locator("..");
  const toolbarBox = await box(toolbar);
  expect(Math.round(toolbarBox.height)).toBe(52);
  expect(Math.round(toolbarBox.width)).toBe(359); // 360 px pane minus its 1 px hairline
  const pane = toolbar.locator("..");
  const paneBox = await box(pane);
  expect(Math.round(paneBox.width)).toBe(360);
  expect(Math.round(paneBox.x)).toBe(232);
  await expect(page.getByTestId("deck.count")).toHaveText("3 notes · 5 cards");
  expect(await toolbar.getByTestId("deck.count").count()).toBe(1);
  await expect(toolbar.getByTestId("deck.add")).toHaveAccessibleName("New card");
  const search = await box(page.getByTestId("deck.search"));
  expect(search.y).toBeGreaterThan(toolbarBox.y + toolbarBox.height);
  expect((await box(row(page, ada.id))).y).toBeGreaterThan(search.y);
  // The detail pane is to the right.
  const empty = await box(page.getByTestId("deck.detail.empty"));
  expect(Math.round(empty.x)).toBe(232 + 360);

  // Rows: line 1 front + queue label on the right, line 2 back.
  const front = row(page, one.id).getByText("Capital of France?");
  const label = page.getByTestId(`deck.row.${one.id}.due`);
  await expect(label).toHaveText("New");
  const frontBox = await box(front);
  const labelBox = await box(label);
  expect(labelBox.x).toBeGreaterThan(frontBox.x);
  expect(Math.abs(labelBox.y + labelBox.height - (frontBox.y + frontBox.height))).toBeLessThan(4);
  const backBox = await box(row(page, one.id).getByText("Paris"));
  expect(backBox.y).toBeGreaterThan(frontBox.y + frontBox.height - 1);
  const rowBox = await box(row(page, one.id));
  expect(Math.abs(labelBox.x + labelBox.width - (rowBox.x + rowBox.width))).toBeLessThanOrEqual(16);
  await expect(row(page, ada.id)).toContainText("Ada Lovelace");
  await expect(row(page, ada.id)).toContainText("First programmer");
  const photo = await box(page.getByTestId(`deck.row.${ada.id}.photo`));
  expect(Math.round(photo.width)).toBe(36);
  expect(Math.round(photo.height)).toBe(36);
  expect(Math.round(photo.x)).toBeLessThan(Math.round((await box(row(page, ada.id).getByText("Ada Lovelace"))).x));
  expect((await box(row(page, both.id))).height).toBeGreaterThanOrEqual(44);

  // The list and editor toolbars share one hairline.
  await row(page, both.id).click();
  await expect(page.getByTestId("editor.front")).toHaveValue("greeting");
  const editorToolbar = page.locator("#editor-title").locator("..");
  const editorBox = await box(editorToolbar);
  expect(Math.round(editorBox.height)).toBe(52);
  expect(Math.round(editorBox.y + editorBox.height)).toBe(Math.round(toolbarBox.y + toolbarBox.height));
  const hairlines = await page.evaluate(() =>
    ["#deck-title", "#editor-title"].map((selector) => {
      const style = getComputedStyle(document.querySelector(selector)!.parentElement!);
      return [style.borderBottomWidth, style.borderBottomColor];
    }),
  );
  expect(hairlines[0]).toEqual(hairlines[1]);
  expect(hairlines[0]![0]).toBe("1px");
});

// ---------- AC 52: selection is the route ----------

test("desktop_selection: a row click selects; cold load selects; ↑ ↓ replace; Enter edits; Delete deletes (AC 52)", async ({
  page,
}) => {
  const { user, both, one, ada } = await deckUser();
  await signIn(page, user);
  await page.getByTestId("nav.cards").click();
  await row(page, one.id).click();
  await expect(page).toHaveURL(new RegExp(`/app/cards/${one.id}$`));
  await expect(page.getByTestId("editor.front")).toHaveValue("Capital of France?");
  await expect(row(page, ada.id)).toBeVisible();
  const selected = () =>
    page
      .locator('[data-testid^="deck.row."][aria-current="true"]')
      .evaluateAll((elements) => elements.map((element) => element.getAttribute("data-testid")));
  await expect.poll(selected).toEqual([`deck.row.${one.id}`]);

  await cold(page, user, `/app/cards/${ada.id}`);
  await expect(page.getByTestId("editor.name")).toHaveValue("Ada Lovelace");
  await expect.poll(selected).toEqual([`deck.row.${ada.id}`]);

  // ↓ ↑ move focus and selection with replace (newest first: ada, one, both).
  await row(page, ada.id).focus();
  const length = await page.evaluate(() => history.length);
  await page.keyboard.press("ArrowDown");
  await expect(page).toHaveURL(new RegExp(`/app/cards/${one.id}$`));
  await expect(row(page, one.id)).toBeFocused();
  await expect.poll(selected).toEqual([`deck.row.${one.id}`]);
  await page.keyboard.press("ArrowDown");
  await expect(page).toHaveURL(new RegExp(`/app/cards/${both.id}$`));
  await expect(row(page, both.id)).toBeFocused();
  await page.keyboard.press("ArrowUp");
  await expect(page).toHaveURL(new RegExp(`/app/cards/${one.id}$`));
  await expect(row(page, one.id)).toBeFocused();
  await expect(page.getByTestId("editor.front")).toHaveValue("Capital of France?");
  expect(await page.evaluate(() => history.length)).toBe(length);

  // Enter focuses the editor's first field.
  await page.keyboard.press("Enter");
  await expect(page.getByTestId("editor.front")).toBeFocused();

  // Delete on a focused row deletes it at once (AC 27).
  await row(page, both.id).focus();
  await page.keyboard.press("Delete");
  await expect(row(page, both.id)).toHaveCount(0);
  await expect.poll(() => noteStatus(user, both.id)).toBe(404);
  await row(page, ada.id).focus();
  await page.keyboard.press("Backspace");
  await expect(row(page, ada.id)).toHaveCount(0);
  await expect.poll(() => noteStatus(user, ada.id)).toBe(404);
  await expect(page.getByTestId("deck.count")).toHaveText("1 note · 1 card");
});

// ---------- AC 53: the row menu ----------

test("desktop_rowMenu: right-click opens a popover at the pointer; Edit, Delete, no Cancel; Esc and outside click close (AC 53)", async ({
  page,
}) => {
  const { user, both, one, ada } = await deckUser();
  await signIn(page, user);
  await page.getByTestId("nav.cards").click();
  const target = await box(row(page, one.id));
  const at = { x: Math.round(target.x + 120), y: Math.round(target.y + 20) };
  await page.mouse.click(at.x, at.y, { button: "right" });
  const menu = page.locator(":popover-open");
  await expect(menu).toHaveCount(1);
  const menuBox = await box(menu);
  expect(Math.abs(menuBox.x - at.x)).toBeLessThanOrEqual(1);
  expect(Math.abs(menuBox.y - at.y)).toBeLessThanOrEqual(1);
  await expect(menu.getByTestId(`deck.row.${one.id}.edit`)).toHaveText("Edit");
  await expect(menu.getByTestId(`deck.row.${one.id}.delete`)).toHaveText("Delete");
  await expect(menu.locator("button")).toHaveCount(2);
  expect(await page.locator("dialog[open]").count()).toBe(0);
  // Delete is destructive (a different colour than Edit).
  const colours = await menu
    .locator("button")
    .evaluateAll((elements) => elements.map((element) => getComputedStyle(element).color));
  expect(colours[0]).not.toBe(colours[1]);

  await page.keyboard.press("Escape");
  await expect(menu).toHaveCount(0);
  await expect(row(page, one.id)).toBeVisible();
  expect(path(page)).toBe("/app/cards");

  await page.mouse.click(at.x, at.y, { button: "right" });
  await expect(page.locator(":popover-open")).toHaveCount(1);
  await page.mouse.click(1200, 600);
  await expect(page.locator(":popover-open")).toHaveCount(0);
  expect(path(page)).toBe("/app/cards");
  expect(await noteStatus(user, one.id)).toBe(200);

  // Edit opens the note; Delete deletes at once.
  await row(page, ada.id).click({ button: "right" });
  await page.getByTestId(`deck.row.${ada.id}.edit`).click();
  await expect(page).toHaveURL(new RegExp(`/app/cards/${ada.id}$`));
  await expect(page.getByTestId("editor.name")).toHaveValue("Ada Lovelace");
  await row(page, both.id).click({ button: "right" });
  await page.getByTestId(`deck.row.${both.id}.delete`).click();
  await expect(row(page, both.id)).toHaveCount(0);
  await expect.poll(() => noteStatus(user, both.id)).toBe(404);
});

// ---------- AC 54: the editor pane ----------

test("desktop_editor: Revert only while dirty, Save disabled until dirty and valid, Added date, Delete (AC 54)", async ({
  page,
}) => {
  const { user, both, one } = await deckUser();
  await signIn(page, user);
  await cold(page, user, `/app/cards/${both.id}`);
  await expect(page.locator("#editor-title")).toHaveText("Edit card");
  const save = page.getByTestId("editor.save");
  const revert = page.getByTestId("editor.revert");
  await expect(save).toHaveText("Save");
  await expect(save).toBeDisabled();
  await expect(revert).toHaveCount(0);
  // Title left, Revert/Save right.
  const titleBox = await box(page.locator("#editor-title"));
  const area = await box(content(page));
  expect(titleBox.x).toBeLessThan(232 + 360 + 40);
  // Left-aligned form under the title.
  const frontBox = await box(page.getByTestId("editor.front"));
  expect(frontBox.x - titleBox.x).toBeLessThan(40);

  // Dirty: Revert appears, Save enables; Revert restores fields and directions.
  await page.getByTestId("editor.back").fill("hi");
  await page.getByTestId("editor.direction.back-front").click();
  await expect(revert).toBeVisible();
  await expect(revert).toHaveText("Revert");
  await expect(save).toBeEnabled();
  const saveBox = await box(save);
  expect(saveBox.x + saveBox.width).toBeGreaterThan(area.x + area.width - 40);
  expect((await box(revert)).x).toBeLessThan(saveBox.x);
  await revert.click();
  await expect(page.getByTestId("editor.back")).toHaveValue("hello");
  await expect(page.getByTestId("editor.direction.back-front")).toHaveAttribute("aria-checked", "true");
  await expect(revert).toHaveCount(0);
  await expect(save).toBeDisabled();

  // Invalid (empty back): Save disabled though dirty.
  await page.getByTestId("editor.back").fill("");
  await expect(revert).toBeVisible();
  await expect(save).toBeDisabled();
  await page.getByTestId("editor.back").fill("hello there");
  await expect(save).toBeEnabled();
  await save.click();
  await expect(save).toBeDisabled();
  await expect.poll(async () => (await rest(user, "GET", `/notes/${both.id}`)).fields.back).toBe("hello there");

  // Added <date>: created today → this year's "Added 1 Dec"-style footnote; Delete on the right.
  const added = page.getByText(/^Added /);
  const today = new Intl.DateTimeFormat("en-GB", { day: "numeric", month: "short" }).format(new Date());
  await expect(added).toHaveText(`Added ${today}`);
  const deleteBox = await box(page.getByTestId("editor.delete"));
  expect(deleteBox.x).toBeGreaterThan((await box(added)).x + 200);
  await expect(page.getByTestId("editor.delete")).toHaveText("Delete card");

  // A new note: Revert empties it.
  await page.getByTestId("nav.add").click();
  await expect(page.locator("#editor-title")).toHaveText("New card");
  await expect(save).toBeDisabled();
  await page.getByTestId("editor.front").fill("bonjour");
  await expect(revert).toBeVisible();
  await expect(save).toBeDisabled(); // back still empty
  await page.getByTestId("editor.back").fill("hello");
  await expect(save).toBeEnabled();
  await revert.click();
  await expect(page.getByTestId("editor.front")).toHaveValue("");
  await expect(page.getByTestId("editor.back")).toHaveValue("");
  await expect(revert).toHaveCount(0);
  await expect(page.getByText(/^Added /)).toHaveCount(0);

  // Delete card deletes (AC 30).
  await cold(page, user, `/app/cards/${one.id}`);
  await page.getByTestId("editor.delete").click();
  await expect.poll(() => noteStatus(user, one.id)).toBe(404);
  await expect(page).toHaveURL(/\/app\/cards$/);
});

// ---------- AC 55: leaving a dirty editor ----------

test("desktop_discard: another row, a sidebar item, Esc and Back ask first; Keep Editing stays, Discard goes (AC 55)", async ({
  page,
}) => {
  const { user, both, one } = await deckUser();
  await signIn(page, user);
  const editorURL = new RegExp(`/app/cards/${both.id}$`);
  const dirty = async () => {
    await cold(page, user, `/app/cards/${both.id}`);
    await page.getByTestId("editor.front").fill("greeting, edited");
    await expect(page.getByTestId("editor.revert")).toBeVisible();
  };
  const keep = async () => {
    await expect(page.getByTestId("editor.discard")).toBeVisible();
    await expect(page.getByTestId("editor.keepEditing")).toBeFocused();
    await page.getByTestId("editor.keepEditing").click();
    await expect(page.getByTestId("editor.discard")).toBeHidden();
    await expect(page).toHaveURL(editorURL);
    await expect(page.getByTestId("editor.front")).toHaveValue("greeting, edited");
  };
  const leaves: [string, () => Promise<void>, RegExp][] = [
    ["row", () => row(page, one.id).click(), new RegExp(`/app/cards/${one.id}$`)],
    ["nav.study", () => page.getByTestId("nav.study").click(), /\/app\/$/],
    ["nav.cards", () => page.getByTestId("nav.cards").click(), /\/app\/cards$/],
    ["nav.add", () => page.getByTestId("nav.add").click(), /\/app\/cards\/new$/],
    ["nav.settings", () => page.getByTestId("nav.settings").click(), /\/app\/settings$/],
    [
      "Esc",
      async () => {
        await page.getByTestId("editor.front").focus();
        await page.keyboard.press("Escape"); // field → row
        await page.keyboard.press("Escape"); // row → /app/cards
      },
      /\/app\/cards$/,
    ],
  ];
  for (const [name, leave, target] of leaves) {
    await dirty();
    await leave();
    await keep();
    await leave();
    await expect(page.getByTestId("editor.discard"), name).toBeVisible();
    await page.getByTestId("editor.discard").click();
    await expect(page, name).toHaveURL(target);
  }
  // Back: from Cards to a dirty editor, Back asks; Discard goes back.
  await cold(page, user, "/app/cards");
  await row(page, both.id).click();
  await page.getByTestId("editor.front").fill("greeting, edited");
  await page.goBack();
  await keep();
  await page.goBack();
  await expect(page.getByTestId("editor.discard")).toBeVisible();
  await page.getByTestId("editor.discard").click();
  await expect(page).toHaveURL(/\/app\/cards$/);
  expect((await rest(user, "GET", `/notes/${both.id}`)).fields.front).toBe("greeting");

  // A clean editor leaves at once.
  await row(page, both.id).click();
  await expect(page.getByTestId("editor.front")).toHaveValue("greeting");
  await page.getByTestId("nav.study").click();
  await expect(page).toHaveURL(/\/app\/$/);
  await expect(page.getByTestId("editor.discard")).toHaveCount(0);
});

// ---------- AC 56: Settings and Tokens ----------

test("desktop_settings: Settings and Access Tokens panes; dialogs stay centred (AC 56)", async ({ page }) => {
  const { user } = await deckUser();
  await signIn(page, user);
  await page.getByTestId("nav.settings").click();
  const title = page.locator("#settings-title");
  await expect(title).toHaveText("Settings");
  const toolbar = await box(title.locator(".."));
  expect(Math.round(toolbar.height)).toBe(52);
  expect(Math.round(toolbar.x)).toBe(232);
  await expect(page.getByTestId("settings.account.email")).toContainText(user.email.toLowerCase());
  // Groups left-aligned under the title, in AC 36's order.
  const ids = [
    "settings.account.email",
    "settings.tokens",
    "settings.signOut",
    "settings.connect",
    "settings.theme",
    "settings.aiApp",
    "settings.privacy",
    "settings.deleteAccount",
  ];
  const ys = [];
  for (const id of ids) ys.push((await box(page.getByTestId(id))).y);
  expect(ys).toEqual([...ys].sort((a, b) => a - b));
  const group = await box(page.getByTestId("settings.tokens"));
  const titleBox = await box(title);
  expect(group.x - titleBox.x).toBeLessThan(24);
  expect(await page.locator("dialog[open]").count()).toBe(0);

  // Delete account: a centred alert.
  await page.getByTestId("settings.deleteAccount").click();
  const confirm = page.getByTestId("settings.deleteAccount.confirm");
  await expect(confirm).toBeVisible();
  await expectCentredDialog(page, confirm);
  await page.getByTestId("settings.deleteAccount.cancel").click();
  await expect(confirm).toBeHidden();

  // Tokens replaces Settings in the same pane.
  await page.getByTestId("settings.tokens").click();
  await expect(page).toHaveURL(/\/app\/settings\/tokens$/);
  await expect(title).toHaveCount(0);
  const back = page.getByTestId("tokens.back");
  await expect(back).toHaveText("Settings");
  await expect(page.getByText("Access Tokens", { exact: true })).toBeVisible();
  const add = await box(page.getByTestId("tokens.add"));
  const backBox = await box(back);
  expect(Math.round(backBox.x)).toBeLessThan(232 + 40);
  expect(add.x + add.width).toBeGreaterThan(1440 - 40);
  expect(Math.abs(add.y + add.height / 2 - (backBox.y + backBox.height / 2))).toBeLessThan(2);
  await expect.poll(() => current(page)).toEqual(["nav.settings"]);
  expect(await page.locator("dialog[open]").count()).toBe(0);

  // The create form and the created token stay centred dialogs.
  await page.getByTestId("tokens.add").click();
  await expect(page.getByTestId("tokens.name")).toBeVisible();
  await expectCentredDialog(page, page.getByTestId("tokens.name"));
  await page.getByTestId("tokens.name").fill("Desktop");
  await page.getByTestId("tokens.create").click();
  await expect(page.getByTestId("tokens.value")).toBeVisible();
  await expectCentredDialog(page, page.getByTestId("tokens.value"));
  await page.getByTestId("tokens.done").click();
  await expect(page.getByTestId("tokens.value")).toBeHidden();

  // tokens.back returns to Settings.
  await back.click();
  await expect(page).toHaveURL(/\/app\/settings$/);
  await expect(title).toBeVisible();
});

/** `inside` sits in an open modal dialog centred in the window. */
async function expectCentredDialog(page: Page, inside: Locator) {
  const dialog = page.locator("dialog[open]").filter({ has: inside });
  await expect(dialog).toHaveCount(1);
  const panel = await dialog.evaluate((element) => {
    // The visible panel: the dialog itself, or its first child when the dialog is the full-window backdrop.
    const rect = element.getBoundingClientRect();
    const target = rect.width >= innerWidth - 1 ? (element.firstElementChild as Element) : element;
    const r = target.getBoundingClientRect();
    return { x: r.x, y: r.y, width: r.width, height: r.height };
  });
  const viewport = page.viewportSize()!;
  expect(Math.abs(panel.x + panel.width / 2 - viewport.width / 2)).toBeLessThanOrEqual(2);
  expect(panel.width).toBeLessThan(700);
}

// ---------- AC 57 + 58: desktop keys and the shortcuts sheet ----------

test("desktop_keys: S, D, N, /, ⌘S/Ctrl+S, ⌘/Ctrl+Enter, Esc chain; no key in fields; 3 on Cards sends nothing (AC 57)", async ({
  page,
}) => {
  const { user, both } = await deckUser();
  await signIn(page, user);
  const reviews: string[] = [];
  page.on("request", (request) => {
    if (/\/cards\/[^/]+\/review$/.test(new URL(request.url()).pathname)) reviews.push(request.url());
  });

  await page.keyboard.press("d");
  await expect(page).toHaveURL(/\/app\/cards$/);
  // Study's keys act only on Study.
  for (const key of ["3", "Space", "Enter", "1", "ArrowRight", "e", "r"]) await page.keyboard.press(key);
  await page.waitForTimeout(300);
  expect(reviews).toEqual([]);
  await expect(page).toHaveURL(/\/app\/cards$/);
  await expect(page.locator("dialog[open]")).toHaveCount(0);

  await page.keyboard.press("s");
  await expect(page).toHaveURL(/\/app\/$/);
  await expect(page.getByTestId("study.card")).toBeVisible();
  // A modifier held: nothing.
  await page.keyboard.press("Alt+d");
  await page.waitForTimeout(200);
  await expect(page).toHaveURL(/\/app\/$/);

  // / from Study: Cards, then the search field.
  await page.keyboard.press("/");
  await expect(page).toHaveURL(/\/app\/cards$/);
  await expect(page.getByTestId("deck.search")).toBeFocused();
  // In a text field, letters type.
  await page.keyboard.type("sdn");
  await expect(page.getByTestId("deck.search")).toHaveValue("sdn");
  await expect(page).toHaveURL(/\/app\/cards$/);
  await page.getByTestId("deck.search").fill("");
  await page.getByTestId("deck.search").blur();

  // N: a new card in the pane, focus in Front.
  await page.keyboard.press("n");
  await expect(page).toHaveURL(/\/app\/cards\/new$/);
  await expect(page.getByTestId("editor.front")).toBeFocused();
  await expect(aside(page)).toBeVisible();

  // ⌘S / Ctrl+S save from inside a field, and the browser's Save is prevented.
  await page.evaluate(() => {
    (window as unknown as { __saveKeys: boolean[] }).__saveKeys = [];
    window.addEventListener("keydown", (event) => {
      if (event.key === "s" && (event.metaKey || event.ctrlKey)) {
        (window as unknown as { __saveKeys: boolean[] }).__saveKeys.push(event.defaultPrevented);
      }
    });
  });
  await page.getByTestId("editor.front").fill("bonjour");
  await page.getByTestId("editor.back").fill("hello");
  await page.keyboard.press("ControlOrMeta+s");
  await expect.poll(async () => (await rest(user, "GET", "/notes?query=bonjour")).length).toBe(1);
  expect(await page.evaluate(() => (window as unknown as { __saveKeys: boolean[] }).__saveKeys)).toEqual([true]);
  // The PATCH is on the server before its response settles the editor: until then a key is dropped (isSaving) and
  // the response's rebase resets the fields. Revert gone = settled and clean.
  const saved = async (back: string) => {
    await expect.poll(async () => (await rest(user, "GET", `/notes/${both.id}`)).fields.back).toBe(back);
    await expect(page.getByTestId("editor.revert")).toHaveCount(0);
  };
  for (const combo of ["Control+s", "Meta+s"]) {
    await cold(page, user, `/app/cards/${both.id}`);
    await page.getByTestId("editor.back").fill(`hello ${combo}`);
    await page.evaluate(() => {
      (window as unknown as { __saveKeys: boolean[] }).__saveKeys = [];
      window.addEventListener("keydown", (event) => {
        if (event.key === "s" && (event.metaKey || event.ctrlKey)) {
          (window as unknown as { __saveKeys: boolean[] }).__saveKeys.push(event.defaultPrevented);
        }
      });
    });
    await page.keyboard.press(combo);
    await saved(`hello ${combo}`);
    expect(await page.evaluate(() => (window as unknown as { __saveKeys: boolean[] }).__saveKeys)).toEqual([true]);
  }
  for (const combo of ["Control+Enter", "Meta+Enter"]) {
    await page.getByTestId("editor.back").fill(`hello ${combo}`);
    await page.keyboard.press(combo);
    await saved(`hello ${combo}`);
  }
  // A clean editor: ⌘S does nothing but still never opens the browser's Save dialog.
  await expect(page.getByTestId("editor.save")).toBeDisabled();

  // Esc in a field → the selected row; Esc on the row (clean) → /app/cards.
  await page.getByTestId("editor.front").focus();
  await page.keyboard.press("Escape");
  await expect(row(page, both.id)).toBeFocused();
  await expect(page).toHaveURL(new RegExp(`/app/cards/${both.id}$`));
  await page.keyboard.press("Escape");
  await expect(page).toHaveURL(/\/app\/cards$/);
  await expect(page.getByTestId("deck.detail.empty")).toBeVisible();

  // On Study, the keys still rate.
  await page.keyboard.press("s");
  await expect(page.getByTestId("study.card")).toBeVisible();
  await page.keyboard.press("Space");
  await expect(page.getByTestId("study.rate.good")).toBeVisible();
  await page.keyboard.press("3");
  await expect.poll(() => reviews.length).toBe(1);
});

test("desktop_shortcuts: ? lists the desktop rows with ⌘ on Apple, Ctrl elsewhere; N and / caps with a mouse (AC 58)", async ({
  page,
  context,
}) => {
  const { user } = await deckUser();
  await signIn(page, user);
  const apple = await page.evaluate(() => {
    const data = (navigator as unknown as { userAgentData?: { platform?: string } }).userAgentData;
    return /mac|iphone|ipad|ios/i.test(data?.platform ?? navigator.platform);
  });
  await page.keyboard.press("?");
  const sheet = page.getByTestId("study.shortcuts");
  await expect(sheet).toBeVisible();
  for (const action of ["Study", "Cards", "Search the cards", "New card", "Move in the cards list", "Save the card"]) {
    await expect(sheet.getByText(action, { exact: true })).toBeVisible();
  }
  const saveRow = sheet.locator("li").filter({ hasText: "Save the card" });
  await expect(saveRow).toContainText(apple ? "⌘" : "Ctrl");
  await expect(saveRow).not.toContainText(apple ? "Ctrl" : "⌘");
  await page.keyboard.press("Escape");

  // The caps with a fine pointer.
  await expect(page.getByTestId("nav.add").locator("kbd")).toBeVisible();
  await expect(page.getByTestId("nav.add").locator("kbd")).toHaveText("N");
  await page.getByTestId("nav.cards").click();
  const searchCap = page.getByTestId("deck.search").locator("..").locator("kbd");
  await expect(searchCap).toBeVisible();
  await expect(searchCap).toHaveText("/");
  await page.getByTestId("deck.search").fill("x");
  await expect(searchCap).toBeHidden();

  // The other platform: Ctrl on Windows, ⌘ on a Mac.
  const other = await context.newPage();
  await other.addInitScript(
    (platform) => {
      Object.defineProperty(navigator, "platform", { get: () => platform });
      Object.defineProperty(navigator, "userAgentData", { get: () => ({ platform }) });
    },
    apple ? "Win32" : "MacIntel",
  );
  await other.goto(`${user.base}/app/`);
  await expect(other.getByTestId("study.card")).toBeVisible();
  await other.keyboard.press("?");
  const otherRow = other.getByTestId("study.shortcuts").locator("li").filter({ hasText: "Save the card" });
  await expect(otherRow).toContainText(apple ? "Ctrl" : "⌘");
  await expect(otherRow).not.toContainText(apple ? "⌘" : "Ctrl");
  await other.close();
});

// ---------- AC 58 + 59: fine pointer vs touch ----------

const compact = [
  "nav.study",
  "nav.cards",
  "nav.settings",
  "nav.add",
  "deck.add",
  "deck.search",
  "editor.save",
  "editor.revert",
  "editor.delete",
  "tokens.back",
];

/** Heights of the AC 59 controls, the row menu items, rows, sidebar and list pane widths, at 1440 × 900. */
async function measure(page: Page, user: User, note: Note) {
  const heights: Record<string, number> = {};
  const h = async (id: string, locator = page.getByTestId(id)) =>
    (heights[id] = Math.round((await box(locator)).height));
  await cold(page, user, `/app/cards/${note.id}`);
  await expect(page.getByTestId("editor.front")).toHaveValue("greeting");
  for (const id of ["nav.study", "nav.cards", "nav.settings", "nav.add", "deck.add", "editor.save", "editor.delete"])
    await h(id);
  // deck.search's control: the field box around the input.
  await h("deck.search", page.getByTestId("deck.search").locator(".."));
  await page.getByTestId("editor.back").fill("hi");
  await h("editor.revert");
  await page.getByTestId("editor.revert").click();
  await h("row", page.getByTestId(`deck.row.${note.id}`));
  const widths = {
    sidebar: Math.round((await box(aside(page))).width),
    list: Math.round((await box(page.locator("#deck-title").locator("../.."))).width),
  };
  await page.getByTestId(`deck.row.${note.id}`).click({ button: "right" });
  await h("menu.edit", page.getByTestId(`deck.row.${note.id}.edit`));
  await h("menu.delete", page.getByTestId(`deck.row.${note.id}.delete`));
  await page.keyboard.press("Escape");
  await cold(page, user, "/app/settings/tokens");
  await h("tokens.back");
  return { heights, widths };
}

test("desktop_sizes_mouse: 32 px controls, 28 px menu items, rows ≥ 44 px, N and / caps (AC 58, 59)", async ({
  page,
}) => {
  const { user, both } = await deckUser();
  await signIn(page, user);
  const { heights, widths } = await measure(page, user, both);
  for (const id of compact) expect(heights[id], id).toBe(32);
  expect(heights["menu.edit"]).toBe(28);
  expect(heights["menu.delete"]).toBe(28);
  expect(heights["row"]).toBeGreaterThanOrEqual(44);
  expect(widths).toEqual({ sidebar: 232, list: 360 });
});

test.describe(() => {
  test.use({ hasTouch: true });
  test("desktop_sizes_touch: 44 px controls and menu items, same layout, no N or / caps (AC 58, 59)", async ({
    page,
  }) => {
    const { user, both } = await deckUser();
    await signIn(page, user);
    const { heights, widths } = await measure(page, user, both);
    for (const id of compact) expect(heights[id], id).toBe(44);
    expect(heights["menu.edit"]).toBe(44);
    expect(heights["menu.delete"]).toBe(44);
    expect(heights["row"]).toBeGreaterThanOrEqual(44);
    expect(widths).toEqual({ sidebar: 232, list: 360 });
    await expect(page.getByTestId("nav.add").locator("kbd")).toBeHidden();
    await page.getByTestId("nav.cards").click();
    await expect(page.getByTestId("deck.search").locator("..").locator("kbd")).toBeHidden();
  });
});

// ---------- Code review follow-ups (ACs 52, 54, 55, 57, 47) ----------

test("desktop_reviewFixes: delete goes to /app/cards, ⌘S prevented under the prompt, Save keeps focus, ↑↓ + Keep Editing, Esc in a dirty pane, unfiltered count", async ({
  page,
}) => {
  const { user, both, one, ada } = await deckUser();
  await signIn(page, user);
  await page.getByTestId("nav.cards").click();
  await expect(page.getByTestId("nav.cards.count")).toHaveText("3");

  // The sidebar count is the deck's total, not the search's.
  await page.getByTestId("deck.search").fill("Ada");
  await expect.poll(() => page.locator('[data-testid^="deck.row."][data-testid$=".due"]').count()).toBe(1);
  await expect(page.getByTestId("nav.cards.count")).toHaveText("3");
  await page.getByTestId("deck.search").fill("");
  await expect(row(page, both.id)).toBeVisible();

  // Save (⌘/Ctrl+S) keeps focus in the field.
  await row(page, both.id).click();
  await page.getByTestId("editor.back").fill("hello again");
  await page.keyboard.press("ControlOrMeta+s");
  await expect.poll(async () => (await rest(user, "GET", `/notes/${both.id}`)).fields.back).toBe("hello again");
  await expect(page.getByTestId("editor.back")).toBeFocused();

  // ⌘S while "Discard changes?" shows: still never the browser's Save.
  await page.getByTestId("editor.back").fill("dirty");
  await page.evaluate(() => {
    (window as unknown as { __saveKeys: boolean[] }).__saveKeys = [];
    window.addEventListener("keydown", (event) => {
      if (event.key === "s" && (event.metaKey || event.ctrlKey)) {
        (window as unknown as { __saveKeys: boolean[] }).__saveKeys.push(event.defaultPrevented);
      }
    });
  });
  await page.getByTestId("nav.study").click();
  await expect(page.getByTestId("editor.discard")).toBeVisible();
  await page.keyboard.press("ControlOrMeta+s");
  expect(await page.evaluate(() => (window as unknown as { __saveKeys: boolean[] }).__saveKeys)).toEqual([true]);
  await page.getByTestId("editor.keepEditing").click();
  await expect(page.getByTestId("editor.discard")).toBeHidden();

  // ↑ ↓ from a dirty editor ask first; Keep Editing leaves focus on the open row.
  await row(page, both.id).focus();
  await page.keyboard.press("ArrowUp");
  await expect(page.getByTestId("editor.discard")).toBeVisible();
  await page.getByTestId("editor.keepEditing").click();
  await expect(page).toHaveURL(new RegExp(`/app/cards/${both.id}$`));
  await expect(row(page, both.id)).toBeFocused();
  await expect(page.getByTestId("editor.back")).toHaveValue("dirty");

  // Esc anywhere in a dirty pane (here: on a direction toggle, not a field) asks first.
  await page.getByTestId("editor.direction.front-back").focus();
  await page.keyboard.press("Escape");
  await expect(page.getByTestId("editor.discard")).toBeVisible();
  await page.getByTestId("editor.keepEditing").click();
  await expect(page).toHaveURL(new RegExp(`/app/cards/${both.id}$`));
  await page.getByTestId("editor.revert").click();

  // Deleting from the pane goes to /app/cards, not Back (Back here would be the previously opened note).
  await row(page, one.id).click();
  await expect(page).toHaveURL(new RegExp(`/app/cards/${one.id}$`));
  await row(page, ada.id).click();
  await expect(page.getByTestId("editor.name")).toHaveValue("Ada Lovelace");
  await page.getByTestId("editor.delete").click();
  await expect(page).toHaveURL(/\/app\/cards$/);
  await expect(page.getByTestId("deck.detail.empty")).toBeVisible();
  await expect.poll(() => noteStatus(user, ada.id)).toBe(404);
  await expect(page.getByTestId("nav.cards.count")).toHaveText("2");
});

test("desktop_studyKeysAfterNav: after clicking Study in the sidebar, Space reveals and 3 rates (AC 50, 57)", async ({
  page,
}) => {
  const { user } = await deckUser();
  await signIn(page, user);
  await page.getByTestId("nav.cards").click();
  await expect(page).toHaveURL(/\/app\/cards$/);
  await page.getByTestId("nav.study").click();
  await expect(page.getByTestId("study.card")).toBeVisible();
  await page.keyboard.press("Space");
  await expect(page.getByTestId("study.rate.good")).toBeVisible();
  const review = page.waitForRequest((request) => /\/cards\/[^/]+\/review$/.test(new URL(request.url()).pathname));
  await page.keyboard.press("3");
  await review;
});

// ---------- Re-validation of the 034p4 QA fixes (bugs 1 and 2) ----------

test("desktop_rowMenuStays: a held right-click keeps the menu open; Esc gives focus back to the row; another row's right-click moves it; a sidebar click closes it (AC 53)", async ({
  page,
}) => {
  const { user, one, ada } = await deckUser();
  await signIn(page, user);
  await page.getByTestId("nav.cards").click();
  const menu = page.locator(":popover-open");

  // A human right-click: press, hold, release (contextmenu fires on mousedown in WebKit and macOS browsers).
  const first = await box(row(page, one.id));
  await page.mouse.move(first.x + 100, first.y + 20);
  await page.mouse.down({ button: "right" });
  await page.waitForTimeout(150);
  await page.mouse.up({ button: "right" });
  await page.waitForTimeout(500);
  await expect(menu).toHaveCount(1);
  await expect(menu.getByTestId(`deck.row.${one.id}.edit`)).toBeVisible();
  await expect(menu.getByTestId(`deck.row.${one.id}.edit`)).toBeFocused();

  // Hovering and pressing inside the menu (not on an item's release yet) keeps it open.
  const editBox = await box(menu.getByTestId(`deck.row.${one.id}.edit`));
  await page.mouse.move(editBox.x + 10, editBox.y + 5);
  await page.waitForTimeout(200);
  await expect(menu).toHaveCount(1);

  await page.keyboard.press("Escape");
  await expect(menu).toHaveCount(0);
  await expect(row(page, one.id)).toBeFocused();
  expect(path(page)).toBe("/app/cards");

  // Another row's right-click while the menu is open: one menu, for that row, at the new pointer.
  await page.mouse.click(first.x + 100, first.y + 20, { button: "right" });
  await expect(menu).toHaveCount(1);
  const second = await box(row(page, ada.id));
  const at = { x: Math.round(second.x + 80), y: Math.round(second.y + 16) };
  await page.mouse.click(at.x, at.y, { button: "right" });
  await page.waitForTimeout(300);
  await expect(menu).toHaveCount(1);
  await expect(menu.getByTestId(`deck.row.${ada.id}.edit`)).toBeVisible();
  await expect(menu.getByTestId(`deck.row.${one.id}.edit`)).toHaveCount(0);
  const menuBox = await box(menu);
  expect(Math.abs(menuBox.x - at.x)).toBeLessThanOrEqual(1);
  expect(Math.abs(menuBox.y - at.y)).toBeLessThanOrEqual(1);

  // A sidebar click closes it and navigates.
  await page.getByTestId("nav.settings").click();
  await expect(page).toHaveURL(/\/app\/settings$/);
  await expect(menu).toHaveCount(0);
  await page.getByTestId("nav.cards").click();
  await expect(row(page, ada.id)).toBeVisible();
  await expect(menu).toHaveCount(0);
});

test("desktop_studyKeysAfterDiscard: a sidebar click through Discard Changes leaves Study's keys working (AC 50, 55, 57)", async ({
  page,
}) => {
  const { user, one } = await deckUser();
  await signIn(page, user);
  await page.getByTestId("nav.cards").click();
  await page.getByTestId(`deck.row.${one.id}`).click();
  await page.getByTestId("editor.back").fill("changed");
  await page.getByTestId("nav.study").click();
  await page.getByTestId("editor.discard").click();
  await expect(page).toHaveURL(/\/app\/?$/);
  await expect(page.getByTestId("study.card")).toBeVisible();
  await page.keyboard.press("Space");
  await expect(page.getByTestId("study.rate.good")).toBeVisible();
});

test("desktop_studyKeysAfterKeyboardNav: Tab to Study in the sidebar, Enter, then Space reveals (AC 50, 57)", async ({
  page,
}) => {
  const { user } = await deckUser();
  await signIn(page, user);
  await page.getByTestId("nav.cards").click();
  await page.getByTestId("nav.study").focus();
  await page.keyboard.press("Enter");
  await expect(page).toHaveURL(/\/app\/?$/);
  await expect(page.getByTestId("study.card")).toBeVisible();
  await page.keyboard.press("Space");
  await expect(page.getByTestId("study.rate.good")).toBeVisible();
});

test("desktop_studyKeysAfterSameItem: clicking Study while already on Study, then Space reveals (AC 50, 57)", async ({
  page,
}) => {
  const { user } = await deckUser();
  await signIn(page, user);
  await expect(page.getByTestId("study.card")).toBeVisible();
  await page.getByTestId("nav.study").click();
  await page.keyboard.press("Space");
  await expect(page.getByTestId("study.rate.good")).toBeVisible();
});
