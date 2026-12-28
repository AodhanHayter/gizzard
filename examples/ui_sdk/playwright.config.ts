import { defineConfig, devices } from "@playwright/test";

// Other ports than a development server, or the tests of `examples/demo`, take.
const port = 4770;
const vitePort = 5186;

export default defineConfig({
  testDir: "browser",
  outputDir: "../../tmp/playwright-ui-sdk",
  forbidOnly: Boolean(process.env["CI"]),
  reporter: "list",
  use: { baseURL: `http://localhost:${port}` },
  projects: [
    { name: "chromium", use: { ...devices["Desktop Chrome"] } },
    { name: "firefox", use: { ...devices["Desktop Firefox"] } },
    { name: "webkit", use: { ...devices["Desktop Safari"] } },
  ],
  webServer: {
    command: "mix phx.server",
    // Phoenix starts Vite after it listens. A page asked for before Vite listens is sent without server rendering.
    url: `http://localhost:${vitePort}/@vite/client`,
    env: {
      PORT: `${port}`,
      VITE_PORT: `${vitePort}`,
      MIX_ENV: "dev",
      GIZZARD_LIVE_VIEW: "",
      GIZZARD_DEPS: "",
    },
    reuseExistingServer: false,
    timeout: 120_000,
  },
});
