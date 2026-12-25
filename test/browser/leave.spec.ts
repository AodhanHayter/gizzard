// What becomes of an event that has no reply yet when its island's LiveView goes away: a link is followed, the
// socket drops, or the parent of a nested LiveView crashes. Also islands in nested and sticky LiveViews, which
// LiveView destroys, or keeps, where it only disconnects the main one.
import type { Page } from "@playwright/test";

import { expect, open, test } from "./fixtures";

const panel = (page: Page, id: string) => ({
  host: page.locator(`#${id}`),
  qty: page.locator(`#${id} .qty`),
  said: page.locator(`#${id} .said`),
  status: page.locator(`#${id} .status`),
  notes: page.locator(`#${id} .notes li`),
  more: () => page.click(`#${id} .more`),
});

const noReply = (id: string) =>
  new RegExp(`^Error: gizzard GZ411: <\\.panel id="${id}"> got no reply to "slow": `, "u");

const refused = (page: Page) => page.evaluate(() => window.refused);
const replied = (page: Page) => page.evaluate(() => window.replied);
const disconnect = (page: Page) =>
  page.evaluate(() => {
    window.liveSocket.disconnect();
  });
const connect = (page: Page) =>
  page.evaluate(() => {
    window.liveSocket.connect();
  });

// Long enough for the event to be out, and less than the 300 or 400 ms that the server takes over it.
const inFlight = (page: Page) => page.waitForTimeout(100);

async function openLeave(page: Page, path = "/leave") {
  await open(page, path);
  await expect(page.locator("#nested-panel.phx-connected")).toBeVisible();
  await expect(page.locator("#nested-todos.phx-connected")).toBeVisible();
}

test("an event in flight when a navigate link is followed is refused", async ({ page }) => {
  await openLeave(page);

  await panel(page, "a").more();
  await inFlight(page);
  await page.click("#navigate");

  await expect(page.locator("#page")).toHaveText("other");
  await expect.poll(() => refused(page)).toMatch(noReply("a"));
  expect(await replied(page)).toBeUndefined();
});

test("an event in flight in a nested LiveView when a navigate link is followed is refused", async ({
  page,
}) => {
  await openLeave(page);

  await panel(page, "inner").more();
  await inFlight(page);
  await page.click("#navigate");

  await expect(page.locator("#page")).toHaveText("other");
  await expect.poll(() => refused(page)).toMatch(noReply("inner"));
});

test("an event of an island in a nested LiveView is replied to, with its props and pushes", async ({
  page,
}) => {
  await openLeave(page);
  const inner = panel(page, "inner");

  await inner.more();

  await expect(inner.said).toHaveText("replied 2");
  await expect(inner.qty).toHaveText("2");
  await expect(inner.notes).toHaveText(["set 2"]);
  await expect(panel(page, "a").qty).toHaveText("1");
});

for (const [what, leave, comeBack] of [
  ["the socket drops", disconnect, connect],
  ["its parent crashes", (page: Page) => page.click("#crash"), () => Promise.resolve()],
] as const) {
  test(`an island in a nested LiveView when ${what} is told so, and starts again`, async ({
    page,
  }) => {
    await openLeave(page);
    const inner = panel(page, "inner");
    await expect(inner.status).toHaveText("online 0");
    const first = await page.locator("#inner-pid").textContent();
    const island = await inner.host.elementHandle();

    await inner.more();
    await inFlight(page);
    await leave(page);

    await expect(inner.said).toHaveText(noReply("inner"));
    await expect(inner.status).toHaveText("offline 0");
    await comeBack(page);

    // LiveView builds the elements of a nested LiveView anew when its parent joins again. So this is a new island,
    // which has seen one server process, and its generation() is 0.
    await expect(page.locator("#inner-pid")).not.toHaveText(first ?? "", { timeout: 15_000 });
    expect(await island?.evaluate((element) => element.isConnected)).toBe(false);
    await expect(inner.status).toHaveText("online 0");
    await expect(inner.qty).toHaveText("1");
    await inner.more();
    await expect(inner.said).toHaveText("replied 2");
    await expect(inner.qty).toHaveText("2");
    await expect(inner.notes).toHaveText(["set 2"]);
  });

  test(`an optimistic change in a nested LiveView is undone when ${what}`, async ({ page }) => {
    await openLeave(page);
    const titles = page.locator("#todos li span");
    const first = await page.locator("#inner-pid").textContent();

    await page.getByLabel("New todo").fill("Tea");
    await page.click("#todos .add");
    await expect(titles).toHaveText(["Milk", "Rent", "Tea"], { timeout: 200 });
    await leave(page);

    await expect(page.getByRole("alert")).toHaveText("Not saved. Try again.");
    await expect(titles).toHaveText(["Milk", "Rent"]);
    await comeBack(page);

    await expect(page.locator("#inner-pid")).not.toHaveText(first ?? "", { timeout: 15_000 });
    await page.getByLabel("New todo").fill("Tea");
    await page.click("#todos .add");
    await expect(page.locator("#server")).toHaveText("Milk,Rent,Tea");
    await expect(titles).toHaveText(["Milk", "Rent", "Tea"]);
  });
}

