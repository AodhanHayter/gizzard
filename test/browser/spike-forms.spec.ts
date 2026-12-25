// What the design of forms and uploads stands on, without any code of Gizzard: controls inside an ignored element,
// joined to a LiveView `<form>` outside it by their `form` attribute. See docs/design/phase-6-notes.md.
import type { Page } from "@playwright/test";

import { expect, open, test } from "./fixtures.js";

interface Params {
  _target?: Array<string>;
  f: Record<string, string | Array<string>>;
}
type Entry = ["change" | "submit", Params];

async function log(page: Page): Promise<Array<Entry>> {
  const value: unknown = JSON.parse((await page.locator("#log").textContent()) ?? "[]");
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- the spike page wrote this text
  return value as Array<Entry>;
}

const last = async (page: Page): Promise<Params | undefined> => (await log(page)).at(-1)?.[1];

const socket = (page: Page, call: "connect" | "disconnect") =>
  page.evaluate((method) => {
    window.liveSocket[method]();
  }, call);

/** Sets every kind of control, one after another, and returns what the server must receive. */
async function fillAll(page: Page, name: string): Promise<Record<string, string | Array<string>>> {
  await page.locator("#name").fill(name);
  await page.locator("#flag").check();
  await page.locator("#size-m").check();
  await page.locator("#country").selectOption("ie");
  await page.locator("#tags").selectOption(["a", "c"]);
  await page.locator("#note").fill("two\nlines");
  await page.locator("#count").fill("42");
  await page.locator("#due").fill("2026-03-04");
  await page.locator("#password").fill("hunter2");
  return {
    name,
    flag: "true",
    size: "m",
    country: "ie",
    tags: ["a", "c"],
    note: "two\nlines",
    count: "42",
    due: "2026-03-04",
    password: "hunter2",
  };
}

