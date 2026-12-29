// What an island says to the server and hears from it. The ordering of replies, pushes and props is in
// order.spec.ts, and optimistic updates are in optimistic.spec.ts.
import type { Page } from "@playwright/test";

import { expect, open, test } from "./fixtures";

const panel = (page: Page, id: string) => ({
  host: page.locator(`#${id}`),
  qty: page.locator(`#${id} .qty`),
  said: page.locator(`#${id} .said`),
  status: page.locator(`#${id} .status`),
  notes: page.locator(`#${id} .notes li`),
  press: (button: string) => page.click(`#${id} .${button}`),
});

test("an event resolves with its typed reply, and the server's change is in the island", async ({
  page,
}) => {
  await open(page, "/panels");
  const a = panel(page, "a");

  await a.press("more");

  await expect(a.said).toHaveText("replied 2");
  await expect(a.qty).toHaveText("2");
  await expect(panel(page, "b").qty).toHaveText("1");
});

test("an event's name is read when it is called", async ({ page }) => {
  await open(page, "/panels");
  await page.click("#rewire");
  await expect(panel(page, "a").host).toHaveAttribute("data-e-set_qty", "set_b");

  await panel(page, "a").press("more");

  await expect(panel(page, "a").said).toHaveText("replied 2");
  await expect(panel(page, "b").qty).toHaveText("2");
  await expect(panel(page, "a").qty).toHaveText("1");
});

test("a push reaches the one island with that id", async ({ page }) => {
  await open(page, "/panels");

  await page.click("#push-a");
  await expect(panel(page, "a").notes).toHaveText(["for a"]);
  await page.click("#push-b");
  await expect(panel(page, "b").notes).toHaveText(["for b"]);

  await expect(panel(page, "a").notes).toHaveText(["for a"]);
  await expect(panel(page, "inner").notes).toHaveCount(0);
});

test("two subscriptions that share one handler each hear a push, until each is cleaned up", async ({
  page,
}) => {
  await open(page, "/panels");
  await page.click("#push-a");
  await expect(panel(page, "a").notes).toHaveText(["for a"]);
  expect(await page.evaluate(() => window.heard)).toEqual(["for a", "for a"]);

  await panel(page, "a").press("mute");
  await page.click("#push-a");

  await expect(panel(page, "a").notes).toHaveText(["for a", "for a"]);
  expect(await page.evaluate(() => window.heard)).toEqual(["for a", "for a", "for a"]);
});

test("an event whose reply removes its island still resolves", async ({ page }) => {
  await open(page, "/panels");
  await page.click("#rewire-b");
  await expect(panel(page, "b").host).toHaveAttribute("data-e-set_qty", "drop_b");

  await panel(page, "b").press("more");

  await expect(panel(page, "b").host).toHaveCount(0);
  await expect.poll(() => page.evaluate(() => window.replied)).toBe(2);
  expect(await page.evaluate(() => window.refused)).toBeUndefined();
});

test("an island in a LiveComponent with phx-target speaks to the component", async ({ page }) => {
  await open(page, "/panels");
  const inner = panel(page, "inner");

  await inner.press("more");

  await expect(inner.said).toHaveText("replied 2");
  await expect(inner.qty).toHaveText("2");
  // The LiveView would have noted an event that missed its target.
  await expect(page.locator("#got")).toHaveText("");
  await expect(panel(page, "a").qty).toHaveText("1");
});

test("an event that may be left out is a function only where it is wired", async ({ page }) => {
  await open(page, "/panels");

  await panel(page, "a").press("note");
  await panel(page, "b").press("note");

  await expect(page.locator("#got")).toHaveText("from b");
});

test("useLive() pushes to the LiveView and to one target, and runs JS commands", async ({
  page,
  problems,
}) => {
  // What LiveView says of a selector that matches nothing.
  problems.require(/nothing found matching the phx-target selector "#nothing"/u);
  await open(page, "/panels");
  const a = panel(page, "a");

  await a.press("ping");
  await expect(a.said).toHaveText('{"who":"live"}');
  await a.press("ping-component");
  await expect(a.said).toHaveText('{"who":"component"}');

  await a.press("ping-all");
  await expect(a.said).toHaveText(
    /^Error: gizzard GZ412: <\.panel id="a"> pushed "ping" to "solid-island", which matched 3 targets/u,
  );
  await a.press("ping-nothing");
  await expect(a.said).toHaveText(
    /^Error: gizzard GZ412: <\.panel id="a"> pushed "ping" to "#nothing", which matched 0 targets/u,
  );

  await a.press("js");
  await expect(a.host).toHaveClass(/touched/u);
});

test("a JS command prop runs, and what it did stays through a patch", async ({ page }) => {
  await open(page, "/panels");

  await panel(page, "b").press("toggle");
  await expect(page.locator("#flag")).not.toHaveClass(/flagged/u);
  await panel(page, "a").press("toggle");

  await expect(page.locator("#flag")).toHaveClass(/flagged/u);
  await page.click("#push-a");
  await expect(panel(page, "a").notes).toHaveCount(1);
  await expect(page.locator("#flag")).toHaveClass(/flagged/u);
});

