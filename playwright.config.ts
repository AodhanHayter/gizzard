import { defineConfig, devices } from "@playwright/test";

const baseURL = "http://127.0.0.1:4747";

export default defineConfig({
  testDir: "test/browser",
  outputDir: "tmp/playwright",
  fullyParallel: true,
  forbidOnly: Boolean(process.env.CI),
  reporter: "list",
  use: { baseURL },
  projects: [
    { name: "chromium", use: { ...devices["Desktop Chrome"] } },
    { name: "firefox", use: { ...devices["Desktop Firefox"] } },
    { name: "webkit", use: { ...devices["Desktop Safari"] } },
  ],
  webServer: { command: "mix test.server", url: `${baseURL}/basic`, reuseExistingServer: false },
});
