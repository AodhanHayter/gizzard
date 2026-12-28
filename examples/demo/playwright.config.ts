import { defineConfig, devices } from "@playwright/test";

// Other ports than a development server of this application takes.
const port = 4760;
const vitePort = 5176;

export default defineConfig({
  testDir: "browser",
  outputDir: "../../tmp/playwright-demo",
  forbidOnly: Boolean(process.env["CI"]),
  reporter: "list",
  use: { baseURL: `http://localhost:${port}` },
  projects: [{ name: "chromium", use: { ...devices["Desktop Chrome"] } }],
  webServer: {
    command: "mix phx.server",
    // Phoenix starts Vite after it listens. A page asked for before Vite listens is sent without server rendering.
    url: `http://localhost:${vitePort}/@vite/client`,
    env: {
      PORT: `${port}`,
      VITE_PORT: `${vitePort}`,
      MIX_ENV: "dev",
      DEMO_CROWD: "off",
      GIZZARD_LIVE_VIEW: "",
      GIZZARD_DEPS: "",
    },
    reuseExistingServer: false,
    timeout: 120_000,
  },
});
