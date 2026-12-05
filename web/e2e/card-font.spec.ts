import type { Locator, Page } from "@playwright/test";
import { addCards, addNote, expect, expectedSignedOut401, newUser, shot, signIn, test, type User } from "./helpers";

// Spec 041 (web, AC 12 → AC 1–8 + 9–11, 13): "Card font" (System / American Typewriter) and "Heavier first letter" in
// Settings › Appearance, stored in localStorage as `cardFont` / `cardFirstLetter`; Study draws the card text that way.
// Phone (390 × 844, touch) and desktop (1440 × 900), light and dark, Chromium and WebKit. Screenshots:
// web-<screen>-<state>-<width>-<scheme>.png. Accent rule (design-critic round, 2026-12-03): the first character of
// each word of 3+ graphemes; apostrophes stay inside a word; emoji and punctuation never.

const sizes = [
  { width: 390, height: 844 },
  { width: 1440, height: 900 },
];
const schemes = ["light", "dark"] as const;

const short: [string, string] = ["la mer", "the sea"];
// Inner apostrophes stay in the word and count towards its 3 graphemes: "I'm" is accented, "in" is not.
const apostrophe: [string, string] = ["l’homme", "I'm in the cell's hat"];
const long: [string, string] = [
  "Which treaty, signed in 1648, ended the Thirty Years' War and is often cited as the origin of the modern state system?",
  "The Peace of Westphalia, a series of treaties signed in Osnabrück and Münster that ended the war and set out the principle of state sovereignty in Europe.",
];
const cjk: [string, string] = ["東京 — Tokyo 🗼", "日本の首都 🇯🇵"];
const person = { name: "Ada Lovelace", description: "wrote the first published computer program" };
const accents: Record<string, string[]> = {
  [short[0]]: ["m"],
  [short[1]]: ["t", "s"],
  [apostrophe[0]]: ["l"],
  [apostrophe[1]]: ["I", "t", "c", "h"],
  [cjk[0]]: ["T"],
  [cjk[1]]: ["日"],
  [person.name]: ["A", "L"],
  [person.description]: ["w", "t", "f", "p", "c", "p"],
};

const front = (page: Page) => page.getByTestId("study.front");
const back = (page: Page) => page.getByTestId("study.back");

type Style = { typeface: "system" | "americanTypewriter"; firstLetter: boolean };
const styles = {
  standard: { typeface: "system", firstLetter: false },
  typewriter: { typeface: "americanTypewriter", firstLetter: false },
  accent: { typeface: "system", firstLetter: true },
  both: { typeface: "americanTypewriter", firstLetter: true },
} satisfies Record<string, Style>;

/** Stores the style the way Settings does, then reloads so theme.js and the app read it. */
async function useStyle(page: Page, style: Style) {
  await page.evaluate((s) => {
    localStorage.setItem("cardFont", s.typeface);
    localStorage.setItem("cardFirstLetter", String(s.firstLetter));
  }, style);
  await page.reload();
  await expect(page.getByTestId("study.card").or(page.getByTestId("study.message"))).toBeVisible();
}

interface TextStyle {
  family: string;
  size: number;
  lineHeight: number;
  weight: number;
  color: string;
  text: string;
  accents: { text: string; weight: number; color: string; stroke: string; shadow: string; family: string }[];
}

async function textStyle(locator: Locator): Promise<TextStyle> {
  return locator.evaluate((element) => {
    const style = getComputedStyle(element);
    return {
      family: style.fontFamily,
      size: parseFloat(style.fontSize),
      lineHeight: parseFloat(style.lineHeight),
      weight: Number(style.fontWeight),
      color: style.color,
      text: element.textContent ?? "",
      accents: [...element.querySelectorAll("span.card-accent")].map((span) => {
        const s = getComputedStyle(span);
        return {
          text: span.textContent ?? "",
          weight: Number(s.fontWeight),
          color: s.color,
          stroke: s.getPropertyValue("-webkit-text-stroke-width"),
          shadow: s.textShadow,
          family: s.fontFamily,
        };
      }),
    };
  });
}

/** The text a reader copies: the element's content selected as one range (AC 13). */
async function selected(locator: Locator): Promise<string> {
  return locator.evaluate((element) => {
    const range = document.createRange();
    range.selectNodeContents(element);
    const selection = getSelection()!;
    selection.removeAllRanges();
    selection.addRange(range);
    const text = selection.toString();
    selection.removeAllRanges();
    return text;
  });
}

/** Font, accent spans and copy text of one card text, for `style`. `weight`: the text's own weight (500 question,
 *  400 body answer); `system`: the default run's style of the same text, for the size ratio. */
