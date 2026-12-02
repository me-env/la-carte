import type { Page, Request } from "@playwright/test";
import { addCards, expect, newUser, rest, shot, signIn, test, type User } from "./helpers";

// Spec 038 (re-rate a past card), the web side (AC 20, decisions 4, 5, 11) and the REST contract (AC 4, PUT happy
// path + 409/404/422) against the real API scripts/web-e2e.sh starts.

const front = (page: Page) => page.getByTestId("study.front");
const back = (page: Page) => page.getByTestId("study.back");
const previous = (page: Page) => page.getByTestId("study.previous");
const rated = (page: Page) => page.getByTestId("study.rated");
const pastCard = (page: Page) => page.getByTestId("study.pastCard");

/** Review requests (POST = a rating, PUT = a re-rate), in order. */
function recordReviews(page: Page): { method: string; id: string; body: Record<string, unknown> }[] {
  const reviews: { method: string; id: string; body: Record<string, unknown> }[] = [];
  page.on("request", (request: Request) => {
    const match = /\/cards\/([^/]+)\/review$/.exec(new URL(request.url()).pathname);
    if (match) reviews.push({ method: request.method(), id: match[1], body: request.postDataJSON() });
  });
  return reviews;
}

async function studyDeck(page: Page, pairs: [string, string][]): Promise<{ user: User; ids: string[] }> {
  const user = await newUser();
  const ids = (await addCards(user, pairs)).map(String);
  await signIn(page, user);
  return { user, ids };
}

/** Seconds between a card's last review and its due date. */
const interval = (card: { due: string; last_review: string }) =>
  (Date.parse(card.due) - Date.parse(card.last_review)) / 1000;

