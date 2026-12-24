import { expect, test } from "@playwright/test";

test("islands render from their attributes and follow a change", async ({ page }) => {
  const problems: Array<string> = [];
  page.on("console", (message) => {
    if (message.type() === "error" || message.type() === "warning") {
      problems.push(message.text());
    }
  });
  page.on("pageerror", (error) => problems.push(error.message));
  await page.goto("/probe");
  await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible();
  const named = page.locator("#named");
  await expect(named.locator("[data-testid=connected]")).toHaveText("online");

  await page.evaluate(() => {
    const button = document.querySelector("#op");
    button?.setAttribute("phx-value-ops", JSON.stringify([["set", "currency", "USD"]]));
    button?.dispatchEvent(new MouseEvent("click", { bubbles: true }));
  });

  await expect(named.locator("dd").first()).toHaveText("USD");
  await expect(page.locator("#spread dd").first()).toHaveText("USD");
  expect(problems).toEqual([]);
});
