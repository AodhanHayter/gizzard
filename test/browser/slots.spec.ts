// Slots: HEEx that LiveView renders and keeps patching inside an island.
import type { Page } from "@playwright/test";

import { expect, open, test } from "./fixtures";
import { crash, holdFormEvents, rejoin, send } from "./stream-page";

declare global {
  interface Window {
    /** What the `Count` hook of the test application was called with. */
    hookLog?: Array<string>;
    /** Elements tagged to see whether they are still the same. */
    tagged?: Map<string, Element>;
  }
}

const set = (page: Page, values: Record<string, string | number | boolean>) =>
  send(page, [{ op: "set", set: values }]);

const PARTS = ["#text", "#click", "#hooked", "#input", "#nested", "#component", "#body", "#head"];

// Remembers the elements in the first card's slots.
const tag = (page: Page) =>
  page.evaluate((selectors) => {
    window.tagged = new Map(
      selectors.map((selector) => [selector, document.querySelector(`#card ${selector}`)!]),
    );
  }, PARTS);

// The parts that are not the elements that were tagged.
const replaced = (page: Page) =>
  page.evaluate(
    (selectors) =>
      selectors.filter(
        (selector) => document.querySelector(`#card ${selector}`) !== window.tagged?.get(selector),
      ),
    PARTS,
  );

const mounts = (page: Page) =>
  page.evaluate(() => (window.hookLog ?? []).filter((call) => call === "mounted").length);

// Every element with the id is one element: LiveView has made no second copy of a slot.
const copies = (page: Page, id: string) => page.locator(`[id="${id}"]`).count();

const footer = (page: Page) => page.locator("#card article #text");

test("each slot is where the component places it, in both cards", async ({ page }) => {
  await open(page, "/slots");

  await expect(page.locator("#card .children #body")).toHaveText("body 0");
  await expect(page.locator("#card header #head")).toHaveText("head 0");
  await expect(footer(page)).toHaveText("footer 0");
  await expect(page.locator("#other header #other-head")).toHaveText("head 0");
  await expect(page.locator("#other article #other-text")).toHaveText("footer 0");
});

test("content bound to an assign updates in the same nodes, and a hook mounts once", async ({
  page,
}) => {
  await open(page, "/slots");
  await tag(page);

  await set(page, { text: "new", body: "body 1", head: "head 1", count: 2, hook: 1, label: "l1" });

  await expect(footer(page)).toHaveText("new");
  await expect(page.locator("#card #body")).toHaveText("body 1");
  await expect(page.locator("#card #head")).toHaveText("head 1");
  await expect(page.locator("#other #other-head")).toHaveText("head 1");
  await expect(page.locator("#card #hooked")).toHaveText("hook 1");
  await expect(page.locator("#card #nested .count")).toHaveText("2");
  await expect(page.locator("#card #label")).toHaveText("l1");
  expect(await replaced(page)).toEqual([]);
  expect(await mounts(page)).toBe(1);
  expect(
    await page.evaluate(() => window.hookLog?.filter((call) => call === "updated").length),
  ).toBe(1);
});

test("phx-click, a LiveComponent, a nested island and its events work in a slot", async ({
  page,
}) => {
  await open(page, "/slots");
  await tag(page);

  await page.click("#card #click");
  await expect(page.locator("#card #click")).toHaveText("clicked 1");
  await page.click("#card #component-click");
  await expect(page.locator("#card #component-click")).toHaveText("component 1");

  // The nested island keeps its own state while the server updates it.
  await page.locator("#card #nested button").click();
  await set(page, { count: 3 });
  await expect(page.locator("#card #nested .count")).toHaveText("3");
  await expect(page.locator("#card #nested button")).toHaveText("clicked 1");

  // An island in the slot pushes an event, gets the reply and takes a push.
  await page.click("#card #slotted .more");
  await expect(page.locator("#slotted .said")).toHaveText("replied 2");
  await expect(page.locator("#slotted .qty")).toHaveText("2");
  await page.click("#push-slotted");
  await expect(page.locator("#slotted .notes")).toHaveText("for slotted");
  expect(await replaced(page)).toEqual([]);
});

