// How the stream tests drive `/streams` and read it: the island's rows, the native stream's and what the server
// intends.
import type { Page } from "@playwright/test";

import { expect } from "./fixtures";

export interface Op {
  op: "insert" | "delete" | "reset" | "prop" | "seed" | "crash" | "set" | "reveal" | "clear";
  /** The assigns that `set` sets, on `/slots` and `/slot-places`. */
  set?: Record<string, string | number | boolean>;
  id?: number;
  ids?: Array<number>;
  text?: string;
  at?: number;
  limit?: number;
  update_only?: boolean;
}

/** How many batches of ops the LiveView has applied and the page shows. */
async function renders(page: Page): Promise<number> {
  return Number(await page.locator("#truth").getAttribute("data-renders"));
}

// Sends the ops without waiting for them. They reach the LiveView from outside the page: an event of the page's
// own would unlock a locked form.
async function push(page: Page, ops: Array<Op>): Promise<void> {
  const topic = await page.locator("#truth").getAttribute("data-topic");
  await page.request.post(`/ops/${topic}`, { data: ops });
}

/** Has the server apply `ops` in one render, and waits until the page shows it. A lock does not hide that. */
export async function send(page: Page, ops: Array<Op>): Promise<void> {
  const before = await renders(page);
  await push(page, ops);
  await expect.poll(() => renders(page)).toBe(before + 1);
}

/** Makes the LiveView crash, and waits until a new one has mounted. */
export async function crash(page: Page): Promise<void> {
  const process = await page.locator("#truth").getAttribute("data-process");
  await push(page, [{ op: "crash" }]);
  await expect(page.locator("#truth")).not.toHaveAttribute("data-process", process ?? "");
  await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible();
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

export interface HeldForm {
  /** Types in the page's form, whose change event is kept back, so that the form stays locked. */
  lock: () => Promise<void>;
  /** Lets the held event go and waits for the unlock. */
  release: () => Promise<void>;
}

/** Call before the page is opened. */
export async function holdFormEvents(page: Page): Promise<HeldForm> {
  const held: Array<() => void> = [];
  let holding = false;
  await page.routeWebSocket(/\/live\/websocket/u, (socket) => {
    const server = socket.connectToServer();
    socket.onMessage((message) => {
      if (holding && String(message).includes('"type":"form"')) {
        held.push(() => {
          server.send(message);
        });
      } else {
        server.send(message);
      }
    });
    server.onMessage((message) => {
      socket.send(message);
    });
  });
  return {
    lock: async () => {
      holding = true;
      await page.locator("#typed").pressSequentially("x");
      await expect(page.locator("#form[data-phx-ref-lock]")).toHaveCount(1);
    },
    release: async () => {
      holding = false;
      for (const send of held.splice(0)) {
        send();
      }
      await expect(page.locator("[data-phx-ref-lock]")).toHaveCount(0);
    },
  };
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
