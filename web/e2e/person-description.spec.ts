import type { Locator, Page } from "@playwright/test";
import { addNote, expect, expectedSignedOut401, newUser, shot, signIn, test } from "./helpers";

// Spec 063: a person description shaped from its punctuation (web subset, rows 12-17 and 20). Synthetic people,
// the iOS renders' fixtures. 390 × 844, light and dark, Chromium and WebKit.
// Screenshots: study-063-<shape>-<side>-<scheme>.png, side = desc-q | desc-rev | name-rev | nophoto-rev.

type Shape = { id: string; text: string; headline?: string; details?: string[] };

const shapes: Shape[] = [
  {
    id: "dash",
    text:
      "Head of Platform Partnerships, Northern Europe, Copenhagen. — Previously ran developer relations at " +
      "Contoso (2019–2024) and co-founded a small analytics studio; joined Fabrikam in Sep 2025.",
    headline: "Head of Platform Partnerships, Northern Europe, Copenhagen.",
    details: [
      "Previously ran developer relations at Contoso (2019–2024) and co-founded a small analytics studio.",
      "Joined Fabrikam in Sep 2025.",
    ],
  },
  {
    id: "list",
    text:
      "Staff Engineer, Payments, Oslo. — Works on the ledger: refunds, payouts and reconciliation; runs the " +
      "on-call rota; also mentors two new hires.",
    headline: "Staff Engineer, Payments, Oslo.",
    details: [
      "Works on the ledger: refunds, payouts and reconciliation.",
      "Runs the on-call rota.",
      "Also mentors two new hires.",
    ],
  },
  {
    id: "unshaped",
    text:
      "Solutions Engineer, Field Engineering EMEA, Lyon, SE staffed full-time on the Harbor Freight Assistant " +
      "project (Jul 2026–Feb 2027), joined Acme in Jun 2026.",
  },
];
// A spaced en dash range is not a separator (AC 4): one paragraph, drawn as before.
const range: Shape = {
  id: "range",
  text: "Board member 2019 – 2024 at the Oslo rowing club, then treasurer of the regional federation in Bergen",
};

interface Block {
  text: string;
  fontSize: number;
  fontWeight: string;
  color: string;
  align: string;
  top: number;
  bottom: number;
  left: number;
  right: number;
  width: number;
  boxTop: number;
  boxBottom: number;
}

/** The shaped lines (the aria-hidden column's block spans) of a description element, top to bottom. */
async function blocks(el: Locator): Promise<Block[]> {
  return el.locator('[aria-hidden="true"] > span.block').evaluateAll((spans) =>
    spans.map((s) => {
      const cs = getComputedStyle(s);
      // The painted text's box (a block span is as wide as its column; its text may be narrower).
      const range = document.createRange();
      range.selectNodeContents(s);
      const r = range.getBoundingClientRect();
      const box = s.getBoundingClientRect();
      return {
        text: (s.textContent ?? "").replace(/\s+/g, " ").trim(),
        fontSize: parseFloat(cs.fontSize),
        fontWeight: cs.fontWeight,
        color: cs.color,
        align: cs.textAlign,
        top: r.top,
        bottom: r.bottom,
        left: r.left,
        right: r.right,
        width: box.width,
        boxTop: box.top,
        boxBottom: box.bottom,
      };
    }),
  );
}

const mid = (b: { left: number; right: number }) => (b.left + b.right) / 2;

async function box(l: Locator) {
  const b = await l.boundingBox();
  if (!b) throw new Error("no box");
  return b;
}

/** Screen readers get the raw string once and no shaped line (AC 17). */
async function expectRawOnce(el: Locator, s: Shape, what: string) {
  const aria = await el.ariaSnapshot();
  const count = aria.split(s.text).length - 1;
  expect.soft(count, `${what}: raw string read exactly once (aria: ${aria})`).toBe(1);
  if (s.details) {
    const shaped = s.details.find((d) => !s.text.includes(d));
    if (shaped) expect.soft(aria, `${what}: a shaped line is exposed`).not.toContain(shaped);
  }
  if (s.headline) {
    await expect.soft(el.locator("span.sr-only"), `${what}: one sr-only raw string`).toHaveText(s.text);
    await expect.soft(el.locator('[aria-hidden="true"]'), `${what}: shaped lines aria-hidden`).toHaveCount(1);
  }
}