test("rerate_flow: Back/B shows the past card, Esc and the given key keep, Forgot re-rates with PUT, queue continues (AC 20)", async ({
  page,
}) => {
  test.setTimeout(90_000);
  const { user, ids } = await studyDeck(page, [
    ["greeting", "hello"],
    ["gratitude", "thank you"],
    ["farewell", "goodbye"],
    ["control", "again once"],
  ]);
  const reviews = recordReviews(page);

  // Absent before any rating, also once revealed.
  await expect(front(page)).toHaveText("greeting");
  await expect(previous(page)).toHaveCount(0);
  await page.keyboard.press("b");
  await page.keyboard.press("Space");
  await expect(back(page)).toHaveText("hello");
  await expect(previous(page)).toHaveCount(0);
  await expect(pastCard(page)).toHaveCount(0);

  // Rate card 1 Got it: Back appears.
  await page.keyboard.press("3");
  await expect(front(page)).toHaveText("gratitude");
  await expect(previous(page)).toBeVisible();
  await expect(previous(page)).toHaveAccessibleName("Previous card");
  await expect.poll(() => reviews.length).toBe(1);
  const statsBefore = await rest(user, "GET", "/stats");
  const firstReview = (await rest(user, "GET", `/cards/${ids[0]}`)).last_review as string;

  // Click Back: the past card, answer shown, "Rated Got it"; no request.
  await previous(page).click();
  await expect(pastCard(page)).toBeVisible();
  await expect(front(page)).toHaveText("greeting");
  await expect(back(page)).toHaveText("hello");
  await expect(rated(page)).toHaveText("Rated Got it");
  // Only one rated card: no older one to go to.
  await expect(previous(page)).toHaveCount(0);

  // Esc returns to the live card unchanged, no request.
  await page.keyboard.press("Escape");
  await expect(pastCard(page)).toHaveCount(0);
  await expect(front(page)).toHaveText("gratitude");
  await expect(back(page)).toHaveCount(0);
  await expect(rated(page)).toHaveCount(0);

  // B, then the given rating's key (3) keeps: back to live, no request.
  await page.keyboard.press("b");
  await expect(rated(page)).toHaveText("Rated Got it");
  await page.keyboard.press("3");
  await expect(pastCard(page)).toHaveCount(0);
  await expect(front(page)).toHaveText("gratitude");
  // The given rating's button keeps too.
  await page.keyboard.press("b");
  await expect(rated(page)).toHaveText("Rated Got it");
  await page.getByTestId("study.rate.good").click();
  await expect(pastCard(page)).toHaveCount(0);
  await expect(front(page)).toHaveText("gratitude");
  await page.waitForTimeout(300);
  expect(reviews.map((r) => r.method)).toEqual(["POST"]);

  // B, click Forgot: one PUT {rating: again, reviewed_at: the review's time}, back to the live card.
  await page.keyboard.press("b");
  await expect(rated(page)).toHaveText("Rated Got it");
  await page.getByTestId("study.rate.again").click();
  await expect(pastCard(page)).toHaveCount(0);
  await expect(front(page)).toHaveText("gratitude");
  await expect.poll(() => reviews.length).toBe(2);
  expect(reviews[1].method).toBe("PUT");
  expect(reviews[1].id).toBe(ids[0]);
  expect(reviews[1].body.rating).toBe("again");
  expect(Math.abs(Date.parse(reviews[1].body.reviewed_at as string) - Date.parse(firstReview))).toBeLessThan(1000);

  // Back again: the entry now reads Forgot.
  await page.keyboard.press("b");
  await expect(rated(page)).toHaveText("Rated Forgot");
  await page.keyboard.press("Escape");
  await expect(front(page)).toHaveText("gratitude");

  // Server: the card is scheduled as if only Forgot was given at the original time; one review, not two.
  const card = await rest(user, "GET", `/cards/${ids[0]}`);
  expect(Date.parse(card.last_review)).toBe(Date.parse(firstReview));
  const statsAfter = await rest(user, "GET", "/stats");
  expect(statsAfter.reviewed_today).toBe(statsBefore.reviewed_today);
  // Control: a fresh card rated Forgot once gets the same state and interval.
  const control = await rest(user, "POST", `/cards/${ids[3]}/review`, { rating: "again" });
  expect(card.state).toBe(control.state);
  expect(Math.abs(interval(card) - interval(control))).toBeLessThan(2);
  // And not the Got it schedule: a new card's Got it waits longer than its Forgot.
  const goodControl = await rest(user, "POST", `/cards/${ids[2]}/review`, { rating: "good" });
  expect(interval(goodControl)).toBeGreaterThan(interval(card) + 60);

  // The queue continues: rate the live card, the study goes on.
  await page.keyboard.press("Space");
  await expect(back(page)).toHaveText("thank you");
  await page.keyboard.press("3");
  await expect.poll(() => reviews.filter((r) => r.method === "POST").length).toBe(2);
  // Wait for the rating to land (Back is off while it is in flight), then the next card shows.
  await expect(front(page)).not.toHaveText("gratitude");
  await expect(previous(page)).toBeEnabled();
  // Two rated cards in the session: Back, then Back again reaches the older one.
  await page.keyboard.press("b");
  await expect(front(page)).toHaveText("gratitude");
  await expect(rated(page)).toHaveText("Rated Got it");
  await expect(previous(page)).toBeVisible();
  await previous(page).click();
  await expect(front(page)).toHaveText("greeting");
  await expect(rated(page)).toHaveText("Rated Forgot");
  await page.keyboard.press("Escape");
  await expect(pastCard(page)).toHaveCount(0);
  // No browser-history entries (decision 11).
  expect(await page.evaluate(() => history.length)).toBeLessThanOrEqual(3);
});

test("rerate_backButtonKeepsHistoryClean: Back adds no browser-history entry (decision 11)", async ({ page }) => {
  await studyDeck(page, [
    ["greeting", "hello"],
    ["gratitude", "thank you"],
  ]);
  await page.keyboard.press("Space");
  await page.keyboard.press("3");
  await expect(front(page)).toHaveText("gratitude");
  const url = page.url();
  const length = await page.evaluate(() => history.length);
  await previous(page).click();
  await expect(rated(page)).toHaveText("Rated Got it");
  expect(page.url()).toBe(url);
  expect(await page.evaluate(() => history.length)).toBe(length);
});

