// The order in which one event's push, its reply, a server push and the new props reach the page, with and
// without a locked `phx-change` form around the island. docs/design/phase-3-notes.md records the measurement.
import type { Page } from "@playwright/test";

import type { Mark } from "../support/assets/js/trace";
import { expect, open, test } from "./fixtures";

// Marks "unlocked" when LiveView takes the form's loading class away, which the syncing-changes guide says it
// keeps until it has acknowledged every event.
async function watchUnlock(page: Page) {
  await page.evaluate(() => {
    const around = document.querySelector("#around")!;
    let loading = false;
    new MutationObserver(() => {
      const now = around.classList.contains("phx-change-loading");
      if (loading && !now) {
        window.trace?.push({ what: "unlocked", at: performance.now() });
      }
      loading = now;
    }).observe(around, { attributeFilter: ["class"] });
  });
}

// Lets the island's event go while the server still works on it, and types in the form, which locks it.
async function lockWhileInFlight(page: Page) {
  await page.waitForTimeout(100);
  await page.locator("#native").pressSequentially("z");
  await expect(page.locator("#around.phx-change-loading")).toBeVisible();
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

const names = (marks: Array<Mark>) => marks.map(({ what }) => what);

// Loads the page, sends one event with `button` and returns the order of what followed.
async function record(page: Page, form: boolean, button: string): Promise<Array<string>> {
  await open(page, form ? "/order?form=1" : "/order");
  await page.evaluate(() => {
    window.trace = [];
  });
  await watchUnlock(page);

  await page.click(button);
  if (form) {
    await lockWhileInFlight(page);
  }

  const marks = await trace(page, form ? 5 : 4);
  await expect(page.locator("#order .count")).toHaveText("1");
  return names(marks);
}

for (const form of [false, true]) {
  const situation = form ? "under a locked form" : "without a lock";

  // Under a lock the reply and the server push overtake the props, which wait for the form's acknowledgement.
  // The props are applied before the loading class goes, which the runtime relies on.
  test(`LiveView's own order ${situation}`, async ({ page }) => {
    expect(await record(page, form, "#measure button")).toEqual(
      form
        ? ["push", "server push", "reply", "props 1", "unlocked"]
        : ["push", "props 1", "server push", "reply"],
    );
  });

  // An event's promise resolves after the props of its reply, also under a lock. A server push is not delayed.
  test(`an island's event ${situation}`, async ({ page }) => {
    expect(await record(page, form, "#order button")).toEqual(
      form
        ? ["island event", "island push 1", "props 1", "unlocked", "island reply 1"]
        : ["island event", "props 1", "island push 1", "island reply 1"],
    );
  });
}
