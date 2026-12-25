// Where LiveView could lose a slot: in a dialog that a Solid `<Portal>` puts outside the island, in an island that
// first appears inside a locked form, and on a page that is being left or whose nested LiveView is offline.
import type { Locator, Page } from "@playwright/test";

import { expect, open, test } from "./fixtures";
import { crash, holdFormEvents, rejoin, send } from "./stream-page";

declare global {
  interface Window {
    /** What was wrong with the slots in each frame that `watch` looked at. */
    lostSlots?: Array<string>;
  }
}

const set = (page: Page, values: Record<string, string | number | boolean>) =>
  send(page, [{ op: "set", set: values }]);

const dialog = (page: Page, id = "dialog") =>
  page.locator("[role=dialog]:not(solid-island *)", { has: page.locator(`#${id}-text`) });

const copies = (page: Page, id: string) => page.locator(`[id="${id}"]`).count();

async function expectPlaced(page: Page, prefix: string, text: string) {
  await expect(page.locator(`#${prefix}card article #${prefix}card-text`)).toHaveText(text);
  await expect(dialog(page, `${prefix}dialog`).locator(`#${prefix}dialog-text`)).toHaveText(text);
  expect(await copies(page, `${prefix}card-text`)).toBe(1);
  expect(await copies(page, `${prefix}dialog-text`)).toBe(1);
}

test("a slot in a dialog outside the island stays there when only its content changes", async ({
  page,
}) => {
  await open(page, "/slot-places");
  await expectPlaced(page, "", "text 0");
  const node = await page.locator("#dialog-text").elementHandle();
  await page.locator("#dialog-counter button").click();

  for (const value of ["text 1", "text 2"]) {
    await set(page, { text: value });
    await expectPlaced(page, "", value);
  }

  expect(await node?.evaluate((element) => element.isConnected)).toBe(true);
  await expect(page.locator("#dialog-counter button")).toHaveText("clicked 1");
  await page.click("#dialog-click");
  await expect(page.locator("#dialog-click")).toHaveText("clicked 1");
  await expect(page.locator("#truth")).toHaveAttribute("data-clicked", "1");
});

test("a dialog keeps its slot's nodes and focus while it is patched, closed and opened", async ({
  page,
}) => {
  await open(page, "/slot-places");
  await page.click("#dialog-input");
  await page.keyboard.type("ab");

  await set(page, { text: "text 1" });
  await expect(page.locator("#dialog-input")).toBeFocused();
  await expect(page.locator("#dialog-input")).toHaveValue("ab");

  await page.click("#dialog .toggle");
  await expect(page.locator("[role=dialog]")).toHaveCount(0);
  await expect(page.locator("#dialog-text")).toBeHidden();
  await set(page, { text: "text 2" });
  await page.click("#dialog .toggle");
  await expectPlaced(page, "", "text 2");
});

for (const [how, leave] of [
  ["a rejoin", rejoin],
  ["a crash", crash],
] as const) {
  test(`a dialog keeps its slot through ${how}`, async ({ page, problems }) => {
    problems.allow(/crash|failed|error/iu);
    await open(page, "/slot-places");
    await expectPlaced(page, "", "text 0");
    await page.locator("#dialog-counter button").click();

    await leave(page);
    await set(page, { text: "after" });

    await expectPlaced(page, "", "after");
    await expect(page.locator("#dialog-counter button")).toHaveText("clicked 1");
  });
}

test("islands whose ids read like another island's slot and stream take nothing from it", async ({
  page,
}) => {
  await open(page, "/slot-places?ids=1");
  await expect(page.locator("#feed li span")).toHaveText(["Line 1"]);
  await expect(page.locator("#feed-lines .count")).toHaveText("0");
  const namesake = page.locator("#card-footer article #namesake-text");
  await expect(namesake).toHaveText("namesake text 0");
  await expectPlaced(page, "", "text 0");

  await set(page, { text: "text 1", count: 3 });

  await expect(page.locator("#feed-lines .count")).toHaveText("3");
  await expect(namesake).toHaveText("namesake text 1");
  await expectPlaced(page, "", "text 1");
});

// What the render that shows the late island also does elsewhere on the page, while the form is still locked.
async function expectRestOfPage(page: Page) {
  await expect(page.locator("#bystander .count")).toHaveText("1");
  await expect(page.locator("#panel .notes li")).toHaveText(["revealed"]);
  await expect(page.locator("#late-bystander")).toHaveCount(1);
  await expect.poll(() => page.evaluate(() => window.hookLog)).toContain("mounted");
  await expect(page.locator("#late")).toHaveCount(0);
  expect(await copies(page, "late-text")).toBe(0);
}

async function expectLateIsland(page: Page) {
  await expect(page.locator("#late article #late-text")).toHaveText("text 0");
  expect(await copies(page, "late-text")).toBe(1);
  // One hook is outside the form. The one in the slot is mounted once it is there.
  const calls = await page.evaluate(() => window.hookLog ?? []);
  const count = (name: string) => calls.filter((call) => call === name).length;
  expect(count("mounted") - count("destroyed")).toBe(2);

  await page.click("#late-click");
  await expect(page.locator("#late-click")).toHaveText("clicked 1");
  await set(page, { text: "text 1" });
  await expect(page.locator("#late article #late-text")).toHaveText("text 1");
  await expect(page.locator("#card article #card-text")).toHaveText("text 1");
}

