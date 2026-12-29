// Islands with a form in a LiveComponent, and several of them on one page: each form, its events and its upload
// belong to the LiveView or the component that the island is in.
import type { Page } from "@playwright/test";

import { expect, open, test } from "./fixtures.js";

interface Server {
  changes: number;
  saves: Array<{
    email: string;
    names: Array<string | null>;
    password_length: number;
    files: Array<string>;
  }>;
}

async function server(page: Page, place: string): Promise<Server> {
  const value: unknown = JSON.parse((await page.locator(`#server-${place}`).textContent()) ?? "{}");
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- the test page wrote this text
  return value as Server;
}

const island = (page: Page, place: string) => page.locator(`#contact-${place}`);
const idle = (page: Page, place: string) =>
  expect(island(page, place).locator(".state")).toContainText("pending:false");

// A form of plain params, as LiveView documents for a search. The Ecto and Ash sources have the same hidden field in
// the checkout specs, which look for "SECRET" too.
test("an application's own hidden field of a map's form never reaches the browser", async ({
  page,
}) => {
  const response = await page.request.get("/ssr/map-form");
  const html = await response.text();
  expect(html).toContain('value="apple"');
  expect(html).not.toContain("SECRET");

  await open(page, "/map-form");
  await island(page, "map").locator(".email").fill("next@b.c");
  await expect.poll(async () => (await server(page, "map")).changes).toBe(1);
  await idle(page, "map");
  const hidden = page.locator('#contact-map input[type="hidden"][name="f[_persistent_id]"]');
  await expect(hidden).toHaveValue("7");
  expect(await page.content()).not.toContain("SECRET");
  await expect(page.locator('[name="f[token]"]')).toHaveCount(0);
  // What was submitted, too.
  await expect(page.locator("#server-map")).not.toContainText("token");
});

const places = ["page", "left", "right"];

for (const place of places) {
  const others = places.filter((other) => other !== place);

  test(`the form of ${place} sends its changes and its submit to its own owner`, async ({
    page,
  }) => {
    await open(page, "/form-places");
    const here = island(page, place);
    await expect(here.locator(".email")).toHaveValue(`${place}@b.c`);
    // What is typed elsewhere waits there, also when this form is submitted.
    for (const other of others) {
      await island(page, other).locator(".password").fill("elsewhere");
      await idle(page, other);
    }

    await here.locator(".email").fill("nope");
    await expect(here.locator(".errors")).toHaveText("must have an @");
    await here.locator(".add-line").click();
    await expect(here.locator(".name")).toHaveCount(2);
    await here.locator(".name").nth(1).fill("second");
    await here.locator(".password").fill("hunter2");
    await here.locator(".email").fill("ok@b.c");
    await idle(page, place);
    await here.locator(".submit").click();

    await expect.poll(async () => (await server(page, place)).saves.length).toBe(1);
    expect((await server(page, place)).saves).toEqual([
      {
        email: "ok@b.c",
        names: [`line of ${place}`, "second"],
        password_length: 7,
        files: [],
      },
    ]);
    await expect(here.locator(".password")).toHaveValue("");
    await expect(here.locator(".email")).toHaveValue(`${place}@b.c`);
    for (const other of others) {
      expect((await server(page, other)).saves).toEqual([]);
      await expect(island(page, other).locator(".email")).toHaveValue(`${other}@b.c`);
      await expect(island(page, other).locator(".password")).toHaveValue("elsewhere");
      await expect(island(page, other).locator(".name")).toHaveCount(1);
      await expect(island(page, other).locator(".errors")).toHaveText("");
    }
  });

  test(`files are picked, dropped and added to the upload of ${place}`, async ({ page }) => {
    await open(page, "/form-places");
    const here = island(page, place);
    const entries = here.locator(".entry");
    const chooser = page.waitForEvent("filechooser");
    await here.locator(".pick").click();
    await (
      await chooser
    ).setFiles([{ name: "picked.png", mimeType: "image/png", buffer: Buffer.from("abc") }]);
    await expect(entries).toHaveText(["picked.png"]);
    await here.locator(".add").click();
    await expect(entries).toHaveText(["picked.png", "added.png"]);
    await here.locator(".submit").click();
    await expect.poll(async () => (await server(page, place)).saves.length).toBe(1);
    const [save] = (await server(page, place)).saves;
    // LiveView promises no order for what it consumes.
    expect(save?.files).toHaveLength(2);
    expect(save?.files).toEqual(expect.arrayContaining(["added.png:5", "picked.png:3"]));
    await expect(entries).toHaveCount(0);

    await here.locator(".drop").evaluate((target) => {
      const data = new DataTransfer();
      data.items.add(new File(["dropped"], "dropped.png", { type: "image/png" }));
      for (const event of ["dragenter", "dragover", "drop"]) {
        target.dispatchEvent(
          new DragEvent(event, { bubbles: true, cancelable: true, dataTransfer: data }),
        );
      }
    });
    await expect(entries).toHaveText(["dropped.png"]);
    for (const other of others) {
      await expect(island(page, other).locator(".entry")).toHaveCount(0);
    }
  });
}
