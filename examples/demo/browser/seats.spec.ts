// The seat map as two buyers use it. The simulated ones are off: see `playwright.config.ts`.
import { expect } from "@playwright/test";
import type { Locator, Page } from "@playwright/test";

import { test, visit } from "./page";

const seat = (page: Page, id: string): Locator => page.locator(`[data-seat="${id}"]`);

/** Free seats of the balcony. The server keeps what earlier tests bought. */
const freeSeats = async (page: Page): Promise<Array<{ id: string; name: string }>> => {
  const ids = await page
    .locator('[data-seat^="B-"][data-state="free"]')
    .evaluateAll((seats) => seats.map((element) => element.getAttribute("data-seat") ?? ""));
  // Anywhere among them, since the tests of a repeated run do not wait for each other.
  const from = Math.floor(Math.random() * (ids.length - 3));
  return ids.slice(from).map((id) => {
    const [, row, number] = id.split("-");
    return { id, name: `Balcony, row ${row}, seat ${number}` };
  });
};

test("the hall is in the first response, and shows without JavaScript", async ({ browser }) => {
  const context = await browser.newContext({ javaScriptEnabled: false });
  const page = await context.newPage();
  await page.goto("/seats");

  await expect(page.locator("#seat_map [data-seat]")).toHaveCount(1915);
  await expect(page.locator('#seat_map [data-state="sold"]').first()).toBeVisible();
  await expect(page.getByRole("img", { name: "The stage from" })).toBeVisible();
  await context.close();
});

test("a seat is in the basket before the server answers, and then in the other buyer's hall", async ({
  page,
  browser,
  problems,
}) => {
  await visit(page, "/seats");
  const [wanted] = await freeSeats(page);
  if (!wanted) {
    throw new Error("The balcony is full");
  }
  const other = await browser.newPage();
  await visit(other, "/seats");

  await page.getByRole("button", { name: "400 ms" }).click();
  await seat(page, wanted.id).click();
  // The delay is 400 ms, so what shows within half of it is no answer.
  await expect(seat(page, wanted.id)).toHaveAttribute("data-state", "mine", { timeout: 200 });
  await expect(page.locator(".basket li[data-waiting]")).toContainText(wanted.name, {
    timeout: 100,
  });

  await expect(seat(other, wanted.id)).toHaveAttribute("data-state", "held");
  await expect(page.locator(".basket li[data-waiting]")).toHaveCount(0);
  await expect(page.locator("#order")).toBeVisible();

  await page.getByRole("button", { name: `Give back ${wanted.name}` }).click();
  await expect(seat(other, wanted.id)).toHaveAttribute("data-state", "free");
  await other.close();
  expect(problems).toStrictEqual([]);
});

test("of two buyers who click the same seat one gets it, and the other's basket is as it was", async ({
  page,
  browser,
}) => {
  await visit(page, "/seats");
  const [mine, theirs, both] = await freeSeats(page);
  if (!mine || !theirs || !both) {
    throw new Error("The balcony is full");
  }
  const other = await browser.newPage();
  await visit(other, "/seats");
  await seat(page, mine.id).click();
  await seat(other, theirs.id).click();
  await expect(page.locator("#order")).toBeVisible();
  await expect(other.locator("#order")).toBeVisible();

  await Promise.all(
    [page, other].map(async (buyer) => {
      await buyer.getByRole("button", { name: "400 ms" }).click();
      await seat(buyer, both.id).dispatchEvent("click");
    }),
  );

  const outcomeOf = async (buyer: Page) => ({
    state: await seat(buyer, both.id).getAttribute("data-state"),
    seats: await buyer.locator(".basket li:not([data-waiting])").count(),
    told: await buyer.getByText("Somebody was faster.").isVisible(),
  });
  await expect(async () => {
    const outcomes = await Promise.all([page, other].map(outcomeOf));
    expect(outcomes).toContainEqual({ state: "mine", seats: 2, told: false });
    expect(outcomes).toContainEqual({ state: "held", seats: 1, told: true });
  }).toPass();
  await other.close();
});

test("a rival takes the next seat, and the one after it is yours again", async ({ page }) => {
  await visit(page, "/seats");
  const [lost, next] = await freeSeats(page);
  if (!lost || !next) {
    throw new Error("The balcony is full");
  }
  await page.getByRole("checkbox", { name: "Beat me to the next seat" }).check();
  await seat(page, lost.id).click();

  await expect(page.getByRole("status")).toContainText(`${lost.name} is taken`);
  await expect(seat(page, lost.id)).toHaveAttribute("data-state", "held");
  await expect(page.locator(".basket li")).toHaveCount(0);

  await seat(page, next.id).click();
  await expect(page.locator(".basket li")).toHaveCount(1);
});

