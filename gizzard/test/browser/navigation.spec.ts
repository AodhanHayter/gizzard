// `Link` and `useLive().navigate` and `patch`: live navigation, with no page load.
import type { Page } from "@playwright/test";

import { expect, open, test } from "./fixtures";

declare global {
  interface Window {
    /** Set by a test. A page load would lose it. */
    sameDocument?: boolean;
  }
}

async function mark(page: Page) {
  await page.evaluate(() => {
    window.sameDocument = true;
  });
}

const sameDocument = (page: Page) => page.evaluate(() => window.sameDocument === true);
const cleanups = (page: Page) => page.evaluate(() => window.cleanups ?? []);

for (const path of ["/nav", "/ssr/nav"]) {
  test(`Link navigate goes to another LiveView without a page load, from ${path}`, async ({
    page,
  }) => {
    await open(page, path);
    await mark(page);
    await expect(page.locator("#nav-counter .count")).toHaveText("1");

    await page.click("#nav_bar .navigate");

    await expect(page.locator("#page")).toHaveText("other");
    await expect(page).toHaveURL(/\/nav\/other$/u);
    // The new page's islands are rendered by the browser and started.
    await expect(page.locator("#other-counter[gz-ready] .count")).toHaveText("2");
    // The old page's are stopped.
    await expect.poll(() => cleanups(page)).toEqual(["nav"]);
    await expect(page.locator("#nav_bar")).toHaveCount(0);
    expect(await sameDocument(page)).toBe(true);

    await page.goBack();

    await expect(page.locator("#page")).toHaveText("nav");
    await expect(page.locator("#nav_bar[gz-ready] .tab")).toHaveText("one");
    await expect(page.locator("#nav-counter[gz-ready] .count")).toHaveText("1");
    await expect.poll(() => cleanups(page)).toEqual(["nav", "other"]);
    expect(await sameDocument(page)).toBe(true);
  });
}

test("Link patch stays in the LiveView, and browser back undoes it", async ({ page }) => {
  await open(page, "/nav");
  await mark(page);
  const island = await page.locator("#nav_bar nav").elementHandle();

  await page.click("#nav_bar .patch");

  await expect(page.locator("#nav_bar .tab")).toHaveText("two");
  await expect(page).toHaveURL(/\/nav\?tab=two$/u);
  expect(await island?.evaluate((element) => element.isConnected)).toBe(true);
  expect(await cleanups(page)).toEqual([]);

  await page.goBack();
  await expect(page.locator("#nav_bar .tab")).toHaveText("one");
  expect(await sameDocument(page)).toBe(true);
});

test("replace takes the place of the history entry", async ({ page }) => {
  await open(page, "/nav");
  await mark(page);
  await page.click("#nav_bar .patch");
  await expect(page.locator("#nav_bar .tab")).toHaveText("two");

  await page.click("#nav_bar .replace");
  await expect(page.locator("#nav_bar .tab")).toHaveText("replaced");
  await page.goBack();

  await expect(page.locator("#nav_bar .tab")).toHaveText("one");
});

test("useLive().patch and navigate do the same", async ({ page }) => {
  await open(page, "/nav");
  await mark(page);

  await page.click("#nav_bar .patch-call");
  await expect(page.locator("#nav_bar .tab")).toHaveText("three");
  await page.click("#nav_bar .navigate-call");

  await expect(page.locator("#other-counter[gz-ready]")).toBeVisible();
  await expect.poll(() => cleanups(page)).toEqual(["nav"]);
  expect(await sameDocument(page)).toBe(true);
});

test("Link href is an ordinary link", async ({ page }) => {
  await open(page, "/nav");
  await mark(page);

  await page.click("#nav_bar .plain");

  await expect(page.locator("#count")).toHaveText("0");
  expect(await sameDocument(page)).toBe(false);
});
