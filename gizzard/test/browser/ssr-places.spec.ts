// Server rendering through `Gizzard.SSR` wherever an island can be, with the Node pool on the production build and
// with the Vite development server. Solid marks what it renders on the server with `_hk`, so a root without one
// was rendered by the browser.
import type { Page } from "@playwright/test";

import { expect, open, test } from "./fixtures";
import { connect, keep } from "./server-nodes";

const serverRendered = (page: Page, id: string) => page.locator(`#${id} [data-root] [_hk]`);

// Each with the count that the connected render gives.
const PLACES = [
  ["a LiveView", "/ssr/layouts", "in-view", "2"],
  ["a nested LiveView", "/ssr/layouts", "in-child", "2"],
  ["the app layout", "/ssr/layouts", "in-app-layout", "1"],
  ["the root layout", "/ssr/layouts", "in-root-layout", "1"],
  ["a controller's page", "/ssr/dead", "dead-counter", "1"],
] as const;

for (const [mode, query] of [
  ["the production build", "manual"],
  ["the development server", "dev=vite&manual"],
] as const) {
  for (const [place, path, id, connected] of PLACES) {
    test(`an island in ${place} hydrates and works before the join, on ${mode}`, async ({
      page,
    }) => {
      const kept = await keep(page, `#${id} [data-root] *`);
      await page.goto(`${path}?${query}`);
      await page.waitForFunction(() => window.islandsReady === true);

      await expect(page.locator(`#${id}[gz-ready] .count`)).toHaveText("1");
      const before = await kept();
      expect(before.server).toBeGreaterThan(0);
      expect(before.same).toBe(true);
      await expect(page.locator(`#${id} [data-root] > *`)).toHaveCount(1);
      await expect(serverRendered(page, id)).not.toHaveCount(0);
      await page.click(`#${id} button`);
      await expect(page.locator(`#${id} button`)).toHaveText("clicked 1");
      expect(await page.evaluate(() => window.liveSocket.isConnected())).toBe(false);

      await page.evaluate(() => window.connect?.());
      // A controller's page has no LiveView to join. LiveView mounts its hooks there without a socket.
      if (path !== "/ssr/dead") {
        await expect.poll(() => page.evaluate(() => window.liveSocket.isConnected())).toBe(true);
      }

      await expect(page.locator(`#${id} .count`)).toHaveText(connected);
      expect(await kept()).toEqual(before);
      await expect(page.locator(`#${id} button`)).toHaveText("clicked 1");
      await expect(page.locator("solid-island[ssr]")).toHaveCount(0);
    });
  }
}

for (const path of ["/ssr/layouts", "/ssr/nested", "/ssr/deferred"]) {
  test(`${path} hydrates under a Content-Security-Policy that allows only its nonce`, async ({
    page,
  }) => {
    const kept = await keep(page, "solid-island [data-root] *:not(script)");
    const response = await page.goto(`${path}?csp=strict&manual`);
    expect(response?.headers()["content-security-policy"]).toMatch(/^script-src 'nonce-[\w-]+'$/u);
    await page.waitForFunction(() => window.islandsReady === true);

    const before = await kept();
    expect(before.server).toBeGreaterThan(5);
    expect(before.same).toBe(true);
    await connect(page);
    expect(await kept()).toEqual(before);
  });
}

// With the nonce also in `<meta property="csp-nonce">`, which Vite reads for the tags that it adds itself.
test("islands that the browser renders work under that policy too", async ({ page }) => {
  await open(page, "/ssr/deferred?csp=strict&pool=stopped");

  await expect(page.locator("solid-island [data-root] [_hk]")).toHaveCount(0);
  await expect(page.locator("#lazy .part #slotted")).toHaveText("in the slot");
  await expect(page.locator("#item-10 .data")).toHaveText("data for ten");
});

