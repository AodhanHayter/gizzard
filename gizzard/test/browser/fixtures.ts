import { expect, test as base } from "@playwright/test";
import type { Page } from "@playwright/test";

interface Problems {
  /** A console error or warning that this test causes on purpose, and must see. */
  require: (pattern: RegExp) => void;
  /** One that may appear. */
  allow: (pattern: RegExp) => void;
}

/** Fails a test on any console error, console warning or uncaught error that the test did not name. */
export const test = base.extend<{ problems: Problems }>({
  problems: [
    async ({ page }, use) => {
      const seen: Array<string> = [];
      const required: Array<RegExp> = [];
      const allowed: Array<RegExp> = [];
      page.on("console", (message) => {
        if (message.type() === "error" || message.type() === "warning") {
          seen.push(message.text());
        }
      });
      page.on("pageerror", (error) => {
        seen.push(`uncaught: ${error.message}`);
      });

      await use({
        require: (pattern) => {
          required.push(pattern);
        },
        allow: (pattern) => {
          allowed.push(pattern);
        },
      });

      const known = [...required, ...allowed];
      expect(seen.filter((text) => !known.some((pattern) => pattern.test(text)))).toEqual([]);
      expect(required.filter((pattern) => !seen.some((text) => pattern.test(text)))).toEqual([]);
    },
    { auto: true },
  ],
});

export { expect };

/** Loads a page and waits until the LiveView has joined and every island has started. */
export async function open(page: Page, path: string): Promise<void> {
  await page.goto(path);
  await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible();
  await expect(page.locator("solid-island:not([gz-ready])")).toHaveCount(0);
}
