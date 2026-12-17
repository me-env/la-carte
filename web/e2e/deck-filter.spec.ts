import type { Page, Request, Route } from "@playwright/test";
import { addNote, expect, newUser, rest, shot, signIn, test, type User } from "./helpers";

// Spec 045 (web, 045b): the Cards type filter beside the search, against the real API. Narrow (390, touch: the
// filter opens an action sheet) and wide (1280: a popover under the button). Screens: light + dark in Chromium,
// WebKit light, web-deck-filter-<state>-<width>-<scheme>.png. Functional tests run in both browsers.

const allowConsole = {
  patterns: [
    /\/oauth\/session\/refresh/,
    // WebKit's page screenshot injects a <style> the CSP refuses (as in cards-screens.spec.ts).
    /^style-src-elem blocked inline on \/app\//,
    /^Refused to apply a stylesheet because its hash, its nonce, or 'unsafe-inline' does not appear/,
  ],
};

const narrow = { width: 390, height: 844 };
const wideSize = { width: 1280, height: 800 };
const layouts = [
  { name: "390", viewport: narrow, hasTouch: true, wide: false },
  { name: "1280", viewport: wideSize, hasTouch: false, wide: true },
];

const id = (page: Page, testid: string) => page.getByTestId(testid);

/** Basic: greeting, gratitude, bakery. Person: Ada Lovelace, Josephine Baker. No stations. */
async function standardDeck(): Promise<User> {
  const user = await newUser();
  await addNote(user, "basic", { front: "greeting", back: "hello" });
  await addNote(user, "basic", { front: "gratitude", back: "thank you" });
  await addNote(user, "basic", { front: "bakery", back: "boulangerie" }, [{ prompt: ["front"] }]);
  for (const [name, description] of [
    ["Ada Lovelace", "First programmer"],
    ["Josephine Baker", "Singer and dancer"],
  ])
    await addNote(user, "person", { photo: `${user.base}/icon.png`, name, description }, [{ prompt: ["photo"] }]);
  return user;
}

/** The ids of the visible rows (deck.row.<id> only, not their sub-elements). */
const rowIds = (page: Page) =>
  page.locator('[data-testid^="deck.row."]').evaluateAll((elements) =>
    elements
      .map((e) => e.dataset.testid ?? "")
      .filter((t) => /^deck\.row\.[^.]+$/.test(t))
      .map((t) => t.slice("deck.row.".length)),
  );

/** Ids of the user's notes of `type` (or all), from the API. */
async function idsOf(user: User, type?: string): Promise<string[]> {
  const notes = await rest(user, "GET", `/notes?limit=500${type ? `&type=${type}` : ""}`);
  return notes.map((n: { id: string }) => n.id);
}

const sorted = (ids: string[]) => [...ids].sort();

/** Every GET /notes the page sends, as its search params. */
function trackLoads(page: Page) {
  const loads: URLSearchParams[] = [];
  page.on("request", (request: Request) => {
    const url = new URL(request.url());
    if (request.method() === "GET" && url.pathname === "/notes") loads.push(url.searchParams);
  });
  return loads;
}

async function openCards(page: Page, wide: boolean) {
  await id(page, wide ? "nav.cards" : "study.deck").click();
  await expect(id(page, "deck.filter")).toBeVisible();
  // Compact: the deck is a sheet that rises 8 px (animate-sheet-in, 250 ms). Boxes read mid-rise come from different
  // frames, so let every animation on the filter's ancestors finish before measuring.
  await id(page, "deck.filter").evaluate(async (el) => {
    for (let n: Element | null = el; n; n = n.parentElement)
      await Promise.all(n.getAnimations().map((a) => a.finished.catch(() => {})));
  });
}

/** The filter glyph: "filled" when its disc is drawn filled (line.3.horizontal.decrease.circle.fill). */
const glyph = (page: Page) =>
  id(page, "deck.filter")
    .locator("svg circle")
    .evaluate((c) => (c.getAttribute("fill") === "currentColor" ? "filled" : "outline"));

