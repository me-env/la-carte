import js from "@eslint/js";
import svelte from "eslint-plugin-svelte";
import globals from "globals";
import ts from "typescript-eslint";

export default ts.config(
  { ignores: ["dist", "dist-render", "node_modules", "scripts/fixtures"] },
  js.configs.recommended,
  ...ts.configs.recommended,
  ...svelte.configs.recommended,
  { languageOptions: { globals: { ...globals.browser, ...globals.node } } },
  {
    files: ["**/*.svelte", "**/*.svelte.ts"],
    languageOptions: { parserOptions: { parser: ts.parser } },
  },
  // Spec 034 decision 6: text reaches the page only through Svelte's escaping, never an HTML sink.
  { rules: { "svelte/no-at-html-tags": "error" } },
  {
    files: ["**/*.ts", "**/*.svelte"],
    rules: {
      "no-restricted-properties": [
        "error",
        ...["innerHTML", "outerHTML", "insertAdjacentHTML"].map((property) => ({
          property,
          message: "An HTML sink (spec 034 decision 6): set textContent or render through Svelte.",
        })),
        ...["write", "writeln"].map((property) => ({
          object: "document",
          property,
          message: "An HTML sink (spec 034 decision 6).",
        })),
      ],
    },
  },
);
