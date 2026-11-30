// The design rules of web-app.md §2, enforced (spec 034 decision 10). `npm run lint:design` after `vite build`:
//   1. no arbitrary values or variants: the built CSS has no escaped `\[` or `\(` (authoritative; `\(` is v4's
//      parenthesis form, `w-(--x)`); the sources are scanned for `-[` / `[&` / `-(` too, for a file and line;
//   3. in src/**/*.svelte: no <style>, style=, style:, @apply, max-*: variant, {@html}; text-accent only in Counter;
//   4. @apply only in app.css's @layer components.
// Rule 2 (no default palette) holds by the @theme resets. Each rule has a failing fixture in lint-design.test.mjs.
import { readdirSync, readFileSync } from "node:fs";
import { basename, join, relative } from "node:path";
import { fileURLToPath } from "node:url";

/** Problems in one built CSS file. */
export function lintBuiltCss(css, file) {
  return ["\\[", "\\("]
    .filter((escaped) => css.includes(escaped))
    .map((escaped) => `${file}: arbitrary value or variant in the built CSS (escaped "${escaped}")`);
}

const svelteRules = [
  [/<style[\s>]/, "a <style> block (use utilities; a missing value is a token in app.css)"],
  [/\sstyle\s*=/, "a style= attribute (CSP style-src 'self')"],
  [/\sstyle:[\w-]+/, "a style: directive (CSP style-src 'self')"],
  [/@apply\b/, "@apply outside app.css's @layer components"],
  [/(^|[\s"'`{[(,])max-[\w-]*:/, "a max-*: variant (mobile first: unprefixed = phone, then sm: md: lg:)"],
  [/\{@html\b/, "{@html} (text only through Svelte's escaping)"],
];

/** Problems in one source file under src/. */
export function lintSource(text, file) {
  const problems = [];
  const lines = text.split("\n");
  lines.forEach((line, index) => {
    const at = `${file}:${index + 1}`;
    if (/[\w:]-\[|\[&|[\w:]-\(/.test(line)) problems.push(`${at}: arbitrary value or variant ("-[", "[&" or "-(")`);
    if (file.endsWith(".svelte")) {
      for (const [pattern, message] of svelteRules) if (pattern.test(line)) problems.push(`${at}: ${message}`);
      if (/\btext-accent\b/.test(line) && basename(file) !== "Counter.svelte") {
        problems.push(`${at}: text-accent outside Counter.svelte (the accent rule)`);
      }
    } else if (!file.endsWith("app.css") && /@apply\b/.test(line)) {
      problems.push(`${at}: @apply outside app.css's @layer components`);
    }
  });
  if (file.endsWith("app.css")) problems.push(...lintAppCss(text, file));
  return problems;
}

/** app.css: @apply only inside `@layer components { … }`. */
function lintAppCss(text, file) {
  const problems = [];
  let depth = 0;
  let componentsDepth = -1;
  text.split("\n").forEach((line, index) => {
    if (/@layer\s+components\s*\{/.test(line) && componentsDepth < 0) componentsDepth = depth;
    if (/@apply\b/.test(line) && (componentsDepth < 0 || depth <= componentsDepth)) {
      problems.push(`${file}:${index + 1}: @apply outside @layer components`);
    }
    depth += (line.match(/\{/g) ?? []).length - (line.match(/\}/g) ?? []).length;
    if (componentsDepth >= 0 && depth <= componentsDepth) componentsDepth = -1;
  });
  return problems;
}

function files(dir, extensions) {
  return readdirSync(dir, { recursive: true, withFileTypes: true })
    .filter((entry) => entry.isFile() && extensions.some((ext) => entry.name.endsWith(ext)))
    .map((entry) => join(entry.parentPath, entry.name));
}

function main() {
  const root = fileURLToPath(new URL("..", import.meta.url));
  const problems = [];
  const css = files(join(root, "dist/assets"), [".css"]);
  if (css.length === 0) problems.push("dist/assets has no CSS: run `vite build` first");
  for (const file of css) problems.push(...lintBuiltCss(readFileSync(file, "utf8"), relative(root, file)));
  for (const file of files(join(root, "src"), [".svelte", ".ts", ".css"])) {
    problems.push(...lintSource(readFileSync(file, "utf8"), relative(root, file)));
  }
  if (problems.length > 0) {
    console.error(problems.join("\n"));
    console.error(`lint:design: ${problems.length} problem(s) (docs/design/web-app.md §2)`);
    process.exit(1);
  }
  console.log("lint:design: OK");
}

if (process.argv[1] === fileURLToPath(import.meta.url)) main();
