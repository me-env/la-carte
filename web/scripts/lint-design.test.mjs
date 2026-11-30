// Every design rule must catch its fixture, so a broken check is noticed (spec 034 decision 10).
import { describe, expect, it } from "vitest";
import { lintBuiltCss, lintSource } from "./lint-design.mjs";

// Built with joins, so these strings never read as classes to anything scanning this file.
const open = "[";
const paren = "(";
const failing = {
  "an arbitrary value": ["src/components/A.svelte", `<div class="w-${open}37px]"></div>`],
  "an arbitrary variant": ["src/components/A.svelte", `<div class="${open}&>*]:p-4"></div>`],
  "a parenthesis value": ["src/components/A.svelte", `<div class="w-${paren}--x)"></div>`],
  "a parenthesis colour": ["src/components/A.svelte", `<div class="bg-${paren}--color-accent)"></div>`],
  "a parenthesis value with a type hint": ["src/components/A.svelte", `<div class="text-${paren}length:--x)"></div>`],
  "a parenthesis value behind a variant": ["src/components/A.svelte", `<div class="md:p-${paren}--x)"></div>`],
  "an arbitrary value in TypeScript": ["src/lib/a.ts", `const c = "bg-${open}#fff]";`],
  "a <style> block": ["src/components/A.svelte", "<style>\n  p { color: red; }\n</style>"],
  "a style= attribute": ["src/components/A.svelte", '<p style="color: red">x</p>'],
  "a style: directive": ["src/components/A.svelte", "<p style:color={c}>x</p>"],
  "@apply in a component": ["src/components/A.svelte", '<p class="x">{"@apply p-4"}</p>'],
  "a max-*: variant": ["src/components/A.svelte", '<p class="max-md:hidden">x</p>'],
  "{@html}": ["src/components/A.svelte", "<p>{@html text}</p>"],
  "text-accent outside Counter": ["src/components/Study.svelte", '<b class="text-accent">8</b>'],
  "@apply in a .css file": ["src/other.css", ".x { @apply p-4; }"],
  "@apply in app.css outside @layer components": ["src/app.css", "@layer base {\n  .x { @apply p-4; }\n}"],
};

describe("lint:design", () => {
  for (const [name, [file, text]] of Object.entries(failing)) {
    it(`fails on ${name}`, () => {
      expect(lintSource(text, file)).not.toEqual([]);
    });
  }

  it("fails on an escaped bracket in the built CSS, with the file", () => {
    expect(lintBuiltCss(".w-\\[37px\\]{width:37px}", "dist/assets/index.css")).toEqual([
      'dist/assets/index.css: arbitrary value or variant in the built CSS (escaped "\\[")',
    ]);
  });

  for (const css of [
    `.w-\\${paren}--x\\){}`,
    `.bg-\\${paren}--color-accent\\){}`,
    `.text-\\${paren}length\\:--x\\){}`,
  ]) {
    it(`fails on an escaped parenthesis in the built CSS: ${css}`, () => {
      expect(lintBuiltCss(css, "a.css")).toEqual([
        'a.css: arbitrary value or variant in the built CSS (escaped "\\(")',
      ]);
    });
  }

  it("gives the file and line of a source problem", () => {
    expect(lintSource(`<p>\n<div class="h-${open}3px]"></div>`, "src/A.svelte")).toEqual([
      'src/A.svelte:2: arbitrary value or variant ("-[", "[&" or "-(")',
    ]);
  });

  it("passes the allowed forms", () => {
    const ok = [
      '<b class="font-normal text-accent">8</b>',
      '<p class="max-w-measure md:max-h-sheet-max aria-pressed:bg-surface *:col-start-1">x</p>',
      "<script>const first = cards[0];</script>",
    ].join("\n");
    expect(lintSource(ok, "src/components/Counter.svelte")).toEqual([]);
    expect(lintSource("@layer components {\n  .b { @apply flex; }\n}", "src/app.css")).toEqual([]);
    expect(lintBuiltCss(".aria-pressed\\:bg-surface{}", "a.css")).toEqual([]);
  });
});