test("rerate_shortcutsSheet: `?` lists B Previous card (AC 20)", async ({ page }) => {
  await studyDeck(page, [["greeting", "hello"]]);
  await page.keyboard.press("?");
  const sheet = page.getByTestId("study.shortcuts");
  await expect(sheet).toBeVisible();
  const row = sheet.locator("li").filter({ hasText: "Previous card" });
  await expect(row).toHaveCount(1);
  await expect(row.locator("kbd, span").filter({ hasText: /^B$/ }).first()).toBeVisible();
});

test("rerate_fromCaughtUp: Back from All caught up, Forgot brings the card back (decisions 1, 4)", async ({ page }) => {
  const { user, ids } = await studyDeck(page, [["greeting", "hello"]]);
  const reviews = recordReviews(page);
  await page.keyboard.press("Space");
  await page.keyboard.press("4");
  await expect(page.getByTestId("study.message")).toHaveText("All caught up");
  await expect(previous(page)).toBeVisible();
  await page.keyboard.press("b");
  await expect(pastCard(page)).toBeVisible();
  await expect(rated(page)).toHaveText("Rated Easy");
  await page.keyboard.press("1");
  await expect.poll(() => reviews.map((r) => r.method)).toEqual(["POST", "PUT"]);
  // Forgot → due in a minute: caught up until then, with a sooner next due.
  await expect(pastCard(page)).toHaveCount(0);
  await expect(page.getByTestId("study.message").or(front(page))).toBeVisible();
  const card = await rest(user, "GET", `/cards/${ids[0]}`);
  expect(interval(card)).toBeLessThan(15 * 60);
});

test.describe(() => {
  test.use({ allowConsole: { patterns: [/Failed to load resource|\/oauth\/session\/refresh/] } });

  test("rerate_failures: 5xx keeps the past card with the notice; 409 drops the entry, back to live (decision 5)", async ({
    page,
    context,
  }) => {
    await studyDeck(page, [
      ["greeting", "hello"],
      ["gratitude", "thank you"],
    ]);
    await page.keyboard.press("Space");
    await page.keyboard.press("3");
    await expect(front(page)).toHaveText("gratitude");

    let status = 500;
    await context.route(
      (url) => /\/cards\/[^/]+\/review$/.test(url.pathname),
      (route) =>
        route.request().method() === "PUT"
          ? route.fulfill({ status, contentType: "application/json", body: '{"detail":"x"}' })
          : route.continue(),
    );
    await page.keyboard.press("b");
    await page.keyboard.press("1");
    await expect(page.getByTestId("study.reportNotice")).toHaveText("Couldn't change the rating");
    await expect(pastCard(page)).toBeVisible();
    await expect(front(page)).toHaveText("greeting");

    status = 409;
    await page.keyboard.press("1");
    await expect(pastCard(page)).toHaveCount(0);
    await expect(front(page)).toHaveText("gratitude");
    await expect(page.getByTestId("study.reportNotice")).toHaveText("Couldn't change the rating");
    // The entry left the stack: nothing to go back to.
    await expect(previous(page)).toHaveCount(0);
  });
});

// ---------- REST contract against the real API (AC 4 + PUT happy path) ----------

async function put(user: User, id: string, body: unknown): Promise<Response> {
  return fetch(new URL(`/cards/${id}/review`, user.base), {
    method: "PUT",
    headers: { Authorization: `Bearer ${user.token}`, "Content-Type": "application/json" },
    body: JSON.stringify(body),
  });
}