test("an island with a slot that the first of two keystrokes reveals does not stop the page", async ({
  page,
}) => {
  const form = await holdFormEvents(page);
  await open(page, "/slot-places");

  await page.locator("#typed").pressSequentially("a");
  await form.lock();

  await expectRestOfPage(page);
  await form.release();
  await expectLateIsland(page);
});

test("an island with a slot that the server adds to a locked form does not stop the page", async ({
  page,
}) => {
  const form = await holdFormEvents(page);
  await open(page, "/slot-places");
  await form.lock();

  await send(page, [{ op: "reveal" }]);

  await expectRestOfPage(page);
  await form.release();
  await expectLateIsland(page);
});

test("an event whose reply adds an island with a slot to a locked form is resolved", async ({
  page,
}) => {
  const form = await holdFormEvents(page);
  await open(page, "/slot-places");

  await page.click("#panel .more");
  await form.lock();

  await expect(page.locator("#panel .said")).toHaveText("replied 2");
  await expect(page.locator("#panel .qty")).toHaveText("2");
  await expectRestOfPage(page);
  await form.release();
  await expectLateIsland(page);
});

// Looks at every frame until `gone` leaves the page: whether each text is visible, in its place.
async function watch(page: Page, prefix: string, gone: Locator) {
  await gone.evaluate((marker, start) => {
    window.lostSlots = [];
    const places = [
      `#${start}card article #${start}card-text`,
      `[role=dialog] #${start}dialog-text`,
      `[role=dialog] #${start}dialog-counter .count`,
    ];
    const look = () => {
      if (!marker.isConnected) {
        return;
      }
      for (const place of places) {
        if (document.querySelector(place)?.checkVisibility() !== true) {
          window.lostSlots?.push(place);
        }
      }
      requestAnimationFrame(look);
    };
    requestAnimationFrame(look);
  }, prefix);
}

const lost = (page: Page) => page.evaluate(() => Array.from(new Set(window.lostSlots)));

test("slots stay on the page that a link leaves until the next page is there", async ({ page }) => {
  await open(page, "/slot-places");
  await expectPlaced(page, "", "text 0");
  await page.locator("#dialog-counter button").click();
  await page.locator("#card-counter button").click();
  await page.locator("#dialog-input").fill("typed");
  await watch(page, "", page.locator("#truth"));

  await page.click("#next");
  // The next page takes 800 ms to mount.
  await page.waitForTimeout(300);
  await expect(page.locator("#page")).toHaveText("first");
  expect(await lost(page)).toEqual([]);
  await expectPlaced(page, "", "text 0");
  await expect(page.locator("#dialog-counter button")).toHaveText("clicked 1");
  await expect(page.locator("#card-counter button")).toHaveText("clicked 1");
  await expect(page.locator("#dialog-input")).toHaveValue("typed");
  // No LiveView answers any more, as for the rest of the page, and nothing breaks.
  await page.click("#dialog-click");

  // The next page has the same islands, with the same ids.
  await expect(page.locator("#page")).toHaveText("second");
  expect(await lost(page)).toEqual([]);
  await expectPlaced(page, "", "text 0");
  await expect(page.locator("[role=dialog]")).toHaveCount(1);
  await expect(page.locator("#dialog-counter button")).toHaveText("clicked 0");
  // LiveView mounted the hooks on the nodes that are shown now, and not on those of the page that is gone.
  await expect(page.locator("#card-panel .status")).toHaveText("online 0");
  await expect(page.locator("#dialog-panel .status")).toHaveText("online 0");
  await set(page, { text: "text 1" });
  await expectPlaced(page, "", "text 1");
  await page.click("#dialog-click");
  await expect(page.locator("#dialog-click")).toHaveText("clicked 1");
});

for (const [what, leave, comeBack] of [
  [
    "the socket is down",
    (page: Page) =>
      page.evaluate(() => {
        window.liveSocket.disconnect();
      }),
    (page: Page) =>
      page.evaluate(() => {
        window.liveSocket.connect();
      }),
  ],
  ["its parent has crashed", crash, () => Promise.resolve()],
] as const) {
  test(`slots of a nested LiveView stay while ${what}`, async ({ page, problems }) => {
    problems.allow(/crash|failed|error/iu);
    await open(page, "/slot-places?nested=1");
    await expect(page.locator("#nested-live.phx-connected")).toBeVisible();
    await expectPlaced(page, "inner-", "inner");
    const pid = page.locator("#inner-pid");
    const first = await pid.textContent();
    const marker = await pid.elementHandle();
    await page.locator("#inner-dialog-counter button").click();
    await watch(page, "inner-", pid);

    await leave(page);
    if (await marker?.evaluate((element) => element.isConnected)) {
      await page.waitForTimeout(300);
      await expectPlaced(page, "inner-", "inner");
      await expect(page.locator("#inner-dialog-counter button")).toHaveText("clicked 1");
      await page.click("#inner-dialog-click");
    }
    await comeBack(page);

    await expect(pid).not.toHaveText(first ?? "", { timeout: 15_000 });
    expect(await lost(page)).toEqual([]);
    await expectPlaced(page, "inner-", "inner");
    await expect(page.locator("#inner-card-panel .status")).toHaveText("online 0");
    await expect(page.locator("#inner-dialog-panel .status")).toHaveText("online 0");
    await page.click("#inner-dialog-click");
    await expect(page.locator("#inner-dialog-click")).toHaveText("clicked 1");
    await expect(page.locator("#inner-card-click")).toHaveText("clicked 1");
    await expect(page.locator("[role=dialog]")).toHaveCount(2);
  });
}
