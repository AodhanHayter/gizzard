// How the stream tests drive `/streams` and read it: the island's rows, the native stream's and what the server
// intends.
import type { Page } from "@playwright/test";

import { expect } from "./fixtures";

export interface Op {
  op: "insert" | "delete" | "reset" | "prop" | "seed" | "crash";
  id?: number;
  ids?: Array<number>;
  text?: string;
  at?: number;
  limit?: number;
  update_only?: boolean;
}

/** How many events the LiveView has applied and the page shows. */
async function renders(page: Page): Promise<number> {
  return Number(await page.locator("#truth").getAttribute("data-renders"));
}

// Sends the event without waiting for it.
async function push(page: Page, ops: Array<Op>): Promise<void> {
  await page.locator("#ops").evaluate((element: HTMLElement, value) => {
    window.liveSocket.execJS(
      element,
      JSON.stringify([["push", { event: "ops", value: { ops: value } }]]),
    );
  }, ops);
}

/** Has the server apply `ops` in one render, and waits until the page shows it. */
export async function send(page: Page, ops: Array<Op>): Promise<void> {
  const before = await renders(page);
  await push(page, ops);
  await expect.poll(() => renders(page)).toBe(before + 1);
}

/** Makes the LiveView crash, and waits until a new one has mounted. */
export async function crash(page: Page): Promise<void> {
  await push(page, [{ op: "crash" }]);
  await expect.poll(() => renders(page)).toBe(0);
}

/** Disconnects and joins again, to a new mount. */
export async function rejoin(page: Page): Promise<void> {
  await page.evaluate(() => {
    window.liveSocket.disconnect();
  });
  await expect(page.locator("[data-phx-main].phx-connected")).toHaveCount(0);
  await page.evaluate(() => {
    window.liveSocket.connect();
  });
  await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible();
}

export interface Rows {
  island: Array<string>;
  native: Array<string>;
  server: Array<string>;
}

export async function rows(page: Page, island = "feed"): Promise<Rows> {
  return page.evaluate((id) => {
    const islandRows = document.querySelectorAll<HTMLElement>(`#${id} li`);
    const nativeRows = document.querySelectorAll("#native > li");
    return {
      island: Array.from(
        islandRows,
        (row) =>
          `${row.dataset["dom"]?.replace("lines-", "")}:${row.querySelector("span")?.textContent}`,
      ),
      native: Array.from(
        nativeRows,
        (row) => `${row.id.replace("native-", "")}:${row.textContent}`,
      ),
      server: (document.querySelector<HTMLElement>("#truth")?.dataset["rows"] ?? "")
        .split("\n")
        .filter(Boolean),
    };
  }, island);
}

/** The island equals the native stream, which equals what the server intends. */
export async function expectSame(page: Page, step: string): Promise<void> {
  await expect
    .poll(async () => {
      const { island, native, server } = await rows(page);
      const compare = (list: Array<string>) =>
        list.join() === server.join() ? "as intended" : list;
      return { step, island: compare(island), native: compare(native) };
    })
    .toEqual({ step, island: "as intended", native: "as intended" });
}
