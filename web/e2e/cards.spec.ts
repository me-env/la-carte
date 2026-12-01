import type { Locator, Page, Request } from "@playwright/test";
import { randomUUID } from "node:crypto";
import {
  addCards,
  addNote,
  EMPTY,
  expect,
  expectedSignedOut401,
  newUser,
  noteStatus,
  rest,
  signIn,
  test,
  useFakeIdentity,
  type User,
} from "./helpers";

// Spec 034 phase 2 in a real browser: Cards, search, the row menu and the note editor (ACs 25–35).
// Every test runs under helpers.ts's automatic AC 35 guard (zero CSP violations, zero console errors); the few
// expected browser log lines of a deliberately failed request are allowed per test, by status.
// Phase 4 (AC 46): from 1024 px the same routes render in the desktop shell, not as sheets, so this phase-2 sheet suite
// runs at 1023 × 800, the widest phone-layout window (sheets float from 720). desktop.spec.ts covers the shell.
test.use({ viewport: { width: 1023, height: 800 } });

const failedLoad = (status: number) =>
  new RegExp(`^Failed to load resource: the server responded with a status of ${status} `);
const abortedLoad = /Failed to load resource|net::ERR_FAILED|Load failed/;

/** The ids of the rows on screen, top to bottom. */
async function rowIds(page: Page): Promise<string[]> {
  return page.locator('[data-testid^="deck.row."]').evaluateAll((elements) =>
    elements
      .map((element) => element.getAttribute("data-testid") ?? "")
      .filter((id) => /^deck\.row\.[^.]+$/.test(id))
      .map((id) => id.slice("deck.row.".length)),
  );
}

/** The not-found copy: design web-app.md §12 dropped the spec's full stop (a title, as "Can't reach your deck"). */
const notFound = "Couldn't load this card";
const row = (page: Page, id: string) => page.getByTestId(`deck.row.${id}`);
const deckSheet = (page: Page) => page.getByRole("dialog", { name: "Cards" });
const editorSheet = (page: Page) => page.locator("dialog:has([data-testid='editor.close'])");

/** Requests matching `method` and a `/notes…` path, as they are sent. */
function recordNotes(page: Page, method: string): Request[] {
  const requests: Request[] = [];
  page.on("request", (request) => {
    if (request.method() === method && new URL(request.url()).pathname.startsWith("/notes")) requests.push(request);
  });
  return requests;
}

/** Signs `user` in and opens Cards with D. */
async function openCards(page: Page, user: User) {
  await signIn(page, user);
  await page.keyboard.press("d");
  await expect(page).toHaveURL(/\/app\/cards$/);
  await expect(page.getByTestId("deck.count").or(page.getByTestId("deck.message"))).toBeVisible();
}

// ---------- AC 25: the list ----------

test("deck_list: rows newest first, labels, person photo, ellipsis, count; D, study.deck, Back, deck.close, Esc (AC 25)", async ({
  page,
}) => {
  const user = await newUser();
  const both = await addNote(user, "basic", { front: "greeting", back: "hello" });
  const one = await addNote(user, "basic", { front: "Capital of France?", back: "Paris" }, [{ prompt: ["front"] }]);
  const long = await addNote(
    user,
    "basic",
    {
      front: "What is the name of the long, narrow inlet of the sea between high cliffs, typical of Norway and Chile?",
      back: "A fjord, carved by glaciers during the last ice age and later flooded by the rising sea",
    },
    [{ prompt: ["front"] }],
  );
  const person = await addNote(
    user,
    "person",
    { photo: `${user.base}/icon.png`, name: "Ada Lovelace", description: "First programmer" },
    [{ prompt: ["photo"] }, { prompt: ["name"] }],
  );
  const reported = await addNote(user, "basic", { front: "reported", back: "out" }, [{ prompt: ["front"] }]);
  await rest(user, "POST", `/cards/${reported.cards[0].id}/report`, { reason: "drop" });
  const reviewed = await addNote(user, "basic", { front: "reviewed", back: "easy" }, [{ prompt: ["front"] }]);
  await rest(user, "POST", `/cards/${reviewed.cards[0].id}/review`, { rating: "easy" });

  await signIn(page, user);
  // study.deck opens Cards.
  await page.getByTestId("study.deck").click();
  await expect(page).toHaveURL(/\/app\/cards$/);
  await expect(deckSheet(page)).toBeVisible();
  await expect(deckSheet(page).getByRole("heading", { level: 1 })).toHaveText("Cards");
  await expect(page.getByTestId("deck.search")).toBeVisible();

  // One row per note, newest first (as GET /notes).
  const expected = [reviewed, reported, person, long, one, both].map((note) => note.id);
  await expect.poll(() => rowIds(page)).toEqual(expected);

  // Labels (028) and directions.
  await expect(page.getByTestId(`deck.row.${both.id}.due`)).toHaveText("New");
  await expect(page.getByTestId(`deck.row.${both.id}.state`)).toHaveText("2 directions");
  await expect(page.getByTestId(`deck.row.${one.id}.due`)).toHaveText("New");
  await expect(page.getByTestId(`deck.row.${one.id}.state`)).toHaveCount(0);
  await expect(page.getByTestId(`deck.row.${person.id}.state`)).toHaveText("2 directions");
  await expect(page.getByTestId(`deck.row.${reported.id}.due`)).toHaveText("Reported");
  await expect(page.getByTestId(`deck.row.${reviewed.id}.due`)).toHaveText(/^(Tomorrow|In \d+ days|In \d+ weeks)$/);

  // Front in ink, back in secondary ink, one line each with an ellipsis.
  const styles = await row(page, long.id).evaluate((element) => {
    const texts = [...element.querySelectorAll("span")].filter(
      (span) => span.children.length === 0 && (span.textContent ?? "").length > 40,
    );
    return texts.map((span) => {
      const style = getComputedStyle(span);
      return {
        text: span.textContent,
        color: style.color,
        whiteSpace: style.whiteSpace,
        overflow: style.textOverflow,
        clipped: span.scrollWidth > span.clientWidth,
        height: span.getBoundingClientRect().height,
        lineHeight: parseFloat(style.lineHeight),
      };
    });
  });
  expect(styles).toHaveLength(2);
  for (const style of styles) {
    expect(style.whiteSpace).toBe("nowrap");
    expect(style.overflow).toBe("ellipsis");
    expect(style.clipped).toBe(true);
    expect(style.height).toBeLessThan(style.lineHeight * 1.5);
  }
  expect(styles[0]!.text).toContain("narrow inlet");
  expect(styles[0]!.color).not.toBe(styles[1]!.color);
  const titleColor = await deckSheet(page)
    .getByRole("heading", { level: 1 })
    .evaluate((element) => getComputedStyle(element).color);
  expect(styles[0]!.color).toBe(titleColor);

  // Person row: a 44 px circle.
  const photo = page.getByTestId(`deck.row.${person.id}.photo`);
  await expect(photo).toBeVisible();
  const box = (await photo.boundingBox())!;
  expect(Math.round(box.width)).toBe(44);
  expect(Math.round(box.height)).toBe(44);
  const radius = await photo.evaluate((element) => parseFloat(getComputedStyle(element).borderTopLeftRadius));
  expect(radius).toBeGreaterThanOrEqual(22);
  await expect(row(page, person.id)).toContainText("Ada Lovelace");
  await expect(row(page, person.id)).toContainText("First programmer");

  // Count: 6 notes, 2+1+1+2+1+1 cards.
  await expect(page.getByTestId("deck.count")).toHaveText("6 notes · 8 cards");

  // Back closes to Study; D opens again; deck.close closes; Esc closes.
  await page.goBack();
  await expect(page).toHaveURL(/\/app\/$/);
  await expect(deckSheet(page)).toBeHidden();
  await page.keyboard.press("d");
  await expect(deckSheet(page)).toBeVisible();
  await page.getByTestId("deck.close").click();
  await expect(page).toHaveURL(/\/app\/$/);
  await expect(deckSheet(page)).toBeHidden();
  await page.waitForTimeout(100);
  await page.keyboard.press("d");
  await expect(deckSheet(page)).toBeVisible();
  await page.keyboard.press("Escape");
  await expect(deckSheet(page)).toBeHidden();
  await expect(page).toHaveURL(/\/app\/$/);
  await expect(page.getByTestId("study.card")).toBeVisible();
});

