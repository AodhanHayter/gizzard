// The BEAM monitor. The canvases have no text, so these read the values beside them, which come from the same numbers.
import { expect } from "@playwright/test";
import type { Locator, Page } from "@playwright/test";

import { test, visit } from "./page";

const valueOf = (page: Page, name: string): Locator =>
  page.getByRole("region", { name }).locator("h2 b");
const numberOf = async (page: Page, name: string): Promise<number> =>
  Number((await valueOf(page, name).innerText()).replaceAll(",", ""));

/** Rests the mouse at a part of the width of the lines. */
const pointAt = async (page: Page, part: number): Promise<void> => {
  const box = await page.locator(".traces-area").boundingBox();
  if (!box) {
    throw new Error("The lines are not on the screen");
  }
  await page.mouse.move(box.x + box.width * part, box.y + 40);
};

/** Whoever ran a load before, in this run or one that is repeated. */
const whenIdle = async (page: Page): Promise<void> => {
  await expect(page.getByRole("button", { name: "Fill the schedulers" })).toBeEnabled({
    timeout: 10_000,
  });
};

test("10,000 processes show at once, and can be found again in the past", async ({ page }) => {
  await visit(page, "/beam");
  await whenIdle(page);
  await page.getByRole("button", { name: "400 ms" }).click();
  await page.getByRole("button", { name: "Start 10,000 processes" }).click();
  await expect(page.getByRole("button", { name: "Start 10,000 processes" })).toBeDisabled({
    timeout: 200,
  });
  await page.getByRole("button", { name: "None" }).click();

  await expect.poll(() => numberOf(page, "Processes")).toBeGreaterThan(9000);
  await whenIdle(page);
  await expect.poll(() => numberOf(page, "Processes")).toBeLessThan(5000);

  // Somewhere in the last 30 seconds it was high, and pointing there asks nobody.
  await page.getByRole("button", { name: "Pause" }).click();
  await expect(async () => {
    const found: Array<number> = [];
    for (let part = 0.6; part < 1; part += 0.02) {
      await pointAt(page, part);
      await page.waitForTimeout(40);
      found.push(await numberOf(page, "Processes"));
    }
    // Before the server started there is no number.
    expect(Math.max(...found.filter((value) => !Number.isNaN(value)))).toBeGreaterThan(9000);
  }).toPass();
});

test("what was measured before the visit is there, the list of processes is not", async ({
  page,
}) => {
  // The server has measured since it started, which a first test can be close to.
  await page.waitForTimeout(6500);
  await visit(page, "/beam");
  await expect(page.getByText("The busiest processes now")).toBeVisible();

  await page.getByRole("button", { name: "Pause" }).click();
  await pointAt(page, 0.82);
  await expect.poll(() => numberOf(page, "Processes")).toBeGreaterThan(10);
  await expect(page.getByText("The list of processes starts with your visit")).toBeVisible();

  await page.getByRole("button", { name: "Back to now" }).click();
  await page.mouse.move(2, 2);
  await expect(page.getByText("The busiest processes now")).toBeVisible();
});

test("the lines zoom with the wheel and the keyboard, and move with a drag", async ({ page }) => {
  await visit(page, "/beam");
  await pointAt(page, 0.5);
  await page.mouse.wheel(0, -500);
  await expect(page.getByText("30 s wide")).toHaveCount(0);

  await page.mouse.down();
  await pointAt(page, 0.9);
  await page.mouse.up();
  await expect(page.getByRole("button", { name: "Back to now" })).toBeVisible();
  await page.locator(".traces-area").press("End");
  await expect(page.getByRole("button", { name: "Pause" })).toBeVisible();
});

test("a process opens in LiveView's part, and the list sorts here", async ({ page }) => {
  await visit(page, "/beam");
  await page.getByRole("button", { name: "Memory", exact: true }).click();
  await expect(page.getByRole("button", { name: "Memory", exact: true })).toHaveAttribute(
    "aria-pressed",
    "true",
  );
  await page.getByRole("button", { name: "Demo.Beam", exact: true }).click();
  await expect(page.locator(".process")).toContainText("Demo.Beam.init/1");
  await expect(page.locator(".process")).toContainText("Messages waiting");
});

test("the lines go on after a lost connection", async ({ page }) => {
  await visit(page, "/beam");
  await expect.poll(() => numberOf(page, "Processes")).toBeGreaterThan(10);
  await page.evaluate(() => window.liveSocket.disconnect());
  await expect(page.locator(".badge")).toHaveCount(0);
  await page.waitForTimeout(1500);
  await page.evaluate(() => window.liveSocket.connect());
  await expect(page.locator(".badge", { hasText: "live" })).toBeVisible();

  // The history that comes with the new connection fills the hole: every point has a value.
  await page.waitForTimeout(500);
  await page.getByRole("button", { name: "Pause" }).click();
  for (const part of [0.9, 0.93, 0.95, 0.97]) {
    await pointAt(page, part);
    await page.waitForTimeout(250);
    await expect(valueOf(page, "Processes")).not.toHaveText("–");
  }
});

test("the plain version draws on the server", async ({ page }) => {
  await visit(page, "/beam?version=liveview");
  const line = page.locator("#plain .trace path").first();
  const before = await line.getAttribute("d");
  await expect(line).not.toHaveAttribute("d", before ?? "");
  await page.getByRole("button", { name: "10 s" }).click();
  await expect(page.getByRole("button", { name: "10 s" })).toHaveClass(/btn-active/u);
});
