// Streams and slots on a server-rendered page: the server's nodes survive hydration and the join, and what was
// done before the join stays. The HTML comes from the test SSR plug.
import type { Page } from "@playwright/test";

import { expect, open, test } from "./fixtures";
import { expectSame, send } from "./stream-page";

// Takes the elements that `selector` matches before any module script runs, and says which are still there.
async function keep(page: Page, selector: string) {
  await page.addInitScript((matching) => {
    document.addEventListener("readystatechange", () => {
      if (document.readyState === "interactive") {
        window.serverNodes = new Map([["kept", Array.from(document.querySelectorAll(matching))]]);
      }
    });
  }, selector);

  return () =>
    page.evaluate((matching) => {
      const server = window.serverNodes?.get("kept") ?? [];
      const now = Array.from(document.querySelectorAll(matching));
      return {
        server: server.length,
        same: now.length === server.length && now.every((node, index) => node === server[index]),
      };
    }, selector);
}

async function connect(page: Page) {
  await page.evaluate(() => window.connect?.());
  await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible();
  await expect(page.locator("solid-island:not([gz-ready])")).toHaveCount(0);
}

test("the server's rows survive hydration and the join, with what was done to them", async ({
  page,
}) => {
  const kept = await keep(page, "#feed [data-root] li, #feed [data-root] li *");
  await page.goto("/ssr/streams?manual");
  await page.waitForFunction(() => window.islandsReady === true);

  await expect(page.locator("#feed[gz-ready] li span")).toHaveText(["Line 1", "Line 2", "Line 3"]);
  expect(await kept()).toEqual({ server: 9, same: true });
  await page.click("[data-dom=lines-2] button");
  await expect(page.locator("[data-dom=lines-2] button")).toHaveText("1");
  expect(await page.evaluate(() => window.liveSocket.isConnected())).toBe(false);

  await connect(page);

  await expectSame(page, "joined");
  expect(await kept()).toEqual({ server: 9, same: true });
  await expect(page.locator("[data-dom=lines-2] button")).toHaveText("1");
  await send(page, [{ op: "insert", id: 4, at: 0 }]);
  await expectSame(page, "then an insert");
});

const SLOT_PARTS = "#card #body, #card #head, #card #text, #card #click, #card #hooked";

test("the server's slot content survives hydration and the join", async ({ page }) => {
  const kept = await keep(page, SLOT_PARTS);
  await page.goto("/ssr/slots?manual");
  await page.waitForFunction(() => window.islandsReady === true);

  // Hydrated: the slots are in their places before the socket connects.
  await expect(page.locator("#card[gz-ready] .children #body")).toHaveText("body 0");
  await expect(page.locator("#card[gz-ready] article #text")).toHaveText("footer 0");
  expect(await kept()).toEqual({ server: 5, same: true });
  await page.click("#card > [data-root] .rotate");

  await connect(page);

  await page.click("#card #click");
  await expect(page.locator("#card #click")).toHaveText("clicked 1");
  await send(page, [{ op: "set", set: { text: "after", hook: 1 } }]);
  await expect(page.locator("#card #text")).toHaveText("after");
  expect(await kept()).toEqual({ server: 5, same: true });
  // Still rotated: the component hydrated, and was not rendered again.
  await expect(page.locator("#card .footer > :last-child")).toHaveClass("before");
  expect(await page.evaluate(() => window.hookLog)).toEqual(["mounted", "updated"]);
});

// Solid's development build warns about a hydration mismatch and about a primitive used where it may not be,
// which the production build does not. The fixtures fail a test on any warning.
for (const path of ["/ssr/streams", "/ssr/slots", "/streams", "/slots"]) {
  test(`${path} runs on the development build without a warning`, async ({ page }) => {
    await open(page, `${path}?dev=1`);

    await send(
      page,
      path.endsWith("slots")
        ? [{ op: "set", set: { footer: false } }]
        : [{ op: "insert", id: 4, at: 0 }],
    );
    if (path.endsWith("slots")) {
      await send(page, [{ op: "set", set: { footer: true, text: "back" } }]);
      await page.click("#card > [data-root] .show");
      await page.click("#card > [data-root] .show");
      await expect(page.locator("#card article #text")).toHaveText("back");
    } else {
      await expectSame(page, "inserted");
    }
  });
}

// The island that the server did not render clones the slot's template, so that it shows before the join.
test("without server rendering, a slot shows the dead render's content before the join", async ({
  page,
}) => {
  await page.goto("/slots?manual");
  await page.waitForFunction(() => window.islandsReady === true);

  await expect(page.locator("#card[gz-ready] article #text")).toHaveText("footer 0");
  const node = await page.locator("#card #text").elementHandle();

  await connect(page);

  await send(page, [{ op: "set", set: { text: "after" } }]);
  await expect(page.locator("#card #text")).toHaveText("after");
  // LiveView adopted the copy.
  expect(await node?.evaluate((element) => element.isConnected)).toBe(true);
  await expect(page.locator('[id="text"]')).toHaveCount(1);
});