// ---------- AC 26: search ----------

test("deck_search: 0.3 s debounce, one request per pause, last answer wins, / focuses, No matches (AC 26)", async ({
  page,
}) => {
  const user = await newUser();
  await addCards(user, [
    ["greeting", "hello"],
    ["grape", "fruit"],
    ["gift", "present"],
  ]);
  await openCards(page, user);
  const queries: { query: string; at: number }[] = [];
  page.on("request", (request) => {
    const url = new URL(request.url());
    if (url.pathname === "/notes" && url.searchParams.get("query"))
      queries.push({ query: url.searchParams.get("query")!, at: Date.now() });
  });

  // The / cap shows with a keyboard; / focuses the field (and types nothing).
  await expect(deckSheet(page).locator("kbd", { hasText: "/" })).toBeVisible();
  await page.keyboard.press("/");
  await expect(page.getByTestId("deck.search")).toBeFocused();
  await expect(page.getByTestId("deck.search")).toHaveValue("");

  // Three keys 100 ms apart: one request, ≥ 0.3 s after the last key.
  let lastKey = 0;
  for (const key of "gra") {
    await page.keyboard.press(key);
    lastKey = Date.now();
    await page.waitForTimeout(100);
  }
  await expect.poll(() => queries.length).toBe(1);
  expect(queries[0]!.query).toBe("gra");
  expect(queries[0]!.at - lastKey).toBeGreaterThanOrEqual(250);
  await expect.poll(() => rowIds(page).then((ids) => ids.length)).toBe(1);
  await expect(page.locator('[data-testid^="deck.row."]').first()).toContainText("grape");
  await page.waitForTimeout(600);
  expect(queries).toHaveLength(1);

  // The last answer wins: "g" answers late (1.5 s), "gi" answers at once; the list stays on "gi".
  await page.route(
    (url) => url.pathname === "/notes" && url.searchParams.get("query") === "g",
    async (route) => {
      await new Promise((resolve) => setTimeout(resolve, 1500));
      await route.continue();
    },
  );
  await page.getByTestId("deck.search").fill("g");
  await expect.poll(() => queries.map((entry) => entry.query)).toContain("g");
  await page.getByTestId("deck.search").fill("gi");
  await expect.poll(() => queries.map((entry) => entry.query)).toContain("gi");
  await expect.poll(() => rowIds(page).then((ids) => ids.length)).toBe(1);
  await page.waitForTimeout(2000); // "g"'s late answer (3 notes) has arrived by now
  expect(await rowIds(page)).toHaveLength(1);
  await expect(page.locator('[data-testid^="deck.row."]').first()).toContainText("gift");

  // No matches.
  await page.getByTestId("deck.search").fill("zzz");
  await expect(page.getByTestId("deck.message")).toHaveText("No matches");
  await expect(page.getByTestId("deck.retry")).toHaveCount(0);
  // Clearing brings everything back.
  await page.getByTestId("deck.search").fill("");
  await expect.poll(() => rowIds(page).then((ids) => ids.length)).toBe(3);
});

test("deck_empty: an empty deck says No cards yet (AC 26)", async ({ page }) => {
  test.skip(!EMPTY, "needs the empty API");
  await signIn(page, undefined, EMPTY);
  await page.keyboard.press("d");
  await expect(page.getByTestId("deck.message")).toHaveText("No cards yet");
  await expect(page.getByTestId("deck.search")).toBeVisible();
  await expect(page.getByTestId("deck.count")).toHaveCount(0);
});

test.describe(() => {
  test.use({ allowConsole: { patterns: [expectedSignedOut401, abortedLoad] } });
  test("deck_offline: Can't reach your deck + deck.retry recovers (AC 26)", async ({ page }) => {
    const user = await newUser();
    await addCards(user, [["greeting", "hello"]]);
    await signIn(page, user);
    const notes = (url: URL) => url.pathname === "/notes";
    await page.route(notes, (route) => route.abort());
    await page.keyboard.press("d");
    await expect(page.getByTestId("deck.message")).toHaveText("Can't reach your deck");
    await expect(page.getByTestId("deck.retry")).toBeVisible();
    await page.unroute(notes);
    await page.getByTestId("deck.retry").click();
    await expect.poll(() => rowIds(page).then((ids) => ids.length)).toBe(1);
    await expect(page.getByTestId("deck.message")).toHaveCount(0);
  });
});

