// The team board as its visitors use it. The simulated colleagues are off: see `playwright.config.ts`.
import { expect } from "@playwright/test";
import type { Locator, Page } from "@playwright/test";

import { test, visit } from "./page";

const card = (page: Page, title: string): Locator =>
  page.locator("[data-card]", { hasText: title });
const column = (page: Page, id: string): Locator => page.locator(`[data-column="${id}"]`);

/** Adds a card with a title of its own, so that the tests do not move each other's. */
const addCard = async (page: Page, name: string, to: string): Promise<string> => {
  const title = `${name} ${Math.random().toString(36).slice(2, 8)}`;
  await page.getByRole("region", { name: to }).getByRole("button", { name: "Add a card" }).click();
  await page.getByLabel(`New card in ${to}`).fill(title);
  await page.keyboard.press("Enter");
  await page.keyboard.press("Escape");
  await expect(card(page, title)).toBeVisible();
  return title;
};

/**
 * Takes a card to a column, and leaves the button of the mouse down. The other tests move cards on the same board, so
 * the card can be elsewhere when the button goes down. Then the hand is opened, and it aims again.
 */
const carry = async (page: Page, title: string, to: string): Promise<void> => {
  const hand = page.locator(".in-hand");
  await expect(async () => {
    await card(page, title).scrollIntoViewIfNeeded();
    const from = await card(page, title).boundingBox();
    const list = await column(page, to).boundingBox();
    if (!from || !list) {
      throw new Error("It is not on the screen");
    }
    await page.mouse.move(from.x + from.width / 2, from.y + from.height / 2);
    await page.mouse.down();
    // The page may have scrolled to the card.
    await page.mouse.move(list.x + 60, Math.max(120, list.y + 4), { steps: 8 });
    try {
      await expect(hand).toContainText(title, { timeout: 200 });
    } catch (error) {
      if (await hand.isVisible()) {
        await page.keyboard.press("Escape");
      }
      await page.mouse.up();
      throw error;
    }
  }).toPass();
};

test("a card is in its column before the server answers, for the others after it, and Undo takes it back", async ({
  page,
  browser,
}) => {
  await visit(page, "/board");
  const title = await addCard(page, "Move", "Ideas");
  const other = await browser.newPage();
  await visit(other, "/board");
  await expect(column(other, "ideas")).toContainText(title);

  await page.getByRole("button", { name: "400 ms" }).click();
  await carry(page, title, "doing");
  await page.mouse.up();
  await expect(column(page, "doing")).toContainText(title, { timeout: 200 });
  await expect(column(other, "doing")).toContainText(title);

  await page.getByRole("button", { name: "None" }).click();
  await page.keyboard.press("ControlOrMeta+z");
  await expect(column(page, "ideas")).toContainText(title);
  await expect(column(other, "ideas")).toContainText(title);
  await other.close();
});

test("the others see who carries which card", async ({ page, browser }) => {
  await visit(page, "/board");
  const title = await addCard(page, "Carry", "Ideas");
  const other = await browser.newPage();
  await visit(other, "/board");

  await carry(page, title, "next");
  const carried = other.locator(".carried", { hasText: title });
  await expect(carried).toBeVisible();
  await expect(other.locator(".cursor", { has: carried })).toContainText(/Guest \d+/u);

  await page.mouse.up();
  await expect(carried).toHaveCount(0);
  await expect(column(other, "next")).toContainText(title);
  await other.close();
});

test("a move that the server refuses goes back, and the board says so", async ({ page }) => {
  await visit(page, "/board");
  const title = await addCard(page, "Refuse", "Ideas");
  await page.getByRole("checkbox", { name: "Refuse my next move" }).check();

  await carry(page, title, "done");
  await page.mouse.up();

  await expect(page.locator(".notice")).toContainText("The server refused");
  await expect(column(page, "ideas")).toContainText(title);
  await expect(page.getByRole("button", { name: "Undo" })).toBeDisabled();

  await carry(page, title, "done");
  await page.mouse.up();
  await expect(page.getByRole("button", { name: "Undo" })).toBeEnabled();
  await expect(column(page, "done")).toContainText(title);
});

test("chosen cards travel together, and Escape leaves everything where it was", async ({
  page,
}) => {
  await visit(page, "/board");
  const first = await addCard(page, "First", "Ideas");
  const second = await addCard(page, "Second", "Ideas");
  await card(page, first).click({ modifiers: ["Shift"] });
  await card(page, second).click({ modifiers: ["Shift"] });

  await carry(page, second, "check");
  await expect(page.locator(".in-hand")).toHaveAttribute("data-many", "2");
  await page.keyboard.press("Escape");
  await page.mouse.up();
  await expect(column(page, "ideas")).toContainText(first);
  await expect(column(page, "ideas")).toContainText(second);

  await carry(page, second, "check");
  await page.mouse.up();
  await expect(column(page, "check")).toContainText(new RegExp(`${first}.*${second}`, "u"));
});

test("the keyboard moves a card", async ({ page }) => {
  await visit(page, "/board");
  const title = await addCard(page, "Keys", "Ideas");
  await card(page, title).focus();
  await page.keyboard.press("Space");
  await expect(card(page, title)).toHaveAttribute("data-lifted", "");
  await page.keyboard.press("ArrowRight");
  await expect(column(page, "next")).toContainText(title);
  await expect(card(page, title)).toBeFocused();
  await page.keyboard.press("Space");

  await expect(card(page, title)).not.toHaveAttribute("data-lifted", "");
  await page.reload();
  await expect(column(page, "next")).toContainText(title);
});

test("the search finds a card, and a card moved while others are hidden lands beside the right one", async ({
  page,
}) => {
  await visit(page, "/board");
  const title = await addCard(page, "Needle", "Ideas");
  await page.getByRole("searchbox", { name: "Search" }).fill(title.toUpperCase());
  await expect(page.locator("[data-card]")).toHaveCount(1);

  await carry(page, title, "doing");
  await page.mouse.up();
  await expect(column(page, "doing")).toContainText(title);
  await page.getByRole("searchbox", { name: "Search" }).fill("");
  await expect(column(page, "doing").locator("[data-card]").nth(1)).toBeVisible();
});

test("a card opens in the URL, and LiveView edits it while it is open", async ({ page }) => {
  await visit(page, "/board");
  const title = await addCard(page, "Open", "Ideas");
  await card(page, title).click();
  await expect(page).toHaveURL(/card=c/u);

  await page.getByLabel("Title").fill(`${title} again`);
  await expect(card(page, `${title} again`)).toBeVisible();
  await page.getByLabel("Owner").selectOption("Lin");
  await expect(card(page, title).locator(".face-lin")).toBeVisible();
  await page.getByLabel("Comment").fill("Hello");
  await page.getByRole("button", { name: "Send", exact: true }).click();
  await expect(card(page, title)).toContainText("1 comment");

  await page.goBack();
  await expect(page.locator(".sheet")).not.toHaveAttribute("data-open", "");
  await page.goForward();
  await expect(page.getByLabel("Title")).toHaveValue(`${title} again`);
  await page.getByRole("button", { name: "Close" }).click();
  await expect(page).toHaveURL(/board$/u);
});

test("the plain version moves the same cards with buttons", async ({ page }) => {
  await visit(page, "/board");
  const title = await addCard(page, "Plain", "Ideas");
  await page.getByRole("link", { name: "LiveView only" }).click();

  await page.getByRole("button", { name: `Move right: ${title}` }).click();
  await expect(page.locator("#plain .column").nth(1)).toContainText(title);
  await expect(page.locator("#lab-saved")).toHaveText(/\d ms/u);
});