/** The testids of the visible menu options, in order, and the checked one. */
async function menuState(page: Page) {
  const items = page.locator('[role="menuitemradio"]:visible');
  return {
    order: await items.evaluateAll((e) => e.map((x) => (x as HTMLElement).dataset.testid)),
    checked: await page
      .locator('[role="menuitemradio"][aria-checked="true"]:visible')
      .evaluateAll((e) => e.map((x) => (x as HTMLElement).dataset.testid)),
  };
}

async function pick(page: Page, option: string) {
  await id(page, "deck.filter").click();
  await id(page, `deck.filter.${option}`).click();
  await expect(id(page, `deck.filter.${option}`)).toBeHidden();
}

const detail = (page: Page) => id(page, "deck.message").locator("xpath=following-sibling::p[1]");

// ---------- Screens (AC 1, 2, 4, 5, 7, 8, 14, 16) ----------

for (const layout of layouts) {
  for (const scheme of ["light", "dark"] as const) {
    test.describe(() => {
      test.use({
        viewport: layout.viewport,
        hasTouch: layout.hasTouch,
        deviceScaleFactor: 2,
        colorScheme: scheme,
        allowConsole,
      });
      test(`deckFilter_screens_${layout.name}_${scheme}`, async ({ page, browserName }) => {
        test.skip(browserName === "webkit" && scheme !== "light", "WebKit: light only");
        test.setTimeout(120_000);
        const capture = (state: string) => shot(page, browserName, `web-deck-filter-${state}-${layout.name}-${scheme}`);
        const user = await standardDeck();
        const all = await idsOf(user);
        const people = await idsOf(user, "person");
        const loads = trackLoads(page);
        await signIn(page, user);
        await openCards(page, layout.wide);
        await expect.poll(async () => sorted(await rowIds(page))).toEqual(sorted(all));

        // AC 1: on the search row, right after deck.search; idle: outline glyph, label "Filter".
        const filter = id(page, "deck.filter");
        await expect(filter).toHaveAttribute("aria-label", "Filter");
        expect(await glyph(page)).toBe("outline");
        const field = (await id(page, "deck.search").locator("xpath=ancestor::label[1]").boundingBox())!;
        const button = (await filter.boundingBox())!;
        expect(button.x, "filter right of the search field").toBeGreaterThanOrEqual(field.x + field.width - 1);
        expect(Math.abs(button.y + button.height / 2 - (field.y + field.height / 2)), "same row").toBeLessThan(2);
        console.log(
          `filter box ${browserName} ${layout.name}: ${JSON.stringify(button)}; field ${JSON.stringify(field)}`,
        );
        // AC 16: ink, as the toolbar's Add (no accent).
        const color = (t: string) =>
          id(page, t)
            .first()
            .evaluate((e) => getComputedStyle(e).color);
        const ink = await color("deck.add");
        expect(await color("deck.filter")).toBe(ink);
        await capture("idle");

        // AC 2: All, Questions, People, Stations, Places (spec 056 AC 27); checkmark on All.
        await filter.click();
        await expect(id(page, "deck.filter.all")).toBeVisible();
        expect(await menuState(page)).toEqual({
          order: [
            "deck.filter.all",
            "deck.filter.basic",
            "deck.filter.person",
            "deck.filter.station",
            "deck.filter.location",
          ],
          checked: ["deck.filter.all"],
        });
        await expect(page.locator('[role="menuitemradio"]:visible')).toHaveText([
          "All",
          "Questions",
          "People",
          "Stations",
          "Places",
        ]);
        await capture("menu");

        // AC 3, 4, 14: People → person rows only, one request with type=person and no query, filled glyph.
        const before = loads.length;
        await id(page, "deck.filter.person").click();
        await expect.poll(async () => sorted(await rowIds(page))).toEqual(sorted(people));
        await expect.poll(() => loads.length).toBeGreaterThan(before);
        const sent = loads.slice(before);
        expect(sent.map((p) => p.toString())).toEqual(["limit=500&type=person"]);
        await expect(filter).toHaveAttribute("aria-label", "Filter: People");
        expect(await glyph(page)).toBe("filled");
        expect(await color("deck.filter")).toBe(ink);
        await expect(id(page, "deck.count")).toHaveText(/^2 notes · 2 cards$/);
        if (layout.wide) await expect(id(page, "nav.cards.count")).toHaveText(String(all.length)); // AC 13
        await capture("active");
        await filter.click();
        expect((await menuState(page)).checked).toEqual(["deck.filter.person"]);
        await page.keyboard.press("Escape");
        await expect(id(page, "deck.filter.person")).toBeHidden();

        // AC 5: People + "bak" → Josephine Baker only (not "bakery"); one request with both.
        const typed = loads.length;
        const search = id(page, "deck.search");
        await search.click();
        await search.pressSequentially("bak");
        const baker = (await rest(user, "GET", "/notes?limit=500&type=person&query=bak")) as { id: string }[];
        expect(baker).toHaveLength(1);
        await expect.poll(() => rowIds(page)).toEqual([baker[0]!.id]);
        await page.waitForTimeout(500);
        const searched = loads.slice(typed).filter((p) => p.has("query"));
        expect(
          searched.map((p) => [p.get("query"), p.get("type")]),
          "debounced: one request with both",
        ).toEqual([["bak", "person"]]);
        await search.blur();
        await capture("search");

        // AC 8: People + "thank" (only a question matches) → No Results, "in People", Search All Cards.
        await search.fill("thank");
        await expect(id(page, "deck.message")).toHaveText('No Results for "thank"');
        await expect(detail(page)).toHaveText("in People");
        await expect(id(page, "deck.filter.searchAll")).toHaveText("Search All Cards");
        expect(await rowIds(page)).toEqual([]);
        await search.blur();
        await capture("search-empty");
        await id(page, "deck.filter.searchAll").click();
        await expect(filter).toHaveAttribute("aria-label", "Filter");
        expect(await glyph(page)).toBe("outline");
        await expect(search).toHaveValue("thank");
        const thank = (await rest(user, "GET", "/notes?limit=500&query=thank")) as { id: string }[];
        expect(thank).toHaveLength(1);
        await expect.poll(() => rowIds(page)).toEqual([thank[0]!.id]);

        // AC 7: Stations on a deck without stations → No Stations, Show All → All, the whole deck.
        await search.fill("");
        await expect.poll(async () => sorted(await rowIds(page))).toEqual(sorted(all));
        await pick(page, "station");
        await expect(id(page, "deck.message")).toHaveText("No Stations");
        await expect(detail(page)).toHaveText("Show all cards to see the rest of your deck.");
        await expect(id(page, "deck.filter.showAll")).toHaveText("Show All");
        await expect(filter).toHaveAttribute("aria-label", "Filter: Stations");
        await capture("empty");
        await id(page, "deck.filter.showAll").click();
        await expect(filter).toHaveAttribute("aria-label", "Filter");
        await expect.poll(async () => sorted(await rowIds(page))).toEqual(sorted(all));
        await expect(id(page, "deck.message")).toHaveCount(0);
        expect(await glyph(page)).toBe("outline");
      });
    });
  }
}