// ---------- AC 27: open, menu, delete ----------

test("deck_rowMenuAndDelete: click opens the note, right-click menu Edit/Delete, Delete and Backspace keys (AC 27)", async ({
  page,
}) => {
  const user = await newUser();
  const notes = [];
  for (const word of ["alpha", "bravo", "charlie", "delta"])
    notes.push(await addNote(user, "basic", { front: word, back: word.toUpperCase() }, [{ prompt: ["front"] }]));
  const [alpha, bravo, charlie, delta] = notes;
  const deletes = recordNotes(page, "DELETE");
  await openCards(page, user);

  // Click opens /app/cards/<id>.
  await row(page, alpha.id).click();
  await expect(page).toHaveURL(new RegExp(`/app/cards/${alpha.id}$`));
  await expect(page.getByTestId("editor.front")).toHaveValue("alpha");
  await page.getByTestId("editor.close").click();
  await expect(page).toHaveURL(/\/app\/cards$/);

  // Right-click: the menu with Edit and Delete; Edit opens the note.
  await row(page, bravo.id).click({ button: "right" });
  await expect(page.getByTestId(`deck.row.${bravo.id}.edit`)).toBeVisible();
  await expect(page.getByTestId(`deck.row.${bravo.id}.delete`)).toBeVisible();
  await page.getByTestId(`deck.row.${bravo.id}.edit`).click();
  await expect(page).toHaveURL(new RegExp(`/app/cards/${bravo.id}$`));
  await expect(page.getByTestId("editor.front")).toHaveValue("bravo");
  await page.getByTestId("editor.close").click();
  await expect(page).toHaveURL(/\/app\/cards$/);

  // Right-click → Delete: immediate, the row leaves, the server agrees.
  await row(page, bravo.id).click({ button: "right" });
  await page.getByTestId(`deck.row.${bravo.id}.delete`).click();
  await expect(row(page, bravo.id)).toHaveCount(0);
  await expect.poll(() => noteStatus(user, bravo.id)).toBe(404);
  expect(deletes.map((request) => new URL(request.url()).pathname)).toEqual([`/notes/${bravo.id}`]);
  await expect(page.getByTestId("deck.count")).toHaveText("3 notes · 3 cards");

  // Delete and Backspace on a focused row.
  await row(page, charlie.id).focus();
  await page.keyboard.press("Delete");
  await expect(row(page, charlie.id)).toHaveCount(0);
  await expect.poll(() => noteStatus(user, charlie.id)).toBe(404);
  await row(page, delta.id).focus();
  await page.keyboard.press("Backspace");
  await expect(row(page, delta.id)).toHaveCount(0);
  await expect.poll(() => noteStatus(user, delta.id)).toBe(404);
  expect(await rowIds(page)).toEqual([alpha.id]);
  await expect(page).toHaveURL(/\/app\/cards$/);
});

test.describe(() => {
  test.use({ allowConsole: { patterns: [expectedSignedOut401, failedLoad(500)] } });
  test("deck_deleteFailure: a failed DELETE restores the row with the iOS message (AC 27)", async ({ page }) => {
    const user = await newUser();
    const note = await addNote(user, "basic", { front: "keep me", back: "here" }, [{ prompt: ["front"] }]);
    await openCards(page, user);
    let release: () => void = () => {};
    const held = new Promise<void>((resolve) => (release = resolve));
    await page.route(
      (url) => url.pathname === `/notes/${note.id}`,
      async (route) => {
        if (route.request().method() !== "DELETE") return route.continue();
        await held;
        await route.fulfill({ status: 500, contentType: "application/json", body: '{"detail":"boom"}' });
      },
    );
    await row(page, note.id).focus();
    await page.keyboard.press("Delete");
    // Immediate: the row leaves before the server answers.
    await expect(row(page, note.id)).toHaveCount(0);
    release();
    await expect(row(page, note.id)).toBeVisible();
    await expect(page.getByTestId("deck.error")).toHaveText("Couldn't delete the card. Try again.");
    expect(await noteStatus(user, note.id)).toBe(200);
  });
});

test.describe(() => {
  test.use({ viewport: { width: 390, height: 844 }, hasTouch: true });
  test("deck_longPress: a touch long-press opens the menu and doesn't open the note (AC 27)", async ({ page }) => {
    const user = await newUser();
    const note = await addNote(user, "basic", { front: "hold", back: "me" }, [{ prompt: ["front"] }]);
    await openCards(page, user);
    const target = row(page, note.id);
    const box = (await target.boundingBox())!;
    const point = { clientX: box.x + box.width / 2, clientY: box.y + box.height / 2 };
    await target.dispatchEvent("pointerdown", { pointerType: "touch", isPrimary: true, ...point });
    await page.waitForTimeout(700);
    await expect(page.getByTestId(`deck.row.${note.id}.edit`)).toBeVisible();
    await target.dispatchEvent("pointerup", { pointerType: "touch", isPrimary: true, ...point });
    await target.dispatchEvent("click", point);
    await expect(page).toHaveURL(/\/app\/cards$/);
    await page.getByTestId("deck.menu.cancel").click();
    await expect(page.getByTestId(`deck.row.${note.id}.edit`)).toBeHidden();
    // A short tap still opens the note.
    await target.tap();
    await expect(page).toHaveURL(new RegExp(`/app/cards/${note.id}$`));
  });
});

// ---------- AC 28, 29: new notes ----------

const checked = (locator: Locator) => expect(locator).toHaveAttribute("aria-checked", "true");
const unchecked = (locator: Locator) => expect(locator).toHaveAttribute("aria-checked", "false");

