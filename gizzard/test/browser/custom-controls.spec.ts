// Controls that are no native ones, such as those of a component library: as fields of `createForm`, and with
// `createControl` as one field of a form that HEEx renders.
import type { Page } from "@playwright/test";

import { control, error, line, push, saved, server, socket, state } from "./checkout-page.js";
import { expect, open, test } from "./fixtures.js";

const idle = (page: Page) => expect(state(page)).toContainText("pending:false");
const radio = (page: Page, name: string) => page.getByRole("radio", { name, exact: true });
const toggle = (page: Page, name: string) => page.getByRole("button", { name, exact: true });
const stepper = (page: Page) => page.getByRole("spinbutton");

for (const source of ["ecto", "ash"]) {
  test.describe(`custom controls of a form of ${source}`, () => {
    const path = `/checkout?controls=custom&source=${source}`;

    test("a text, a boolean, a list and a field of a row are submitted", async ({ page }) => {
      await open(page, path);
      await radio(page, "m").click();
      await page.getByRole("switch").click();
      await toggle(page, "a").click();
      await toggle(page, "c").click();
      await expect(radio(page, "m")).toBeChecked();
      await expect(page.getByRole("switch")).toBeChecked();
      await expect(toggle(page, "c")).toHaveAttribute("aria-pressed", "true");
      await expect(state(page)).toContainText("dirty:true");
      await idle(page);
      await page.locator("#submit").click();
      await expect.poll(async () => (await server(page)).saves.length).toBe(1);
      expect(await saved(page)).toMatchObject({ size: "m", express: true, tags: ["a", "c"] });
      await expect(state(page)).toContainText("dirty:false");

      // Nothing chosen is sent too, and does not leave what was stored.
      await page.getByRole("switch").click();
      await toggle(page, "a").click();
      await toggle(page, "c").click();
      await idle(page);
      await page.locator("#submit").click();
      await expect.poll(async () => (await server(page)).saves.length).toBe(2);
      expect(await saved(page)).toMatchObject({ size: "m", express: false, tags: [] });
    });

    test("a choice is a change of its field, and the visible element says what is wrong", async ({
      page,
    }) => {
      await open(page, path);
      const count = stepper(page).first();
      await expect(count).toHaveText("1");
      await expect(count).toHaveAttribute("id", "f_count");
      await expect(count).not.toHaveAttribute("aria-invalid");
      await count.click();
      await expect(count).toHaveText("0");
      await expect.poll(async () => (await server(page)).last.target).toEqual(["f", "count"]);
      await expect(error(page, "count")).toHaveText(/^must be greater than/u);
      await expect(count).toHaveAttribute("aria-invalid", "true");
      await expect(count).toHaveAttribute("aria-describedby", "f_count_error");
    });

    test("the server's value replaces a choice, and a reset drops one", async ({ page }) => {
      await open(page, path);
      await radio(page, "m").click();
      await expect.poll(async () => (await server(page)).changes).toBe(1);
      await idle(page);
      await push(page, "fill", { size: "l" });
      await expect(radio(page, "l")).toBeChecked();
      await control(page, "email").fill("next@b.c");
      await expect.poll(async () => (await server(page)).last.f).toMatchObject({ size: "l" });
      await idle(page);

      await page.evaluate(() => {
        window.liveSocket.enableLatencySim(300);
      });
      await radio(page, "s").click();
      await page.locator("#reset").click();
      await expect(radio(page, "l")).toBeChecked();
    });

    test("a late reply never takes back a newer choice", async ({ page }) => {
      await open(page, path);
      await page.evaluate(() => {
        window.liveSocket.enableLatencySim(300);
      });
      await radio(page, "s").click();
      await page.waitForTimeout(150);
      await radio(page, "m").click();
      await page.waitForTimeout(250);
      await expect(radio(page, "m")).toBeChecked();
      await idle(page);
      await expect(radio(page, "m")).toBeChecked();
      expect((await server(page)).last.f).toMatchObject({ size: "m" });
    });

    test("a control that is hidden and shown again keeps the choice", async ({ page }) => {
      await open(page, path);
      await radio(page, "m").click();
      await idle(page);
      await page.locator("#show-size").click();
      await expect(radio(page, "m")).toHaveCount(0);
      await page.locator("#show-size").click();
      await expect(radio(page, "m")).toBeChecked();
      await page.locator("#submit").click();
      await expect.poll(async () => (await saved(page))?.size).toBe("m");
    });

    test("a server value replaces the text of an editor, except in the focused one", async ({
      page,
    }) => {
      await open(page, path);
      const editor = page.locator("#f_country [contenteditable]");
      const held = page.locator("#f_country + output");
      // Without anything typed, and with it.
      await editor.focus();
      await push(page, "fill", { country: "none", note: "one" });
      await expect
        .poll(async () => page.locator("solid-island").getAttribute("data-p-form"))
        .toContain("none");
      await expect(held).toHaveText("");
      await page.keyboard.type("Norway");
      await expect
        .poll(async () => (await server(page)).last.f)
        .toMatchObject({ country: "Norway" });
      await idle(page);
      await push(page, "fill", { country: "Server" });
      await expect
        .poll(async () => page.locator("solid-island").getAttribute("data-p-form"))
        .toContain("Server");
      await expect(held).toHaveText("Norway");

      await control(page, "email").focus();
      await push(page, "fill", { country: "Later" });
      await expect(held).toHaveText("Later");
    });

    test("a debounced control sends its last value once", async ({ page }) => {
      await open(page, path);
      await push(page, "fill", { count: "9" });
      const count = stepper(page).first();
      await expect(count).toHaveText("9");
      await count.click();
      await count.click();
      await count.click();
      await expect(count).toHaveText("6");
      await expect.poll(async () => (await server(page)).last.f).toMatchObject({ count: "6" });
      expect((await server(page)).changes).toBe(1);
    });
  });
}