test("a focused input in a slot keeps its text and focus while the slot changes", async ({
  page,
}) => {
  await open(page, "/slots");

  await page.click("#card #input");
  await page.keyboard.type("abcd");
  await page.keyboard.press("ArrowLeft");
  await set(page, { text: "changed" });
  await expect(footer(page)).toHaveText("changed");
  await page.keyboard.type("X");

  await expect(page.locator("#card #input")).toHaveValue("abcXd");
  await expect(page.locator("#card #input")).toBeFocused();
});

test("a form in a slot sends its change and submit to the LiveView", async ({ page }) => {
  await open(page, "/slots");

  await page.locator("#slot-q").pressSequentially("tea");
  await expect(page.locator("#truth")).toHaveAttribute("data-got", "typed tea");
  await page.click("#slot-send");
  await expect(page.locator("#truth")).toHaveAttribute("data-got", "sent tea");
});

test("a slot keeps its nodes while the component hides and shows its place, and reorders", async ({
  page,
}) => {
  await open(page, "/slots");
  await tag(page);
  await page.locator("#card #input").fill("typed");

  await page.click("#card > [data-root] .show");
  await expect(page.locator("#card article")).toHaveCount(0);
  // What the user typed is in the node, which is out of sight and not gone.
  await expect(page.locator("#card #input")).toHaveValue("typed");
  // The server updates the hidden slot: still one copy, out of sight.
  await set(page, { text: "while hidden", hook: 5 });
  expect(await copies(page, "text")).toBe(1);
  await expect(page.locator("#card #text")).toBeHidden();

  await page.click("#card > [data-root] .show");
  await expect(footer(page)).toHaveText("while hidden");
  await expect(page.locator("#card #hooked")).toHaveText("hook 5");

  for (const order of [
    ["slot", "after", "before"],
    ["after", "before", "slot"],
    ["before", "slot", "after"],
  ]) {
    await page.click("#card > [data-root] .rotate");
    await expect
      .poll(() =>
        page.evaluate(() =>
          Array.from(document.querySelector("#card .footer")!.children, (child) =>
            child.tagName === "ARTICLE" ? "slot" : child.className,
          ),
        ),
      )
      .toEqual(order);
  }

  await set(page, { text: "after reorder" });
  await expect(footer(page)).toHaveText("after reorder");
  expect(await replaced(page)).toEqual([]);
  expect(await mounts(page)).toBe(1);
  expect(await copies(page, "text")).toBe(1);
});

test("a slot that the server takes away and gives again is shown again", async ({ page }) => {
  await open(page, "/slots");

  await set(page, { footer: false });
  await expect(page.locator("#card #text")).toHaveCount(0);
  await expect(page.locator("#card article gz-slot")).toHaveCount(0);

  await set(page, { footer: true, text: "back" });
  await expect(footer(page)).toHaveText("back");
  await set(page, { text: "and updates" });
  await expect(footer(page)).toHaveText("and updates");
  await page.click("#card #click");
  await expect(page.locator("#card #click")).toHaveText("clicked 1");
  expect(await copies(page, "text")).toBe(1);
  await expect(page.locator("#card #nested")).toHaveAttribute("gz-ready", "");
});

for (const [how, leave] of [
  ["a rejoin", rejoin],
  ["a crash", crash],
] as const) {
  test(`${how} keeps the slot's nodes, and the hook is mounted once`, async ({
    page,
    problems,
  }) => {
    problems.allow(/crash|failed|error/iu);
    await open(page, "/slots");
    await tag(page);
    await page.locator("#card #nested button").click();

    await leave(page);
    await set(page, { text: "after" });

    await expect(footer(page)).toHaveText("after");
    expect(await replaced(page)).toEqual([]);
    await expect(page.locator("#card #nested button")).toHaveText("clicked 1");
    expect(await mounts(page)).toBe(1);
    expect(await copies(page, "text")).toBe(1);
  });
}

