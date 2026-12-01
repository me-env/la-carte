import { defineConfig, devices } from "@playwright/test";

// Spec 034 E2E (owner: qa-validator). Run through scripts/web-e2e.sh, which builds the app, starts the APIs and sets
// E2E_BASE_URL, E2E_EMPTY_URL, E2E_DENIED_URL, E2E_TOKEN and E2E_SHOTS.
export default defineConfig({
  testDir: "e2e",
  timeout: 60_000,
  expect: { timeout: 10_000 },
  fullyParallel: true,
  workers: process.env.CI ? 2 : 4,
  retries: 0,
  forbidOnly: !!process.env.CI,
  reporter: [["list"], ["./e2e/results-reporter.ts"]],
  use: {
    baseURL: process.env.E2E_BASE_URL,
    testIdAttribute: "data-testid",
    trace: "retain-on-failure",
  },
  projects: [
    // channel "chromium": the full browser in new headless mode. The default headless shell never fires
    // requestAnimationFrame on this Mac (every click waited forever for "stable").
    { name: "chromium", use: { ...devices["Desktop Chrome"], channel: "chromium" } },
    { name: "webkit", use: { ...devices["Desktop Safari"] } },
  ],
});