test("editor_newBasic: N from an empty Study, defaults, validity, Ctrl/⌘+Enter posts, Study picks it up (AC 28, 29)", async ({
  page,
}) => {
  const user = await newUser();
  const posts = recordNotes(page, "POST");
  await signIn(page, user);
  await expect(page.getByTestId("study.message")).toHaveText("No cards yet");
  await page.keyboard.press("n");
  await expect(page).toHaveURL(/\/app\/cards\/new$/);
  await expect(editorSheet(page)).toBeVisible();
  await expect(editorSheet(page).getByRole("heading", { name: "New card" })).toBeVisible();
  await expect(page.getByTestId("editor.type.basic")).toHaveAttribute("aria-pressed", "true");
  await expect(page.getByTestId("editor.type.person")).toHaveAttribute("aria-pressed", "false");
  await expect(page.getByTestId("editor.front")).toBeVisible();
  await expect(page.getByTestId("editor.back")).toBeVisible();
  await expect(page.getByTestId("editor.photo")).toHaveCount(0);
  await checked(page.getByTestId("editor.direction.front-back"));
  await checked(page.getByTestId("editor.direction.back-front"));
  const save = page.getByTestId("editor.save");
  await expect(save).toBeDisabled();

  await page.getByTestId("editor.front").fill("bonjour");
  await expect(save).toBeDisabled();
  await page.keyboard.press("ControlOrMeta+Enter"); // invalid: nothing sent
  await page.getByTestId("editor.back").fill("hello");
  await expect(save).toBeEnabled();
  // No direction: disabled with the hint; one direction is enough.
  await page.getByTestId("editor.direction.front-back").click();
  await page.getByTestId("editor.direction.back-front").click();
  await unchecked(page.getByTestId("editor.direction.front-back"));
  await expect(page.getByTestId("editor.directionsHint")).toHaveText("Choose at least one direction");
  await expect(save).toBeDisabled();
  await page.getByTestId("editor.direction.front-back").click();
  await expect(page.getByTestId("editor.directionsHint")).toHaveCount(0);
  await page.getByTestId("editor.direction.back-front").click();
  await expect(save).toBeEnabled();
  expect(posts).toHaveLength(0);

  // ⌘/Ctrl+Enter from a field saves, closes back to Study, and Study shows the new card.
  await page.getByTestId("editor.back").focus();
  await page.keyboard.press("ControlOrMeta+Enter");
  await expect(page).toHaveURL(/\/app\/$/);
  await expect(editorSheet(page)).toHaveCount(0);
  expect(posts).toHaveLength(1);
  const body = posts[0]!.postDataJSON();
  expect(body.type).toBe("basic");
  expect(body.fields).toEqual({ front: "bonjour", back: "hello" });
  expect(body.directions).toHaveLength(2);
  await expect(page.getByTestId("study.front")).toHaveText(/bonjour|hello/);
  const notes = await rest(user, "GET", "/notes");
  expect(notes).toHaveLength(1);
  expect(notes[0].cards).toHaveLength(2);
});

test("editor_newFromCards: deck.add and N in Cards; save adds the row on top and updates the count (AC 28, 29)", async ({
  page,
}) => {
  const user = await newUser();
  const old = await addNote(user, "basic", { front: "old", back: "card" }, [{ prompt: ["front"] }]);
  await openCards(page, user);
  await page.getByTestId("deck.add").click();
  await expect(page).toHaveURL(/\/app\/cards\/new$/);
  await page.getByTestId("editor.close").click(); // clean: closes at once
  await expect(page).toHaveURL(/\/app\/cards$/);
  await page.waitForTimeout(100);
  await page.keyboard.press("n");
  await expect(page).toHaveURL(/\/app\/cards\/new$/);
  await page.getByTestId("editor.front").fill("new word");
  await page.getByTestId("editor.back").fill("new answer");
  await page.getByTestId("editor.save").click();
  await expect(page).toHaveURL(/\/app\/cards$/);
  await expect.poll(() => rowIds(page).then((ids) => ids.length)).toBe(2);
  const ids = await rowIds(page);
  expect(ids[1]).toBe(old.id);
  await expect(row(page, ids[0]!)).toContainText("new word");
  await expect(page.getByTestId(`deck.row.${ids[0]}.state`)).toHaveText("2 directions");
  await expect(page.getByTestId("deck.count")).toHaveText("2 notes · 3 cards");
});

test.describe(() => {
  test.use({ allowConsole: { patterns: [expectedSignedOut401, failedLoad(422)] } });
  test("editor_newPerson: fields, hint, no default direction, preview, 422 detail, then a valid post (AC 28, 29, 31)", async ({
    page,
  }) => {
    const user = await newUser();
    const posts = recordNotes(page, "POST");
    await openCards(page, user);
    await page.getByTestId("deck.add").click();
    await page.getByTestId("editor.type.person").click();
    await expect(page.getByTestId("editor.type.person")).toHaveAttribute("aria-pressed", "true");
    await expect(page.getByTestId("editor.photo")).toBeVisible();
    await expect(page.getByTestId("editor.name")).toBeVisible();
    await expect(page.getByTestId("editor.description")).toBeVisible();
    await expect(page.getByTestId("editor.front")).toHaveCount(0);
    await expect(
      editorSheet(page)
        .getByText("Role, or how you know them")
        .or(page.getByTestId("editor.description").and(page.locator('[placeholder="Role, or how you know them"]'))),
    ).toHaveCount(1);
    for (const id of ["photo-name+description", "name-photo+description", "description-name+photo"])
      await unchecked(page.getByTestId(`editor.direction.${id}`));
    await expect(page.getByTestId("editor.directionsHint")).toHaveText("Choose at least one direction");
    await expect(page.getByTestId("editor.photoPreview")).toHaveCount(0);

    const save = page.getByTestId("editor.save");
    await page.getByTestId("editor.name").fill("Grace Hopper");
    await expect(save).toBeDisabled();
    // A direction needs an answer: with the name alone, all three are unavailable (014c).
    await expect(page.getByTestId("editor.direction.name-photo+description")).toBeDisabled();
    await page.getByTestId("editor.description").fill("Rear admiral");
    await page.getByTestId("editor.direction.name-photo+description").click();
    await expect(save).toBeEnabled();

    // A non-http(s) photo gets no preview (the client also holds Save back for it).
    await page.getByTestId("editor.photo").fill("ftp://example.com/grace.jpg");
    await expect(page.getByTestId("editor.photoPreview")).toHaveCount(0);
    await expect(page.getByTestId("editor.description")).toHaveValue("Rear admiral");
    await page.getByTestId("editor.photo").fill("");
    await expect(save).toBeEnabled();

    // A 422: its `detail` shows in editor.error and the editor stays open. The API's own 422s (a bad photo URL, a
    // missing field) are all caught by the client first, so this one is answered by the test.
    const detail = "A person note needs the field 'name'.";
    const notes = (url: URL) => url.pathname === "/notes";
    await page.route(notes, (route) =>
      route.request().method() === "POST"
        ? route.fulfill({ status: 422, contentType: "application/json", body: JSON.stringify({ detail }) })
        : route.continue(),
    );
    await save.click();
    await expect(page.getByTestId("editor.error")).toHaveText(detail);
    await expect(page).toHaveURL(/\/app\/cards\/new$/);
    await page.unroute(notes);

    // A photo URL: the 88 px circle preview above the fields; emptying it removes it.
    await page.getByTestId("editor.photo").fill(`${user.base}/icon.png`);
    const preview = page.getByTestId("editor.photoPreview");
    await expect(preview).toBeVisible();
    const box = (await preview.boundingBox())!;
    expect(Math.round(box.width)).toBe(88);
    expect(Math.round(box.height)).toBe(88);
    expect(
      await preview.evaluate((element) => parseFloat(getComputedStyle(element).borderTopLeftRadius)),
    ).toBeGreaterThanOrEqual(44);
    const photoField = (await page.getByTestId("editor.photo").boundingBox())!;
    expect(box.y + box.height).toBeLessThanOrEqual(photoField.y);
    await page.getByTestId("editor.photo").fill("");
    await expect(preview).toHaveCount(0);
    await page.getByTestId("editor.photo").fill(`${user.base}/icon.png`);
    await expect(preview).toBeVisible();

    await page.getByTestId("editor.direction.photo-name+description").click();
    await save.click();
    await expect(page).toHaveURL(/\/app\/cards$/);
    const body = posts.at(-1)!.postDataJSON();
    expect(body.type).toBe("person");
    expect(body.fields).toEqual({ photo: `${user.base}/icon.png`, name: "Grace Hopper", description: "Rear admiral" });
    expect(body.directions.map((direction: { prompt: string[] }) => direction.prompt)).toEqual(
      expect.arrayContaining([["name"], ["photo"]]),
    );
    expect(body.directions).toHaveLength(2);
    const ids = await rowIds(page);
    expect(ids).toHaveLength(1);
    await expect(page.getByTestId(`deck.row.${ids[0]}.photo`)).toBeVisible();
    await expect(page.getByTestId(`deck.row.${ids[0]}.state`)).toHaveText("2 directions");
  });
});

