// What a browser does with a module whose first request failed, which decides what the runtime does with an island
// whose chunk did not load: it imports the chunk once more, and then leaves the island as the server sent it.
import { expect as baseExpect, test as baseTest } from "@playwright/test";
import type { Page } from "@playwright/test";

import { expect, test } from "./fixtures";
import { connect, keep } from "./server-nodes";

// Serves modules from nowhere. The first request for `fails` is refused.
async function modules(page: Page, fails: string) {
  let refused = false;
  await page.route("**/from-nowhere/**", async (route) => {
    const name = new URL(route.request().url()).pathname.split("/").at(-1) ?? "";
    if (name === fails && !refused) {
      refused = true;
      await route.fulfill({ status: 503, body: "" });
      return;
    }
    const body =
      name === "parent.js"
        ? 'import dep from "./dep.js"; export default dep;'
        : 'export default "loaded";';
    await route.fulfill({ contentType: "text/javascript", body });
  });
  await page.goto("/basic");
}

const load = (page: Page, url: string) =>
  page.evaluate(async (specifier) => {
    try {
      const module: { default: string } = await import(specifier);
      return module.default;
    } catch {
      return "failed";
    }
  }, url);

baseTest("a second import of a module that failed asks for it again", async ({ page }) => {
  await modules(page, "a.js");

  baseExpect(await load(page, "/from-nowhere/a.js")).toBe("failed");
  baseExpect(await load(page, "/from-nowhere/a.js")).toBe("loaded");
});

// So a retry cannot promise anything: in WebKit a failed import that the chunk makes itself stays failed.
baseTest("a second import after one of its imports failed", async ({ page, browserName }) => {
  await modules(page, "dep.js");

  baseExpect(await load(page, "/from-nowhere/parent.js")).toBe("failed");
  baseExpect(await load(page, "/from-nowhere/parent.js")).toBe(
    browserName === "webkit" ? "failed" : "loaded",
  );
});

test("a chunk that fails once is loaded again, and its island hydrates", async ({
  page,
  problems,
}) => {
  problems.allow(/503|Failed to load resource|Loading failed for the module|preload/i);
  let requests = 0;
  // The first request is the preload link's, and the second the import's. The retry is what gets through.
  await page.route("**/assets/Counter-*.js", async (route) => {
    requests += 1;
    await (requests <= 2 ? route.fulfill({ status: 503, body: "" }) : route.continue());
  });
  const kept = await keep(page, "#counter [data-root] *");
  await page.goto("/ssr?manual");
  await page.waitForFunction(() => window.islandsReady === true);

  await expect(page.locator("#counter[gz-ready]")).toHaveCount(1);
  expect(requests).toBe(3);
  expect((await kept()).same).toBe(true);
  await connect(page);
  await expect(page.locator("#counter .count")).toHaveText("2");
});

test("a chunk that keeps failing leaves the server's HTML, and the other islands work", async ({
  page,
  problems,
}) => {
  problems.require(/GZ401: the chunk for counter did not load/);
  problems.require(/GZ404: <\.counter id="counter"> did not load/);
  problems.allow(/503|Failed to load resource|Loading failed for the module|preload/i);
  await page.route("**/assets/Counter-*.js", (route) => route.fulfill({ status: 503, body: "" }));
  // The host asks for the chunk again when it is upgraded.
  const given = page.waitForEvent("console", (message) => message.text().includes("GZ404"));
  await page.goto("/ssr?manual");
  await page.waitForFunction(() => window.islandsReady === true);

  await page.evaluate(() => window.connect?.());
  await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible();
  await expect(page.locator("#rows li")).toHaveCount(3);
  await expect(page.locator("#counter .count")).toHaveText("1");
  await expect(page.locator("#counter:not([gz-ready])")).toHaveCount(1);
  await expect(page.locator("#rows[gz-ready]")).toHaveCount(1);
  await given;
  await expect(page.locator("#counter .count")).toHaveText("1");
});
