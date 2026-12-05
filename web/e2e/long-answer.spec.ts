import { mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import type { Locator } from "@playwright/test";
import {
  addNote,
  expect,
  expectedSignedOut401,
  lineStats,
  newUser,
  shot,
  signIn,
  test,
  textLines,
  type TextLine,
} from "./helpers";

// Spec 042 (docs/specs/042-long-answer-layout.md), web: a long revealed answer reads like the long person
// description as the prompt: left-aligned, an even rag (last line ≥ 50 % of the widest), the block (left edge +
// widest line / 2) within 4 px of the column centre. Cases:
// - B: basic, centred question "Platform repo?", long back (AC 1, 2, 9);
// - leading: basic, 3+ line question, same back: the answer's left edge = the question's (±1, AC 4);
// - short: basic, 1–2 line answer: lines centred, widths unchanged from main (AC 5 as amended; a notch is logged);
// - P: person, no photo, name → description, long (AC 6, 9: also the full column, not max-w-caption);
// - Pshort: person, no photo, name → "Audio lead, North Radio." (AC 7);
// - Pq: person, no photo, description → name: the prompt description, before and after reveal, an even block in the
//   full column whose box is fitted to its widest line (manager decisions 1 and 2);
// - photo: person with a photo, name → photo + description: the caption, centred and balanced in max-w-caption
//   (AC 8; its line texts go to <shots>/long-answer/*.json to compare with main).
// Breaks only at spaces, no line starts with a dash or a number cut from its word, no overflow, text unchanged
// (AC 9). 390 × 844 (touch) and 1440 × 900, light and dark, Chromium and WebKit. Synthetic text only.
// Screenshots: web-study-<state>-<width>-<scheme>.png.

const sizes = [
  { width: 390, height: 844 },
  { width: 1440, height: 900 },
];
const schemes = ["light", "dark"] as const;

const B =
  "The shared configuration repository and build system that owns service routes, releases, and cluster settings.";
const P =
  "PRX (radio side). Head of audio/video distribution projects, North Radio group. Main scoping contact: ingest workflow, SFTP drop to the partner portal; entry point for the named radio tech contact (compliance referent still TBD).";
const shortP = "Audio lead, North Radio.";
const leadingFront =
  "Which shared repository holds the service routes, the release settings, the cluster configuration and the build system for every team in the company, and who owns it?";
const shortBack = "The shared configuration repository and its build system";
/** AC 5 (amended): 1–2 line answers' line widths (px) on main 7915749, by browser and width. A wider second line
 *  is an older defect (backlog follow-up): it is logged, and must stay as on main. */
const onMain: Record<string, Record<number, { short: number[]; B: number[] }>> = {
  chromium: { 390: { short: [191, 232], B: [] }, 1440: { short: [516], B: [489, 507] } },
  webkit: { 390: { short: [191, 233], B: [] }, 1440: { short: [517], B: [490, 507] } },
};

interface Measure {
  lines: TextLine[];
  text: string;
  align: string;
  boxLeft: number;
  boxWidth: number;
  maxWidth: string;
  cardMaxWidth: string;
  captionMaxWidth: string;
  columnCentre: number;
  scrollWidth: number;
  clientWidth: number;
  viewport: number;
  stageScrollWidth: number;
  stageClientWidth: number;
}

/** Lines (textLines), the box, the column centre (the study stage's content box) and the reference max widths. */
async function measure(locator: Locator): Promise<Measure> {
  const lines = await textLines(locator);
  const rest = await locator.evaluate((element) => {
    const stage = document.getElementById("study-stage")!;
    const s = getComputedStyle(stage);
    const sr = stage.getBoundingClientRect();
    const left = sr.left + parseFloat(s.paddingLeft);
    const inner = stage.clientWidth - parseFloat(s.paddingLeft) - parseFloat(s.paddingRight);
    const probe = (cls: string) => {
      const div = document.createElement("div");
      div.className = cls;
      element.parentElement!.appendChild(div);
      const value = getComputedStyle(div).maxWidth;
      div.remove();
      return value;
    };
    const box = element.getBoundingClientRect();
    return {
      text: element.textContent ?? "",
      align: getComputedStyle(element).textAlign,
      boxLeft: box.left,
      boxWidth: box.width,
      maxWidth: getComputedStyle(element).maxWidth,
      cardMaxWidth: probe("max-w-card"),
      captionMaxWidth: probe("max-w-caption"),
      columnCentre: left + inner / 2,
      scrollWidth: element.scrollWidth,
      clientWidth: element.clientWidth,
      viewport: document.documentElement.clientWidth,
      stageScrollWidth: stage.scrollWidth,
      stageClientWidth: stage.clientWidth,
    };
  });
  return { lines, ...rest };
}

const edge = (m: Measure) => Math.min(...m.lines.map((l) => l.left));
const widest = (m: Measure) => Math.max(...m.lines.map((l) => l.width));

/** AC 9: text unchanged, no overflow, breaks only at spaces, no line starting with a dash or a cut number. */
function checkBreaks(m: Measure, source: string, label: string) {
  const s = (what: string) => `${label}: ${what}`;
  expect.soft(m.text.trim(), s("text unchanged")).toBe(source);
  expect.soft(m.scrollWidth, s("no overflow")).toBeLessThanOrEqual(m.clientWidth);
  expect.soft(m.stageScrollWidth, s("stage doesn't scroll sideways")).toBeLessThanOrEqual(m.stageClientWidth);
  const offset = m.text.indexOf(source.slice(0, 8));
  for (const [n, line] of m.lines.entries()) {
    expect.soft(line.right, s(`line ${n} inside the window`)).toBeLessThanOrEqual(m.viewport);
    expect.soft(line.text, s(`line ${n} starts with a dash`)).not.toMatch(/^\p{Pd}/u);
    if (n === 0) continue;
    expect.soft(m.text[line.start - 1] ?? " ", s(`line ${n} "${line.text}" breaks at a space`)).toMatch(/\s/);
    expect.soft(line.text, s(`line ${n} starts with a number cut from its word`)).not.toMatch(/^\d/);
    // A hyphenated break would end the line above inside a word.
    const above = m.lines[n - 1]!;
    expect.soft(m.text[above.end + 1] ?? " ", s(`line ${n - 1} "${above.text}" ends at a word end`)).toMatch(/\s/);
  }
  expect.soft(offset, s("source found")).toBeGreaterThanOrEqual(0);
}

/** AC 1, 2, 6: 3+ lines, one left edge, last ≥ 50 % of the widest, block centre within 4 px of the column centre. */
function checkEvenBlock(m: Measure, label: string) {
  const s = (what: string) => `${label}: ${what}`;
  const st = lineStats(m.lines);
  expect.soft(m.lines.length, s(`3+ lines (${st.widths.join(",")})`)).toBeGreaterThanOrEqual(3);
  expect.soft(m.align, s("left-aligned")).toBe("left");
  const e = edge(m);
  for (const line of m.lines)
    expect.soft(Math.abs(line.left - e), s(`line on the left edge: ${line.text}`)).toBeLessThanOrEqual(1);
  expect
    .soft(st.last, s(`last line ≥ 50 % of the widest (${st.widths.join(",")})`))
    .toBeGreaterThanOrEqual(0.5 * st.widest);
  const centre = e + widest(m) / 2;
  expect
    .soft(Math.abs(centre - m.columnCentre), s(`block centre ${centre} vs column ${m.columnCentre}`))
    .toBeLessThanOrEqual(4);
}

/** AC 7: 1–2 lines, each centred within 4 px of the column centre, no line wider than the one above. */
function checkCentredBalanced(m: Measure, label: string) {
  const s = (what: string) => `${label}: ${what}`;
  const st = lineStats(m.lines);
  expect.soft(m.lines.length, s(`1–2 lines (${st.widths.join(",")})`)).toBeLessThanOrEqual(2);
  for (const line of m.lines) {
    const mid = line.left + line.width / 2;
    expect
      .soft(Math.abs(mid - m.columnCentre), s(`line centred: ${line.text} ${mid} vs ${m.columnCentre}`))
      .toBeLessThanOrEqual(4);
  }
  for (let i = 1; i < m.lines.length; i++)
    expect
      .soft(m.lines[i]!.width, s(`line ${i} not wider than the one above`))
      .toBeLessThanOrEqual(m.lines[i - 1]!.width + 1);
}

/** AC 5 (amended): lines centred within 4 px, same count and widths (±2 px) as on main; a notch is only logged. */
function checkCentredAsMain(m: Measure, main: number[], label: string) {
  const s = (what: string) => `${label}: ${what}`;
  const st = lineStats(m.lines);
  for (const line of m.lines) {
    const mid = line.left + line.width / 2;
    expect
      .soft(Math.abs(mid - m.columnCentre), s(`line centred: ${line.text} ${mid} vs ${m.columnCentre}`))
      .toBeLessThanOrEqual(4);
  }
  expect
    .soft(st.widths.length, s(`line count as on main (${st.widths.join(",")} vs ${main.join(",")})`))
    .toBe(main.length);
  for (const [i, w] of st.widths.entries())
    expect.soft(Math.abs(w - (main[i] ?? 0)), s(`line ${i} width ${w} as on main ${main[i]}`)).toBeLessThanOrEqual(2);
  const notch = Math.max(0, ...st.widths.slice(1).map((w, i) => w - st.widths[i]!));
  test.info().annotations.push({ type: "notch", description: `${label}: ${notch}px (main ${main.join(",")})` });
}

/** Manager decision 2 (and AC 2's means): the box is fitted to its widest line and starts on the left edge. */
function checkFitted(m: Measure, label: string) {
  expect
    .soft(Math.abs(m.boxWidth - widest(m)), `${label}: box ${m.boxWidth} fitted to the widest line ${widest(m)}`)
    .toBeLessThanOrEqual(2);
  expect
    .soft(Math.abs(m.boxLeft - edge(m)), `${label}: box left ${m.boxLeft} on the text edge ${edge(m)}`)
    .toBeLessThanOrEqual(2);
}

/** AC 6 / decision 1: the full column (max-w-card), not the caption width. */
function checkFullColumn(m: Measure, label: string) {
  expect.soft(m.maxWidth, `${label}: max-width is the card column`).toBe(m.cardMaxWidth);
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
      const shotName = (state: string) => `web-study-${state}-${size.width}-${scheme}`;

      test(`long_answer_${size.width}_${scheme}: spec 042 layouts`, async ({ page, browserName }) => {
        const user = await newUser();
        // Creation order = due order.
        await addNote(user, "basic", { front: "Platform repo?", back: B }, [{ prompt: ["front"] }]);
        await addNote(user, "basic", { front: leadingFront, back: B }, [{ prompt: ["front"] }]);
        await addNote(user, "basic", { front: "Config repo?", back: shortBack }, [{ prompt: ["front"] }]);
        await addNote(user, "person", { name: "Lise Moreau", description: P }, [{ prompt: ["name"] }]);
        await addNote(user, "person", { name: "Noa Lindqvist", description: shortP }, [{ prompt: ["name"] }]);
        await addNote(user, "person", { name: "Ines Varga", description: P }, [{ prompt: ["description"] }]);
        await addNote(user, "person", { photo: `${user.base}/icon.png`, name: "Theo Marchal", description: P }, [
          { prompt: ["name"] },
        ]);
        await signIn(page, user);
        await page.evaluate(() => document.fonts.ready);
        const metrics: Record<string, unknown> = {};
        const record = (state: string, m: Measure) => {
          metrics[state] = {
            lines: m.lines.map((l) => l.text),
            widths: lineStats(m.lines).widths,
            edge: edge(m),
            blockCentre: edge(m) + widest(m) / 2,
            columnCentre: m.columnCentre,
            box: [m.boxLeft, m.boxWidth],
            maxWidth: m.maxWidth,
          };
        };
        const front = page.getByTestId("study.front");
        const back = page.getByTestId("study.back");
        const reveal = async () => {
          await page.keyboard.press("Space");
          await expect(back.first()).toBeVisible();
          await page.waitForTimeout(400); // fade-in and the ResizeObserver fit
        };

        // B: centred question, long answer.
        await expect(front).toHaveText("Platform repo?");
        await reveal();
        await shot(page, browserName, shotName("basic-long-answer"));
        let m = await measure(back);
        record("B", m);
        const q = await textLines(front);
        expect.soft(q.length, "B: question one line").toBe(1);
        // AC 1 is at 390; wider, B may fit in 2 lines: then it is the 1–2 line case (AC 5: centred, as on main).
        if (size.width === 390 || m.lines.length >= 3) {
          checkEvenBlock(m, "B");
          checkFitted(m, "B");
        } else checkCentredAsMain(m, onMain[browserName]![size.width]!.B, "B (2 lines)");
        checkBreaks(m, B, "B");
        await page.keyboard.press("3");

        // Leading question: the answer shares its left edge (#16).
        await expect(front).toContainText("Which shared repository");
        await reveal();
        await shot(page, browserName, shotName("basic-leading-question"));
        m = await measure(back);
        record("leading", m);
        const ql = await textLines(front);
        record("leading-question", { ...m, lines: ql });
        expect.soft(ql.length, "leading fixture: question 3+ lines").toBeGreaterThanOrEqual(3);
        expect
          .soft(Math.abs(edge(m) - Math.min(...ql.map((l) => l.left))), "leading: answer left edge = question's")
          .toBeLessThanOrEqual(1);
        await page.keyboard.press("3");

        // Short answer: centred, balanced.
        await expect(front).toHaveText("Config repo?");
        await reveal();
        await shot(page, browserName, shotName("basic-short-answer"));
        m = await measure(back);
        record("short", m);
        checkCentredAsMain(m, onMain[browserName]![size.width]!.short, "short");
        await page.keyboard.press("3");

        // P: person, no photo, long description revealed.
        await expect(front).toHaveText("Lise Moreau");
        await reveal();
        await expect(page.getByTestId("study.photo")).toHaveCount(0);
        const desc = back.filter({ hasText: "PRX (radio side)" });
        await shot(page, browserName, shotName("person-nophoto-description-long"));
        m = await measure(desc);
        record("P", m);
        checkEvenBlock(m, "P");
        checkFitted(m, "P");
        checkFullColumn(m, "P");
        checkBreaks(m, P, "P");
        await page.keyboard.press("3");

        // Pshort: person, no photo, short description.
        await expect(front).toHaveText("Noa Lindqvist");
        await reveal();
        const shortDesc = back.filter({ hasText: shortP });
        await shot(page, browserName, shotName("person-nophoto-description-short"));
        m = await measure(shortDesc);
        record("Pshort", m);
        checkCentredBalanced(m, "Pshort");
        checkFullColumn(m, "Pshort");
        await page.keyboard.press("3");

        // Pq: the description is the prompt, no photo: full column, fitted, before and after reveal.
        await expect(front).toContainText("PRX (radio side)");
        await page.waitForTimeout(400);
        await shot(page, browserName, shotName("person-nophoto-description-prompt"));
        m = await measure(front);
        record("Pq", m);
        checkEvenBlock(m, "Pq");
        checkFitted(m, "Pq");
        checkFullColumn(m, "Pq");
        checkBreaks(m, P, "Pq");
        const beforeLines = m.lines.map((l) => l.text);
        await reveal();
        await shot(page, browserName, shotName("person-nophoto-description-prompt-revealed"));
        m = await measure(front);
        record("Pq-revealed", m);
        checkEvenBlock(m, "Pq revealed");
        checkFitted(m, "Pq revealed");
        checkFullColumn(m, "Pq revealed");
        expect
          .soft(
            m.lines.map((l) => l.text),
            "Pq: same lines after reveal",
          )
          .toEqual(beforeLines);
        await page.keyboard.press("3");

        // Photo: the caption, unchanged.
        await expect(front).toHaveText("Theo Marchal");
        await reveal();
        await expect(page.getByTestId("study.photo")).toBeVisible();
        const caption = back.filter({ hasText: "PRX (radio side)" });
        await shot(page, browserName, shotName("person-photo-description"));
        m = await measure(caption);
        record("photo", m);
        expect.soft(m.align, "photo: caption centred").toBe("center");
        expect.soft(m.maxWidth, "photo: caption width").toBe(m.captionMaxWidth);
        for (const line of m.lines) {
          const mid = line.left + line.width / 2;
          expect
            .soft(Math.abs(mid - m.columnCentre), `photo: caption line centred ${line.text}`)
            .toBeLessThanOrEqual(4);
        }
        const st = lineStats(m.lines);
        expect
          .soft(st.last, `photo: balanced, last ≥ 45 % (${st.widths.join(",")})`)
          .toBeGreaterThanOrEqual(0.45 * st.widest);
        checkBreaks(m, P, "photo");
        await page.keyboard.press("3");
        await expect(page.getByTestId("study.message")).toHaveText("All caught up");

        const shots = process.env.E2E_SHOTS;
        if (shots) {
          const dir = join(shots, "long-answer");
          mkdirSync(dir, { recursive: true });
          writeFileSync(join(dir, `${browserName}-${size.width}-${scheme}.json`), JSON.stringify(metrics, null, 2));
        }
      });
    });
  }
}
