// `createForm` against an Ecto changeset and an AshPhoenix form: one page, one component, two form sources.
import type { Page } from "@playwright/test";

import {
  control,
  error,
  line,
  lines,
  names,
  oneRecord,
  saved,
  server,
  socket,
  state,
  values,
} from "./checkout-page.js";
import { expect, open, test } from "./fixtures.js";
import { connect, keep } from "./server-nodes.js";

declare global {
  interface Window {
    /** The values that the controls under record have held, by selector. */
    valueLogs?: Map<string, Array<string>>;
  }
}

/** The frames that the server sends over the socket, from now on. */
function received(page: Page): Array<string> {
  const frames: Array<string> = [];
  page.on("websocket", (socket) => {
    socket.on("framereceived", (frame) => frames.push(String(frame.payload)));
  });
  return frames;
}

/** Records every value that a text control holds from now on: what is typed, and what is written to it. */
async function record(page: Page, selector: string): Promise<() => Promise<Array<string>>> {
  await page.locator(selector).evaluate((element: HTMLInputElement, name) => {
    const log: Array<string> = [];
    window.valueLogs ??= new Map();
    window.valueLogs.set(name, log);
    const native = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value");
    const read = (): string => String(native?.get?.call(element));
    Object.defineProperty(element, "value", {
      configurable: true,
      get: read,
      set: (value: string) => {
        native?.set?.call(element, value);
        log.push(value);
      },
    });
    element.addEventListener("input", () => {
      log.push(read());
    });
  }, selector);
  return () => page.evaluate((name) => window.valueLogs?.get(name) ?? [], selector);
}

/** Each value is the start of `final`, and none is shorter than the one before it: nothing was taken back. */
function expectNoRegression(log: Array<string>, final: string): void {
  expect(log.filter((value) => !final.startsWith(value))).toEqual([]);
  expect(log.filter((value, index) => value.length < (log[index - 1]?.length ?? 0))).toEqual([]);
  expect(log.at(-1)).toBe(final);
}

// Solid's development build warns about a hydration mismatch, an untracked read and a primitive used where it may
// not be, which the production build does not. The fixtures fail a test on any warning. The server-rendered page
// takes the Vite development server's HTML and code.
for (const [path, query] of [
  ["/checkout", "dev=1"],
  ["/ssr/checkout", "dev=vite"],
]) {
  test(`a form works without a warning in development on ${path}`, async ({ page }) => {
    await open(page, `${path}?${query}&source=ecto`);
    await control(page, "email").fill("nope");
    await expect(error(page, "email")).toHaveText("must have an @");
    await page.locator("#add-line").click();
    await expect(lines(page)).toHaveCount(3);
    await line(page, 2).locator(".remove").click();
    await expect(lines(page)).toHaveCount(2);
    await page.locator("#docs .add").click();
    await expect(page.locator("#docs li")).toHaveCount(1);
    await control(page, "email").fill("a@b.c");
    await expect(state(page)).toContainText("pending:false");
    await page.locator("#submit").click();
    await expect.poll(async () => (await server(page)).saves.length).toBe(1);
  });
}