test("rerate_api: PUT replaces the latest review; 409 / 404 / 422 as the contract says (AC 4)", async () => {
  const user = await newUser();
  const [a, b, c] = (
    await addCards(user, [
      ["a", "1"],
      ["b", "2"],
      ["c", "3"],
    ])
  ).map(String);
  const conflict = { detail: "This review can no longer be changed" };

  // No review yet → 409, card unchanged.
  const before = await rest(user, "GET", `/cards/${a}`);
  let response = await put(user, a, { rating: "again", reviewed_at: new Date().toISOString() });
  expect(response.status).toBe(409);
  expect(await response.json()).toEqual(conflict);
  expect(await rest(user, "GET", `/cards/${a}`)).toEqual(before);

  // Happy path: good, then PUT again with the review's time → 200, the Card schema, last_review kept.
  const reviewed = await rest(user, "POST", `/cards/${a}/review`, { rating: "good" });
  response = await put(user, a, { rating: "again", reviewed_at: reviewed.last_review });
  expect(response.status).toBe(200);
  const replaced = await response.json();
  expect(Object.keys(replaced).sort()).toEqual(Object.keys(reviewed).sort());
  expect(replaced.id).toBe(a);
  expect(Date.parse(replaced.last_review)).toBe(Date.parse(reviewed.last_review));
  const control = await rest(user, "POST", `/cards/${b}/review`, { rating: "again" });
  expect(replaced.state).toBe(control.state);
  expect(Math.abs(interval(replaced) - interval(control))).toBeLessThan(2);
  // The response is what GET serves.
  expect(await rest(user, "GET", `/cards/${a}`)).toEqual(replaced);

  // Replacing again (the same review, still the latest) works: again → good.
  response = await put(user, a, { rating: "good", reviewed_at: reviewed.last_review });
  expect(response.status).toBe(200);
  const back = await response.json();
  expect(interval(back)).toBeGreaterThan(interval(replaced) + 60);

  // reviewed_at off by > 1 s (a second review since) → 409, nothing changed.
  const current = await rest(user, "GET", `/cards/${a}`);
  const stale = new Date(Date.parse(reviewed.last_review) - 5000).toISOString();
  response = await put(user, a, { rating: "easy", reviewed_at: stale });
  expect(response.status).toBe(409);
  expect(await response.json()).toEqual(conflict);
  expect(await rest(user, "GET", `/cards/${a}`)).toEqual(current);
  // Within 1 s is the same review.
  response = await put(user, a, {
    rating: "good",
    reviewed_at: new Date(Date.parse(reviewed.last_review) + 500).toISOString(),
  });
  expect(response.status).toBe(200);

  // 422: bad rating, missing reviewed_at.
  const c1 = await rest(user, "POST", `/cards/${c}/review`, { rating: "good" });
  expect((await put(user, c, { rating: "meh", reviewed_at: c1.last_review })).status).toBe(422);
  expect((await put(user, c, { rating: "again" })).status).toBe(422);

  // 404: unknown card, deleted card.
  expect(
    (await put(user, "00000000-0000-0000-0000-000000000000", { rating: "again", reviewed_at: c1.last_review })).status,
  ).toBe(404);
  await rest(user, "DELETE", `/cards/${c}`);
  expect((await put(user, c, { rating: "again", reviewed_at: c1.last_review })).status).toBe(404);

  // Another user's card is not found either.
  const other = await newUser();
  expect((await put(other, a, { rating: "again", reviewed_at: reviewed.last_review })).status).toBe(404);
});

// ---------- Screens: web/study-revisit (phone and ≥ 1024 px), light and dark ----------

const sizes = [
  { width: 390, height: 844 },
  { width: 1440, height: 900 },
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
            /Failed to load resource|\/oauth\/session\/refresh/,
            /^style-src-elem blocked inline on \/app\//,
            /^Refused to apply a stylesheet because its hash, its nonce, or 'unsafe-inline' does not appear/,
          ],
        },
      });
      test(`rerateScreens_${size.width}_${scheme}`, async ({ page, browserName }) => {
        test.skip(browserName === "webkit" && scheme !== "light", "WebKit: light only");
        const capture = (state: string) => shot(page, browserName, `web-${state}-${size.width}-${scheme}`);
        await studyDeck(page, [
          ["greeting", "hello"],
          ["gratitude", "thank you"],
        ]);
        await page.keyboard.press("Space");
        await page.keyboard.press("3");
        await expect(front(page)).toHaveText("gratitude");
        await capture("study-front-afterrating");
        await previous(page).click();
        await expect(rated(page)).toHaveText("Rated Got it");
        await capture("study-revisit");
        await page.keyboard.press("Escape");
        await page.keyboard.press("Space");
        await page.keyboard.press("1");
        // gratitude Forgot is due in a minute: caught up until then.
        await expect(page.getByTestId("study.message")).toHaveText("All caught up");
        await capture("study-caughtup-afterrating");
        await page.keyboard.press("b");
        await expect(rated(page)).toHaveText("Rated Forgot");
        await capture("study-revisit-caughtup");
      });
    });
  }
}
