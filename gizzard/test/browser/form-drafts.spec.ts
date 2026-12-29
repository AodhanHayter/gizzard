// When the browser keeps what the user typed and when it drops it, and that nothing typed for one record reaches
// another: each clause of the rule in docs/design/phase-6-notes.md, against an Ecto changeset and an AshPhoenix form.
import type { Page } from "@playwright/test";

import {
  control,
  line,
  names,
  oneRecord,
  pin,
  push,
  saved,
  server,
  socket,
  state,
  values,
} from "./checkout-page.js";
import { expect, open, test } from "./fixtures.js";

const idle = (page: Page) => expect(state(page)).toContainText("pending:false");
const pins = (page: Page) => page.locator("solid-island input.pin");
/** Clicks in one task, as quick ones are under latency: no answer comes between them. */
const click = (page: Page, ...buttons: Array<[number, string]>) =>
  page.evaluate((all) => {
    const rows = Array.from(document.querySelectorAll("solid-island fieldset.line"));
    for (const [index, selector] of all) {
      rows[index]?.querySelector<HTMLButtonElement>(selector)?.click();
    }
  }, buttons);

async function threeLines(page: Page): Promise<void> {
  await page.locator("#add-line").click();
  await expect.poll(() => values(names(page))).toEqual(["apple", "pear", ""]);
  await names(page).nth(2).fill("kiwi");
  await expect(state(page)).toContainText("valid:true dirty:true pending:false");
}

/** A debounced change must have had the time to be sent, or not to be. */
const afterDebounce = (page: Page) => page.waitForTimeout(500);

