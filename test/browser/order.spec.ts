// The order in which one event's push, its reply, a server push and the new props reach the page: with nothing in
// the way, with a locked element around the island, and with a `patch` link followed in between.
// docs/design/phase-3-notes.md records the measurement.
import type { Page } from "@playwright/test";

import type { Mark } from "../support/assets/js/trace";
import { expect, open, test } from "./fixtures";

// What a test does while the island's event is unanswered.
type Hold = "change" | "submit" | "click" | "own-click" | "patch" | "back";

// Marks "unlocked" when LiveView takes the element's loading class away, which the syncing-changes guide says it
// keeps until it has acknowledged every event.
async function watchUnlock(page: Page) {
  await page.evaluate(() => {
    const around = document.querySelector("#around")!;
    let loading = false;
    new MutationObserver(() => {
      const now = /phx-(?:change|submit|click)-loading/u.test(around.className);
      if (loading && !now) {
        window.trace?.push({ what: "unlocked", at: performance.now() });
      }
      loading = now;
    }).observe(around, { attributeFilter: ["class"] });
  });
}

// Lets the island's event go while the server still works on it, and then does what holds the props back.
async function holdWhileInFlight(page: Page, hold: Hold) {
  // The click that sent the island's event has locked the element too.
  if (hold === "own-click") {
    await expect(page.locator("#around.phx-click-loading")).toBeVisible();
    return;
  }
  await page.waitForTimeout(100);
  if (hold === "patch") {
    await page.click("#patch", { noWaitAfter: true });
    return;
  }
  if (hold === "back") {
    await page.evaluate(() => {
      history.back();
    });
    return;
  }
  await (hold === "change"
    ? page.locator("#native").pressSequentially("z")
    : page.click("#lock", { noWaitAfter: true }));
  await expect(page.locator(`#around.phx-${hold}-loading`)).toBeVisible();
}

async function trace(page: Page, length: number): Promise<Array<Mark>> {
  await expect.poll(() => page.evaluate(() => window.trace?.length ?? 0)).toBe(length);
  const marks = await page.evaluate(() => window.trace ?? []);
  const from = marks[0]?.at ?? 0;
  const line = marks.map(({ what, at }) => `${what} +${Math.round(at - from)}ms`).join(", ");
  test.info().annotations.push({ type: "order", description: line });
  console.log(`${test.info().project.name} ${test.info().title}: ${line}`);
  return marks;
}

// The holds that mark the element around the island, and so end with "unlocked".
const LOCKS = new Set<Hold | undefined>(["change", "submit", "click", "own-click"]);

const names = (marks: Array<Mark>) => marks.map(({ what }) => what);

// Loads the page, sends one event with `button` and returns the order of what followed.
async function record(page: Page, button: string, hold?: Hold): Promise<Array<string>> {
  await open(page, hold === undefined ? "/order" : `/order?lock=${hold}`);
  if (hold === "back") {
    await page.click("#patch");
    await expect(page).toHaveURL(/tab=two$/u);
  }
  await page.evaluate(() => {
    window.trace = [];
  });
  await watchUnlock(page);

  await page.click(button);
  if (hold !== undefined) {
    await holdWhileInFlight(page, hold);
  }

  const marks = await trace(page, LOCKS.has(hold) ? 5 : 4);
  await expect(page.locator("#order .count")).toHaveText("1");
  return names(marks);
}

const situations = {
  change: "in a form locked by phx-change",
  click: "in an element locked by a phx-click with phx-disable-with",
  "own-click": "in an element that is locked by its own phx-click",
};

test("LiveView's own order without a lock", async ({ page }) => {
  expect(await record(page, "#measure button")).toEqual([
    "push",
    "props 1",
    "server push",
    "reply",
  ]);
});

test("an island's event without a lock", async ({ page }) => {
  expect(await record(page, "#order button")).toEqual([
    "island event",
    "props 1",
    "island push 1",
    "island reply 1",
  ]);
});

for (const lock of ["change", "click", "own-click"] as const) {
  // Under a lock the reply and the server push overtake the props, which wait for the element's acknowledgement.
  // The props are applied before the loading class goes, which the runtime relies on.
  test(`LiveView's own order ${situations[lock]}`, async ({ page }) => {
    expect(await record(page, "#measure button", lock)).toEqual([
      "push",
      "server push",
      "reply",
      "props 1",
      "unlocked",
    ]);
  });

  // An event's promise resolves after the props of its reply, also under a lock. A server push is not delayed.
  test(`an island's event ${situations[lock]}`, async ({ page }) => {
    expect(await record(page, "#order button", lock)).toEqual([
      "island event",
      "island push 1",
      "props 1",
      "unlocked",
      "island reply 1",
    ]);
  });
}

// LiveView writes the text of `phx-disable-with` over what is in the element, and the island goes with it.
test("an island's event resolves when phx-disable-with replaces the island", async ({ page }) => {
  await open(page, "/order?lock=disable-with");
  await page.evaluate(() => {
    window.trace = [];
  });

  await page.click("#order button");

  await expect(page.locator("#order")).toHaveCount(0);
  expect(names(await trace(page, 2))).toEqual(["island event", "island reply 1"]);
  // The patch that waited for the lock brings a new island.
  await expect(page.locator("#order[gz-ready] .count")).toHaveText("1");
});

// `phx-submit` marks its form as loading and does not lock it, so nothing is held back. An event's promise waits
// for the submit all the same.
test("LiveView's own order in a form that is submitting", async ({ page }) => {
  expect(await record(page, "#measure button", "submit")).toEqual([
    "push",
    "props 1",
    "server push",
    "reply",
    "unlocked",
  ]);
});

test("an island's event in a form that is submitting", async ({ page }) => {
  expect(await record(page, "#order button", "submit")).toEqual([
    "island event",
    "props 1",
    "island push 1",
    "unlocked",
    "island reply 1",
  ]);
});

// While a `patch` link is pending, LiveView keeps the props and the server's pushes back, and not the reply.
for (const [hold, situation] of [
  ["patch", "when a patch link is followed"],
  ["back", "when the browser goes back to another patch"],
] as const) {
  test(`LiveView's own order ${situation}`, async ({ page }) => {
    expect(await record(page, "#measure button", hold)).toEqual([
      "push",
      "reply",
      "props 1",
      "server push",
    ]);
  });

  test(`an island's event ${situation}`, async ({ page }) => {
    expect(await record(page, "#order button", hold)).toEqual([
      "island event",
      "props 1",
      "island push 1",
      "island reply 1",
    ]);
  });
}