// ---------- AC 30: edit ----------

test("editor_editBasic: fills the note, PATCH sends only what changed, directions, editor.delete (AC 30)", async ({
  page,
}) => {
  const user = await newUser();
  const note = await addNote(user, "basic", { front: "greeting", back: "hello" });
  const patches = recordNotes(page, "PATCH");
  const deletes = recordNotes(page, "DELETE");
  await openCards(page, user);
  await row(page, note.id).click();
  await expect(editorSheet(page).getByRole("heading", { name: "Edit card" })).toBeVisible();
  await expect(page.getByTestId("editor.front")).toHaveValue("greeting");
  await expect(page.getByTestId("editor.back")).toHaveValue("hello");
  await checked(page.getByTestId("editor.direction.front-back"));
  await checked(page.getByTestId("editor.direction.back-front"));
  await expect(page.getByTestId("editor.delete")).toHaveText("Delete card");

  await page.getByTestId("editor.back").fill("hi");
  await page.getByTestId("editor.save").click();
  await expect(page).toHaveURL(/\/app\/cards$/);
  expect(patches).toHaveLength(1);
  expect(new URL(patches[0]!.url()).pathname).toBe(`/notes/${note.id}`);
  const body = patches[0]!.postDataJSON();
  expect(body.fields).toEqual({ back: "hi" });
  await expect(row(page, note.id)).toContainText("hi");
  expect((await rest(user, "GET", `/notes/${note.id}`)).fields).toEqual({ front: "greeting", back: "hi" });

  // Remove a direction: the note keeps one card.
  await row(page, note.id).click();
  await page.getByTestId("editor.direction.back-front").click();
  await page.getByTestId("editor.save").click();
  await expect(page).toHaveURL(/\/app\/cards$/);
  expect(patches).toHaveLength(2);
  const second = patches[1]!.postDataJSON();
  expect(second.directions.map((direction: { prompt: string[] }) => direction.prompt)).toEqual([["front"]]);
  expect(second.fields ?? {}).toEqual({});
  expect((await rest(user, "GET", `/notes/${note.id}`)).cards).toHaveLength(1);
  await expect(page.getByTestId(`deck.row.${note.id}.state`)).toHaveCount(0);

  // editor.delete deletes and closes.
  await row(page, note.id).click();
  await page.getByTestId("editor.delete").click();
  await expect(page).toHaveURL(/\/app\/cards$/);
  await expect(row(page, note.id)).toHaveCount(0);
  expect(deletes).toHaveLength(1);
  expect(await noteStatus(user, note.id)).toBe(404);
  await expect(page.getByTestId("deck.message")).toHaveText("No cards yet");
});

test('editor_editPerson: Edit person, preview, "" clears the description (AC 30, 31)', async ({ page }) => {
  const user = await newUser();
  const note = await addNote(
    user,
    "person",
    { photo: `${user.base}/icon.png`, name: "Ada Lovelace", description: "First programmer" },
    [{ prompt: ["photo"] }],
  );
  const patches = recordNotes(page, "PATCH");
  await openCards(page, user);
  await row(page, note.id).click();
  await expect(editorSheet(page).getByRole("heading", { name: "Edit person" })).toBeVisible();
  await expect(page.getByTestId("editor.photoPreview")).toBeVisible();
  await expect(page.getByTestId("editor.photo")).toHaveValue(`${user.base}/icon.png`);
  await expect(page.getByTestId("editor.name")).toHaveValue("Ada Lovelace");
  await expect(page.getByTestId("editor.description")).toHaveValue("First programmer");
  await checked(page.getByTestId("editor.direction.photo-name+description"));
  await unchecked(page.getByTestId("editor.direction.name-photo+description"));
  await unchecked(page.getByTestId("editor.direction.description-name+photo"));

  await page.getByTestId("editor.description").fill("");
  await page.getByTestId("editor.save").click();
  await expect(page).toHaveURL(/\/app\/cards$/);
  expect(patches).toHaveLength(1);
  expect(patches[0]!.postDataJSON().fields).toEqual({ description: "" });
  const fields = (await rest(user, "GET", `/notes/${note.id}`)).fields;
  expect(fields.description ?? "").toBe("");
  expect(fields.name).toBe("Ada Lovelace");
});

