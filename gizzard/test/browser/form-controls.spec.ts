// What each kind of control is written, and what it sends when the user cannot change it or has typed no value yet,
// against an Ecto changeset and an AshPhoenix form.
import type { Page } from "@playwright/test";

import { control, oneRecord, push, saved, server, state } from "./checkout-page.js";
import { expect, open, test } from "./fixtures.js";

const idle = (page: Page) => expect(state(page)).toContainText("pending:false");
const size = (page: Page, option: string) =>
  page.locator(`solid-island [name="f[size]"][value="${option}"]`);

for (const source of ["ecto", "ash"]) {
  test.describe(`controls of a form of ${source}`, () => {
    const path = `/checkout?source=${source}`;

    test("a disabled control is left as it is, and sends nothing", async ({ page }) => {
      await open(page, path);
      await control(page, "express").check();
      await size(page, "m").check();
      await control(page, "tags][").selectOption(["a", "c"]);
      await idle(page);
      await page.locator("#submit").click();
      await expect.poll(async () => (await server(page)).saves.length).toBe(1);

      // The checkbox, the radio group and, through a `<fieldset>`, the multi-select.
      await page.locator("#lock").click();
      await control(page, "email").fill("next@b.c");
      await expect.poll(async () => (await server(page)).last.f?.email).toBe("next@b.c");
      await idle(page);
      await expect(control(page, "express")).toBeChecked();
      await expect(size(page, "m")).toBeChecked();
      await expect(control(page, "tags][")).toHaveValues(["a", "c"]);
      await page.locator("#submit").click();
      await expect.poll(async () => (await saved(page))?.email).toBe("next@b.c");
      expect(await saved(page)).toMatchObject({ express: true, size: "m", tags: ["a", "c"] });

      // It takes part again as soon as it can be changed.
      await page.locator("#lock").click();
      await control(page, "express").uncheck();
      await control(page, "tags][").selectOption([]);
      await idle(page);
      await page.locator("#submit").click();
      await expect.poll(async () => (await server(page)).saves.length).toBe(3);
      expect(await saved(page)).toMatchObject({ express: false, size: "m", tags: [] });
    });

    test("the choice that is disabled in a radio group stays chosen", async ({ page }) => {
      await open(page, path);
      await size(page, "m").check();
      await idle(page);
      await page.locator("#submit").click();
      await expect.poll(async () => (await saved(page))?.size).toBe("m");
      await page.locator("#lock-m").click();
      await control(page, "email").fill("next@b.c");
      await idle(page);
      await page.locator("#submit").click();
      await expect.poll(async () => (await saved(page))?.email).toBe("next@b.c");
      expect((await saved(page))?.size).toBe("m");
      await size(page, "s").check();
      await idle(page);
      await page.locator("#submit").click();
      await expect.poll(async () => (await saved(page))?.size).toBe("s");
    });

    test("text that is no number gives way to the server's value, and to a reset", async ({
      page,
    }) => {
      await open(page, path);
      const count = control(page, "count");
      const isValid = () => count.evaluate((input: HTMLInputElement) => input.validity.valid);
      await count.fill("");
      await idle(page);
      const typeBad = async () => {
        await count.focus();
        await page.keyboard.type("1e");
        expect(await isValid()).toBe(false);
      };
      await typeBad();
      // The change of another control carries the form, and its answer leaves the text alone.
      await control(page, "email").fill("next@b.c");
      await expect.poll(async () => (await server(page)).last.f?.email).toBe("next@b.c");
      await idle(page);
      expect(await isValid()).toBe(false);

      await push(page, "fill", { count: "5" });
      await expect(count).toHaveValue("5");
      expect(await isValid()).toBe(true);

      await count.fill("");
      await control(page, "email").focus();
      await idle(page);
      await expect.poll(async () => count.inputValue()).toBe("");
      await typeBad();
      await page.locator("#reset").click();
      expect(await isValid()).toBe(true);
      await page.locator("#submit").click();
      await expect.poll(async () => (await saved(page))?.email).toBe("next@b.c");
      expect((await saved(page))?.count).toBeNull();
    });

    test("a server-rendered multi-select shows what is chosen before any script runs", async ({
      page,
      browser,
      baseURL,
    }) => {
      await open(page, `${path}&${oneRecord()}`);
      await control(page, "tags][").selectOption(["a", "c"]);
      await control(page, "country").selectOption("ie");
      await idle(page);
      await page.locator("#submit").click();
      await expect.poll(async () => (await saved(page))?.tags).toEqual(["a", "c"]);

      const context = await browser.newContext({ javaScriptEnabled: false });
      const still = await context.newPage();
      await still.goto(`${baseURL ?? ""}/ssr${path}&${oneRecord()}`);
      await expect(control(still, "country")).toHaveValue("ie");
      await expect(control(still, "tags][")).toHaveValues(["a", "c"]);
      await context.close();
    });
  });
}
