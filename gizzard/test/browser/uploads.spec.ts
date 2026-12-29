// `createUpload`: two upload fields of one form, one that waits for the submit and one that uploads at once, on the
// same page against an Ecto and an AshPhoenix form.
import type { Page } from "@playwright/test";

import { expect, open, test } from "./fixtures.js";

async function saves(page: Page): Promise<Array<{ files: Array<string> }>> {
  const value: unknown = JSON.parse((await page.locator("#server").textContent()) ?? "{}");
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- the test page wrote this text
  return (value as { saves: Array<{ files: Array<string> }> }).saves;
}

const file = (name: string, size: number, type = "text/plain") => ({
  name,
  mimeType: type,
  buffer: Buffer.alloc(size, "a"),
});

const entries = (page: Page, upload: string) => page.locator(`#${upload} li`);

async function pick(
  page: Page,
  upload: string,
  ...files: Array<ReturnType<typeof file>>
): Promise<void> {
  const chooser = page.waitForEvent("filechooser");
  await page.locator(`#${upload} .pick`).click();
  await (await chooser).setFiles(files);
}

async function drop(page: Page, selector: string, name: string, type: string): Promise<void> {
  await page.locator(selector).evaluate(
    (target, dropped) => {
      const data = new DataTransfer();
      data.items.add(new File(["dropped"], dropped.name, { type: dropped.type }));
      for (const event of ["dragenter", "dragover", "drop"]) {
        target.dispatchEvent(
          new DragEvent(event, { bubbles: true, cancelable: true, dataTransfer: data }),
        );
      }
    },
    { name, type },
  );
}

for (const source of ["ecto", "ash"]) {
  test.describe(`uploads beside a form of ${source}`, () => {
    const path = `/checkout?source=${source}`;

    test("files are picked, dropped and added, and a submit consumes them", async ({ page }) => {
      await open(page, path);
      await pick(page, "photos", file("one.png", 10, "image/png"));
      await expect(entries(page, "photos")).toContainText(["one.png"]);
      // On an element inside the drop target.
      await drop(page, "#photos legend", "two.jpg", "image/jpeg");
      await expect(entries(page, "photos")).toContainText(["one.png", "two.jpg"]);
      await expect(entries(page, "photos").locator(".percent")).toHaveText(["0", "0"]);
      await page.locator("#docs .add").click();
      await expect(entries(page, "docs")).toContainText(["added.txt"]);

      await page.locator("#submit").click();
      // LiveView promises no order for what it consumes.
      await expect.poll(async () => (await saves(page)).at(-1)?.files).toHaveLength(3);
      expect((await saves(page)).at(-1)?.files).toEqual(
        expect.arrayContaining(["photos/one.png:10", "photos/two.jpg:7", "docs/added.txt:5"]),
      );
      await expect(entries(page, "photos")).toHaveCount(0);
      await expect(entries(page, "docs")).toHaveCount(0);
    });

    test("an auto upload reports its progress before the submit", async ({ page }) => {
      await open(page, path);
      await page.evaluate(() => window.liveSocket.enableLatencySim(100));
      await pick(page, "docs", file("big.txt", 200_000));
      const percent = entries(page, "docs").locator(".percent");
      await expect(percent).not.toHaveText("0");
      await expect(percent).not.toHaveText("100");
      await expect(percent).toHaveText("100", { timeout: 20_000 });
      await page.evaluate(() => window.liveSocket.disableLatencySim());
    });

    test("an entry that is too large or of the wrong type shows why, and can be cancelled", async ({
      page,
    }) => {
      await open(page, path);
      await pick(page, "photos", file("big.png", 200_000, "image/png"), file("no.txt", 3));
      await expect(entries(page, "photos").locator(".errors")).toHaveText([
        "too_large",
        "not_accepted",
      ]);
      await entries(page, "photos").first().getByRole("button").click();
      await expect(entries(page, "photos")).toHaveCount(1);
      await entries(page, "photos").first().getByRole("button").click();
      await expect(entries(page, "photos")).toHaveCount(0);
      await page.locator("#submit").click();
      await expect.poll(async () => (await saves(page)).at(-1)?.files).toEqual([]);
    });

    test("more files than the upload takes is an error of the upload", async ({ page }) => {
      await open(page, path);
      await pick(
        page,
        "photos",
        file("a.png", 1, "image/png"),
        file("b.png", 1, "image/png"),
        file("c.png", 1, "image/png"),
      );
      await expect(page.locator("#photos > .errors")).toHaveText("too_many_files");
    });

    test("an invalid form keeps the chosen files for the next submit", async ({ page }) => {
      await open(page, path);
      await pick(page, "photos", file("kept.png", 4, "image/png"));
      await page.locator('solid-island [name="f[email]"]').fill("nope");
      await page.locator("#submit").click();
      await expect(page.locator("#f_email_error")).toHaveText("must have an @");
      await expect(entries(page, "photos")).toContainText(["kept.png"]);
      await expect(page.locator("#state")).toContainText("pending:false");
      await page.locator('solid-island [name="f[email]"]').fill("a@b.c");
      await page.locator("#submit").click();
      await expect
        .poll(async () => (await saves(page)).at(-1)?.files)
        .toEqual(["photos/kept.png:4"]);
    });
  });
}