test("an event of a nested LiveView while the socket is down is refused at once, and a command runs", async ({
  page,
}) => {
  await openLeave(page);
  const inner = panel(page, "inner");
  await disconnect(page);
  await expect(inner.status).toHaveText("offline 0");

  await inner.more();
  await expect(inner.said).toHaveText(noReply("inner"));
  // JS commands need no server.
  await page.click("#inner .js");
  await expect(inner.host).toHaveClass(/touched/u);

  await connect(page);
  await expect(inner.status).toHaveText("online 0");
  await expect(inner.qty).toHaveText("1");
});

test("an event that waits for a lock in a nested LiveView settles when its parent crashes", async ({
  page,
}) => {
  await openLeave(page, "/leave?form=1");
  const titles = page.locator("#todos li span");
  await page.getByLabel("New todo").fill("Tea");
  await page.click("#todos .add");
  await inFlight(page);
  await page.locator("#native").pressSequentially("z");
  // The event has been replied to after 300 ms, and the form is locked for 500 ms more.
  await page.waitForTimeout(400);
  await expect(page.locator("#around.phx-change-loading")).toBeVisible();

  await page.click("#crash");

  await expect(titles).toHaveText(["Milk", "Rent"]);
  await expect(page.getByRole("alert")).toHaveCount(0);
});

test("an event whose reply comes after its island was removed still resolves", async ({ page }) => {
  await openLeave(page);

  // In one task, so that the event is out before the server's removal arrives.
  await page.evaluate(() => {
    document.querySelector<HTMLElement>("#remove-a")?.click();
    document.querySelector<HTMLElement>("#a .more")?.click();
  });

  await expect(panel(page, "a").host).toHaveCount(0);
  await expect.poll(() => replied(page)).toBe(2);
  expect(await refused(page)).toBeUndefined();
});

test("an event whose reply removes its island resolves in a portal too", async ({ page }) => {
  await openLeave(page);

  await panel(page, "portal").more();

  await expect(panel(page, "portal").host).toHaveCount(0);
  await expect.poll(() => replied(page)).toBe(2);
  expect(await refused(page)).toBeUndefined();
});

test("an island in a sticky LiveView keeps its event through a navigation", async ({ page }) => {
  await open(page, "/sticky");
  await expect(page.locator("[data-phx-session]:not([data-phx-main]).phx-connected")).toBeVisible();
  const inner = panel(page, "inner");

  await inner.more();
  await expect(inner.said).toHaveText("replied 2");
  await expect(inner.qty).toHaveText("2");
  await expect(inner.notes).toHaveText(["set 2"]);

  await inner.more();
  await inFlight(page);
  await page.click("#other");
  await expect(page.locator("#page")).toHaveText("other");

  await expect(inner.said).toHaveText("replied 3");
  await expect(inner.qty).toHaveText("3");
  await expect(inner.notes).toHaveText(["set 2", "set 3"]);
  await expect(inner.status).toHaveText("online 0");

  // LiveView joins a sticky one again by itself, and keeps its elements.
  await disconnect(page);
  await expect(inner.status).toHaveText("offline 0");
  await connect(page);
  await expect(inner.status).toHaveText("online 1");
  await expect(inner.qty).toHaveText("1");
});
