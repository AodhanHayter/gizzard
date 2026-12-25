// Solid's `action` and `createOptimisticStore` around an island's events, written as the README shows them. The
// list is watched for every state it passes through, so that a flicker back to the old one fails.
import type { Page } from "@playwright/test";

import { expect, open, test } from "./fixtures";

declare global {
  interface Window {
    /** The list as it read after each change to it, without repeats. */
    seen?: Array<string>;
  }
}

async function watch(page: Page) {
  await page.evaluate(() => {
    const list = document.querySelector("#todos ul")!;
    const read = () => Array.from(list.querySelectorAll("span"), (el) => el.textContent).join(",");
    window.seen = [read()];
    new MutationObserver(() => {
      if (read() !== window.seen?.at(-1)) {
        window.seen?.push(read());
      }
    }).observe(list, { subtree: true, childList: true, characterData: true });
  });
}

const seen = (page: Page) => page.evaluate(() => window.seen);
const titles = (page: Page) => page.locator("#todos li span");
const remove = (page: Page, title: string) =>
  page.locator("#todos li", { hasText: title }).locator("button").click();

async function add(page: Page, title: string) {
  await page.getByLabel("New todo").fill(title);
  await page.click("#todos .add");
}

// The event is out and the server is busy with it. Typing in the form then locks it until well after the reply.
async function lockWhileInFlight(page: Page) {
  await page.waitForTimeout(100);
  await page.locator("#native").pressSequentially("z");
  await expect(page.locator("#around.phx-change-loading")).toBeVisible();
}

// Every event has been answered and the form, if there is one, is unlocked.
async function settled(page: Page) {
  await expect(page.locator("#around.phx-change-loading")).toHaveCount(0);
  await expect(page.locator("#todos.phx-hook-loading")).toHaveCount(0);
}

for (const form of [false, true]) {
  const situation = form ? " inside a locked form" : "";
  const path = form ? "/todos?form=1" : "/todos";

  test(`an added row appears at once and is confirmed without a flicker${situation}`, async ({
    page,
  }) => {
    await open(page, path);
    await watch(page);

    await add(page, "Tea");
    // Before the server, which takes 300 ms, can have answered.
    await expect(titles(page)).toHaveText(["Milk", "Rent", "Tea"], { timeout: 200 });
    await expect(page.locator("#server")).toHaveText("Milk,Rent");
    if (form) {
      await lockWhileInFlight(page);
    }

    await expect(page.locator("#server")).toHaveText("Milk,Rent,Tea");
    await settled(page);
    await expect(titles(page)).toHaveText(["Milk", "Rent", "Tea"]);
    expect(await seen(page)).toEqual(["Milk,Rent", "Milk,Rent,Tea"]);
  });

  test(`a removed row goes at once and stays gone, without a flicker${situation}`, async ({
    page,
  }) => {
    await open(page, path);
    await watch(page);

    await remove(page, "Milk");
    await expect(titles(page)).toHaveText(["Rent"], { timeout: 200 });
    if (form) {
      await lockWhileInFlight(page);
    }

    await expect(page.locator("#server")).toHaveText("Rent");
    await settled(page);
    await expect(titles(page)).toHaveText(["Rent"]);
    expect(await seen(page)).toEqual(["Milk,Rent", "Rent"]);
  });

  test(`a change that the server refuses is undone${situation}`, async ({ page }) => {
    await open(page, path);
    await watch(page);

    await remove(page, "Rent");
    await expect(titles(page)).toHaveText(["Milk"], { timeout: 200 });
    if (form) {
      await lockWhileInFlight(page);
    }

    await expect(titles(page)).toHaveText(["Milk", "Rent"]);
    await settled(page);
    expect(await seen(page)).toEqual(["Milk,Rent", "Milk", "Milk,Rent"]);
  });
}

test("a change made while the socket is down is undone, and says so", async ({ page }) => {
  await open(page, "/todos");
  await page.evaluate(() => {
    window.liveSocket.disconnect();
  });
  await expect(page.locator("[data-phx-main].phx-connected")).toHaveCount(0);
  await watch(page);

  await remove(page, "Milk");

  await expect(page.getByRole("alert")).toHaveText("Not saved. Try again.");
  await expect(titles(page)).toHaveText(["Milk", "Rent"]);
  expect(await seen(page)).toEqual(["Milk,Rent", "Rent", "Milk,Rent"]);
});

test("a change that loses its connection on the way is undone, and says so", async ({ page }) => {
  await open(page, "/todos");

  await add(page, "Tea");
  await expect(titles(page)).toHaveText(["Milk", "Rent", "Tea"], { timeout: 200 });
  await page.evaluate(() => {
    window.liveSocket.disconnect();
  });

  await expect(page.getByRole("alert")).toBeVisible();
  await expect(titles(page)).toHaveText(["Milk", "Rent"]);
});
