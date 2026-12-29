// Server-rendered islands: the server's nodes stay, the island works before the socket connects, and an island
// that waits for data does not disturb the next one.
import type { Page } from "@playwright/test";

import { expect, test } from "./fixtures";

declare global {
  interface Window {
    /** The server-rendered elements of each island, taken before any module script ran. */
    serverNodes?: Map<string, Array<Element>>;
  }
}

const rows = ["item 1 1", "item 2 2", "item 3 3"];

// Which of an island's server elements are still in the page, and how many elements are not the server's.
async function nodes(page: Page, island: string) {
  return page.evaluate((id) => {
    const server = window.serverNodes?.get(id) ?? [];
    const now = Array.from(document.querySelectorAll(`#${id} [data-root] *`));
    return {
      server: server.length,
      kept: server.filter((node) => node.isConnected).length,
      added: now.filter((node) => !server.includes(node)).length,
    };
  }, island);
}

async function expectServerNodes(page: Page) {
  for (const island of ["rows", "counter"]) {
    const { server, kept, added } = await nodes(page, island);
    expect(server, island).toBeGreaterThan(0);
    expect({ kept, added }, island).toEqual({ kept: server, added: 0 });
  }
}

// The island that waits for data comes before the ordinary ones.
for (const [build, query] of [
  ["the production build", "manual"],
  ["the development server", "dev=vite&manual"],
] as const) {
  test(`server-rendered islands hydrate before the join and keep the server's nodes, on ${build}`, async ({
    page,
  }) => {
    await hydrates(page, query);
  });
}

async function hydrates(page: Page, query: string) {
  await page.addInitScript(() => {
    // "interactive" comes after parsing and before the first module script.
    document.addEventListener("readystatechange", () => {
      if (document.readyState === "interactive") {
        window.serverNodes = new Map(
          Array.from(document.querySelectorAll("solid-island"), (host) => [
            host.id,
            Array.from(host.querySelectorAll("[data-root] *:not(script)")),
          ]),
        );
      }
    });
  });
  await page.goto(`/ssr?${query}`);
  await page.waitForFunction(() => window.islandsReady === true);

  await expect(page.locator("solid-island[gz-ready]")).toHaveCount(3);
  await expect(page.locator("solid-island[ssr]")).toHaveCount(0);
  await expectServerNodes(page);
  await expect(page.locator("#rows li")).toHaveText(rows);
  await expect(page.locator("#counter .count")).toHaveText("1");
  // The island that waits for its data gets it in the browser.
  await expect(page.locator("#slow .data")).toHaveText("data");

  // Interactive before the socket connects.
  await page.locator("#counter button").click();
  await expect(page.locator("#counter button")).toHaveText("clicked 1");
  expect(await page.evaluate(() => window.liveSocket.isConnected())).toBe(false);

  await page.evaluate(() => window.connect?.());
  await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible();
  // The connected render's value, which differs from the one the island hydrated with.
  await expect(page.locator("#counter .count")).toHaveText("2");

  await expectServerNodes(page);
  await expect(page.locator("#rows li")).toHaveText(rows);
  await expect(page.locator("#counter button")).toHaveText("clicked 1");
  await page.click("#inc");
  await expect(page.locator("#counter .count")).toHaveText("3");
}
