import { expect, test as base } from "@playwright/test";
import type { Page } from "@playwright/test";

// Each test fails on anything that the page logs as an error, such as a refusal of the policy or a `GZ` code.
export const test = base.extend<{ problems: Array<string> }>({
  problems: [
    async ({ page }, use) => {
      const problems: Array<string> = [];
      page.on("console", (message) => {
        if (message.type() === "error" || message.text().includes("gizzard GZ")) {
          problems.push(message.text());
        }
      });
      page.on("pageerror", (error) => problems.push(String(error)));
      await use(problems);
      expect(problems).toStrictEqual([]);
    },
    { auto: true },
  ],
});

export const visit = async (page: Page, path: string): Promise<void> => {
  await page.goto(path);
  await expect(page.locator(".badge", { hasText: "live" })).toBeVisible();
};
