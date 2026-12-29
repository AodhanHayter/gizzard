// A stream inside a `<form phx-change>` whose acknowledgement is delayed. While the form is locked the island
// keeps its rows. After the acknowledgement it equals the native stream in every case.
//
// LiveView 1.2 has a defect of its own here: for some operations its native stream ends up different from what the
// server intends, and the island mirrors it. phoenix_live_view pull request #4558 fixes it in 1.3. The cases that
// show it assert that the native stream is wrong on 1.2, so that they fail if a release of 1.2 fixes it, and that
// it is right on any later version.
import type { Page } from "@playwright/test";

import { expect, open, test } from "./fixtures";
import { expectSame, holdFormEvents, rejoin, rows, send } from "./stream-page";
import type { Op } from "./stream-page";

const insert = (id: number, options: Partial<Op> = {}): Op => ({ op: "insert", id, ...options });
const remove = (id: number): Op => ({ op: "delete", id });
const reset = (ids: Array<number>): Op => ({ op: "reset", ids });

interface Case {
  /** One render per entry, all while the form is locked. */
  renders: Array<Array<Op>>;
  /** LiveView 1.2's native stream ends up wrong. */
  defect?: true;
}

const cases: Record<string, Case> = {
  "an insert at the end": { renders: [[insert(4)]] },
  "an update, then another": {
    renders: [[insert(2, { text: "two" })], [insert(2, { text: "TWO" }), { op: "prop" }]],
  },
  "one delete": { renders: [[remove(2), { op: "prop" }]] },
  "a delete of every row": { renders: [[remove(1), remove(2), remove(3)]] },
  "a reset": { renders: [[reset([7, 8, 9]), { op: "prop" }]] },
  "a reset that keeps a row": { renders: [[reset([3, 1, 7]), { op: "prop" }]] },
  "an insert at the start": { renders: [[insert(4, { at: 0 })]], defect: true },
  "an insert at an index": { renders: [[insert(4, { at: 1 })]], defect: true },
  "an insert with a limit": { renders: [[insert(4, { at: 0, limit: 3 })]], defect: true },
  "an insert, then a delete": { renders: [[insert(4)], [remove(4)]], defect: true },
  "an insert, then a reset": { renders: [[insert(4)], [reset([7, 8])]], defect: true },
};

const hasDefect = async (page: Page) =>
  (await page.evaluate(() => window.liveSocket.version())).startsWith("1.2.");

for (const [name, { renders, defect }] of Object.entries(cases)) {
  test(`${name}, under a lock: the island equals the native stream`, async ({ page }) => {
    const form = await holdFormEvents(page);
    await open(page, "/streams?form=1");
    // A row that each case keeps, if it keeps any, with state of its own.
    await page.click("[data-dom=lines-3] button");
    const before = await rows(page);

    await form.lock();
    for (const ops of renders) {
      await send(page, ops);
    }
    // LiveView applies deletes and resets to the locked container at once. The island does not follow.
    expect((await rows(page)).island).toEqual(before.island);
    await form.release();

    await expect
      .poll(async () => {
        const { island, native } = await rows(page);
        return island.join() === native.join() ? "as the native stream" : { island, native };
      })
      .toBe("as the native stream");
    const { native, server } = await rows(page);
    if (defect && (await hasDefect(page))) {
      expect(
        native,
        "LiveView 1.2 fixed the locked-stream defect (phoenix_live_view#4558): delete this exception",
      ).not.toEqual(server);
    } else {
      expect(native).toEqual(server);
    }
    // The row is the same component, unless the case took it away.
    if (native.includes("3:Line 3")) {
      await expect(page.locator("[data-dom=lines-3] button")).toHaveText("1");
    }
  });
}

test("two changes of the form in flight", async ({ page }) => {
  const form = await holdFormEvents(page);
  await open(page, "/streams?form=1");

  await form.lock();
  await send(page, [insert(4)]);
  await form.lock();
  await send(page, [insert(5), { op: "prop" }]);
  await form.release();

  await expectSame(page, "both acknowledged");
});

// The documented workaround: the island is rendered through `<.portal>` to a target outside the form, so nothing
// about it is locked.
for (const [name, { renders }] of Object.entries(cases)) {
  test(`${name}, with the island outside the locked form, is right`, async ({ page }) => {
    const form = await holdFormEvents(page);
    await open(page, "/streams?form=1&out=1");
    await expect(page.locator("#outside #feed[gz-ready]")).toBeVisible();

    await form.lock();
    for (const ops of renders) {
      await send(page, ops);
      const { island, server } = await rows(page);
      expect(island).toEqual(server);
    }
    await form.release();

    const { island, server } = await rows(page);
    expect(island).toEqual(server);
  });
}

test("outside the form, a rejoin gives the island the new mount's rows", async ({ page }) => {
  await open(page, "/streams?form=1&out=1");
  await send(page, [insert(4)]);

  await rejoin(page);

  await expect(page.locator("#outside li")).toHaveCount(3);
  await expectSame(page, "rejoined");
});
