import type { Page, Route } from "@playwright/test";
import { execFileSync } from "node:child_process";
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { expect, expectedSignedOut401, newUser, rest, shot, signIn, test, type User } from "./helpers";

// Spec 053c: Import from Anki on the web (Settings › Import, /app/settings/import), against a fresh API. The .apkg
// files are synthetic, built at test time by web/e2e/anki_packages.py with the API's fixture builder
// (api/tests/anki_fixture.py); no binary is committed. Screens: web-import-<state>-<theme>-<width>.png.

// The browser logs every non-2xx upload (the 413/422/500 the error tests expect, an aborted request) as a console error.
const rejected = /Failed to load resource|net::ERR_FAILED|\/import\/anki/;
test.use({ allowConsole: { patterns: [expectedSignedOut401, rejected] } });

const ROOT = resolve(fileURLToPath(import.meta.url), "../../..");
let dir = "";
/** The synthetic packages, built once per worker. */
function pkg(name: "sample.apkg" | "clean.apkg" | "all-new.apkg" | "dummy-only.apkg" | "notes.zip"): string {
  if (!dir) {
    dir = mkdtempSync(join(tmpdir(), "anki-e2e-"));
    execFileSync("uv", ["run", "--project", "api", "python", "web/e2e/anki_packages.py", dir], {
      cwd: ROOT,
      stdio: "pipe",
    });
  }
  return join(dir, name);
}

// Anki's due day of the fixture's review cards: col.crt (2024-01-01 04:00 UTC) + 1100 days.
const ANKI_DUE = "2027-01-05T04:00:00";

/** Settings › Import from Anki, through the UI (AC 15). */
async function openImport(page: Page, user: User) {
  await signIn(page, user);
  const wide = (page.viewportSize()?.width ?? 0) >= 1024;
  if (wide) {
    await page.getByTestId("nav.settings").click();
  } else {
    await page.getByTestId("study.deck").click();
    await page.getByTestId("deck.settings").click();
  }
  await page.getByTestId("settings.import").click();
  await page.waitForURL(`${user.base}/app/settings/import`);
  await expect(page.locator("#import-title")).toHaveText("Import from Anki");
}

const choose = (page: Page, file: string) => page.getByTestId("import.file").first().setInputFiles(file);

/** Holds `POST /import/anki?dry_run=<dry>` until the returned release() is called. */
async function hold(page: Page, dry: boolean): Promise<() => void> {
  let release = () => {};
  const gate = new Promise<void>((done) => (release = done));
  await page.route(
    (url) => url.pathname === "/import/anki" && url.searchParams.get("dry_run") === String(dry),
    async (route: Route) => {
      await gate;
      await route.fallback();
    },
  );
  return release;
}

/** The deck's cards by `front -> back` text. */
// eslint-disable-next-line @typescript-eslint/no-explicit-any
async function cardsByText(user: User): Promise<Map<string, any>> {
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  const cards: any[] = await rest(user, "GET", "/cards");
  return new Map(cards.map((card) => [`${card.front} -> ${card.back}`, card]));
}