/** Rows 12 / 14: lines as expected, centred on `axis`, gaps 16 px, detail lines within max-w-caption. */
function checkShaped(bs: Block[], s: Shape, question: boolean, axis: number, what: string) {
  expect
    .soft(
      bs.map((b) => b.text),
      `${what}: shaped lines`,
    )
    .toEqual([s.headline, ...(s.details ?? [])]);
  const [head, ...details] = bs;
  if (!head) return;
  // 22 / 17 as the prompt (cardFaceSmall / body), 17 / 15 as the answer (body / subheadline), at card scale 1.
  expect.soft(head.fontSize, `${what}: headline size`).toBeCloseTo(question ? 22 : 17, 0);
  expect.soft(Number(head.fontWeight), `${what}: headline weight`).toBe(question ? 500 : 400);
  for (const d of details) {
    expect.soft(d.fontSize, `${what}: detail size "${d.text}"`).toBeCloseTo(question ? 17 : 15, 0);
    expect.soft(Number(d.fontWeight), `${what}: detail weight`).toBe(400);
    expect.soft(d.width, `${what}: detail measure (max-w-caption 425 px at 390)`).toBeLessThanOrEqual(425.5);
  }
  for (const b of bs) {
    expect.soft(b.align, `${what}: centred "${b.text}"`).toBe("center");
    expect
      .soft(Math.abs(mid(b) - axis), `${what}: line centred on the card "${b.text}" (${mid(b)} vs ${axis})`)
      .toBeLessThanOrEqual(2);
    expect.soft(b.color, `${what}: one colour for every line`).toBe(head.color);
  }
}

/** Distance from the bottom of the description's painted lines to the hint's text (rows 13). */
async function hintGap(page: Page, front: Locator): Promise<number> {
  const bottom = await front.evaluate((e) => {
    const range = document.createRange();
    range.selectNodeContents(e.querySelector('[aria-hidden="true"]') ?? e);
    return range.getBoundingClientRect().bottom;
  });
  const hint = await box(page.getByTestId("study.answerHint"));
  return hint.y - bottom;
}

