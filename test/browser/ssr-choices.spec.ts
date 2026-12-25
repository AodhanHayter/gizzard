// Two choices of the server render, each pinned by what a browser sees of it.
//
// What the plug takes from the page beyond the props: the rows of a stream and the content of a slot, also for an
// island that is itself inside a slot. And the renderer: `renderToStream`, awaited, so that what an island reads
// under `<Loading>` and its `lazy` components are in the HTML and are not fetched again.
import { expect, test } from "./fixtures";
import { connect, keep } from "./server-nodes";

declare global {
  interface Window {
    /** The label of each fetch that the browser made. */
    fetched?: Array<string>;
  }
}

test("islands in a slot are server-rendered, and hydrate with the server's nodes", async ({
  page,
}) => {
  const kept = await keep(page, "#outer [data-root] *");
  await page.goto("/ssr/nested?manual");
  await page.waitForFunction(() => window.islandsReady === true);

  await expect(page.locator("#outer-counter[gz-ready] .count")).toHaveText("1");
  await expect(page.locator("#outer-feed[gz-ready] li span")).toHaveText(["Line 1", "Line 2"]);
  const before = await kept();
  expect(before.server).toBeGreaterThan(10);
  expect(before.same).toBe(true);
  await page.click("#outer-counter button");
  await expect(page.locator("#outer-counter button")).toHaveText("clicked 1");
  expect(await page.evaluate(() => window.liveSocket.isConnected())).toBe(false);

  await connect(page);

  await expect(page.locator("#outer-counter .count")).toHaveText("2");
  await expect(page.locator("#outer-feed .v")).toHaveText("2");
  expect(await kept()).toEqual(before);
  await expect(page.locator("#outer-counter button")).toHaveText("clicked 1");
  await page.click("#inc");
  await expect(page.locator("#outer-counter .count")).toHaveText("3");
  await expect(page.locator("#outer-feed li span")).toHaveText(["Line 1", "Line 2", "Line 3"]);
  await expect(page.locator('[id="outer-counter"]')).toHaveCount(1);
});

test("async data and lazy parts are in the server's HTML, and hydrate without a fetch", async ({
  page,
  request,
}) => {
  const html = await (await request.get("/ssr/deferred")).text();
  expect(html).toContain("data for one");
  expect(html).toContain("data for ten");
  expect(html).toContain("lazy note");
  expect(html).not.toContain("waiting");

  // Without the inline scripts that carry the data, which hydration removes.
  const kept = await keep(page, "solid-island [data-root] *:not(script)");
  await page.goto("/ssr/deferred?manual");
  await page.waitForFunction(() => window.islandsReady === true);

  // Each island has its own data, although their ids read alike.
  await expect(page.locator("#item-1 .data")).toHaveText("data for one");
  await expect(page.locator("#item-10 .data")).toHaveText("data for ten");
  await expect(page.locator("#lazy .part #slotted")).toHaveText("in the slot");
  const before = await kept();
  expect(before.same).toBe(true);
  await page.click("#lazy .part button");
  await expect(page.locator("#lazy .part button")).toHaveText("lazy note 1");
  // Each island kept its own value, not only its own text.
  for (const [id, label] of [
    ["item-1", "one"],
    ["item-10", "ten"],
  ]) {
    await page.click(`#${id} button`);
    await expect(page.locator(`#${id} .data`)).toHaveText(`data for ${label} again`);
  }
  await expect(page.locator("#lazy .part #slotted")).toHaveText("in the slot");

  await connect(page);

  await expect(page.locator("#after .count")).toHaveText("2");
  expect(await kept()).toEqual(before);
  await expect(page.locator("#lazy .part #slotted")).toHaveText("in the slot");
  await expect(page.locator("#lazy .part button")).toHaveText("lazy note 1");
  expect(await page.evaluate(() => window.fetched)).toBeUndefined();
});

for (const path of ["/ssr/nested", "/ssr/deferred"]) {
  test(`${path} hydrates from the development server without a warning`, async ({ page }) => {
    const kept = await keep(page, "solid-island [data-root] *:not(script)");
    await page.goto(`${path}?dev=vite&manual`);
    await page.waitForFunction(() => window.islandsReady === true);
    const before = await kept();
    expect(before.server).toBeGreaterThan(5);
    expect(before.same).toBe(true);
    await connect(page);
    await expect(page.locator("solid-island[ssr]")).toHaveCount(0);
    expect(await kept()).toEqual(before);
  });
}