test("ankiImport_previewImportCards", async ({ page }) => {
  test.setTimeout(120_000);
  const user = await newUser();
  await openImport(page, user);

  // AC 15: the picker and the "untick Include media" hint.
  await expect(page.getByTestId("import.file")).toHaveAttribute("accept", ".apkg,.colpkg");
  await expect(page.getByText("Choose File…")).toBeVisible();
  await expect(page.locator("body")).toContainText(/Untick\s*Include media/);

  // AC 16: the preview report of the sample deck (4 notes, 5 cards; one of each skip reason).
  await choose(page, pkg("sample.apkg"));
  const report = page.getByTestId("import.report");
  await expect(report).toBeVisible();
  await expect(report).toContainText("sample.apkg");
  await expect(report).toContainText(/Will Import\s*Notes\s*4\s*Cards\s*5/);
  for (const label of [
    "Cloze notes",
    "Other note types",
    "Only an image or audio",
    "Empty front or back",
    "Suspended",
    "Audio",
    "Formatting",
    "Extra fields",
    "Tags",
    "Decks, merged into one",
  ])
    await expect(report).toContainText(label);
  await expect(report).toContainText(/Suspended\s*1 card/);
  await expect(report).not.toContainText("Already in your deck");
  await expect(report).not.toContainText("Images");
  const samples = page.getByTestId("import.sample");
  await expect(samples).toHaveCount(4);
  await expect(samples.nth(0)).toContainText("cat");
  await expect(samples.nth(2)).toContainText("red");
  await expect(samples.nth(2)).toContainText("2 cards");
  await expect(samples.nth(3)).toContainText("to run");
  await expect(page.getByTestId("import.noSchedule")).toHaveCount(0);
  // Dry run: nothing written yet.
  expect(await rest(user, "GET", "/cards")).toEqual([]);

  // AC 17: import, the result, then Cards lists the notes.
  const confirm = page.getByTestId("import.confirm");
  await expect(confirm).toHaveText("Import 4 Notes");
  await confirm.click();
  const done = page.getByTestId("import.done");
  await expect(done).toContainText("4 notes imported");
  await expect(done).toContainText("5 cards, with their schedule from Anki.");

  // Schedules through the API: Anki's due day kept for review cards, new stays new, learning due now.
  const cards = await cardsByText(user);
  expect([...cards.keys()].sort()).toEqual(
    ["cat -> chat\ncat", "dog -> chien", "red -> rouge", "rouge -> red", "to run -> courir"].sort(),
  );
  const at = (iso: string) => new Date(iso).getTime();
  const fsrs = cards.get("cat -> chat\ncat");
  expect(fsrs.state).toBe("review");
  expect(at(fsrs.due)).toBe(at(`${ANKI_DUE}Z`));
  expect(at(fsrs.last_review)).toBe(at("2026-01-21T00:00:00Z"));
  const replayed = cards.get("dog -> chien");
  expect(replayed.state).toBe("review");
  expect(at(replayed.due)).toBe(at(`${ANKI_DUE}Z`));
  expect(at(replayed.last_review)).toBe(at("2026-01-05T00:00:00Z"));
  const sm2 = cards.get("red -> rouge");
  expect(sm2.state).toBe("review");
  expect(at(sm2.due)).toBe(at(`${ANKI_DUE}Z`));
  expect(at(sm2.last_review)).toBe(at("2026-11-26T04:00:00Z"));
  const fresh = cards.get("rouge -> red");
  expect(fresh.state).toBe("new");
  expect(fresh.last_review).toBeNull();
  expect(Math.abs(at(fresh.due) - Date.now())).toBeLessThan(10 * 60_000);
  const learning = cards.get("to run -> courir");
  expect(learning.state).toBe("learning");
  expect(Math.abs(at(learning.due) - Date.now())).toBeLessThan(10 * 60_000);
  // Decision 9: created_at = the Anki note id (2024-01-02, creation order).
  expect(at(fsrs.created_at)).toBe(1704200000001);

  await page.getByTestId("import.openCards").click();
  await expect(page.getByTestId("deck.count")).toHaveText("4 notes · 5 cards");
  for (const front of ["cat", "dog", "red", "to run"])
    await expect(page.locator('[data-testid^="deck.row."]').filter({ hasText: front }).first()).toBeVisible();

  // The same file again: nothing comes over; the sample has skipped notes, so "Nothing in this file can be imported."
  await page.goto(`${user.base}/app/settings/import`);
  await choose(page, pkg("sample.apkg"));
  await expect(page.getByTestId("import.nothing")).toHaveText("Nothing in this file can be imported.");
  await expect(page.getByTestId("import.report")).toContainText(/Already in your deck\s*4 notes/);
  await expect(page.getByTestId("import.confirm")).toHaveCount(0);
  expect((await rest(user, "GET", "/cards")).length).toBe(5);
});

test("ankiImport_sameFileTwice", async ({ page }) => {
  const user = await newUser();
  await openImport(page, user);
  await choose(page, pkg("clean.apkg"));
  await page.getByTestId("import.confirm").click();
  await expect(page.getByTestId("import.done")).toContainText("2 notes imported");
  await page.getByTestId("import.again").click();
  await choose(page, pkg("clean.apkg"));
  await expect(page.getByTestId("import.nothing")).toHaveText("Everything in this file is already in your deck.");
  await expect(page.getByTestId("import.nothing")).toBeFocused();
  await expect(page.getByTestId("import.confirm")).toHaveCount(0);
  await expect(page.getByTestId("import.report")).toContainText(/Already in your deck\s*2 notes/);
  expect((await rest(user, "GET", "/cards")).length).toBe(2);
});