test.describe("external controls", () => {
  test("a change sends the whole form, its _target and what is unused", async ({ page }) => {
    await open(page, "/spike/controls");
    await page.locator("#name").pressSequentially("ab");
    await expect.poll(async () => (await last(page))?.f["name"]).toBe("ab");
    const params = await last(page);
    expect(params?._target).toEqual(["f", "name"]);
    expect(params?.f).toMatchObject({ other: "", _unused_other: "", _unused_country: "" });
    expect(params?.f).not.toHaveProperty("_unused_name");
  });

  test("phx-debounce on a control waits, and leaving the control sends at once", async ({
    page,
  }) => {
    await open(page, "/spike/controls");
    await page.locator("#slow").pressSequentially("abc", { delay: 20 });
    await page.waitForTimeout(200);
    expect(await log(page)).toEqual([]);
    await expect.poll(async () => (await last(page))?.f["slow"]).toBe("abc");
    expect(await log(page)).toHaveLength(1);

    await page.locator("#slow").pressSequentially("d");
    const before = Date.now();
    await page.locator("#other").focus();
    await expect.poll(async () => (await last(page))?.f["slow"]).toBe("abcd");
    expect(Date.now() - before).toBeLessThan(550);
  });

  test("checkboxes, radios, selects, textareas and other inputs send their values", async ({
    page,
  }) => {
    await open(page, "/spike/controls");
    const values = await fillAll(page, "all");
    await expect.poll(async () => (await last(page))?.f["password"]).toBe("hunter2");
    expect((await last(page))?.f).toMatchObject(values);

    await page.locator("#flag").uncheck();
    await expect.poll(async () => (await last(page))?.f).not.toHaveProperty("flag");
    await page.locator("#tags").selectOption([]);
    await expect.poll(async () => (await last(page))?.f).not.toHaveProperty("tags");
  });

  test("a control that the client adds takes part at once, and one that it removes does not", async ({
    page,
  }) => {
    await open(page, "/spike/controls");
    await page.locator("#add").click();
    await page.locator("#added").pressSequentially("x");
    await expect.poll(async () => (await last(page))?.f["added"]).toBe("x");
    await page.locator("#remove").click();
    await page.locator("#name").pressSequentially("y");
    await expect.poll(async () => (await last(page))?.f["name"]).toBe("y");
    expect((await last(page))?.f).not.toHaveProperty("added");
  });

  test("Enter in a text control submits, with everything marked as used", async ({ page }) => {
    await open(page, "/spike/controls");
    await page.locator("#name").fill("enter");
    await page.locator("#name").press("Enter");
    await expect.poll(async () => (await log(page)).at(-1)?.[0]).toBe("submit");
    const params = await last(page);
    expect(params?.f["name"]).toBe("enter");
    expect(Object.keys(params?.f ?? {}).filter((key) => key.startsWith("_unused_"))).toEqual([]);
  });

  test("a submit marks the form until the reply, and leaves the ignored controls alone", async ({
    page,
  }) => {
    await open(page, "/spike/controls");
    await page.locator("#submit").click();
    await expect(page.locator("#spike")).toHaveClass(/phx-submit-loading/u);
    // LiveView disables no control inside an ignored element, so the runtime has to.
    await expect(page.locator("#submit")).toBeEnabled();
    await expect(page.locator("#name")).toBeEditable();
    await expect(page.locator("#spike")).not.toHaveClass(/phx-submit-loading/u);
    expect((await log(page)).at(-1)?.[0]).toBe("submit");
  });

  test("a form that rejoins gets the values of the external controls back", async ({ page }) => {
    await open(page, "/spike/controls");
    const values = await fillAll(page, "before");
    await expect.poll(async () => (await last(page))?.f["password"]).toBe("hunter2");
    const mount = await page.locator("#mount").textContent();

    await socket(page, "disconnect");
    await page.locator("#name").fill("while away");
    await socket(page, "connect");

    await expect(page.locator("#mount")).not.toHaveText(mount ?? "");
    await expect.poll(async () => (await last(page))?.f["name"]).toBe("while away");
    const recovered = await log(page);
    expect(recovered).toHaveLength(1);
    expect(recovered[0]?.[1].f).toMatchObject({ ...values, name: "while away" });
    await expect(page.locator("#name")).toHaveValue("while away");
    await expect(page.locator("#tags")).toHaveValues(["a", "c"]);
    await expect(page.locator("#flag")).toBeChecked();
  });

  test("a LiveView that crashes gets the values back", async ({ page, problems }) => {
    problems.allow(/.*/u);
    await open(page, "/spike/controls");
    await page.locator("#name").fill("kept");
    await expect.poll(async () => (await last(page))?.f["name"]).toBe("kept");
    const mount = await page.locator("#mount").textContent();
    await page.locator("#crash").click();
    await expect(page.locator("#mount")).not.toHaveText(mount ?? "");
    await expect.poll(async () => (await last(page))?.f["name"]).toBe("kept");
  });
});

const server = (page: Page) => page.locator("#server");
const line = (page: Page, index: number) => page.locator("#rows p").nth(index);

for (const source of ["ecto", "ash"]) {
  test.describe(`nested lists of ${source}`, () => {
    test("rows are removed, moved and added by params from external controls", async ({ page }) => {
      await open(page, `/spike/nested?source=${source}`);
      await expect(server(page)).toHaveText("a,b,c");

      await line(page, 2).locator(".front").click();
      await expect(server(page)).toHaveText("c,a,b");

      await line(page, 1).locator(".remove").click();
      await expect(server(page)).toHaveText("c,b");

      await page.locator("#add").click();
      await expect(server(page)).toHaveText("c,b,");
      await line(page, 2).locator(".line").fill("d");
      await expect(server(page)).toHaveText("c,b,d");
    });

    test("a list whose rows are all removed stays empty", async ({ page }) => {
      await open(page, `/spike/nested?source=${source}`);
      for (const left of ["b,c", "c", ""]) {
        await line(page, 0).locator(".remove").click();
        await expect(server(page)).toHaveText(left);
      }
      await page.locator("#email").fill("c@d");
      await expect(page.locator("#params")).toContainText("c@d");
      await expect(server(page)).toHaveText("");
      await page.locator("#add").click();
      await expect(page.locator("#rows p")).toHaveCount(1);
    });
  });
}