test("a field of a row stays with its record", async ({ page }) => {
  await open(page, "/checkout?controls=custom&source=ecto");
  await line(page, 1).getByRole("spinbutton").click();
  await expect(line(page, 1).getByRole("spinbutton")).toHaveText("0");
  await idle(page);
  await page.locator("#insert").click();
  await expect(page.locator("fieldset.line")).toHaveCount(3);
  await expect(line(page, 1).locator(".name")).toHaveValue("apple");
  await expect(line(page, 1).getByRole("spinbutton")).toHaveText("1");
});

test("a rejoin recovers what was chosen", async ({ page }) => {
  await open(page, `/checkout?controls=custom&source=ecto&key=${test.info().testId}`);
  await radio(page, "m").click();
  await toggle(page, "b").click();
  await idle(page);
  await socket(page, "disconnect");
  await socket(page, "connect");
  // The new process has counted one change: the recovery.
  await expect.poll(async () => (await server(page)).changes).toBe(1);
  expect((await server(page)).last.f).toMatchObject({ size: "m", tags: ["", "b"] });
  await expect(radio(page, "m")).toBeChecked();
});

test("a field that was not used has no error, though it is invalid", async ({ page }) => {
  await open(page, "/checkout?controls=custom&source=ecto");
  await control(page, "email").fill("next@b.c");
  await expect.poll(async () => (await server(page)).last.f).toHaveProperty("_unused_size");
});

test("a choice without an element that carries it says so", async ({ page }) => {
  await open(page, "/checkout?controls=custom&source=ecto");
  await page.locator("#lost").click();
  await expect(page.locator("#failure")).toContainText("GZ419");
});

for (const path of ["/ssr/checkout?controls=custom&dev=vite", "/ssr/controls?dev=vite"]) {
  test(`custom controls hydrate without a warning on ${path}`, async ({ page }) => {
    await open(page, path);
    await expect(page.getByRole("radio").first()).toBeVisible();
    await page.getByRole("radio").nth(1).click();
    await expect(page.getByRole("radio").nth(1)).toBeChecked();
  });
}

interface Order {
  changed: { target: Array<string>; params: object } | null;
  saved: object | null;
  pid: string;
}

async function order(page: Page): Promise<Order> {
  const value: unknown = JSON.parse((await page.locator("#server").textContent()) ?? "{}");
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- the test page wrote this text
  return value as Order;
}