test("the map zooms with the wheel, moves with a drag that picks no seat, and flies to the best", async ({
  page,
}) => {
  await visit(page, "/seats");
  const plan = page.locator(".hall-svg > g");
  await page.locator(".hall-svg").hover();
  await page.mouse.wheel(0, -600);
  await expect(plan).not.toHaveAttribute("transform", "translate(0 0) scale(1)");
  await expect(page.locator(".seat-number").first()).toBeVisible();

  const before = await plan.getAttribute("transform");
  await page.mouse.down();
  await page.mouse.move(300, 300, { steps: 5 });
  await page.mouse.up();
  await expect(plan).not.toHaveAttribute("transform", before ?? "");
  await expect(page.locator(".basket li")).toHaveCount(0);

  await page.getByRole("button", { name: "3", exact: true }).click();
  await page.getByRole("button", { name: "Best together" }).click();
  await expect(page.locator(".basket li")).toHaveCount(3);
  await expect(page.locator('[data-state="mine"]').first()).toBeInViewport();
});

test("the keyboard finds a seat, holds it and gives it back", async ({ page }) => {
  await visit(page, "/seats");
  const map = page.getByRole("listbox");
  await map.focus();
  // The first key shows where the cursor is.
  await page.keyboard.press("ArrowDown");
  const cursor = page.getByRole("option");
  await expect(cursor).toHaveAccessibleName(/^Stalls, row H, seat 25/u);
  for (let row = 0; row < 5; row += 1) {
    await page.keyboard.press("ArrowDown");
  }
  await expect(cursor).toHaveAccessibleName(/^Stalls, row N/u);

  // Not every seat is free.
  await expect(async () => {
    await page.keyboard.press("ArrowRight");
    await expect(cursor).toHaveAccessibleName(/free$/u, { timeout: 50 });
  }).toPass();
  await page.keyboard.press("Enter");
  await expect(cursor).toHaveAccessibleName(/mine$/u);
  await expect(page.locator(".basket li")).toHaveCount(1);
  await page.keyboard.press("Enter");
  await expect(page.locator(".basket li")).toHaveCount(0);
});

test("the checkout is a LiveView form, and a hold survives a lost connection", async ({ page }) => {
  await visit(page, "/seats");
  const [wanted] = await freeSeats(page);
  if (!wanted) {
    throw new Error("The balcony is full");
  }
  await seat(page, wanted.id).click();
  await expect(page.locator("#order")).toBeVisible();

  await page.evaluate(() => {
    window.liveSocket.disconnect(() => {
      window.liveSocket.connect();
    });
  });
  await expect(page.locator(".badge", { hasText: "live" })).toBeVisible();
  await expect(page.locator(".basket li")).toContainText(wanted.name);

  await page.getByLabel("Name").fill("Ann");
  await page.getByLabel("Email").fill("nowhere");
  await page.getByRole("button", { name: "Pay $32" }).click();
  await expect(page.getByText("needs an @ and no spaces")).toBeVisible();
  await page.getByLabel("Email").fill("ann@example.com");
  await page.getByRole("button", { name: "Pay $32" }).click();

  await expect(page.locator("#sold")).toContainText("1 ticket for ann@example.com");
  await expect(seat(page, wanted.id)).toHaveAttribute("data-state", "sold");
  await expect(page.locator(".basket li")).toHaveCount(0);
});

test("the plain version holds the same seats, and the strip measures both", async ({ page }) => {
  await visit(page, "/seats");
  const [first, second] = await freeSeats(page);
  if (!first || !second) {
    throw new Error("The balcony is full");
  }
  await seat(page, first.id).click();
  await expect(page.locator("#lab-saved")).toHaveText(/\d ms/u);

  await page.getByRole("link", { name: "LiveView only" }).click();
  await expect(page.locator(`#seat-${first.id}`)).toHaveAttribute("data-state", "mine");
  await page.locator(`#seat-${second.id}`).click();
  await expect(page.locator("#plain .basket li")).toHaveCount(2);

  await page.locator(".lab").getByRole("link", { name: "Gizzard" }).click();
  await expect(page.locator("#seat_map .basket li")).toHaveCount(2);
});