async function expectCardText(
  locator: Locator,
  expected: string,
  style: Style,
  base: number | null,
  system?: TextStyle,
) {
  const t = await textStyle(locator);
  // `base` null: an answer, whose own weight depends on its length (cardText.answerWeight); the accent steps from it.
  const weight = base ?? t.weight;
  const where = `"${expected.slice(0, 24)}"`;
  expect.soft(t.text.trim(), `${where}: textContent`).toBe(expected);
  expect.soft((await selected(locator)).trim(), `AC 13 ${where}: copied text`).toBe(expected);
  if (style.typeface === "americanTypewriter") {
    expect
      .soft(t.family, `AC 3 ${where}: font stack`)
      .toMatch(/^"?American Typewriter"?, "?Courier New"?, Courier, monospace$/);
    expect.soft(t.lineHeight / t.size, `${where}: line height 1.45`).toBeCloseTo(1.45, 2);
    if (system && t.size > 0 && weight === 400 && system.size !== t.size)
      expect.soft(t.size / system.size, `${where}: answer at 19/17`).toBeCloseTo(19 / 17, 2);
  } else {
    expect.soft(t.family, `${where}: system font`).not.toContain("Typewriter");
  }
  expect.soft(t.weight, `${where}: weight`).toBe(weight);
  if (!style.firstLetter) {
    expect.soft(t.accents.length, `AC 2 ${where}: no accent spans with the toggle off`).toBe(0);
    return t;
  }
  const want = accents[expected];
  if (want)
    expect
      .soft(
        t.accents.map((a) => a.text.trim()),
        `AC 4/8 ${where}: accented characters`,
      )
      .toEqual(want);
  else expect.soft(t.accents.length, `AC 4 ${where}: accent spans`).toBeGreaterThan(5);
  for (const a of t.accents) {
    expect.soft(a.color, `AC 4 ${where}: accent '${a.text}' in the same colour`).toBe(t.color);
    expect.soft([...a.text.trim()].length, `AC 4 ${where}: accent '${a.text}' is one character`).toBe(1);
    if (style.typeface === "system") {
      expect.soft(a.weight, `AC 4 ${where}: accent '${a.text}' one weight step heavier`).toBe(weight + 100);
    } else {
      const heavier = a.weight > weight || (a.stroke !== "" && a.stroke !== "0px") || a.shadow !== "none";
      expect
        .soft(heavier, `AC 4 ${where}: typewriter accent '${a.text}' drawn heavier (${JSON.stringify(a)})`)
        .toBe(true);
      expect.soft(a.family, `AC 4 ${where}: typewriter accent keeps the face`).toBe(t.family);
    }
  }
  return t;
}

/** No sideways overflow of the text or the stage; inside the window (AC 7). */
async function expectWraps(locator: Locator, align: "left" | "center") {
  const w = await locator.evaluate((element) => {
    const rect = element.getBoundingClientRect();
    const stage = document.querySelector("#study-stage");
    return {
      align: getComputedStyle(element).textAlign,
      scroll: element.scrollWidth,
      client: element.clientWidth,
      right: rect.right,
      left: rect.left,
      viewport: document.documentElement.clientWidth,
      lines: Math.round(rect.height / parseFloat(getComputedStyle(element).lineHeight)),
      stage: stage ? [stage.scrollWidth, stage.clientWidth] : [0, 0],
    };
  });
  expect.soft(w.align, "AC 7: alignment").toBe(align === "left" ? "left" : "center");
  expect.soft(w.scroll, "AC 7: no horizontal overflow").toBeLessThanOrEqual(w.client);
  expect.soft(w.right, "AC 7: inside the window").toBeLessThanOrEqual(w.viewport);
  expect.soft(w.left, "AC 7: inside the window").toBeGreaterThanOrEqual(0);
  expect.soft(w.stage[0], "AC 7: the stage doesn't scroll sideways").toBeLessThanOrEqual(w.stage[1]!);
  return w.lines;
}

/** Clicks study.reveal (Space would press whatever button has focus, e.g. Back after leaving a past card). */
async function reveal(page: Page, answer: string) {
  await page.getByTestId("study.reveal").click();
  await expect(back(page)).toHaveText(answer);
  await page.waitForTimeout(400);
}

async function rateGood(page: Page) {
  await page.keyboard.press("3");
}

