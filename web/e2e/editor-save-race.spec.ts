import type { Page, Request, Route } from "@playwright/test";
import { addNote, expect, expectedSignedOut401, newUser, rest, shot, signIn, test } from "./helpers";

// fix/web-editor-save-race: the wide editor pane while a save is in flight. The save request is held by route
// interception, so typing provably happens between the request leaving and its response landing.
//   1. Text typed during the save stays on screen (dirty) for an existing note and for a new note.
//   2. ⌘S/Ctrl+S pressed during the save queues one follow-up save.

test.use({
  viewport: { width: 1440, height: 900 },
  // WebKit: Playwright's screenshot injects a <style> the app's CSP refuses (as in desktop-screens.spec.ts).
  allowConsole: {
    patterns: [
      expectedSignedOut401,
      /^style-src-elem blocked inline on \/app\//,
      /^Refused to apply a stylesheet because its hash, its nonce, or 'unsafe-inline' does not appear/,
    ],
  },
});

/** Holds the first `method` request to a `/notes…` path matching `pattern` until `release()`; counts all of them. */
async function hold(page: Page, method: string, pattern: RegExp) {
  let release!: () => void;
  const gate = new Promise<void>((resolve) => (release = resolve));
  let arrived!: () => void;
  const inFlight = new Promise<void>((resolve) => (arrived = resolve));
  const sent: Request[] = [];
  await page.route(
    (url) => pattern.test(url.pathname),
    async (route: Route) => {
      if (route.request().method() !== method) return route.fallback();
      sent.push(route.request());
      if (sent.length === 1) {
        arrived();
        await gate;
      }
      await route.continue();
    },
  );
  return { release, inFlight, sent };
}

test("saveRace_existingNote: text typed while the PATCH is in flight stays, dirty; a second save sends it", async ({
  page,
  browserName,
}) => {
  const user = await newUser();
  const note = await addNote(user, "basic", { front: "greeting", back: "hello" });
  await signIn(page, user);
  await page.goto(`${user.base}/app/cards/${note.id}`);
  const back = page.getByTestId("editor.back");
  await expect(back).toHaveValue("hello");

  const patch = await hold(page, "PATCH", new RegExp(`/notes/${note.id}$`));
  await back.fill("first");
  await page.keyboard.press("ControlOrMeta+s");
  await patch.inFlight;
  await back.press("End");
  await page.keyboard.type(" more");
  await expect(back).toHaveValue("first more");
  patch.release();

  // The PATCH landed with "first"; the editor keeps " more" and stays dirty.
  await expect.poll(async () => (await rest(user, "GET", `/notes/${note.id}`)).fields.back).toBe("first");
  await expect(page.getByTestId("editor.save")).toBeEnabled();
  await page.waitForTimeout(300); // nothing settles late and wipes it
  await expect(back).toHaveValue("first more");
  await expect(page.getByTestId("editor.revert")).toBeVisible();
  await shot(page, browserName, "saveRace-existing-typedDuringSave");

  await page.keyboard.press("ControlOrMeta+s");
  await expect.poll(async () => (await rest(user, "GET", `/notes/${note.id}`)).fields.back).toBe("first more");
  await expect(page.getByTestId("editor.revert")).toHaveCount(0);
  await expect(back).toHaveValue("first more");
});

test("saveRace_newNote: text typed while the POST is in flight stays in the pane, now on the saved note", async ({
  page,
  browserName,
}) => {
  const user = await newUser();
  await signIn(page, user);
  await page.goto(`${user.base}/app/cards/new`);
  const front = page.getByTestId("editor.front");
  const back = page.getByTestId("editor.back");

  const post = await hold(page, "POST", /\/notes$/);
  await front.fill("bonjour");
  await back.fill("hello");
  await page.keyboard.press("ControlOrMeta+s");
  await post.inFlight;
  await back.press("End");
  await page.keyboard.type(" there");
  post.release();

  // The new note takes its own address; the extra text stays, unsaved.
  await expect(page).toHaveURL(/\/app\/cards\/[^/]+$/);
  await expect(page).not.toHaveURL(/\/new$/);
  const id = new URL(page.url()).pathname.split("/").pop()!;
  expect((await rest(user, "GET", `/notes/${id}`)).fields.back).toBe("hello");
  await page.waitForTimeout(300);
  await expect(front).toHaveValue("bonjour");
  await expect(back).toHaveValue("hello there");
  await expect(page.getByTestId("editor.revert")).toBeVisible();
  await expect(page.locator("#editor-title")).toHaveText("Edit card");
  await shot(page, browserName, "saveRace-new-typedDuringSave");

  // Saving again updates that note (a PATCH), no second note.
  await page.keyboard.press("ControlOrMeta+s");
  await expect.poll(async () => (await rest(user, "GET", `/notes/${id}`)).fields.back).toBe("hello there");
  expect(post.sent).toHaveLength(1);
  expect((await rest(user, "GET", "/notes?query=bonjour")).length).toBe(1);
  await expect(page.getByTestId("editor.revert")).toHaveCount(0);
});

test("saveRace_queuedSaveKey: ⌘S/Ctrl+S during an in-flight PATCH sends one more PATCH once it lands", async ({
  page,
}) => {
  const user = await newUser();
  const note = await addNote(user, "basic", { front: "greeting", back: "hello" });
  await signIn(page, user);
  await page.goto(`${user.base}/app/cards/${note.id}`);
  const back = page.getByTestId("editor.back");
  await expect(back).toHaveValue("hello");

  const patch = await hold(page, "PATCH", new RegExp(`/notes/${note.id}$`));
  await back.fill("first");
  await page.keyboard.press("ControlOrMeta+s");
  await patch.inFlight;
  await back.fill("second");
  await page.keyboard.press("ControlOrMeta+s");
  await page.keyboard.press("ControlOrMeta+s"); // still one follow-up, not two
  await page.waitForTimeout(200);
  expect(patch.sent).toHaveLength(1); // queued, not sent alongside
  patch.release();

  await expect.poll(async () => (await rest(user, "GET", `/notes/${note.id}`)).fields.back).toBe("second");
  await expect(page.getByTestId("editor.revert")).toHaveCount(0);
  await expect(back).toHaveValue("second");
  await page.waitForTimeout(300);
  expect(patch.sent).toHaveLength(2);
  expect(patch.sent[1].postDataJSON().fields.back).toBe("second");
});
