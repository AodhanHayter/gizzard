import { expect, test } from "@playwright/test";

test("a LiveView page loads and connects", async ({ page }) => {
  await page.goto("/basic");
  await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible();

  await page.click("#inc");

  await expect(page.locator("#count")).toHaveText("1");
});
