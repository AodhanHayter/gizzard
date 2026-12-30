// Uses the page that `install_test.exs` writes as a user does, and fails if a component does not work.
import { chromium, expect } from "@playwright/test";

const url = "http://localhost:4000/gizzard";

// Phoenix starts Vite after it listens, and a page asked for before that is sent without server rendering.
await expect(async () => {
  const response = await fetch("http://localhost:5173/@vite/client");
  expect(response.ok).toBe(true);
}).toPass({ timeout: 120_000 });

const html = await (await fetch(url)).text();
expect(html).toMatch(/<solid-island ssr [^>]*data-name="ui_select"/u);

const browser = await chromium.launch();
try {
  const page = await browser.newPage();
  const problems = [];
  page.on("console", (message) => {
    if (message.type() === "error" || message.text().includes("gizzard GZ")) {
      problems.push(message.text());
    }
  });
  page.on("pageerror", (error) => problems.push(String(error)));
  await page.goto(url);
  await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible();
  await expect(page.locator("solid-island:not([gz-ready])")).toHaveCount(0);

  const plan = page.getByRole("combobox", { name: "Plan" });
  await expect(plan).toContainText("Basic");
  // From UI SDK's stylesheet.
  await expect(plan).toHaveCSS("border-top-style", "solid");
  const save = page.getByRole("button", { name: "Save" });
  const place = await save.boundingBox();
  await plan.click();
  await page.getByRole("option", { name: "Pro" }).click();
  await expect(plan).toHaveAccessibleDescription("is sold out");
  // An error that moves a button takes it from under a click.
  expect(await save.boundingBox()).toEqual(place);

  const city = page.getByRole("combobox", { name: "City" });
  await city.fill("be");
  await page.getByRole("option", { name: "Bern" }).click();
  await expect(city).toHaveValue("Bern");
  await save.click();
  await expect(page.locator("#saved")).toHaveText("pro to bern");

  await page.getByRole("button", { name: "Open" }).click();
  const dialog = page.getByRole("dialog", { name: "Hello" });
  await expect(dialog.locator("#inside")).toHaveText("From LiveView");
  await page.keyboard.press("Escape");
  await expect(dialog).toBeHidden();
  expect(problems).toEqual([]);
  console.log("the components work");
} finally {
  await browser.close();
}