test("ankiImport_errors", async ({ page }) => {
  const user = await newUser();
  await openImport(page, user);
  const error = page.getByTestId("import.error");

  // AC 18: a 422 shows its detail in place, named by the file; the picker stays usable.
  await choose(page, pkg("notes.zip"));
  await expect(error).toHaveText("“notes.zip”: This is not an Anki export (.apkg or .colpkg).");
  await expect(error).toBeFocused();
  await expect(page.getByText("Choose File…")).toBeVisible();

  // AC 20: only the legacy dummy collection → the newer-reader message.
  await choose(page, pkg("dummy-only.apkg"));
  await expect(error).toHaveText(
    "“dummy-only.apkg”: This file needs a newer reader. In Anki, export again with “Support older Anki versions” ticked.",
  );

  // A 413 (its own body: building a 100 MB file is a unit test's job) shows its detail too.
  await page.route(
    (url) => url.pathname === "/import/anki",
    (route) =>
      route.fulfill({
        status: 413,
        contentType: "application/json",
        body: JSON.stringify({ detail: "This file is over 100 MB. Export again with “Include media” unticked." }),
      }),
  );
  await choose(page, pkg("sample.apkg"));
  await expect(error).toHaveText(
    "“sample.apkg”: This file is over 100 MB. Export again with “Include media” unticked.",
  );
  await page.unrouteAll();

  // Network failure of the dry run.
  await page.route(
    (url) => url.pathname === "/import/anki",
    (route) => route.abort(),
  );
  await choose(page, pkg("sample.apkg"));
  await expect(error).toHaveText(/Couldn['’]t read the file\. Try again\./);
  await page.unrouteAll();

  // The picker still works after every error.
  await choose(page, pkg("sample.apkg"));
  await expect(page.getByTestId("import.report")).toBeVisible();
  await expect(error).toHaveCount(0);
  expect(await rest(user, "GET", "/cards")).toEqual([]);
});

test("ankiImport_importFailsThenRetries", async ({ page }) => {
  const user = await newUser();
  await openImport(page, user);
  await choose(page, pkg("clean.apkg"));
  const failing = (url: URL) => url.pathname === "/import/anki" && url.searchParams.get("dry_run") === "false";
  await page.route(failing, (route) => route.fulfill({ status: 500, body: "" }));
  await page.getByTestId("import.confirm").click();
  await expect(page.getByTestId("import.error")).toHaveText(/Couldn['’]t import\. Nothing was added\. Try again\./);
  await expect(page.getByTestId("import.report")).toBeVisible();
  await page.unroute(failing);
  await page.getByTestId("import.confirm").click();
  await expect(page.getByTestId("import.done")).toContainText("2 notes imported");
});

test("ankiImport_noSchedule", async ({ page }) => {
  const user = await newUser();
  await openImport(page, user);
  await choose(page, pkg("all-new.apkg"));
  await expect(page.getByTestId("import.noSchedule")).toContainText("This file has no review history");
  await page.getByTestId("import.confirm").click();
  await expect(page.getByTestId("import.done")).toContainText(/1 cards?, all new\./);
  const [card] = await rest(user, "GET", "/cards");
  expect(card.state).toBe("new");
});

test("ankiImport_reading", async ({ page }) => {
  const user = await newUser();
  await openImport(page, user);
  const release = await hold(page, true);
  await choose(page, pkg("sample.apkg"));
  const picker = page.locator('[aria-busy="true"]');
  await expect(picker).toContainText("sample.apkg");
  await expect(picker).toContainText("Reading… Large files can take a minute.");
  await expect(page.getByTestId("import.report")).toHaveCount(0);
  release();
  await expect(page.getByTestId("import.report")).toBeVisible();
});

// ---------- Screens: every state, 390 and 1280, light and dark ----------

const sizes = [
  { width: 390, height: 844 },
  { width: 1280, height: 800 },
];
for (const size of sizes) {
  for (const scheme of ["light", "dark"] as const) {
    test.describe(() => {
      test.use({
        viewport: size,
        deviceScaleFactor: 2,
        colorScheme: scheme,
        hasTouch: size.width === 390,
        allowConsole: {
          patterns: [
            // The error state's 422 is logged by the browser; WebKit's screenshot <style> is refused by the CSP.
            expectedSignedOut401,
            /Failed to load resource: the server responded with a status of 422/,
            /^style-src-elem blocked inline on \/app\//,
            /^Refused to apply a stylesheet because its hash, its nonce, or 'unsafe-inline' does not appear/,
          ],
        },
      });
      test(`ankiImportScreens_${size.width}_${scheme}`, async ({ page, browserName }) => {
        test.skip(browserName === "webkit" && scheme !== "light", "WebKit: light only");
        test.setTimeout(120_000);
        const capture = (state: string) => shot(page, browserName, `web-import-${state}-${scheme}-${size.width}`);
        const user = await newUser();
        await openImport(page, user);
        await capture("empty");

        const releaseRead = await hold(page, true);
        await choose(page, pkg("sample.apkg"));
        await expect(page.locator('[aria-busy="true"]')).toContainText("Reading…");
        await capture("reading");
        releaseRead();
        await expect(page.getByTestId("import.report")).toBeVisible();
        await capture("preview");
        // The rest of the report (Left Out, Examples) under the sticky confirm bar.
        await page.getByTestId("import.sample").last().scrollIntoViewIfNeeded();
        await capture("preview-end");

        const releaseImport = await hold(page, false);
        await page.getByTestId("import.confirm").click();
        await expect(page.getByTestId("import.confirm")).toHaveAttribute("aria-busy", "true");
        await capture("importing");
        releaseImport();
        await expect(page.getByTestId("import.done")).toBeVisible();
        await capture("done");

        await page.getByTestId("import.again").click();
        await choose(page, pkg("notes.zip"));
        await expect(page.getByTestId("import.error")).toBeVisible();
        await capture("error");
      });
    });
  }
}