for (const scheme of ["light", "dark"] as const) {
  test.describe(() => {
    test.use({
      viewport: { width: 390, height: 844 },
      deviceScaleFactor: 2,
      colorScheme: scheme,
      hasTouch: true,
      allowConsole: {
        patterns: [
          expectedSignedOut401,
          /^style-src-elem blocked inline on \/app\//,
          /^Refused to apply a stylesheet because its hash, its nonce, or 'unsafe-inline' does not appear/,
        ],
      },
    });

    test(`person_description_${scheme}: shaped headline and lines, unshaped fallback`, async ({
      page,
      browserName,
    }) => {
      test.setTimeout(120_000);
      const user = await newUser();
      const photo = `${user.base}/icon.png`;
      // Creation order = due order: per shape, description prompt, name prompt (photo), name prompt (no photo).
      for (const s of shapes) {
        await addNote(user, "person", { photo, name: `Ada ${s.id} Q`, description: s.text }, [
          { prompt: ["description"] },
        ]);
        await addNote(user, "person", { photo, name: `Ada ${s.id} N`, description: s.text }, [{ prompt: ["name"] }]);
        if (s.headline)
          await addNote(user, "person", { name: `Ada ${s.id} P`, description: s.text }, [{ prompt: ["name"] }]);
      }
      await addNote(user, "person", { photo, name: "Ada range Q", description: range.text }, [
        { prompt: ["description"] },
      ]);
      // No request may carry a shaped value (AC 18): every body sent is checked for the displayed-only lines.
      const sent: string[] = [];
      page.on("request", (r) => {
        const body = r.postData();
        if (body) sent.push(body);
      });
      await signIn(page, user);
      await page.evaluate(() => document.fonts.ready);
      const name = (s: Shape, tag: string) => `study-063-${s.id}-${tag}-${scheme}`;
      const card = page.getByTestId("study.card");

      for (const s of shapes) {
        // desc-q: the description is the prompt.
        const front = page.getByTestId("study.front");
        await expect(front).toContainText(s.text.slice(0, 24));
        await expect(page.getByTestId("study.answerHint")).toBeVisible();
        await page.waitForTimeout(300);
        const axis = mid(await box(card).then((b) => ({ left: b.x, right: b.x + b.width })));
        await shot(page, browserName, name(s, "desc-q"));
        await expectRawOnce(front, s, `${s.id} desc-q`);
        const gap = await hintGap(page, front);
        if (s.headline) {
          const bs = await blocks(front);
          checkShaped(bs, s, true, axis, `${s.id} desc-q`);
          for (let i = 1; i < bs.length; i++) {
            // 16 px between blocks (their line boxes).
            const between = bs[i].boxTop - bs[i - 1].boxBottom;
            expect.soft(between, `${s.id} desc-q: gap before "${bs[i].text}"`).toBeCloseTo(16, 0);
          }
          // Row 13: the hint 40 px under a shaped prompt (xl).
          expect.soft(gap, `${s.id} desc-q: hint gap (xl)`).toBeGreaterThan(34);
          expect.soft(gap, `${s.id} desc-q: hint gap (xl)`).toBeLessThan(46);
        } else {
          // Unshaped: drawn as spec 042, no shaped column, the text as written.
          await expect.soft(front.locator('[aria-hidden="true"]')).toHaveCount(0);
          expect.soft((await front.textContent())?.replace(/\s+/g, " ").trim()).toBe(s.text);
          expect.soft(gap, `${s.id} desc-q: hint gap (m)`).toBeLessThan(24);
        }
        const before = s.headline ? (await blocks(front))[0]?.color : undefined;
        await page.keyboard.press("Space");
        await expect(page.getByTestId("study.back").first()).toBeVisible();
        await page.waitForTimeout(600);
        if (s.id === "list") await shot(page, browserName, name(s, "desc-rev"));
        if (s.headline) {
          // Row 15: revealed, the prompt's lines recede together.
          const after = await blocks(front);
          for (const b of after) expect.soft(b.color, `${s.id} desc-rev: "${b.text}" receded`).not.toBe(before);
          expect.soft(new Set(after.map((b) => b.color)).size, `${s.id} desc-rev: one receded colour`).toBe(1);
          await expectRawOnce(front, s, `${s.id} desc-rev`);
        }
        await page.keyboard.press("4");

        // name-rev: name asked, with photo.
        await expect(page.getByTestId("study.front")).toHaveText(`Ada ${s.id} N`);
        await page.keyboard.press("Space");
        const back = page.getByTestId("study.back").filter({ hasText: s.text.slice(0, 24) });
        await expect(back).toBeVisible();
        await page.waitForTimeout(600);
        await shot(page, browserName, name(s, "name-rev"));
        await expectRawOnce(back, s, `${s.id} name-rev`);
        if (s.headline) checkShaped(await blocks(back), s, false, axis, `${s.id} name-rev`);
        else await expect.soft(back.locator('[aria-hidden="true"]')).toHaveCount(0);
        await page.keyboard.press("4");

        // nophoto-rev: name asked, no photo.
        if (s.headline) {
          await expect(page.getByTestId("study.front")).toHaveText(`Ada ${s.id} P`);
          await page.keyboard.press("Space");
          const caption = page.getByTestId("study.back").filter({ hasText: s.text.slice(0, 24) });
          await expect(caption).toBeVisible();
          await page.waitForTimeout(600);
          await expect.soft(page.getByTestId("study.photo")).toHaveCount(0);
          await shot(page, browserName, name(s, "nophoto-rev"));
          await expectRawOnce(caption, s, `${s.id} nophoto-rev`);
          checkShaped(await blocks(caption), s, false, axis, `${s.id} nophoto-rev`);
          await page.keyboard.press("4");
        }
      }

      // A spaced en dash range stays one paragraph (AC 4 on screen).
      const front = page.getByTestId("study.front");
      await expect(front).toContainText(range.text.slice(0, 24));
      await page.waitForTimeout(300);
      await shot(page, browserName, name(range, "desc-q"));
      await expect.soft(front.locator('[aria-hidden="true"]')).toHaveCount(0);
      expect.soft((await front.textContent())?.replace(/\s+/g, " ").trim()).toBe(range.text);
      expect.soft(await hintGap(page, front), "range desc-q: hint gap (m)").toBeLessThan(24);
      await page.keyboard.press("Space");
      await expect(page.getByTestId("study.back").first()).toBeVisible();
      await page.keyboard.press("4");
      await expect(page.getByTestId("study.message")).toHaveText("All caught up");

      const shapedOnly = shapes.flatMap((s) => s.details ?? []).filter((d) => !shapes.some((s) => s.text.includes(d)));
      for (const body of sent)
        for (const line of shapedOnly) expect.soft(body, "a request carries a shaped line").not.toContain(line);
    });
  });
}