for (const source of ["ecto", "ash"]) {
  test.describe(`a form of ${source}`, () => {
    const path = `/checkout?source=${source}`;

    test("typing validates through phx-change after the debounce", async ({ page }) => {
      await open(page, path);
      await expect(control(page, "email")).toHaveValue("a@b.c");
      await control(page, "email").pressSequentially("x@", { delay: 30 });
      expect((await server(page)).changes).toBe(0);
      await expect.poll(async () => (await server(page)).changes).toBe(1);
      expect((await server(page)).last.target).toEqual(["f", "email"]);
    });

    test("errors show for touched fields only, and invalid text stays", async ({ page }) => {
      await open(page, path);
      await page.locator("#add-line").click();
      await expect(lines(page)).toHaveCount(3);
      await control(page, "email").fill("nope");
      await expect(error(page, "email")).toHaveText("must have an @");
      await expect(control(page, "email")).toHaveValue("nope");
      await expect(control(page, "email")).toHaveAttribute("aria-invalid", "true");
      // The new row is invalid, and untouched.
      await expect(line(page, 2).locator(".errors").first()).toHaveText("");

      await control(page, "count").fill("1.5");
      await expect(error(page, "count")).toHaveText("is invalid");
      await expect(control(page, "count")).toHaveValue("1.5");
      await expect(state(page)).toContainText("valid:false");
    });

    test("a late reply never takes back what was typed, in the focused control or one just left", async ({
      page,
    }) => {
      await open(page, path);
      await page.evaluate(() => window.liveSocket.enableLatencySim(500));
      await control(page, "email").fill("");
      await control(page, "address][city").fill("");
      const email = await record(page, 'solid-island [name="f[email]"]');
      const city = await record(page, 'solid-island [name="f[address][city]"]');

      // Pauses longer than the debounce, so that several changes are unanswered while the typing goes on.
      await control(page, "email").focus();
      for (const part of ["someone", "@exa", "mple", ".com"]) {
        await page.keyboard.type(part, { delay: 60 });
        await page.waitForTimeout(450);
      }
      // Leave at once, with the last change still on its way.
      await page.keyboard.type("!", { delay: 60 });
      await control(page, "address][city").focus();
      for (const part of ["Ber", "gen"]) {
        await page.keyboard.type(part, { delay: 60 });
        await page.waitForTimeout(450);
      }
      await control(page, "note").focus();

      await expect(state(page)).toContainText("pending:false", { timeout: 15_000 });
      await expect(control(page, "email")).toHaveValue("someone@example.com!");
      await expect(control(page, "address][city")).toHaveValue("Bergen");
      expectNoRegression(await email(), "someone@example.com!");
      expectNoRegression(await city(), "Bergen");
      expect((await server(page)).changes).toBeGreaterThan(4);
      expect((await server(page)).last.f?.["email"]).toBe("someone@example.com!");
      await page.evaluate(() => window.liveSocket.disableLatencySim());
    });

    test("a server value replaces the control's, except in the focused one", async ({ page }) => {
      await open(page, path);
      await control(page, "email").fill("typed@b.c");
      await expect.poll(async () => (await server(page)).changes).toBe(1);
      await expect(state(page)).toContainText("pending:false");
      // Dispatched, so that the focus stays where it is.
      await page.locator("#poke").dispatchEvent("click");
      await expect(control(page, "note")).toHaveValue("poked 1");
      await expect(control(page, "email")).toHaveValue("typed@b.c");

      await control(page, "count").focus();
      await page.locator("#poke").dispatchEvent("click");
      await expect(control(page, "note")).toHaveValue("poked 2");
      await expect(control(page, "email")).toHaveValue("poked2@b.c");
    });

    test("a control in a dialog outside the island holds its field and sends it", async ({
      page,
    }) => {
      await open(page, path);
      await control(page, "note").fill("kept");
      await expect(state(page)).toContainText("pending:false");
      const note = page.locator("dialog textarea");
      await page.locator("#dialog").click();
      await expect(note).toHaveValue("kept");
      await expect(page.locator("solid-island dialog")).toHaveCount(0);
      await note.fill("from the dialog");
      await expect.poll(async () => (await server(page)).last.f?.note).toBe("from the dialog");
      await expect(state(page)).toContainText("pending:false");
      // A server change reaches it too.
      await control(page, "count").focus();
      await page.locator("#poke").dispatchEvent("click");
      await expect(note).toHaveValue("poked 1");
      await page.locator("#dialog").click();
      await expect(note).toHaveCount(0);
      await expect(control(page, "note")).toHaveValue("poked 1");
    });

    test("nested forms: a single one, and a list whose rows are added, moved and removed", async ({
      page,
    }) => {
      await open(page, path);
      await control(page, "address][city").fill("");
      await expect(error(page, "address_city")).toHaveText(/can't be blank|is required/u);
      await control(page, "address][city").fill("Bergen");

      await expect.poll(() => values(names(page))).toEqual(["apple", "pear"]);
      await page.locator("#add-line").click();
      await expect(lines(page)).toHaveCount(3);
      await names(page).nth(2).fill("kiwi");
      await line(page, 1).locator("input.qty").fill("0");
      await expect(line(page, 1).locator(".errors").last()).toHaveText(/greater than/u);

      // The row keeps its elements, and its error, when it moves.
      const pear = await names(page).nth(1).elementHandle();
      await line(page, 1).locator(".front").click();
      await expect.poll(() => values(names(page))).toEqual(["pear", "apple", "kiwi"]);
      await expect(line(page, 0).locator(".errors").last()).toHaveText(/greater than/u);
      await expect(line(page, 1).locator(".errors").last()).toHaveText("");
      expect(
        await names(page)
          .nth(0)
          .evaluate((now, before) => now === before, pear),
      ).toBe(true);

      await line(page, 2).locator(".up").click();
      await expect.poll(() => values(names(page))).toEqual(["pear", "kiwi", "apple"]);

      await line(page, 1).locator(".remove").click();
      await expect.poll(() => values(names(page))).toEqual(["pear", "apple"]);
      await expect(line(page, 0).locator(".errors").last()).toHaveText(/greater than/u);
      await expect(line(page, 1).locator(".errors").last()).toHaveText("");

      await line(page, 0).locator("input.qty").fill("4");
      await expect(line(page, 0).locator(".errors").last()).toHaveText("");
      await page.locator("#submit").click();
      await expect.poll(async () => (await saved(page))?.city).toBe("Bergen");
      expect((await saved(page))?.lines).toEqual([
        ["pear", 4],
        ["apple", 1],
      ]);
    });

    test("a list inside a row of a list: its rows are added, moved and removed", async ({
      page,
    }) => {
      await open(page, path);
      const parts = line(page, 1).locator(".part");
      const labels = parts.locator("input.label");
      for (const [index, label] of ["bolt", "nut", "gear"].entries()) {
        await line(page, 1).locator(".add-part").click();
        await expect(parts).toHaveCount(index + 1);
        await labels.nth(index).fill(label);
      }
      await expect(state(page)).toContainText("valid:true dirty:true pending:false");

      await parts.nth(2).locator(".part-up").click();
      await expect.poll(() => values(labels)).toEqual(["bolt", "gear", "nut"]);
      // The rows inside go with the row that holds them.
      await line(page, 1).locator(".front").click();
      await expect.poll(() => values(names(page))).toEqual(["pear", "apple"]);
      const moved = line(page, 0).locator(".part");
      await expect.poll(() => values(moved.locator("input"))).toEqual(["bolt", "gear", "nut"]);
      await moved.nth(0).locator(".part-remove").click();
      await expect.poll(() => values(moved.locator("input"))).toEqual(["gear", "nut"]);
      await line(page, 1).locator(".add-part").click();
      await expect(line(page, 1).locator(".part")).toHaveCount(1);
      await line(page, 1).locator("input.label").fill("screw");
      await expect(state(page)).toContainText("valid:true dirty:true pending:false");

      await page.locator("#submit").click();
      await expect
        .poll(async () => (await saved(page))?.parts)
        .toEqual([["gear", "nut"], ["screw"]]);
      expect((await saved(page))?.lines.map(([name]) => name)).toEqual(["pear", "apple"]);

      // Every inner row can go, and the inner list stays empty.
      await line(page, 1).locator(".part-remove").click();
      await expect(line(page, 1).locator(".part")).toHaveCount(0);
      await page.locator("#submit").click();
      await expect.poll(async () => (await server(page)).saves.length).toBe(2);
      expect((await saved(page))?.parts).toEqual([["gear", "nut"], []]);
    });

    test("every row can be removed, and the list stays empty", async ({ page }) => {
      await open(page, path);
      await line(page, 0).locator(".remove").click();
      await expect(lines(page)).toHaveCount(1);
      await line(page, 0).locator(".remove").click();
      await expect(lines(page)).toHaveCount(0);
      await control(page, "email").fill("c@d.e");
      await expect(state(page)).toContainText("pending:false");
      await expect.poll(async () => (await server(page)).last.f?.["email"]).toBe("c@d.e");
      await expect(lines(page)).toHaveCount(0);
      await page.locator("#submit").click();
      await expect.poll(async () => (await saved(page))?.lines).toEqual([]);
    });

    test("two quick clicks add two rows", async ({ page }) => {
      await open(page, path);
      await page.evaluate(() => window.liveSocket.enableLatencySim(300));
      await page.locator("#add-line").click();
      await page.locator("#add-line").click();
      await expect(lines(page)).toHaveCount(4, { timeout: 10_000 });
      await page.evaluate(() => window.liveSocket.disableLatencySim());
    });

    test("an invalid submit shows the errors of untouched fields too", async ({ page }) => {
      await open(page, path);
      await page.locator("#add-line").click();
      await expect(lines(page)).toHaveCount(3);
      await expect(line(page, 2).locator(".errors").first()).toHaveText("");
      await page.locator("#submit").click();
      await expect(line(page, 2).locator(".errors").first()).toHaveText(
        /can't be blank|is required/u,
      );
      expect((await server(page)).saves).toEqual([]);
    });

    test("Enter submits, and the server's new form replaces what was typed", async ({ page }) => {
      await open(page, path);
      await control(page, "email").fill("me@b.c+reset");
      await control(page, "email").press("Enter");
      await expect.poll(async () => (await saved(page))?.email).toBe("reset@b.c");
      // The focused control too: LiveView focuses it again after the reply.
      await expect(control(page, "email")).toHaveValue("reset@b.c");
      await expect(state(page)).toContainText("dirty:false");
    });

    test("the submit button is disabled while the submit is unanswered", async ({ page }) => {
      await open(page, path);
      await page.evaluate(() => window.liveSocket.enableLatencySim(500));
      await page.locator("#submit").click();
      await expect(page.locator("#submit")).toBeDisabled();
      await expect(control(page, "email")).not.toBeEditable();
      await expect(state(page)).toContainText("pending:true");
      await expect.poll(async () => (await server(page)).saves.length).toBe(1);
      await expect(page.locator("#submit")).toBeEnabled();
      await expect(control(page, "email")).toBeEditable();
      await page.evaluate(() => window.liveSocket.disableLatencySim());
    });

    test("dirty and reset", async ({ page }) => {
      await open(page, path);
      await expect(state(page)).toContainText("valid:true dirty:false pending:false");
      await control(page, "note").fill("a note");
      await expect(state(page)).toContainText("dirty:true");
      await expect(state(page)).toContainText("pending:false");
      // The server has the note now, so its form holds it too.
      await page.locator("#reset").click();
      await expect(control(page, "note")).toHaveValue("a note");
    });

    test("a rejoin recovers the form from what the controls hold", async ({ page }) => {
      await open(page, `${path}&${oneRecord()}`);
      await page.locator("#add-line").click();
      await expect(lines(page)).toHaveCount(3);
      await names(page).nth(2).fill("kiwi");
      await control(page, "email").fill("kept@b.c");
      await control(page, "express").check();
      await expect(state(page)).toContainText("pending:false");

      await socket(page, "disconnect");
      await control(page, "email").fill("typed while away@b.c");
      await socket(page, "connect");

      await expect
        .poll(async () => (await server(page)).last.f?.["email"])
        .toBe("typed while away@b.c");
      await expect(control(page, "email")).toHaveValue("typed while away@b.c");
      await expect(control(page, "express")).toBeChecked();
      await expect.poll(() => values(names(page))).toEqual(["apple", "pear", "kiwi"]);
      await page.locator("#submit").click();
      await expect.poll(async () => (await saved(page))?.email).toBe("typed while away@b.c");
      expect((await saved(page))?.lines.map(([name]) => name)).toEqual(["apple", "pear", "kiwi"]);
    });

    test("every kind of control round-trips", async ({ page }) => {
      await open(page, path);
      await control(page, "note").fill("two\nlines");
      await control(page, "count").fill("42");
      await control(page, "due").fill("2026-03-04");
      await control(page, "express").check();
      await page.locator('solid-island [name="f[size]"][value="m"]').check();
      await control(page, "country").selectOption("ie");
      await control(page, "tags][").selectOption(["a", "c"]);
      await expect(state(page)).toContainText("pending:false");
      await page.locator("#submit").click();

      await expect.poll(async () => saved(page)).toBeDefined();
      expect(await saved(page)).toMatchObject({
        note: "two\nlines",
        count: 42,
        due: "2026-03-04",
        express: true,
        size: "m",
        country: "ie",
        tags: ["a", "c"],
      });
      await expect(control(page, "tags][")).toHaveValues(["a", "c"]);
      await expect(page.locator('solid-island [name="f[size]"][value="m"]')).toBeChecked();
      await expect(control(page, "note")).toHaveValue("two\nlines");

      // Nothing chosen is sent too.
      await control(page, "express").uncheck();
      await control(page, "country").selectOption("");
      await control(page, "tags][").selectOption([]);
      await expect(state(page)).toContainText("pending:false");
      await page.locator("#submit").click();
      await expect.poll(async () => (await server(page)).saves.length).toBe(2);
      expect(await saved(page)).toMatchObject({ express: false, country: null, tags: [] });
      await expect(control(page, "express")).not.toBeChecked();
      await expect(control(page, "tags][")).toHaveValues([]);
    });

    test("a write-only value is submitted, and nothing secret reaches the browser", async ({
      page,
    }) => {
      const frames = received(page);
      await open(page, path);
      await control(page, "password").fill("WRITEONLY123");
      await expect(state(page)).toContainText("pending:false");
      await control(page, "email").fill("c@d.e");
      await expect(state(page)).toContainText("pending:false");
      // The server never sends it back, and the control keeps it.
      await expect(control(page, "password")).toHaveValue("WRITEONLY123");
      await page.locator("#submit").click();
      await expect.poll(async () => (await saved(page))?.password_length).toBe(12);
      await expect(control(page, "password")).toHaveValue("");

      expect(frames.length).toBeGreaterThan(3);
      expect(frames.filter((frame) => /WRITEONLY|SECRET/u.test(frame))).toEqual([]);
      const html = await page.evaluate(() => document.documentElement.outerHTML);
      expect(html).not.toMatch(/WRITEONLY|SECRET/u);
    });

    test("a server-rendered form hydrates, and is usable before the join", async ({ page }) => {
      const kept = await keep(page, "solid-island [data-root] :is(input, textarea, select)");
      await page.goto(`/ssr${path}&manual&${oneRecord()}`);
      await page.waitForFunction(() => window.islandsReady === true);

      await expect(control(page, "email")).toHaveValue("a@b.c");
      await expect.poll(() => values(names(page))).toEqual(["apple", "pear"]);
      expect((await kept()).same).toBe(true);
      await control(page, "email").fill("early@b.c");
      await control(page, "express").check();
      await expect(page.locator("#values")).toContainText('["early@b.c",true');

      expect(await page.content()).not.toContain("SECRET");

      await connect(page);
      await expect(control(page, "email")).toHaveValue("early@b.c");
      await expect(control(page, "express")).toBeChecked();
      await page.locator("#submit").click();
      await expect.poll(async () => (await saved(page))?.email).toBe("early@b.c");
      expect(await saved(page)).toMatchObject({ express: true });
      expect((await kept()).same).toBe(true);
    });

    test("text typed before the island hydrates is kept", async ({ page }) => {
      let release: (() => void) | undefined;
      const held = new Promise<void>((resolve) => {
        release = resolve;
      });
      await page.route(/\/assets\/Checkout-[^/]*\.js$/u, async (route) => {
        await held;
        await route.continue();
      });
      await page.goto(`/ssr${path}&${oneRecord()}`, { waitUntil: "commit" });
      // Before hydration, the controls hold what the server rendered into them.
      await expect(control(page, "email")).toHaveValue("a@b.c");
      await expect(control(page, "count")).toHaveValue("1");
      await expect(names(page).first()).toHaveValue("apple");
      await control(page, "email").fill("very early@b.c");
      await control(page, "country").selectOption("no");
      release?.();
      await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible();
      await expect(page.locator("solid-island:not([gz-ready])")).toHaveCount(0);

      await expect(control(page, "email")).toHaveValue("very early@b.c");
      await expect(control(page, "country")).toHaveValue("no");
      await page.locator("#submit").click();
      await expect.poll(async () => (await saved(page))?.email).toBe("very early@b.c");
      expect(await saved(page)).toMatchObject({ country: "no" });
    });
  });
}