for (const path of ["/controls", "/ssr/controls"]) {
  test.describe(`an island as a field of a HEEx form on ${path}`, () => {
    test("a choice is a change of its field, and is submitted", async ({ page }) => {
      await open(page, path);
      await expect(radio(page, "red")).toBeChecked();
      await radio(page, "green").click();
      await expect
        .poll(async () => (await order(page)).changed)
        .toMatchObject({ target: ["o", "color"], params: { color: "green", tags: ["a"] } });
      await toggle(page, "b").click();
      await expect
        .poll(async () => (await order(page)).changed)
        .toMatchObject({ target: ["o", "tags"], params: { color: "green", tags: ["a", "b"] } });

      await page.locator("#save").click();
      await expect
        .poll(async () => (await order(page)).saved)
        .toMatchObject({ color: "green", tags: ["a", "b"] });
      // The server's new form shows.
      await expect(radio(page, "red")).toBeChecked();
      await expect(toggle(page, "b")).toHaveAttribute("aria-pressed", "false");
    });

    test("an empty list is sent as empty", async ({ page }) => {
      await open(page, path);
      await toggle(page, "a").click();
      await expect
        .poll(async () => (await order(page)).changed)
        .toMatchObject({ params: { tags: [""] } });
      await expect(toggle(page, "a")).toHaveAttribute("aria-pressed", "false");
    });

    test("what was not chosen in the island is submitted as the server gave it", async ({
      page,
    }) => {
      await open(page, path);
      await page.locator("#force").click();
      await expect(radio(page, "blue")).toBeChecked();
      await page.locator("#save").click();
      await expect
        .poll(async () => (await order(page)).saved)
        .toMatchObject({ color: "blue", tags: ["b", "c"] });
    });

    test("a late reply never takes back a newer choice", async ({ page }) => {
      await open(page, path);
      await page.evaluate(() => {
        window.liveSocket.enableLatencySim(300);
      });
      await radio(page, "green").click();
      await page.waitForTimeout(150);
      await radio(page, "blue").click();
      for (let look = 0; look < 10; look += 1) {
        await expect(radio(page, "blue")).toBeChecked();
        await page.waitForTimeout(80);
      }
      expect((await order(page)).changed).toMatchObject({ params: { color: "blue" } });
    });

    test("a rejoin recovers what was chosen", async ({ page }) => {
      await open(page, path);
      await radio(page, "green").click();
      await toggle(page, "c").click();
      await expect
        .poll(async () => (await order(page)).changed)
        .toMatchObject({ params: { color: "green", tags: ["a", "c"] } });
      const { pid } = await order(page);
      await socket(page, "disconnect");
      await socket(page, "connect");
      await expect.poll(async () => (await order(page)).pid).not.toBe(pid);
      await expect
        .poll(async () => (await order(page)).changed)
        .toMatchObject({ params: { color: "green", tags: ["a", "c"] } });
      await expect(radio(page, "green")).toBeChecked();
    });

    test("a carrier that is shown again has the value, and a choice without one says so", async ({
      page,
    }) => {
      await open(page, path);
      await toggle(page, "b").click();
      await page.locator("#carry").click();
      await toggle(page, "c").click();
      await expect(page.locator("#failure")).toContainText("GZ419");
      await expect(toggle(page, "c")).toHaveAttribute("aria-pressed", "false");
      await page.locator("#carry").click();
      await page.locator("#save").click();
      await expect.poll(async () => (await order(page)).saved).toMatchObject({ tags: ["a", "b"] });
    });

    test("a reset that is cancelled, or of another form, changes nothing", async ({ page }) => {
      await open(page, path);
      await page.evaluate(() => {
        window.liveSocket.enableLatencySim(1000);
        document.querySelector("#order")?.addEventListener("reset", (event) => {
          event.preventDefault();
        });
      });
      await radio(page, "green").click();
      await page.locator("#undo-another").click();
      await expect(radio(page, "green")).toBeChecked();
      await page.locator("#undo").click();
      await page.waitForTimeout(100);
      await expect(radio(page, "green")).toBeChecked();
    });

    test("a reset button shows and submits the server's value", async ({ page }) => {
      await open(page, path);
      await page.evaluate(() => {
        window.liveSocket.enableLatencySim(400);
      });
      await radio(page, "green").click();
      await page.locator("#undo").click();
      await expect(radio(page, "red")).toBeChecked();
      await expect
        .poll(async () => (await order(page)).changed)
        .toMatchObject({ params: { color: "red" } });
    });
  });
}
