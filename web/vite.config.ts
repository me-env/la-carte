import { svelte } from "@sveltejs/vite-plugin-svelte";
import tailwindcss from "@tailwindcss/vite";
import { svelteTesting } from "@testing-library/svelte/vite";
import type { Plugin } from "vite";
import { defineConfig } from "vitest/config";

// The API's built() serves /app only from a folder with index.html (docs/testing.md, web-render.sh --path '/app/render.html…').
const copyRenderToIndex: Plugin = {
  name: "copy-render-to-index",
  enforce: "post",
  generateBundle(_, bundle) {
    const render = bundle["render.html"];
    if (render?.type !== "asset") throw new Error("copy-render-to-index: render.html missing from the bundle");
    this.emitFile({ type: "asset", fileName: "index.html", source: render.source });
  },
};

// Spec 034 decision 2. `--mode render` builds the render harness (render.html) into dist-render/ instead: never in dist/.
export default defineConfig(({ mode }) => ({
  base: "/app/",
  plugins: [tailwindcss(), svelte(), svelteTesting(), ...(mode === "render" ? [copyRenderToIndex] : [])],
  build: {
    outDir: mode === "render" ? "dist-render" : "dist",
    assetsInlineLimit: 0,
    modulePreload: { polyfill: false },
    rollupOptions: { input: mode === "render" ? "render.html" : "index.html" },
  },
  test: {
    environment: "jsdom",
    include: ["tests/**/*.test.ts", "scripts/**/*.test.mjs"],
    setupFiles: ["tests/setup.ts"],
    // app.css as text for the fade-profile test (StudyPlaceCard.test.ts); every other CSS import stays empty.
    css: { include: [/app\.css\?raw$/] },
  },
}));