test("a slot placed in two places logs GZ416", async ({ page, problems }) => {
  problems.require(
    /gizzard GZ416: <.card id="card"> placed props.footer in two places. A slot is one element, so only one of them shows it. Render props.footer once./u,
  );
  await open(page, "/slots");

  await page.click("#card > [data-root] .twice");
  await expect(page.locator("#card aside #text")).toBeVisible();
});

test("islands with a slot are rows of a native stream when each has an element around it", async ({
  page,
}) => {
  await open(page, "/streamed-cards");

  await send(page, [{ op: "insert", id: 4 }]);

  await expect(page.locator("#cards solid-island h4")).toHaveText(["card 2", "card 3", "card 4"]);
  await expect(page.locator("#cards article")).toHaveText(["footer 2", "footer 3", "footer 4"]);
  await expect(page.locator("#cards template")).toHaveCount(6);
});

test("an island with a slot that is itself a row of a native stream logs GZ417", async ({
  page,
  problems,
}) => {
  problems.require(
    /gizzard GZ417: <.card id="cards-[123]"> is a direct child of the stream container #cards, but its form, slots and streams are rendered beside it, so LiveView counts and removes them apart from it. Put one element around each island, and give that element the DOM id of the row./u,
  );
  await open(page, "/streamed-cards?bare=1");
});

test("an island with a form that is itself a row of a native stream logs GZ417", async ({
  page,
  problems,
}) => {
  problems.require(
    /gizzard GZ417: <.contact id="contacts-1"> is a direct child of the stream container #contacts, but its form, slots and streams are rendered beside it/u,
  );
  await open(page, "/streamed-cards?form=1");
});

test("a slot changes at once inside a locked form, while the props wait", async ({ page }) => {
  const form = await holdFormEvents(page);
  await open(page, "/slots?lock=1");
  await form.lock();

  await set(page, { text: "now", title: "title 1" });

  await expect(footer(page)).toHaveText("now");
  const title = page.locator("#card > [data-root] > section > h4");
  await expect(title).toHaveText("title 0");
  await form.release();
  await expect(title).toHaveText("title 1");
  await expect(footer(page)).toHaveText("now");
  expect(await copies(page, "text")).toBe(1);
});

test("a slot that the server takes from or gives to an island in a locked form follows at the unlock", async ({
  page,
}) => {
  const form = await holdFormEvents(page);
  await open(page, "/slots?lock=1");

  await form.lock();
  await set(page, { footer: false });
  await expect(footer(page)).toHaveText("footer 0");
  await form.release();
  await expect(page.locator("#card #text")).toHaveCount(0);

  await form.lock();
  await set(page, { footer: true, text: "back" });
  // Nowhere on the page, not even for a moment that a test can see.
  expect(await copies(page, "text")).toBe(0);
  await form.release();
  await expect(footer(page)).toHaveText("back");
  await set(page, { text: "and updates" });
  await expect(footer(page)).toHaveText("and updates");
  await expect(page.locator("#card #nested")).toHaveAttribute("gz-ready", "");
  expect(await copies(page, "text")).toBe(1);
});

test("a slot that is taken and given again under one lock is in its place after the unlock", async ({
  page,
}) => {
  const form = await holdFormEvents(page);
  await open(page, "/slots?lock=1");

  await form.lock();
  await set(page, { footer: false });
  await set(page, { footer: true, text: "back" });
  await form.release();

  // Nothing on the host changed, so LiveView does not call its hook.
  await expect(footer(page)).toHaveText("back");
  await set(page, { text: "and updates" });
  await expect(footer(page)).toHaveText("and updates");
  expect(await copies(page, "text")).toBe(1);
});

test("an island inside a portal of the page takes props, pushes and replies", async ({ page }) => {
  await open(page, "/slots");
  await expect(page.locator("#portal-target #ported")).toHaveAttribute("gz-ready", "");

  await page.click("#ported .more");
  await expect(page.locator("#ported .said")).toHaveText("replied 2");
  // Its props follow the server, and the island in the slot gets the same value.
  await expect(page.locator("#ported .qty")).toHaveText("2");
  await expect(page.locator("#slotted .qty")).toHaveText("2");
  await page.click("#push-ported");
  await expect(page.locator("#ported .notes")).toHaveText("for ported");
});