// Why the hidden inputs of nested forms belong with the controls, not in the companion form.
test("hidden inputs inside the form fall behind the controls while a change is unanswered", async ({
  page,
}) => {
  await open(page, "/spike/nested?source=ecto&delay=600");
  await page.locator("#rows p").first().locator(".remove").click();
  await page.locator("#email").fill("c@d");
  await expect(page.locator("#server")).toHaveText("b,c");
  // The second change locks the form. What stands beside it already has row b first, the form still has row a.
  await expect(page.locator("#rows input[name='f[lines][0][id]']")).toHaveValue("2");
  await expect(page.locator("[data-companion]").first()).toHaveValue(
    /\["f\[lines\]\[0\]\[id\]", "1"\]/u,
  );
  await expect(page.locator("[data-companion]").first()).toHaveValue(
    /\["f\[lines\]\[0\]\[id\]", "2"\]/u,
  );
});

const text = (name: string, size = 10) => ({
  name,
  mimeType: "text/plain",
  buffer: Buffer.alloc(size, "a"),
});
const docs = (page: Page) => page.locator("#docs li");

async function choose(page: Page, ...files: Array<ReturnType<typeof text>>): Promise<void> {
  const chooser = page.waitForEvent("filechooser");
  await page.locator("#pick").click();
  await (await chooser).setFiles(files);
}

test.describe("live file inputs in a form apart", () => {
  test("a button elsewhere opens the picker, and a submit consumes what was chosen", async ({
    page,
  }) => {
    await open(page, "/spike/uploads");
    await choose(page, text("one.txt", 12));
    await expect(docs(page)).toContainText(["one.txt 0"]);
    await expect(page.locator("#targets")).toHaveText('[["docs"]]');
    await page.locator("#submit").click();
    await expect(page.locator("#consumed")).toHaveText("one.txt:12");
    await expect(docs(page)).toHaveCount(0);
  });

  test("the hook's upload adds files", async ({ page }) => {
    await open(page, "/spike/uploads");
    await page.locator("#add").click();
    await expect(docs(page)).toContainText(["hook.txt 0"]);
  });

  test("a file dropped on an element of the island is added", async ({ page }) => {
    await open(page, "/spike/uploads");
    await page.locator("#drop span").evaluate((target) => {
      const data = new DataTransfer();
      data.items.add(new File(["dropped"], "drop.txt", { type: "text/plain" }));
      for (const type of ["dragenter", "dragover", "drop"]) {
        target.dispatchEvent(
          new DragEvent(type, { bubbles: true, cancelable: true, dataTransfer: data }),
        );
      }
    });
    await expect(docs(page)).toContainText(["drop.txt 0"]);
  });

  test("errors name what is wrong, and an entry can be cancelled", async ({ page }) => {
    await open(page, "/spike/uploads");
    await choose(page, text("big.txt", 200_000), {
      name: "no.png",
      mimeType: "image/png",
      buffer: Buffer.from("x"),
    });
    await expect(docs(page)).toContainText(["[:too_large]", "[:not_accepted]"]);
    await docs(page).first().getByRole("button").click();
    await docs(page).first().getByRole("button").click();
    await expect(docs(page)).toHaveCount(0);
  });

  test("an auto upload reports progress", async ({ page }) => {
    await open(page, "/spike/uploads");
    await page.locator("input[type=file]").nth(1).setInputFiles(text("auto.txt", 55_000));
    await expect(page.locator("#auto")).toHaveText("auto.txt:100");
    const progress = ((await page.locator("#progress").textContent()) ?? "").split(",").map(Number);
    expect(progress.length).toBeGreaterThan(2);
    expect(progress.at(-1)).toBe(100);
  });
});