test("an event called before the join is sent after it", async ({ page }) => {
  await page.goto("/panels?manual");
  const a = panel(page, "a");
  await expect(a.host).toHaveAttribute("gz-ready", "");

  await a.press("more");
  await expect(a.status).toHaveText("offline 0");
  await expect(a.said).toHaveText("");

  await page.evaluate(() => window.connect?.());

  await expect(a.said).toHaveText("replied 2");
  await expect(a.qty).toHaveText("2");
});

test("a JS command prop called before the join runs after it", async ({ page }) => {
  await page.goto("/panels?manual");
  const a = panel(page, "a");
  await expect(a.host).toHaveAttribute("gz-ready", "");

  await a.press("toggle");
  await expect(page.locator("#flag")).not.toHaveClass(/flagged/u);
  await page.evaluate(() => window.connect?.());

  await expect(a.status).toHaveText("online 0");
  await expect(page.locator("#flag")).toHaveClass(/flagged/u);
});

test("an event that waits for a join that never comes is refused after 30 seconds", async ({
  page,
}) => {
  await page.clock.install();
  await page.goto("/panels?manual");
  const a = panel(page, "a");
  await expect(a.host).toHaveAttribute("gz-ready", "");
  await a.press("more");

  await page.clock.fastForward(31_000);

  await expect(a.said).toHaveText(
    /^Error: gizzard GZ411: <\.panel id="a"> got no reply to "set_a": the LiveView did not join within 30 s\./u,
  );
});

test("an event of an island that is removed before the join is refused", async ({ page }) => {
  await page.goto("/panels?manual");
  await expect(panel(page, "a").host).toHaveAttribute("gz-ready", "");
  await panel(page, "a").press("more");

  await page.evaluate(() => {
    document.querySelector("#a")?.remove();
  });

  await expect
    .poll(() => page.evaluate(() => window.refused))
    .toBe(
      'Error: gizzard GZ413: <.panel id="a"> was removed from the page, so "set_a" was not pushed. Do not call an event after the island\'s cleanup has run.',
    );
});

test("an island that pushes receives what was sent before its component had loaded", async ({
  page,
}) => {
  // The join, and its push, come while the component's chunk is still on its way.
  await page.route(/\/assets\/Panel-[^/]*\.js$/u, async (route) => {
    await new Promise((resolve) => {
      setTimeout(resolve, 1000);
    });
    await route.continue();
  });
  // WebKit holds the load event for the chunk.
  await page.goto("/panels?greet=1", { waitUntil: "commit" });
  await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible();
  await expect(panel(page, "a").host).not.toHaveAttribute("gz-ready", "");

  await expect(panel(page, "a").notes).toHaveText(["mounted"]);
});

for (const [situation, path, id] of [
  ["a page without a LiveView", "/dead", "dead"],
  ["the root layout", "/rooted", "root"],
] as const) {
  test(`an island in ${situation} cannot push, and runs its commands`, async ({ page }) => {
    await page.goto(path);
    const island = panel(page, id);
    await expect(island.host).toHaveAttribute("gz-ready", "");
    await expect(island.status).toHaveText("offline 0");

    await island.press("more");

    await expect(island.said).toHaveText(
      `Error: gizzard GZ410: <.panel id="${id}"> is not inside a LiveView, so "set_a" cannot be pushed. Render it from a LiveView, or from a sticky one in the layout.`,
    );
    await expect(island.qty).toHaveText("1");
    if (id === "dead") {
      await island.press("toggle");
      await expect(page.locator("#flag")).toHaveClass(/flagged/u);
    }
  });
}

test("connected() follows the connection, and generation() counts the server's new processes", async ({
  page,
}) => {
  await open(page, "/panels");
  const a = panel(page, "a");
  await expect(a.status).toHaveText("online 0");
  const first = await page.locator("#pid").textContent();

  await page.evaluate(() => {
    window.liveSocket.disconnect();
  });
  await expect(a.status).toHaveText("offline 0");
  await page.evaluate(() => {
    window.liveSocket.connect();
  });
  await expect(a.status).toHaveText("online 1");
  await expect(page.locator("#pid")).not.toHaveText(first ?? "");
  // The island still hears its pushes, once each.
  await page.click("#push-a");
  await expect(a.notes).toHaveText(["for a"]);

  const second = await page.locator("#pid").textContent();
  await page.click("#crash");
  await expect(page.locator("#pid")).not.toHaveText(second ?? "", { timeout: 15_000 });
  await expect(a.status).toHaveText("online 2");
});

test("an event that crashes the LiveView is refused, and the island speaks to the new one", async ({
  page,
}) => {
  await open(page, "/panels");
  const a = panel(page, "a");

  await a.press("crash");

  await expect(a.said).toHaveText(
    /^Error: gizzard GZ411: <\.panel id="a"> got no reply to "crash": /u,
  );
  await expect(a.status).toHaveText("online 1", { timeout: 15_000 });
  await a.press("more");
  await expect(a.said).toHaveText("replied 2");
});

test("server-rendered islands that have events hydrate and use them", async ({ page }) => {
  await open(page, "/ssr/panels");

  await panel(page, "a").press("more");
  await panel(page, "a").press("toggle");

  await expect(panel(page, "a").said).toHaveText("replied 2");
  await expect(page.locator("#flag")).toHaveClass(/flagged/u);
});
