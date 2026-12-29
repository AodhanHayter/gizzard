// What the server-rendered specs share: which of the server's nodes are still in the page, and connecting a page
// that waits with `?manual`.
import type { Page } from "@playwright/test";

import { expect } from "./fixtures";

declare global {
  interface Window {
    /** The server-rendered elements that a selector matched, taken before any module script ran. */
    serverNodes?: Map<string, Array<Element>>;
  }
}

/**
 * Takes the elements that `selector` matches before any module script runs. The function that it returns says how
 * many there were, and whether the page now has those and no others. Call it before `page.goto`.
 */
export async function keep(page: Page, selector: string) {
  await page.addInitScript((matching) => {
    // "interactive" comes after parsing and before the first module script.
    document.addEventListener("readystatechange", () => {
      if (document.readyState === "interactive") {
        window.serverNodes ??= new Map();
        window.serverNodes.set(matching, Array.from(document.querySelectorAll(matching)));
      }
    });
  }, selector);

  return () =>
    page.evaluate((matching) => {
      const server = window.serverNodes?.get(matching) ?? [];
      const now = Array.from(document.querySelectorAll(matching));
      return {
        server: server.length,
        same: now.length === server.length && now.every((node, index) => node === server[index]),
      };
    }, selector);
}

export async function connect(page: Page): Promise<void> {
  await page.evaluate(() => window.connect?.());
  await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible();
  await expect(page.locator("solid-island:not([gz-ready])")).toHaveCount(0);
}
