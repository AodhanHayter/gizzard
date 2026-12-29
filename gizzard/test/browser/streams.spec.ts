// A `{:stream, _}` prop: after every stream operation the island shows the rows that a native stream on the same
// page shows, which are the rows that the server intends.
import type { Page } from "@playwright/test";

import { expect, open, test } from "./fixtures";
import { crash, expectSame, rejoin, rows, send } from "./stream-page";
import type { Op } from "./stream-page";

const insert = (id: number, options: Partial<Op> = {}): Op => ({ op: "insert", id, ...options });
const remove = (id: number): Op => ({ op: "delete", id });
const reset = (ids: Array<number>, options: Partial<Op> = {}): Op => ({
  op: "reset",
  ids,
  ...options,
});

// One render per step, each on top of the one before.
const scenarios: Record<string, Array<[string, Array<Op>]>> = {
  insert: [
    ["at the end", [insert(4)]],
    ["at the start", [insert(5, { at: 0 })]],
    ["at an index", [insert(6, { at: 2 })]],
  ],
  update: [
    ["of an existing row", [insert(2, { text: "two" })]],
    ["with at: 0, which does not move it", [insert(3, { text: "three", at: 0 })]],
    ["with the same content", [insert(3, { text: "three" })]],
  ],
  delete: [
    ["of a middle row", [remove(2)]],
    ["of the first row", [remove(1)]],
    ["of the last row left, with nothing else changing", [remove(3)]],
    ["then an insert", [insert(9)]],
  ],
  reset: [
    ["to a new list", [reset([7, 8, 9])]],
    ["to the same rows in a new order", [reset([9, 7, 8])]],
    ["to an overlapping list", [reset([8, 1, 9])]],
    ["to nothing, with nothing else changing", [reset([])]],
    ["then an insert", [insert(5)]],
  ],
  limit: [
    ["positive, inserting at the start", [insert(4, { at: 0, limit: 3 })]],
    ["negative, appending", [insert(5, { limit: -3 })]],
    ["positive, on a reset", [reset([1, 2, 3, 4], { limit: 2 })]],
    ["negative, on a reset", [reset([1, 2, 3, 4], { limit: -2 })]],
  ],
  update_only: [
    ["of an existing row", [insert(2, { text: "two", update_only: true })]],
    ["of a missing row", [insert(9, { update_only: true })]],
  ],
  "several operations in one render": [
    ["a delete and an insert of one row", [remove(1), insert(1)]],
    [
      "inserts at the start, an update and a delete",
      [insert(4, { at: 0 }), insert(5, { at: 0 }), insert(2, { text: "two" }), remove(3)],
    ],
  ],
};

for (const [name, steps] of Object.entries(scenarios)) {
  test(`${name}: the island equals the native stream after every step`, async ({ page }) => {
    await open(page, "/streams");
    await expectSame(page, "on load");

    for (const [step, ops] of steps) {
      await send(page, ops);
      await expectSame(page, step);
    }
  });
}

// LiveView applies the deletes of one render before its inserts, so this row stays in a native stream, against
// what the server intends. The island does what the native stream does.
test("an insert and a delete of one new row in one render leave it, as in a native stream", async ({
  page,
}) => {
  await open(page, "/streams");
  await send(page, [insert(8), remove(8)]);

  await expect(page.locator("#native li")).toHaveCount(4);
  const { island, native, server } = await rows(page);
  expect(server).toHaveLength(3);
  expect(island).toEqual(native);
});

const lines = (ids: Array<number>) => ids.map((id) => `lines-${id}=Line ${id}`).join("|");

// Every state that the island showed is one that the server had: a prop from one render never stands beside the
// rows of another.
test("a prop and a stream that change in one render arrive in one state", async ({ page }) => {
  await open(page, "/streams");
  await page.evaluate(() => {
    window.feedStates = [];
  });

  await send(page, [insert(4), { op: "prop" }]);
  await expectSame(page, "insert and prop");
  await send(page, [{ op: "prop" }, remove(1)]);
  await expectSame(page, "prop and delete");
  await send(page, [{ op: "prop" }, reset([])]);
  await expectSame(page, "prop and reset to nothing");

  expect(await page.evaluate(() => window.feedStates)).toEqual([
    `feed|1|${lines([1, 2, 3, 4])}`,
    `feed|2|${lines([2, 3, 4])}`,
    "feed|3",
  ]);
});

async function rowNodes(page: Page) {
  await page.evaluate(() => {
    const changes = { added: 0, removed: 0 };
    window.rowChanges = changes;
    new MutationObserver((records) => {
      for (const record of records) {
        changes.added += record.addedNodes.length;
        changes.removed += record.removedNodes.length;
      }
    }).observe(document.querySelector("#feed ul")!, { childList: true });
  });
}

declare global {
  interface Window {
    rowChanges?: { added: number; removed: number };
  }
}

test("one insert adds one row element, and a row keeps its state when another changes", async ({
  page,
}) => {
  await open(page, "/streams");
  await page.click("[data-dom=lines-3] button");
  await rowNodes(page);

  await send(page, [insert(4, { at: 0 })]);
  await expectSame(page, "insert");
  expect(await page.evaluate(() => window.rowChanges)).toEqual({ added: 1, removed: 0 });

  await send(page, [insert(2, { text: "two" })]);
  await expectSame(page, "update");
  expect(await page.evaluate(() => window.rowChanges)).toEqual({ added: 1, removed: 0 });
  await expect(page.locator("[data-dom=lines-3] button")).toHaveText("1");
});

let topics = 0;

// A topic of this test's own, whose rows it can change between two mounts.
const topic = (name: string) => `${name}-${Date.now()}-${++topics}`;

for (const [how, leave] of [
  ["a rejoin after a disconnect", rejoin],
  ["a crash and a remount", crash],
] as const) {
  test(`${how} gives the island the rows of the new mount`, async ({ page, problems }) => {
    problems.allow(/crash|failed|error/iu);
    await open(page, `/streams?t=${topic(how.replaceAll(" ", "-"))}`);
    await page.click("[data-dom=lines-2] button");

    for (const ids of [[2, 3, 4], [], [5]]) {
      await send(page, [{ op: "seed", ids }]);
      await leave(page);
      await expect(page.locator("#native li")).toHaveText(ids.map((id) => `Line ${id}`));
      await expectSame(page, `rows ${ids.join()}`);
    }
    await send(page, [insert(6, { at: 0 })]);
    await expectSame(page, "then an insert");
  });
}

test("a row keeps its state across a rejoin", async ({ page }) => {
  await open(page, "/streams");
  await page.click("[data-dom=lines-2] button");

  await rejoin(page);

  await expectSame(page, "rejoined");
  await expect(page.locator("[data-dom=lines-2] button")).toHaveText("1");
});

test("live navigation away and back gives the island the new mount's rows", async ({ page }) => {
  await open(page, "/streams");
  await send(page, [insert(4)]);

  await page.click("#away");
  await expect(page.locator("#gone")).toBeVisible();
  await page.click("#back");

  await expect(page.locator("#feed li")).toHaveCount(3);
  await expectSame(page, "back");
  await send(page, [insert(5, { at: 0 })]);
  await expectSame(page, "then an insert");
});