// ---------- Functional (both browsers, light) ----------

for (const layout of layouts) {
  test.describe(() => {
    test.use({ viewport: layout.viewport, hasTouch: layout.hasTouch, deviceScaleFactor: 2, allowConsole });

    test(`deckFilter_types_${layout.name}: each option lists only its type, stations included (AC 3)`, async ({
      page,
      browserName,
    }) => {
      const user = await standardDeck();
      const imported = await rest(user, "POST", "/networks", {
        network: "Paris metro",
        angles: ["lines"],
        lines: ["3bis"],
      });
      expect(imported.warnings).toEqual([]);
      const loads = trackLoads(page);
      await signIn(page, user);
      await openCards(page, layout.wide);
      const all = await idsOf(user);
      await expect.poll(async () => sorted(await rowIds(page))).toEqual(sorted(all));
      for (const [type, label] of [
        ["basic", "Questions"],
        ["person", "People"],
        ["station", "Stations"],
      ] as const) {
        const expected = await idsOf(user, type);
        expect(expected.length, `${type} notes seeded`).toBeGreaterThan(0);
        const before = loads.length;
        await pick(page, type);
        await expect.poll(async () => sorted(await rowIds(page))).toEqual(sorted(expected));
        await expect(id(page, "deck.filter")).toHaveAttribute("aria-label", `Filter: ${label}`);
        await expect.poll(() => loads.slice(before).map((p) => p.toString())).toEqual([`limit=500&type=${type}`]);
        if (type === "station") await shot(page, browserName, `web-deck-filter-stations-${layout.name}-light`);
      }
      await pick(page, "all");
      await expect.poll(async () => sorted(await rowIds(page))).toEqual(sorted(all));
      expect(await glyph(page)).toBe("outline");
    });

    test(`deckFilter_noFlash_${layout.name}: rows go at once, All is back at once, a slower earlier answer loses (AC 5, 6)`, async ({
      page,
    }) => {
      const user = await standardDeck();
      const all = await idsOf(user);
      const people = await idsOf(user, "person");
      await signIn(page, user);
      await openCards(page, layout.wide);
      await expect.poll(async () => sorted(await rowIds(page))).toEqual(sorted(all));
      // From here every DOM state's row count and deck.message, so a one-frame blank or "No cards yet" is caught.
      await page.evaluate(() => {
        const seen: string[] = [];
        (window as unknown as { __seen: string[] }).__seen = seen;
        const rows = () =>
          [...document.querySelectorAll<HTMLElement>('[data-testid^="deck.row."]')].filter((e) =>
            /^deck\.row\.[^.]+$/.test(e.dataset.testid ?? ""),
          ).length;
        new MutationObserver(() => {
          const message = document.querySelector('[data-testid="deck.message"]')?.textContent?.trim() ?? "";
          const state = `${rows()}|${message}`;
          if (seen[seen.length - 1] !== state) seen.push(state);
        }).observe(document, { subtree: true, childList: true, characterData: true });
      });
      const seen = () => page.evaluate(() => [...(window as unknown as { __seen: string[] }).__seen]);

      const held: Route[] = [];
      const hold = (match: (p: URLSearchParams) => boolean) =>
        page.route(
          (url) => url.pathname === "/notes" && match(url.searchParams),
          (route) => (route.request().method() === "GET" ? void held.push(route) : route.continue()),
        );
      const release = async () => {
        for (const route of held.splice(0)) await route.continue();
      };

      // AC 6: People with its response held: the non-person rows go at once.
      await hold((p) => p.get("type") === "person");
      await pick(page, "person");
      await expect.poll(async () => sorted(await rowIds(page)), { timeout: 300 }).toEqual(sorted(people));
      expect(held.length).toBe(1);
      await release();
      await page.unrouteAll();

      // AC 6: back to All with the unfiltered reload held: the whole deck at once.
      await hold((p) => !p.has("type") && !p.has("query"));
      await pick(page, "all");
      await expect.poll(async () => sorted(await rowIds(page)), { timeout: 300 }).toEqual(sorted(all));
      await page.waitForTimeout(800);
      expect(sorted(await rowIds(page))).toEqual(sorted(all));
      await release();
      await page.unrouteAll();

      // AC 5: Questions answered late, People picked meanwhile: the late answer never replaces People.
      await hold((p) => p.get("type") === "basic");
      await pick(page, "basic");
      await pick(page, "person");
      await expect.poll(async () => sorted(await rowIds(page))).toEqual(sorted(people));
      await page.waitForTimeout(300);
      await release();
      await page.waitForTimeout(800);
      expect(sorted(await rowIds(page))).toEqual(sorted(people));
      await expect(id(page, "deck.filter")).toHaveAttribute("aria-label", "Filter: People");
      await page.unrouteAll();

      const states = await seen();
      console.log(`deck states ${layout.name}: ${states.join(" → ")}`);
      expect(
        states.filter((s) => s.startsWith("0|")),
        "never a blank or message state",
      ).toEqual([]);
    });

    test(`deckFilter_menu_${layout.name}: closes on Esc, outside, choice${layout.wide ? "" : ", Cancel"}; focus back (AC 15)`, async ({
      page,
    }) => {
      const user = await standardDeck();
      await signIn(page, user);
      await openCards(page, layout.wide);
      const filter = id(page, "deck.filter");
      const all = id(page, "deck.filter.all");
      const open = async () => {
        await filter.click();
        await expect(all).toBeVisible();
        await expect(filter).toHaveAttribute("aria-expanded", "true");
        expect(await page.locator('[role="menuitemradio"]:visible').count()).toBe(5);
        await expect(page.locator('[role="menu"]:visible')).toHaveCount(1);
      };
      const closed = async (how: string, focusBack = true) => {
        await expect(all, how).toBeHidden();
        await expect(filter, how).toHaveAttribute("aria-expanded", "false");
        if (focusBack) await expect(filter, `${how}: focus back on deck.filter`).toBeFocused();
      };
      for (const option of ["all", "basic", "person", "station"])
        await expect(id(page, `deck.filter.${option}`)).toHaveCount(1);

      await open();
      await page.keyboard.press("Escape");
      await closed("Esc");

      // Click outside. Wide: focus follows the click (WAI-ARIA menu button; AC 15 as amended), here the focusable
      // ancestor of the clicked point. Narrow: the backdrop isn't focusable, the sheet hands focus back to the button.
      await open();
      if (layout.wide) {
        await page.mouse.click(900, 600); // the detail pane
        await closed("click outside", false);
        expect(
          await page.evaluate(() => {
            const active = document.activeElement;
            const clicked = document.elementFromPoint(900, 600);
            return !!active && active !== document.body && !!clicked && active.contains(clicked);
          }),
          "click outside: focus follows the click",
        ).toBe(true);
        await expect(filter).not.toBeFocused();
      } else {
        await page.mouse.click(195, 30); // the backdrop above the sheet
        await closed("click outside");
      }
      await expect(page).toHaveURL(/\/app\/cards$/);

      if (!layout.wide) {
        await open();
        await id(page, "deck.filter.cancel").click();
        await closed("Cancel");
        await expect(filter).toHaveAttribute("aria-label", "Filter");
      }

      await open();
      await id(page, "deck.filter.person").click();
      await closed("a choice");
      await expect(filter).toHaveAttribute("aria-label", "Filter: People");
      await open();
      await expect(id(page, "deck.filter.person")).toHaveAttribute("aria-checked", "true");
      for (const option of ["all", "basic", "station"])
        await expect(id(page, `deck.filter.${option}`)).toHaveAttribute("aria-checked", "false");
      await page.keyboard.press("Escape");
      await closed("Esc again");
    });

    test(`deckFilter_reset_${layout.name}: reopening Cards, entering via the editor, or a reload starts at All (AC 10)`, async ({
      page,
    }) => {
      const user = await standardDeck();
      const all = await idsOf(user);
      const people = await idsOf(user, "person");
      await signIn(page, user);
      const isAll = async (how: string) => {
        await expect(id(page, "deck.filter"), how).toHaveAttribute("aria-label", "Filter");
        expect(await glyph(page), how).toBe("outline");
        await expect.poll(async () => sorted(await rowIds(page)), { message: how }).toEqual(sorted(all));
      };
      const people_ = async () => {
        await pick(page, "person");
        await expect.poll(async () => sorted(await rowIds(page))).toEqual(sorted(people));
      };

      // Close and reopen.
      await openCards(page, layout.wide);
      await people_();
      if (layout.wide) await id(page, "nav.study").click();
      else await id(page, "deck.close").click();
      await expect(page).toHaveURL(/\/app\/$/);
      await openCards(page, layout.wide);
      await isAll("reopened");

      // Back in through the editor (Study's Add), then to the list.
      await people_();
      if (layout.wide) await id(page, "nav.study").click();
      else await id(page, "deck.close").click();
      await expect(page).toHaveURL(/\/app\/$/);
      await id(page, layout.wide ? "nav.add" : "study.add").click();
      await expect(page).toHaveURL(/\/app\/cards\/new$/);
      await expect(id(page, "editor.front")).toBeVisible();
      // Wide: the sidebar's Cards. Narrow: the editor closes back to Study (where it was opened), then Cards.
      if (layout.wide) await id(page, "nav.cards").click();
      else {
        await id(page, "editor.close").click();
        await expect(page).toHaveURL(/\/app\/$/);
        await openCards(page, false);
      }
      await expect(page).toHaveURL(/\/app\/cards$/);
      await isAll("via the editor");

      // A reload of /app/cards.
      await people_();
      await page.reload();
      await expect(id(page, "deck.filter")).toBeVisible();
      await isAll("reloaded");
      expect(
        await page.evaluate(() => JSON.stringify({ ...localStorage }) + JSON.stringify({ ...sessionStorage })),
      ).not.toMatch(/person|filter/i);
    });
  });
}