// ---------- AC 32: discard changes ----------

test("editor_discard: close, Esc and Back on a dirty editor ask; Keep Editing is focused; a clean one closes at once (AC 32)", async ({
  page,
}) => {
  const user = await newUser();
  const note = await addNote(user, "basic", { front: "greeting", back: "hello" });
  const posts = recordNotes(page, "POST");
  const patches = recordNotes(page, "PATCH");
  await openCards(page, user);
  const alert = page.getByRole("alertdialog");

  // Clean editors close at once: the button, Esc, Back.
  await page.getByTestId("deck.add").click();
  await page.getByTestId("editor.close").click();
  await expect(page).toHaveURL(/\/app\/cards$/);
  await expect(alert).toHaveCount(0);
  await row(page, note.id).click();
  await expect(page.getByTestId("editor.front")).toHaveValue("greeting");
  await page.waitForTimeout(150); // see the report's note: Esc/Back within ~0 ms of opening closes Cards too
  await page.keyboard.press("Escape");
  await expect(page).toHaveURL(/\/app\/cards$/);
  await expect(editorSheet(page)).toHaveCount(0);
  await row(page, note.id).click();
  await expect(page.getByTestId("editor.front")).toHaveValue("greeting");
  await page.waitForTimeout(150);
  await page.goBack();
  await expect(page).toHaveURL(/\/app\/cards$/);
  await expect(editorSheet(page)).toHaveCount(0);

  // Dirty + editor.close: "Discard changes?", focus on Keep Editing; Keep Editing keeps the text.
  await page.getByTestId("deck.add").click();
  await page.getByTestId("editor.front").fill("draft");
  await page.getByTestId("editor.close").click();
  await expect(alert).toBeVisible();
  await expect(alert).toContainText("Discard changes?");
  await expect(page.getByTestId("editor.keepEditing")).toBeFocused();
  await page.getByTestId("editor.keepEditing").click();
  await expect(alert).toBeHidden();
  await expect(page.getByTestId("editor.front")).toHaveValue("draft");
  await expect(page).toHaveURL(/\/app\/cards\/new$/);

  // Dirty + Esc: asks again; Discard leaves without saving.
  await page.getByTestId("editor.front").focus();
  await page.keyboard.press("Escape");
  await expect(alert).toBeVisible();
  await page.getByTestId("editor.discard").click();
  await expect(page).toHaveURL(/\/app\/cards$/);
  await expect(editorSheet(page)).toHaveCount(0);

  // Dirty edit + Back: the editor stays (its address too) and asks; Discard leaves, nothing patched.
  await row(page, note.id).click();
  await page.getByTestId("editor.back").fill("changed");
  await page.goBack();
  await expect(alert).toBeVisible();
  await expect(page).toHaveURL(new RegExp(`/app/cards/${note.id}$`));
  await expect(page.getByTestId("editor.back")).toHaveValue("changed");
  await page.getByTestId("editor.discard").click();
  await expect(page).toHaveURL(/\/app\/cards$/);
  await expect(editorSheet(page)).toHaveCount(0);
  expect(posts).toHaveLength(0);
  expect(patches).toHaveLength(0);
  expect((await rest(user, "GET", `/notes/${note.id}`)).fields.back).toBe("hello");
  // Still in the app: Back again closes Cards to Study.
  await page.goBack();
  await expect(page).toHaveURL(/\/app\/$/);
  await expect(page.getByTestId("study.card")).toBeVisible();
});

test("editor_beforeunload: closing the tab with a dirty editor asks; a clean one doesn't (AC 32)", async ({
  page,
  context,
}) => {
  const user = await newUser();
  await addCards(user, [["greeting", "hello"]]);
  await signIn(page, user);
  await page.keyboard.press("n");
  await page.getByTestId("editor.front").fill("unsaved");
  const dialogs: string[] = [];
  page.on("dialog", (dialog) => {
    dialogs.push(dialog.type());
    void dialog.dismiss(); // stay
  });
  await page.close({ runBeforeUnload: true });
  await expect.poll(() => dialogs).toEqual(["beforeunload"]);
  expect(page.isClosed()).toBe(false);

  // A clean editor: no prompt.
  const clean = await context.newPage();
  const cleanDialogs: string[] = [];
  clean.on("dialog", (dialog) => {
    cleanDialogs.push(dialog.type());
    void dialog.accept();
  });
  await clean.goto(`${user.base}/app/cards/new`);
  await expect(clean.getByTestId("editor.front")).toBeVisible();
  await clean.getByTestId("editor.front").click(); // a user gesture, so the browser would show the prompt
  await clean.close({ runBeforeUnload: true });
  await expect.poll(() => clean.isClosed()).toBe(true);
  expect(cleanDialogs).toEqual([]);
  // Let the first page go.
  page.removeAllListeners("dialog");
  page.on("dialog", (dialog) => void dialog.accept());
  // close({ runBeforeUnload }) returns before the page is gone: wait, so the prompt isn't answered after the test ends.
  const closed = page.waitForEvent("close");
  await page.close({ runBeforeUnload: true });
  await closed;
});

// ---------- AC 33: deep links ----------

