// The two failures that have a message of their own. Neither may stop `liveSocket.connect()`.
import type { Page } from "@playwright/test";

import { expect, test } from "./fixtures";

// What a server built from newer declarations than the bundle would send: another digest on one island. It is
// written before the first module script runs, as if the server had sent it.
async function serveStale(page: Page): Promise<void> {
  await page.addInitScript(() => {
    document.addEventListener("readystatechange", () => {
      if (document.readyState === "interactive") {
        document.querySelector("#stale")?.setAttribute("data-schema", "0");
      }
    });
  });
}

for (const [rendering, path] of [
  ["client-rendered", "/stale"],
  ["server-rendered", "/ssr/stale"],
] as const) {
  test(`GZ403: a ${rendering} island from a stale bundle does not start`, async ({
    page,
    problems,
  }) => {
    const refusal =
      /gizzard GZ403: <counter id="stale"> was not started: the browser bundle was built from other declarations/u;
    problems.require(refusal);
    await serveStale(page);
    // The island is refused before the socket connects, so the join cannot bring the real digest first.
    const refused = page.waitForEvent("console", (message) => refusal.test(message.text()));
    await page.goto(`${path}?manual`);
    await refused;
    await page.evaluate(() => window.connect?.());
    await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible();
    await expect(page.locator("#fresh[gz-ready]")).toBeVisible();

    await page.click("#inc");

    await expect(page.locator("#fresh .count")).toHaveText("2");
    await expect(page.locator("#stale[gz-ready]")).toHaveCount(0);
    // The server's HTML stays readable where there is some.
    if (rendering === "server-rendered") {
      await expect(page.locator("#stale .count")).toHaveText("1");
    } else {
      await expect(page.locator("#stale [data-root]")).toBeEmpty();
    }
  });
}

test("GZ402: without the hydration script the islands render in the browser", async ({
  page,
  problems,
}) => {
  problems.require(/gizzard GZ402: the server rendered islands, but the hydration script did not/u);
  // The Content-Security-Policy that stops the script, as each browser reports it.
  problems.allow(/Content.Security.Policy|script-src/u);
  await page.goto("/ssr?csp=1");
  await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible();
  await expect(page.locator("solid-island[gz-ready]")).toHaveCount(3);

  await expect(page.locator("#counter .count")).toHaveText("2");
  await expect(page.locator("#rows li")).toHaveText(["item 1 1", "item 2 2", "item 3 3"]);
  await page.locator("#counter button").click();
  await expect(page.locator("#counter button")).toHaveText("clicked 1");
});