// Each still gives a page that the browser renders and that works.
for (const [what, query] of [
  ["a component that throws on the server", "fail=throw"],
  ["a component that reads an event's reply while it renders", "fail=event"],
  ["a component whose data cannot be sent to the browser", "fail=data"],
  ["a stopped Node pool", "pool=stopped"],
  ["a bundle that fails at boot", "pool=broken"],
  ["a render over the time budget", "pool=tight&ms=1000"],
] as const) {
  test(`${what} still gives a working page`, async ({ page }) => {
    const response = await page.request.get(`/ssr/server-only?${query}`);
    expect(response.status()).toBe(200);
    // Only the island beside the throwing one was rendered; the others leave the page as it was.
    expect((await response.text()).includes("_$HY")).toBe(query.startsWith("fail="));

    await open(page, `/ssr/server-only?${query}`);

    await expect(serverRendered(page, "unruly")).toHaveCount(0);
    await expect(page.locator("#unruly .count")).toHaveText("2");
    await page.click("#unruly button");
    await expect(page.locator("#unruly button")).toHaveText("clicked 1");
    await expect(page.locator("#beside .count")).toHaveText("2");
    await expect(page.locator("solid-island[ssr]")).toHaveCount(0);
  });
}

// The id holds the `~` of the render id, which is a combinator in a CSS selector.
test("an id from createUniqueId is found by getElementById and with CSS.escape", async ({
  page,
}) => {
  await open(page, "/ssr/server-only");
  await expect(serverRendered(page, "unruly")).not.toHaveCount(0);

  const id = await page.locator("#unruly button").getAttribute("aria-describedby");
  const found = await page.evaluate(
    (given) => [
      document.getElementById(given)?.className,
      document.querySelector(`#${CSS.escape(given)}`)?.className,
    ],
    id ?? "",
  );

  expect(id).toMatch(/^unruly~\w+$/u);
  expect(found).toEqual(["count", "count"]);
});

test("live navigation renders in the browser", async ({ page }) => {
  await open(page, "/ssr/nav");
  await expect(serverRendered(page, "nav-counter")).not.toHaveCount(0);

  await page.click("#nav_bar .navigate");

  await expect(page.locator("#other-counter[gz-ready] .count")).toHaveText("2");
  await expect(serverRendered(page, "other-counter")).toHaveCount(0);
  await expect(page.locator("#other-counter [data-root] > *")).toHaveCount(1);
});

test("the page preloads the chunks of its islands", async ({ request }) => {
  const html = await (await request.get("/ssr")).text();
  const hrefs = Array.from(
    html.matchAll(/<link rel="modulepreload" href="([^"]+)" nonce="[\w-]+">/gu),
    (match) => match[1] ?? "",
  );

  for (const name of ["Counter", "Rows", "Slow"]) {
    const chunk = hrefs.find((href) => href.startsWith(`/assets/${name}-`));
    expect(chunk, name).toBeDefined();
    expect((await request.get(chunk ?? "")).status()).toBe(200);
  }
});

test("a late chunk leaves the server's HTML readable, and the island renders when it arrives", async ({
  page,
  problems,
}) => {
  problems.require(/GZ401: the chunk for counter took over 5000 ms/u);
  let release: (() => void) | undefined;
  const held = new Promise<void>((resolve) => {
    release = resolve;
  });
  await page.route("**/assets/Counter-*.js", async (route) => {
    await held;
    await route.continue();
  });
  const kept = await keep(page, "#counter [data-root] *");
  await page.goto("/ssr?manual", { waitUntil: "commit" });
  await page.waitForFunction(() => window.islandsReady === true, null, { timeout: 15_000 });

  await page.evaluate(() => window.connect?.());
  await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible();
  await expect(page.locator("#rows[gz-ready] li")).toHaveCount(3);
  await expect(page.locator("#counter:not([gz-ready]) .count")).toHaveText("1");
  expect((await kept()).same).toBe(true);

  release?.();

  await expect(page.locator("#counter[gz-ready] .count")).toHaveText("2");
  await expect(serverRendered(page, "counter")).toHaveCount(0);
  await expect(page.locator("#counter [data-root] > *")).toHaveCount(1);
});
