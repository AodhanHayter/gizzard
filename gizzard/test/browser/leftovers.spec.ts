// What phase 2 left for a browser: an `{:async, _}` prop, and the diagnostics that only show on a page.
import { expect, open, test } from "./fixtures";

test("an {:async, _} prop follows assign_async, and a failure's reason stays on the server", async ({
  page,
}) => {
  const frames: Array<string> = [];
  page.on("websocket", (socket) => {
    socket.on("framereceived", ({ payload }) => frames.push(String(payload)));
  });

  await open(page, "/async");

  await expect(page.locator("#items .state")).toHaveText("done");
  await expect(page.locator("#items li")).toHaveText(["tea", "milk"]);
  await expect(page.locator("#broken .state")).toHaveText("failed");
  await expect(page.locator("#broken li")).toHaveCount(0);
  expect(await page.content()).not.toContain("SECRET");
  expect(frames.join("")).not.toContain("SECRET");
});

test("GZ401: a chunk that takes over 5 seconds does not keep the socket closed", async ({
  page,
  problems,
}) => {
  problems.require(/gizzard GZ401: the chunk for counter took over 5000 ms to load/u);
  await page.route(/\/assets\/Counter-[^/]*\.js$/u, async (route) => {
    await new Promise((resolve) => {
      setTimeout(resolve, 6000);
    });
    await route.continue();
  });

  // WebKit holds the load event for the chunk.
  await page.goto("/ssr", { waitUntil: "commit" });

  // The socket connects while the island is still as the server sent it.
  await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible({ timeout: 10_000 });
  await expect(page.locator("#counter[gz-ready]")).toHaveCount(0);
  await expect(page.locator("#counter .count")).toHaveText("1");
  // And renders, with the connected values, when the chunk arrives.
  await expect(page.locator("#counter[gz-ready] .count")).toHaveText("2");
});

test("GZ407: the development build warns of rows without their key", async ({ page, problems }) => {
  problems.require(
    /gizzard GZ407: rows of prop `items` of <\.keyless_rows id="keyless_rows"> have no "id" field/u,
  );
  await open(page, "/keyless?dev=1");

  await expect(page.locator("#keyless_rows li")).toHaveText(["tea 1"]);
});

test("GZ408: a startup that fails says so and does not stop the socket", async ({
  page,
  problems,
}) => {
  problems.require(/gizzard GZ408: could not start/u);
  // Something else on the page has taken the element's name.
  await page.addInitScript(() => {
    customElements.define("solid-island", class extends HTMLElement {});
  });

  await page.goto("/toggle");

  await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible();
});

test("GZ409: render() in the browser build is refused", async ({ page }) => {
  await open(page, "/toggle");

  const refusal = await page.evaluate(async () => {
    try {
      await window.renderIslands?.([]);
      return "rendered";
    } catch (error) {
      return String(error);
    }
  });

  expect(refusal).toBe(
    "Error: gizzard GZ409: render() runs only in the server bundle. Build it with the gizzard/vite plugin.",
  );
});