test.describe(() => {
  test.use({ allowConsole: { patterns: [expectedSignedOut401, failedLoad(404), failedLoad(422)] } });
  test("deepLinks_cold: /app/cards and /app/cards/<id> open over Study, close to the parent; unknown id (AC 33)", async ({
    page,
  }) => {
    const user = await newUser();
    const note = await addNote(user, "basic", { front: "greeting", back: "hello" });
    await signIn(page, user);

    await page.goto(`${user.base}/app/cards`);
    await expect(deckSheet(page)).toBeVisible();
    await expect(row(page, note.id)).toBeVisible();
    await expect(page.getByTestId("study.card")).toBeAttached();
    await page.getByTestId("deck.close").click();
    await expect(page).toHaveURL(`${user.base}/app/`);
    await expect(page.getByTestId("study.front")).toHaveText(/greeting|hello/);

    await page.goto(`${user.base}/app/cards/${note.id}`);
    await expect(page.getByTestId("editor.front")).toHaveValue("greeting");
    await expect(page.getByTestId("study.card")).toBeAttached();
    await page.getByTestId("editor.close").click();
    await expect(page).toHaveURL(`${user.base}/app/cards`);
    await expect(row(page, note.id)).toBeVisible();
    await page.getByTestId("deck.close").click();
    await expect(page).toHaveURL(`${user.base}/app/`);
    await expect(page.getByTestId("study.card")).toBeVisible();

    // Cold Back from a deep link: also lands on the parent, inside the app.
    await page.goto(`${user.base}/app/cards/${note.id}`);
    await expect(page.getByTestId("editor.front")).toHaveValue("greeting");
    await page.waitForTimeout(150);
    await page.keyboard.press("Escape");
    await expect(page).toHaveURL(`${user.base}/app/cards`);

    await page.goto(`${user.base}/app/cards/${randomUUID()}`);
    await expect(page.getByTestId("editor.message")).toHaveText(notFound);
    await expect(page.getByTestId("editor.retry")).toHaveCount(0);
    await expect(page.getByTestId("editor.save")).toHaveCount(0);
    await expect(editorSheet(page).getByRole("heading", { name: "Edit card" })).toBeVisible();
    await page.getByTestId("editor.close").click();
    await expect(page).toHaveURL(`${user.base}/app/cards`);

    // Cold /app/cards/new.
    await page.goto(`${user.base}/app/cards/new`);
    await expect(editorSheet(page).getByRole("heading", { name: "New card" })).toBeVisible();
  });
});

test.describe(() => {
  test.use({ allowConsole: { patterns: [expectedSignedOut401, failedLoad(422)] } });
  test("deepLinks_malformedId: an id that isn't a note id is unknown too (AC 33)", async ({ page }) => {
    const user = await newUser();
    await signIn(page, user);
    await page.goto(`${user.base}/app/cards/not-a-note`);
    await expect(page.getByTestId("editor.message")).toHaveText(notFound);
    await expect(page.getByTestId("editor.retry")).toHaveCount(0);
  });
});

// ---------- Phase 2 QA fixes: the search clear button, sheets focus their title (design web-app.md §12 items 9–10) ----------

/** True when the right part of `field`'s own pixels (where a browser draws its search-cancel button) is one flat
 *  colour. Decoded in the page with createImageBitmap (no URL load, so the CSP is not involved). */
async function rightSideIsFlat(page: Page, field: Locator): Promise<boolean> {
  const png = (await field.screenshot({ caret: "hide" })).toString("base64");
  return page.evaluate(async (base64) => {
    const bytes = Uint8Array.from(atob(base64), (char) => char.charCodeAt(0));
    const bitmap = await createImageBitmap(new Blob([bytes], { type: "image/png" }));
    const canvas = new OffscreenCanvas(bitmap.width, bitmap.height);
    const context = canvas.getContext("2d")!;
    context.drawImage(bitmap, 0, 0);
    const x0 = Math.floor(bitmap.width * 0.6);
    const { data } = context.getImageData(x0, 0, bitmap.width - x0, bitmap.height);
    for (let i = 4; i < data.length; i += 4)
      for (let c = 0; c < 3; c++) if (Math.abs(data[i + c]! - data[c]!) > 8) return false;
    return true;
  }, png);
}

test.describe(() => {
  // WebKit's element screenshot injects a <style> the CSP refuses (phase 1 measured it; cards-screens.spec.ts too).
  test.use({
    allowConsole: {
      patterns: [
        expectedSignedOut401,
        /^style-src-elem blocked inline on \/app\//,
        /^Refused to apply a stylesheet because its hash, its nonce, or 'unsafe-inline' does not appear/,
      ],
    },
  });
  test("deck_searchClear: one token-coloured clear control; click empties and keeps focus; Esc clears, then closes (§12 item 10)", async ({
    page,
  }) => {
    const user = await newUser();
    await addCards(user, [
      ["greeting", "hello"],
      ["grape", "fruit"],
      ["gift", "present"],
    ]);
    await openCards(page, user);
    const search = page.getByTestId("deck.search");
    const clear = page.getByTestId("deck.search.clear");
    await expect(clear).toHaveCount(0); // empty query: the / cap, no clear

    await search.fill("gra");
    await expect.poll(() => rowIds(page).then((ids) => ids.length)).toBe(1);
    await expect(clear).toHaveCount(1);
    await expect(clear).toBeVisible();
    // The engine's own cancel button is hidden: the field's right side is flat (Chromium drew a blue ×, WebKit a grey one).
    expect(await rightSideIsFlat(page, search), "no native search-cancel button in the field").toBe(true);
    // Positive control: the same check sees the native button when a stylesheet brings it back (whichever way the app
    // hides it: appearance, display, or the background/mask Linux WebKit draws the glyph with).
    await page.evaluate(() => {
      const sheet = new CSSStyleSheet();
      sheet.replaceSync(
        'input[type="search"]::-webkit-search-cancel-button { appearance: auto; -webkit-appearance: searchfield-cancel-button; display: revert; visibility: revert; background: revert; -webkit-mask: revert; mask: revert; }',
      );
      document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
    });
    await search.focus();
    expect(await rightSideIsFlat(page, search), "positive control: a native cancel button is detected").toBe(false);
    await page.evaluate(() => (document.adoptedStyleSheets = document.adoptedStyleSheets.slice(0, -1)));
    // The custom clear is secondary ink (not a system blue).
    const [clearColor, secondary] = await clear.evaluate((button) => {
      const probe = document.createElement("span");
      probe.className = "text-ink-secondary";
      document.body.append(probe);
      const colors = [getComputedStyle(button).color, getComputedStyle(probe).color];
      probe.remove();
      return colors;
    });
    expect(clearColor).toBe(secondary);

    await clear.click();
    await expect(search).toHaveValue("");
    await expect(search).toBeFocused();
    await expect(clear).toHaveCount(0);
    await expect.poll(() => rowIds(page).then((ids) => ids.length)).toBe(3);

    // Esc with a query empties it and stays in Cards; Esc again closes Cards.
    await search.fill("gra");
    await expect.poll(() => rowIds(page).then((ids) => ids.length)).toBe(1);
    await page.keyboard.press("Escape");
    await expect(search).toHaveValue("");
    await expect(search).toBeFocused();
    await expect(page).toHaveURL(/\/app\/cards$/);
    await expect(deckSheet(page)).toBeVisible();
    await expect.poll(() => rowIds(page).then((ids) => ids.length)).toBe(3);
    await page.keyboard.press("Escape");
    await expect(page).toHaveURL(`${user.base}/app/`);
  });
});