for (const source of ["ecto", "ash"]) {
  test.describe(`drafts of a form of ${source}`, () => {
    const path = `/checkout?source=${source}`;

    test("a server that puts another record in the form gets nothing typed for the first", async ({
      page,
    }) => {
      await open(page, path);
      // Sent and validated.
      await control(page, "password").fill("hunter2");
      await pin(page, 0).fill("1234");
      await control(page, "note").fill("a note");
      await idle(page);
      await expect.poll(async () => (await server(page)).last.f?.note).toBe("a note");
      // Not sent yet, and in the focused control.
      await control(page, "email").focus();
      await page.keyboard.type("m");
      await push(page, "other");

      await expect.poll(() => values(names(page))).toEqual(["plum", "fig"]);
      await expect(control(page, "email")).toHaveValue("other@b.c");
      await expect(control(page, "note")).toHaveValue("");
      await expect(control(page, "password")).toHaveValue("");
      await expect.poll(() => values(pins(page))).toEqual(["", ""]);
      await afterDebounce(page);
      await expect(state(page)).toContainText("dirty:false pending:false");

      await page.locator("#submit").click();
      await expect.poll(async () => saved(page)).toBeDefined();
      expect(await saved(page)).toMatchObject({
        shown: "other",
        email: "other@b.c",
        note: null,
        password_length: 0,
        pins: [
          ["plum", 0],
          ["fig", 0],
        ],
      });
    });

    test("a fresh form of the same record keeps what was not sent yet", async ({ page }) => {
      await open(page, path);
      await control(page, "password").focus();
      await page.keyboard.type("hun");
      await push(page, "insert");
      await expect.poll(() => values(names(page))).toEqual(["cherry", "apple", "pear"]);
      await page.keyboard.type("ter2");
      await idle(page);
      await page.locator("#submit").click();
      await expect.poll(async () => (await saved(page))?.password_length).toBe(7);
    });

    test("what was typed in a row stays with its record when a row appears in front of it", async ({
      page,
    }) => {
      await open(page, path);
      const name = names(page).nth(0);
      await name.focus();
      await page.keyboard.press("End");
      await page.keyboard.type("!");
      await push(page, "insert");
      await expect.poll(() => values(names(page))).toEqual(["cherry", "apple!", "pear"]);
      // The user goes on typing in the same row.
      await page.keyboard.type("?");
      await expect.poll(() => values(names(page))).toEqual(["cherry", "apple!?", "pear"]);
      await idle(page);

      await page.locator("#submit").click();
      await expect
        .poll(async () => (await saved(page))?.lines)
        .toEqual([
          ["cherry", 1],
          ["apple!?", 1],
          ["pear", 1],
        ]);
    });

    test("a write-only value typed in a row never moves to the row that takes its place", async ({
      page,
    }) => {
      await open(page, path);
      await pin(page, 0).focus();
      await page.keyboard.type("1234");
      await push(page, "insert");
      await expect.poll(() => values(names(page))).toEqual(["cherry", "apple", "pear"]);
      await expect.poll(() => values(pins(page))).toEqual(["", "1234", ""]);
      await idle(page);

      await page.locator("#submit").click();
      await expect
        .poll(async () => (await saved(page))?.pins)
        .toEqual([
          ["cherry", 0],
          ["apple", 4],
          ["pear", 0],
        ]);
    });

    test("a submit that an upload blocks keeps what was typed", async ({ page }) => {
      // The server refuses the photo only when the submit asks to upload it.
      await open(page, `${path}&photos=refused`);
      const chooser = page.waitForEvent("filechooser");
      await page.locator("#photos .pick").click();
      const buffer = Buffer.from("a");
      await (await chooser).setFiles([{ name: "a.png", mimeType: "image/png", buffer }]);
      await expect(page.locator("#photos li")).toHaveCount(1);
      await control(page, "password").fill("hunter2");
      await idle(page);
      await control(page, "email").focus();
      await page.keyboard.press("End");
      await page.keyboard.type("XYZ");
      await page.keyboard.press("Enter");
      await expect(page.locator("#photos li .errors")).toHaveText("external_metadata_failure");
      await idle(page);

      expect((await server(page)).saves).toEqual([]);
      await expect(control(page, "email")).toHaveValue("a@b.cXYZ");
      await expect(control(page, "password")).toHaveValue("hunter2");
      await expect(page.locator("#submit")).toBeEnabled();

      await page.locator("#photos li button").click();
      await expect(page.locator("#photos li")).toHaveCount(0);
      await page.locator("#submit").click();
      await expect.poll(async () => (await saved(page))?.email).toBe("a@b.cXYZ");
      expect((await saved(page))?.password_length).toBe(7);
      await expect(control(page, "password")).toHaveValue("");
    });

    test("a submit that crashes the LiveView keeps what was typed", async ({ page, problems }) => {
      problems.allow(/.*/u);
      await open(page, `${path}&${oneRecord()}`);
      await control(page, "password").fill("hunter2");
      await pin(page, 1).fill("1234");
      await idle(page);
      await control(page, "email").focus();
      await page.keyboard.press("End");
      await page.keyboard.type("+crash");
      await page.keyboard.press("Enter");

      // A new process, which has counted the recovery alone.
      await expect.poll(async () => (await server(page)).last.f?.email).toBe("a@b.c+crash");
      await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible();
      await idle(page);
      expect((await server(page)).saves).toEqual([]);
      await expect(control(page, "email")).toHaveValue("a@b.c+crash");
      await expect(control(page, "password")).toHaveValue("hunter2");
      await expect(pin(page, 1)).toHaveValue("1234");

      await control(page, "email").fill("fixed@b.c");
      await idle(page);
      await page.locator("#submit").click();
      await expect.poll(async () => (await saved(page))?.email).toBe("fixed@b.c");
      expect(await saved(page)).toMatchObject({
        password_length: 7,
        pins: [
          ["apple", 0],
          ["pear", 4],
        ],
      });
    });

    test("a change that crashes the LiveView, and its recovery too, keeps what was typed", async ({
      page,
      problems,
    }) => {
      problems.allow(/.*/u);
      await open(page, `${path}&${oneRecord()}`);
      await control(page, "password").fill("hunter2");
      await idle(page);
      await control(page, "email").fill("a@b.c+boom");
      // Leaves the control, so that the focus does not keep its text.
      await page.locator("#submit").focus();
      // LiveView recovers a form once, and joins without it when that crashes as well.
      await expect.poll(async () => (await server(page)).crashes, { timeout: 15_000 }).toBe(2);
      await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible({ timeout: 15_000 });
      await idle(page);
      expect((await server(page)).changes).toBe(0);
      await expect(control(page, "email")).toHaveValue("a@b.c+boom");
      await expect(control(page, "password")).toHaveValue("hunter2");
      await control(page, "email").fill("fixed@b.c");
      await idle(page);
      await page.locator("#submit").click();
      await expect.poll(async () => (await saved(page))?.email).toBe("fixed@b.c");
      expect((await saved(page))?.password_length).toBe(7);
    });

    test("a submit that is refused keeps what the server's form holds, a write-only value too", async ({
      page,
    }) => {
      await open(page, path);
      await control(page, "password").fill("hunter2");
      await control(page, "email").fill("me@b.c+refuse");
      await control(page, "note").focus();
      await idle(page);
      await expect.poll(async () => (await server(page)).last.f?.email).toBe("me@b.c+refuse");
      await page.locator("#submit").click();
      await expect.poll(async () => (await server(page)).refused).toBe(true);
      await idle(page);
      await expect(control(page, "email")).toHaveValue("me@b.c+refuse");
      await expect(control(page, "password")).toHaveValue("hunter2");

      // Refused by its validation.
      await control(page, "email").fill("nope");
      await page.locator("#submit").click();
      await expect(page.locator("#f_email_error")).toHaveText("must have an @");
      await idle(page);
      await expect(control(page, "email")).toHaveValue("nope");
      await expect(control(page, "password")).toHaveValue("hunter2");

      // Saved.
      await control(page, "email").fill("me@b.c");
      await page.locator("#submit").click();
      await expect.poll(async () => (await saved(page))?.password_length).toBe(7);
      await expect(control(page, "password")).toHaveValue("");
    });

    test("what is chosen while a submit is unanswered is kept", async ({ page }) => {
      await open(page, path);
      await page.evaluate(() => window.liveSocket.enableLatencySim(400));
      await page.locator("#submit").click();
      await expect(state(page)).toContainText("pending:true");
      await control(page, "country").selectOption("no");
      await expect.poll(async () => (await server(page)).saves.length).toBe(1);
      await expect(control(page, "country")).toHaveValue("no");
      await idle(page);
      await expect(control(page, "country")).toHaveValue("no");
      await page.evaluate(() => window.liveSocket.disableLatencySim());
      await page.locator("#submit").click();
      await expect.poll(async () => (await saved(page))?.country).toBe("no");
    });

    test("a server that answers a change without a form takes nothing back", async ({ page }) => {
      await open(page, `${path}&deaf=1`);
      await control(page, "password").fill("hunter2");
      await control(page, "email").fill("mine@b.c");
      await control(page, "note").focus();
      await expect.poll(async () => (await server(page)).last.f?.email).toBe("mine@b.c");
      await idle(page);
      await expect(control(page, "email")).toHaveValue("mine@b.c");
      await expect(control(page, "password")).toHaveValue("hunter2");
      await page.locator("#submit").click();
      await expect.poll(async () => (await saved(page))?.email).toBe("mine@b.c");
      expect((await saved(page))?.password_length).toBe(7);
    });

    test("reset drops what was typed, sent or not", async ({ page }) => {
      await open(page, path);
      await control(page, "password").fill("hunter2");
      await idle(page);
      await control(page, "email").fill("gone@b.c");
      await page.locator("#reset").dispatchEvent("click");
      await expect(control(page, "email")).toHaveValue("a@b.c");
      await expect(control(page, "password")).toHaveValue("");
      await afterDebounce(page);
      await page.locator("#submit").click();
      await expect
        .poll(async () => saved(page))
        .toMatchObject({
          email: "a@b.c",
          password_length: 0,
        });
    });

    test("a rejoin keeps a write-only value for the same record, and drops it for another", async ({
      page,
    }) => {
      await open(page, `${path}&${oneRecord()}`);
      await control(page, "password").fill("hunter2");
      await idle(page);
      await socket(page, "disconnect");
      await pin(page, 1).fill("1234");
      await socket(page, "connect");
      await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible();
      await idle(page);
      await expect(control(page, "password")).toHaveValue("hunter2");
      await expect(pin(page, 1)).toHaveValue("1234");

      // Another page puts another record where this one was, while this page is away.
      const other = await page.context().newPage();
      await open(other, page.url());
      await socket(page, "disconnect");
      await push(other, "other");
      await expect.poll(() => values(names(other))).toEqual(["plum", "fig"]);
      await socket(page, "connect");
      await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible();
      await expect(control(page, "password")).toHaveValue("");
      await expect(pin(page, 1)).toHaveValue("");
    });

    test("two quick clicks move a row up twice", async ({ page }) => {
      await open(page, path);
      await threeLines(page);
      const { changes } = await server(page);
      await click(page, [2, ".up"], [2, ".up"]);
      await expect.poll(async () => (await server(page)).changes).toBe(changes + 2);
      await idle(page);
      await expect.poll(() => values(names(page))).toEqual(["kiwi", "apple", "pear"]);
    });

    test("a quick move after a removal moves the row that was clicked", async ({ page }) => {
      await open(page, path);
      await threeLines(page);
      // Past the row that goes, so the row is the first one already.
      await click(page, [0, ".remove"], [1, ".up"]);
      await expect.poll(() => values(names(page))).toEqual(["pear", "kiwi"]);
      await afterDebounce(page);
      await idle(page);
      await expect.poll(() => values(names(page))).toEqual(["pear", "kiwi"]);

      await click(page, [0, ".remove"], [0, ".remove"], [1, ".remove"]);
      await expect.poll(() => values(names(page))).toEqual([]);
    });

    test("a move to a place outside the list does nothing", async ({ page }) => {
      await open(page, path);
      await line(page, 0).locator(".up").click();
      await afterDebounce(page);
      await expect.poll(() => values(names(page))).toEqual(["apple", "pear"]);
      expect((await server(page)).changes).toBe(0);
    });

    test("a row that is added before the join arrives with it", async ({ page }) => {
      await page.goto(`/ssr${path}&manual&${oneRecord()}`);
      await page.waitForFunction(() => window.islandsReady === true);
      await expect.poll(() => values(names(page))).toEqual(["apple", "pear"]);
      await page.locator("#add-line").click();
      await page.evaluate(() => window.connect?.());
      await expect.poll(() => values(names(page))).toEqual(["apple", "pear", ""]);
      // And only once.
      await afterDebounce(page);
      await expect.poll(() => values(names(page))).toEqual(["apple", "pear", ""]);
      await page.locator("#add-line").click();
      await expect.poll(() => values(names(page))).toEqual(["apple", "pear", "", ""]);
    });

    test("a row that is added while the page is away arrives with the rejoin, once", async ({
      page,
    }) => {
      await open(page, `${path}&${oneRecord()}`);
      await socket(page, "disconnect");
      await page.locator("#add-line").click();
      await socket(page, "connect");
      await expect.poll(() => values(names(page))).toEqual(["apple", "pear", ""]);
      await afterDebounce(page);
      await expect.poll(() => values(names(page))).toEqual(["apple", "pear", ""]);
      await page.locator("#add-line").click();
      await expect.poll(() => values(names(page))).toEqual(["apple", "pear", "", ""]);
    });
  });
}