/** Rates the deck's last card and waits for "All caught up": that screen lands only once the queue reload the rating
 *  starts (`/cards/due` + `/stats`) has answered. A reload while those are in flight cancels them, and WebKit logs
 *  each cancelled fetch as "… due to access control checks" (CI 47111113944), failing the AC 4 console check. */
async function rateLast(page: Page) {
  await rateGood(page);
  await expect(page.getByTestId("study.message")).toHaveText("All caught up");
}

/** A fresh deck for one pass: short, apostrophe, long, CJK + emoji, then a person (name → photo + description). */
async function seed(user: User) {
  await addCards(user, [short, apostrophe, long, cjk]);
  await addNote(user, "person", { photo: `${user.base}/icon.png`, ...person }, [{ prompt: ["name"] }]);
}

for (const size of sizes) {
  for (const scheme of schemes) {
    test.describe(() => {
      test.use({
        viewport: size,
        deviceScaleFactor: 2,
        colorScheme: scheme,
        hasTouch: size.width === 390,
        allowConsole: {
          patterns: [
            expectedSignedOut401,
            /^style-src-elem blocked inline on \/app\//,
            /^Refused to apply a stylesheet because its hash, its nonce, or 'unsafe-inline' does not appear/,
          ],
        },
      });
      const name = (state: string) => `web-${state}-${size.width}-${scheme}`;

      test(`cardFont_settings_${size.width}_${scheme}: controls, defaults, keys, live apply, reload, unknown values (AC 1, 5, 12)`, async ({
        page,
        browserName,
      }) => {
        test.setTimeout(90_000);
        const user = await newUser();
        await addCards(user, [short]);
        await signIn(page, user);
        await expect(front(page)).toHaveText(short[0]);
        const before = await textStyle(front(page));
        expect(before.family).not.toContain("Typewriter");
        expect(await page.locator("html").getAttribute("data-card-font")).toBeNull();

        const wide = size.width >= 1024;
        if (wide) await page.getByTestId("nav.settings").click();
        else {
          await page.getByTestId("study.deck").click();
          await page.getByTestId("deck.settings").click();
        }
        const theme = page.getByTestId("settings.theme");
        const font = page.getByTestId("settings.cardFont");
        const toggle = page.getByTestId("settings.firstLetter");
        await expect(theme).toBeVisible();
        // AC 1: defaults and order (theme, Card font, toggle), options and labels.
        await expect(font).toHaveValue("system");
        await expect(font).toHaveAccessibleName("Card font");
        expect(await font.locator("option").allTextContents()).toEqual(["System", "American Typewriter"]);
        await expect(toggle).not.toBeChecked();
        await expect(toggle).toHaveAttribute("role", "switch");
        await expect(toggle).toHaveAccessibleName("Heavier first letter");
        // The theme control, then the visible rows (the <label>s), read in one frame: at 390 px the Settings page is
        // still moving when it shows (CI 47089806541), so boxes read one after the other came from different frames.
        const [tb, fb, rowBox] = await page.evaluate(() =>
          ["settings.theme", "settings.cardFont", "settings.firstLetter"].map((id, i) => {
            const e = document.querySelector(`[data-testid="${id}"]`)!;
            return (i === 0 ? e : e.closest("label")!).getBoundingClientRect().toJSON() as DOMRect;
          }),
        );
        expect(fb.y, "Card font under the theme").toBeGreaterThanOrEqual(tb.y + tb.height - 1);
        expect(rowBox.y, "toggle under Card font").toBeGreaterThanOrEqual(fb.y + fb.height - 1);
        await shot(page, browserName, name("settings-cardtype-default"));

        // Switch knob: white in every state; on in dark, the track is mid grey (design-critic round).
        const track = toggle.locator("xpath=following-sibling::span[1]");
        const switchColors = () =>
          track.evaluate((e) => ({
            track: getComputedStyle(e).backgroundColor,
            knob: getComputedStyle(e, "::after").backgroundColor,
          }));
        expect.soft((await switchColors()).knob, "knob white when off").toBe("rgb(255, 255, 255)");

        await font.selectOption("americanTypewriter");
        await toggle.locator("xpath=..").click();
        await expect(toggle).toBeChecked();
        await expect(page.locator("html")).toHaveAttribute("data-card-font", "typewriter");
        expect(
          await page.evaluate(() => [localStorage.getItem("cardFont"), localStorage.getItem("cardFirstLetter")]),
        ).toEqual(["americanTypewriter", "true"]);
        // Read after the track's colour transition.
        if (scheme === "dark")
          await expect
            .poll(async () => (await switchColors()).track, { message: "dark on: mid grey track" })
            .toBe("rgb(142, 142, 147)");
        expect.soft((await switchColors()).knob, "knob white when on").toBe("rgb(255, 255, 255)");
        await page.mouse.move(0, 0);
        await shot(page, browserName, name("settings-cardtype"));

        // AC 5: applies to Study without a reload.
        if (wide) await page.getByTestId("nav.study").click();
        else {
          await page.goBack();
          await page.goBack();
        }
        await expect(front(page)).toHaveText(short[0]);
        await expectCardText(front(page), short[0], styles.both, 500);
        await shot(page, browserName, name("study-cardtype-applied"));

        // AC 5: kept after a reload (theme.js sets the attribute before the CSS).
        await page.reload();
        await expect(front(page)).toHaveText(short[0]);
        await expect(page.locator("html")).toHaveAttribute("data-card-font", "typewriter");
        await expectCardText(front(page), short[0], styles.both, 500);

        // AC 12: unknown stored values read as the defaults.
        await page.evaluate(() => {
          localStorage.setItem("cardFont", "comicSans");
          localStorage.setItem("cardFirstLetter", "yes");
        });
        await page.reload();
        await expect(front(page)).toHaveText(short[0]);
        expect(await page.locator("html").getAttribute("data-card-font")).toBeNull();
        await expectCardText(front(page), short[0], styles.standard, 500);
        await page.goto(`${user.base}/app/settings`);
        await expect(page.getByTestId("settings.cardFont")).toHaveValue("system");
        await expect(page.getByTestId("settings.firstLetter")).not.toBeChecked();
      });

      test(`cardFont_study_${size.width}_${scheme}: default, typewriter, accent, both on every card (AC 2–4, 6–11, 13)`, async ({
        page,
        browserName,
      }) => {
        test.setTimeout(180_000);
        const user = await newUser();
        await seed(user);
        await signIn(page, user);

        // AC 2: defaults: no attribute, no spans, today's face.
        await useStyle(page, styles.standard);
        await expect(front(page)).toHaveText(short[0]);
        const sysQ = await expectCardText(front(page), short[0], styles.standard, 500);
        await reveal(page, short[1]);
        await shot(page, browserName, name("study-default-short-a"));
        const chrome = await page.getByTestId("study.rate.good").evaluate((e) => getComputedStyle(e).fontFamily);
        await rateGood(page);
        await expect(front(page)).toHaveText(apostrophe[0]);
        await reveal(page, apostrophe[1]);
        await rateGood(page);
        await expect(front(page)).toHaveText(long[0]);
        await reveal(page, long[1]);
        const sysLongA = await textStyle(back(page));
        await rateGood(page);
        await expect(front(page)).toHaveText(cjk[0]);
        await reveal(page, cjk[1]);
        await rateGood(page);
        await expect(page.getByTestId("study.card")).toContainText(person.name);
        await page.getByTestId("study.reveal").click();
        await expect(page.getByTestId("study.card")).toContainText(person.description);
        await rateLast(page);

        // Each styled pass studies a fresh copy of the deck (the same texts).
        for (const [label, style] of [
          ["typewriter", styles.typewriter],
          ["firstletter", styles.accent],
          ["typewriter-firstletter", styles.both],
        ] as const) {
          await seed(user);
          await useStyle(page, style);
          const typewriter = style.typeface === "americanTypewriter";
          expect(await page.locator("html").getAttribute("data-card-font")).toBe(typewriter ? "typewriter" : null);

          // Short card.
          await expect(front(page)).toHaveText(short[0]);
          await expectCardText(front(page), short[0], style, 500, sysQ);
          await shot(page, browserName, name(`study-${label}-short-q`));
          await reveal(page, short[1]);
          const q = await expectCardText(front(page), short[0], style, 500);
          await expectCardText(back(page), short[1], style, null);
          // AC 4: the receded question keeps its accent in the receded ink; the answer is ink.
          expect.soft(q.color, "question receded after reveal").not.toBe((await textStyle(back(page))).color);
          // AC 3: chrome stays on the system face.
          expect
            .soft(
              await page.getByTestId("study.rate.good").evaluate((e) => getComputedStyle(e).fontFamily),
              "chrome face",
            )
            .toBe(chrome);
          await shot(page, browserName, name(`study-${label}-short-a`));
          await rateGood(page);

          // Apostrophes (design-critic round).
          await expect(front(page)).toHaveText(apostrophe[0]);
          await reveal(page, apostrophe[1]);
          await expectCardText(front(page), apostrophe[0], style, 500);
          await expectCardText(back(page), apostrophe[1], style, null);
          await rateGood(page);

          // AC 7: long question leading, long answer wrapping; a body answer at 19/17 in the typewriter face.
          await expect(front(page)).toHaveText(long[0]);
          await expectCardText(front(page), long[0], style, 500);
          expect.soft(await expectWraps(front(page), "left"), "long question on 3+ lines").toBeGreaterThanOrEqual(3);
          await shot(page, browserName, name(`study-${label}-long-q`));
          await reveal(page, long[1]);
          const liveBox = { front: await front(page).boundingBox(), back: await back(page).boundingBox() };
          await expectCardText(back(page), long[1], style, null, sysLongA);
          expect.soft(await expectWraps(back(page), "left"), "long answer on 2+ lines").toBeGreaterThanOrEqual(2);
          await shot(page, browserName, name(`study-${label}-long-a`));

          if (label === "typewriter") {
            // AC 10: the inline field uses the same face and spacing, and the text doesn't jump in or out.
            const text = await textStyle(back(page));
            await back(page).dblclick();
            const field = page.getByTestId("study.backField");
            await expect(field).toBeFocused();
            const f = await field.evaluate((e) => {
              const s = getComputedStyle(e);
              return { family: s.fontFamily, size: parseFloat(s.fontSize), lineHeight: parseFloat(s.lineHeight) };
            });
            expect.soft(f.family, "AC 10: field face").toBe(text.family);
            expect.soft(f.size, "AC 10: field size").toBe(text.size);
            expect.soft(f.lineHeight, "AC 10: field line height").toBeCloseTo(text.lineHeight, 1);
            const box = await field.boundingBox();
            expect.soft(Math.abs(box!.y - liveBox.back!.y), "AC 10: field top vs text top").toBeLessThanOrEqual(1);
            expect
              .soft(Math.abs(box!.height - liveBox.back!.height), "AC 10: field height vs text")
              .toBeLessThanOrEqual(2);
            await shot(page, browserName, name("study-typewriter-editing-long-a"));
            await page.keyboard.press("Escape");
            await expect(back(page)).toHaveText(long[1]);
            const after = await back(page).boundingBox();
            expect.soft(Math.abs(after!.y - liveBox.back!.y), "AC 10: text back in place").toBeLessThanOrEqual(0.5);
            expect.soft(Math.abs(after!.height - liveBox.back!.height), "AC 10: same height").toBeLessThanOrEqual(0.5);
          }
          await rateGood(page);

          // AC 8: CJK + emoji.
          await expect(front(page)).toHaveText(cjk[0]);
          await reveal(page, cjk[1]);
          await expectCardText(front(page), cjk[0], style, 500);
          await expectCardText(back(page), cjk[1], style, null);
          await shot(page, browserName, name(`study-${label}-cjk-emoji`));

          // AC 11: the past card (the long one) in the same face and accent, same boxes.
          await page.getByTestId("study.previous").click();
          await expect(page.getByTestId("study.pastCard")).toBeVisible();
          await expect(front(page)).toHaveText(long[0]);
          await page.waitForTimeout(400);
          await expectCardText(front(page), long[0], style, 500);
          await expectCardText(back(page), long[1], style, null, sysLongA);
          const pastBack = await back(page).boundingBox();
          expect
            .soft(Math.abs(pastBack!.height - liveBox.back!.height), "AC 11: past answer height")
            .toBeLessThanOrEqual(1);
          expect
            .soft(Math.abs(pastBack!.width - liveBox.back!.width), "AC 11: past answer width")
            .toBeLessThanOrEqual(1);
          await shot(page, browserName, name(`study-${label}-past`));
          await page.keyboard.press("Escape");
          await expect(page.getByTestId("study.pastCard")).toHaveCount(0);
          await expect(front(page)).toHaveText(cjk[0]);
          if (!(await back(page).isVisible())) await reveal(page, cjk[1]);
          await rateGood(page);

          // AC 9: person card, name prompt → photo + description.
          const name_ = front(page);
          await expect(name_).toHaveText(person.name);
          await expect(name_).toBeVisible();
          await expectCardText(name_, person.name, style, 500);
          await page.getByTestId("study.reveal").click();
          await expect(page.getByTestId("study.photo")).toBeVisible();
          const description = back(page).filter({ hasText: person.description });
          await expect(description).toBeVisible();
          await page.waitForTimeout(400);
          await expectCardText(description, person.description, style, 400);
          await expectCardText(name_, person.name, style, 500);
          await shot(page, browserName, name(`study-${label}-person`));
          await rateLast(page);
        }
        await useStyle(page, styles.standard);
      });
    });
  }
}