test.describe(() => {
  test.use({ allowConsole: { patterns: [expectedSignedOut401, failedLoad(404), failedLoad(422)] } });
  test("sheets_focusOnOpen: Cards, edit and not-found focus their title; a new card its first field (§12 item 9)", async ({
    page,
  }) => {
    const activeId = () => page.evaluate(() => document.activeElement?.id ?? "");
    const activeTestId = () => page.evaluate(() => document.activeElement?.getAttribute("data-testid") ?? "");
    const user = await newUser();
    const note = await addNote(user, "basic", { front: "greeting", back: "hello" });
    await openCards(page, user);
    await expect.poll(activeId).toBe("deck-title");
    await expect(page.locator("#deck-title")).toHaveText("Cards");

    await row(page, note.id).click();
    await expect(page.getByTestId("editor.front")).toHaveValue("greeting");
    await expect.poll(activeId).toBe("editor-title");
    await expect(page.locator("#editor-title")).toHaveText("Edit card");
    await page.getByTestId("editor.close").click();
    await expect(page).toHaveURL(/\/app\/cards$/);

    await page.waitForTimeout(150);
    await page.getByTestId("deck.add").click();
    await expect(page.getByTestId("editor.front")).toBeFocused();
    await page.getByTestId("editor.close").click();
    await expect(page).toHaveURL(/\/app\/cards$/);
    await page.getByTestId("deck.close").click();
    await expect(page).toHaveURL(`${user.base}/app/`);
    await page.keyboard.press("n");
    await expect(page.getByTestId("editor.front")).toBeFocused();

    for (const id of [randomUUID(), "not-a-note"]) {
      await page.goto(`${user.base}/app/cards/${id}`);
      await expect(page.getByTestId("editor.message")).toHaveText(notFound);
      await expect.poll(activeId).toBe("editor-title");
      expect(await activeTestId()).not.toBe("editor.close");
    }
  });
});

test("deepLinks_signedOut: a signed-out deep link opens that note after sign-in (Screens & states)", async ({
  page,
}) => {
  const user = await newUser();
  const note = await addNote(user, "basic", { front: "greeting", back: "hello" });
  await useFakeIdentity(page.context(), user);
  await page.goto(`${user.base}/app/cards/${note.id}`);
  await page.getByTestId("signIn.google").click();
  await page.waitForURL(`${user.base}/app/cards/${note.id}`);
  await expect(page.getByTestId("editor.front")).toHaveValue("greeting");
  await page.getByTestId("editor.close").click();
  await expect(page).toHaveURL(`${user.base}/app/cards`);
});

// ---------- AC 34: sheet geometry ----------

for (const size of [
  { width: 719, height: 900 },
  { width: 720, height: 900 },
  { width: 720, height: 700 },
  { width: 1022, height: 900 }, // the widest even phone-layout width; from 1024 the shell renders panes, not sheets (phase 4, AC 46)
]) {
  test.describe(() => {
    test.use({ viewport: size });
    test(`sheets_geometry_${size.width}x${size.height}: float from 720 (640 wide, ≤ 760 tall, radius 20, 40 px clear), fill below (AC 34)`, async ({
      page,
    }) => {
      const user = await newUser();
      const note = await addNote(user, "basic", { front: "greeting", back: "hello" });
      await openCards(page, user);
      const floats = size.width >= 720;
      for (const [index, sheet] of [deckSheet(page), editorSheet(page)].entries()) {
        if (index === 1) {
          await row(page, note.id).click();
          await expect(page.getByTestId("editor.front")).toHaveValue("greeting");
        }
        await page.waitForTimeout(500); // the rise
        const box = (await sheet.boundingBox())!;
        const look = await sheet.evaluate((element) => ({
          radius: getComputedStyle(element).borderTopLeftRadius,
          backdrop: getComputedStyle(element, "::backdrop").backgroundColor,
        }));
        if (floats) {
          expect(Math.round(box.width)).toBe(640);
          expect(Math.round(box.height)).toBe(Math.min(760, size.height - 80));
          expect(Math.round(box.x)).toBe((size.width - 640) / 2);
          expect(box.y).toBeGreaterThanOrEqual(39.5);
          expect(box.y + box.height).toBeLessThanOrEqual(size.height - 39.5);
          expect(look.radius).toBe("20px");
          expect(look.backdrop).not.toMatch(/^(transparent|rgba\(0, 0, 0, 0\))$/);
        } else {
          expect(box).toEqual({ x: 0, y: 0, width: size.width, height: size.height });
          expect(look.radius).toBe("0px");
        }
      }
    });
  });
}

// ---------- AC 35: the new testids ----------

test("testids_phase2: Study's deck/add, the Cards and editor ids are present (AC 35)", async ({ page }) => {
  const user = await newUser();
  const note = await addNote(user, "person", { photo: `${user.base}/icon.png`, name: "Ada", description: "x" }, [
    { prompt: ["name"] },
  ]);
  await signIn(page, user);
  for (const id of ["study.deck", "study.add"]) await expect(page.getByTestId(id)).toBeVisible();
  await page.getByTestId("study.deck").click();
  for (const id of ["deck.close", "deck.add", "deck.search", "deck.count", `deck.row.${note.id}`]) {
    await expect(page.getByTestId(id)).toBeVisible();
  }
  for (const id of [`deck.row.${note.id}.due`, `deck.row.${note.id}.photo`])
    await expect(page.getByTestId(id)).toBeVisible();
  await row(page, note.id).click();
  for (const id of [
    "editor.close",
    "editor.save",
    "editor.photo",
    "editor.name",
    "editor.description",
    "editor.photoPreview",
    "editor.delete",
    "editor.direction.photo-name+description",
    "editor.direction.name-photo+description",
    "editor.direction.description-name+photo",
  ])
    await expect(page.getByTestId(id)).toBeVisible();
  await page.getByTestId("editor.close").click();
  await page.getByTestId("deck.add").click();
  for (const id of ["editor.type", "editor.type.basic", "editor.type.person", "editor.front", "editor.back"])
    await expect(page.getByTestId(id)).toBeVisible();
});
