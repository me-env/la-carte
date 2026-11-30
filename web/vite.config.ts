import { svelte } from "@sveltejs/vite-plugin-svelte";
import tailwindcss from "@tailwindcss/vite";
import { svelteTesting } from "@testing-library/svelte/vite";
import { defineConfig } from "vitest/config";

// Spec 034 decision 2. `--mode render` builds the render harness (render.html) into dist-render/ instead: never in dist/.
export default defineConfig(({ mode }) => ({
  base: "/app/",
  plugins: [tailwindcss(), svelte(), svelteTesting()],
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
  },
}));
