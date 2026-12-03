import { mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import type { Locator, Page } from "@playwright/test";
import { addNote, expect, expectedSignedOut401, newUser, shot, signIn, test } from "./helpers";

// Person card descriptions (docs/design-system.md "Line breaking"): as the question, 3+ lines are left-aligned with an
// even rag (last line ≥ ~45% of the widest); as the caption under photo + name, centred and balanced. Lines break only
// at spaces ("full-time", "Jul 2026–Feb 2027" stay whole), no line starts with a dash, no number starts a line cut
// from its word (unless inside a run wider than the column), the user's newlines are kept, nothing overflows, the
// text is unchanged, no line is one word alone. Long chains (year chains, phone numbers: the `chain` case) are not
// kept together and wrap normally: there a line may start with a dash or a number, and the evenness ratios don't
// apply; only overflow, lone words and extra scroll versus main fail (manager decision, Dec 2026). Synthetic text only. 390 × 844, 1440 × 900, 1280 × 720; light and dark; Chromium and WebKit.
// Screenshots: web-person-<case>-<role>-<width>-<scheme>.png. Scroll overflow of #study-stage per state goes to
// <shots>/person-lines/<browser>-<width>-<scheme>.json (compared with the same spec run on main).

const sizes = [
  { width: 390, height: 844 },
  { width: 1440, height: 900 },
  { width: 1280, height: 720 },
];
const schemes = ["light", "dark"] as const;

const cases = [
  {
    id: "se",
    name: "Avery Stone",
    text: "Solutions Engineer, Field Engineering EMEA, Lyon. — SE staffed full-time on the Harbor Freight Assistant project (Jul 2026–Feb 2027); joined Acme in Jun 2026.",
  },
  {
    id: "newline",
    name: "Robin Hale",
    text: "Head of Design at Northwind, Berlin.\nPreviously led the mobile team at Contoso (2019–2023); speaks at design meetups across Europe every spring.",
  },
  {
    id: "chain",
    chain: true,
    name: "Sam Ortega",
    text: "Board seat 2016 – 2017 – 2018 – 2019 – 2020 – 2021 – 2022 – 2023 – 2024 – 2025 – 2026; office line +33 1 23 45 67 89 — ask for the front desk.",
  },
];

interface Line {
  text: string;
  start: number;
  end: number;
  left: number;
  right: number;
}
interface Measure {
  lines: Line[];
  textContent: string;
  align: string;
  scrollWidth: number;
  clientWidth: number;
  viewport: number;
  /** Indices where a joined run (inline-block span) wraps inside itself, and whether it's wider than its line. */
  inside: { start: number; end: number; overwide: boolean }[];
  stage: { scrollWidth: number; clientWidth: number; scrollHeight: number; clientHeight: number };
}

/** Line boxes of the description from one-character Ranges, grouped by their baseline row. */
async function measure(locator: Locator): Promise<Measure> {
  return locator.evaluate((element) => {
    const nodes: Text[] = [];
    const walker = document.createTreeWalker(element, NodeFilter.SHOW_TEXT);
    while (walker.nextNode()) nodes.push(walker.currentNode as Text);
    const chars: { ch: string; index: number; top: number; left: number; right: number }[] = [];
    let index = 0;
    for (const node of nodes) {
      const value = node.data;
      for (let i = 0; i < value.length; i++) {
        const range = document.createRange();
        range.setStart(node, i);
        range.setEnd(node, i + 1);
        const rects = [...range.getClientRects()].filter((r) => r.width > 0 || r.height > 0);
        const r = rects[rects.length - 1];
        if (r && !/\s/.test(value[i]!)) chars.push({ ch: value[i]!, index, top: r.top, left: r.left, right: r.right });
        index++;
      }
    }
    const lines: { text: string; start: number; end: number; left: number; right: number; top: number }[] = [];
    for (const c of chars) {
      const last = lines[lines.length - 1];
      if (last && Math.abs(c.top - last.top) < 4) {
        last.end = c.index;
        last.left = Math.min(last.left, c.left);
        last.right = Math.max(last.right, c.right);
      } else lines.push({ text: "", start: c.index, end: c.index, left: c.left, right: c.right, top: c.top });
    }
    const text = element.textContent ?? "";
    for (const line of lines) line.text = text.slice(line.start, line.end + 1);
    // Joined runs: each inline-block span's character range, and whether it is wider than one line would allow.
    const inside: { start: number; end: number; overwide: boolean }[] = [];
    let offset = 0;
    const width = element.getBoundingClientRect().width;
    const spanOf = new Map<Node, HTMLElement>();
    for (const span of element.querySelectorAll<HTMLElement>("span.inline-block")) {
      const w = document.createTreeWalker(span, NodeFilter.SHOW_TEXT);
      while (w.nextNode()) spanOf.set(w.currentNode, span);
    }
    let current: HTMLElement | undefined;
    for (const node of nodes) {
      const span = spanOf.get(node);
      if (span && span !== current) {
        const length = span.textContent?.length ?? 0;
        // Wider than the line: its unwrapped text would not fit (it wraps inside, as the rule allows).
        const lh = parseFloat(getComputedStyle(element).lineHeight);
        inside.push({
          start: offset,
          end: offset + length - 1,
          overwide: span.getBoundingClientRect().height > lh * 1.5 && span.getBoundingClientRect().width >= width - 2,
        });
      }
      current = span;
      offset += node.data.length;
    }
    const stage = document.getElementById("study-stage")!;
    const style = getComputedStyle(element);
    return {
      lines: lines.map(({ text, start, end, left, right }) => ({ text, start, end, left, right })),
      textContent: text,
      align: style.textAlign,
      scrollWidth: element.scrollWidth,
      clientWidth: element.clientWidth,
      viewport: document.documentElement.clientWidth,
      inside,
      stage: {
        scrollWidth: stage.scrollWidth,
        clientWidth: stage.clientWidth,
        scrollHeight: stage.scrollHeight,
        clientHeight: stage.clientHeight,
      },
    };
  });
}

/** The shared checks; soft so every state leaves its screenshot and numbers. */
function check(m: Measure, source: string, label: string, chain = false) {
  const s = (what: string) => `${label}: ${what}`;
  // Text unchanged (the DOM copy is the user's text, newlines included).
  expect.soft(m.textContent, s("text unchanged")).toBe(source);
  // No horizontal overflow: element, its lines, the window, the study stage.
  expect.soft(m.scrollWidth, s("no overflow of the description")).toBeLessThanOrEqual(m.clientWidth);
  for (const line of m.lines)
    expect.soft(line.right, s(`line inside the window: ${line.text}`)).toBeLessThanOrEqual(m.viewport);
  expect.soft(m.stage.scrollWidth, s("study stage doesn't scroll sideways")).toBeLessThanOrEqual(m.stage.clientWidth);
  // Newlines kept: the text after each \n starts a new line.
  for (let i = source.indexOf("\n"); i >= 0; i = source.indexOf("\n", i + 1)) {
    const next = source.slice(i + 1).search(/\S/) + i + 1;
    expect
      .soft(
        m.lines.some((l) => l.start === next),
        s(`newline at ${i} kept`),
      )
      .toBe(true);
  }
  for (const [n, line] of m.lines.entries()) {
    // No lone word: every line of a multi-line text holds at least two words.
    if (m.lines.length > 1) expect.soft(line.text, s(`line ${n} is one word alone`)).toMatch(/\S\s+\S/);
    if (chain) continue; // a long chain wraps normally: a dash or number may start a line
    // No line starts with a dash (em, en, hyphen).
    expect.soft(line.text, s(`line ${n} starts with a dash`)).not.toMatch(/^\p{Pd}/u);
    if (n === 0) continue;
    const run = m.inside.find((r) => r.start < line.start && line.start <= r.end);
    if (run?.overwide) continue; // a run wider than the column may wrap inside, at the browser's breaks
    // Breaks only at spaces: the character before the line is whitespace ("full-time", "2026–Feb" stay whole).
    expect.soft(source[line.start - 1] ?? " ", s(`line ${n} "${line.text}" breaks at a space`)).toMatch(/\s/);
    // No number cut from its word ("Feb / 2027", "in / Jun 2026" is fine; "Jun / 2026" is not).
    if (source[line.start - 1] !== "\n")
      expect.soft(line.text, s(`line ${n} starts with a number cut from its word`)).not.toMatch(/^\d/);
  }
}

function widths(m: Measure) {
  return m.lines.map((l) => Math.round(l.right - l.left));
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
      const shotName = (state: string) => `web-person-${state}-${size.width}-${scheme}`;

      test(`person_lines_${size.width}_${scheme}: description as question and as caption`, async ({
        page,
        browserName,
      }) => {
        const user = await newUser();
        // Creation order = due order: each case as the question (→ name + photo), then as the caption (photo →).
        for (const c of cases) {
          await addNote(user, "person", { photo: `${user.base}/icon.png`, name: `${c.name} Q`, description: c.text }, [
            { prompt: ["description"] },
          ]);
          await addNote(user, "person", { photo: `${user.base}/icon.png`, name: `${c.name} C`, description: c.text }, [
            { prompt: ["photo"] },
          ]);
        }
        await signIn(page, user);
        await page.evaluate(() => document.fonts.ready);
        const metrics: Record<string, unknown> = {};
        const record = (state: string, m: Measure) => {
          metrics[state] = {
            lines: m.lines.map((l) => l.text),
            widths: widths(m),
            align: m.align,
            stageOverflowY: m.stage.scrollHeight - m.stage.clientHeight,
          };
        };
        const stageOverflow = (p: Page) => p.locator("#study-stage").evaluate((e) => e.scrollHeight - e.clientHeight);

        for (const c of cases) {
          const snippet = c.text.slice(0, 24);
          // 1. As the question.
          const front = page.getByTestId("study.front");
          await expect(front).toContainText(snippet);
          await shot(page, browserName, shotName(`${c.id}-question`));
          let m = await measure(front);
          record(`${c.id}-question`, m);
          check(m, c.text, `${c.id} question`, c.chain);
          if (m.lines.length >= 3) {
            expect.soft(m.align, `${c.id} question: 3+ lines lead`).toBe("left");
            const w = widths(m);
            if (!c.chain)
              expect
                .soft(w[w.length - 1]!, `${c.id} question: last line ≥ 45% of the widest (${w.join(",")})`)
                .toBeGreaterThanOrEqual(0.45 * Math.max(...w));
          }
          await page.keyboard.press("Space");
          await expect(page.getByTestId("study.back").first()).toBeVisible();
          await shot(page, browserName, shotName(`${c.id}-question-revealed`));
          m = await measure(front);
          record(`${c.id}-question-revealed`, m);
          check(m, c.text, `${c.id} question revealed`, c.chain);
          await page.keyboard.press("4");

          // 2. As the caption under photo + name.
          await expect(page.getByTestId("study.photo")).toBeVisible();
          metrics[`${c.id}-caption-front`] = { stageOverflowY: await stageOverflow(page) };
          await shot(page, browserName, shotName(`${c.id}-caption-front`));
          await page.keyboard.press("Space");
          const caption = page.getByTestId("study.back").filter({ hasText: snippet });
          await expect(caption).toBeVisible();
          await shot(page, browserName, shotName(`${c.id}-caption`));
          m = await measure(caption);
          record(`${c.id}-caption`, m);
          check(m, c.text, `${c.id} caption`, c.chain);
          expect.soft(m.align, `${c.id} caption centred`).toBe("center");
          if (m.lines.length >= 2 && !c.chain) {
            const w = widths(m);
            expect
              .soft(w[w.length - 1]!, `${c.id} caption: balanced, last line ≥ 45% of the widest (${w.join(",")})`)
              .toBeGreaterThanOrEqual(0.45 * Math.max(...w));
          }
          await page.keyboard.press("4");
        }
        await expect(page.getByTestId("study.message")).toHaveText("All caught up");

        const shots = process.env.E2E_SHOTS;
        if (shots) {
          const dir = join(shots, "person-lines");
          mkdirSync(dir, { recursive: true });
          writeFileSync(join(dir, `${browserName}-${size.width}-${scheme}.json`), JSON.stringify(metrics, null, 2));
        }
      });
    });
  }
}
