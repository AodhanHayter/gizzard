// UI SDK's components as a user operates them: server-rendered, under a strict Content-Security-Policy, in a form of
// `createForm`, in a form of HEEx and around HEEx.
import { expect, test as base } from "@playwright/test";
import type { Page } from "@playwright/test";

// Each test fails on anything that the page logs as an error or a warning, such as a refusal of the policy.
const test = base.extend<{ problems: Array<string> }>({
  problems: [
    async ({ page }, use) => {
      const problems: Array<string> = [];
      page.on("console", (message) => {
        if (message.type() === "error" || message.type() === "warning") {
          problems.push(message.text());
        }
      });
      page.on("pageerror", (error) => problems.push(String(error)));
      await use(problems);
      expect(problems).toStrictEqual([]);
    },
    { auto: true },
  ],
});

async function visit(page: Page, path: string): Promise<void> {
  await page.goto(path);
  await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible();
  await expect(page.locator("solid-island:not([gz-ready])")).toHaveCount(0);
}

const plan = (page: Page) => page.getByRole("combobox", { name: "Plan" });
const city = (page: Page) => page.getByRole("combobox", { name: "City" });
const email = (page: Page) => page.getByLabel("Email");
const book = (page: Page) => page.getByRole("button", { name: "Book" });

for (const [path, shown] of [
  ["/", ["Basic", 'value="Oslo"']],
  ["/heex", ["Basic"]],
] as const) {
  test(`${path} has the labels of the stored values in the server's HTML`, async ({ page }) => {
    const html = await (await page.request.get(path)).text();
    expect(html).toContain("<solid-island ssr ");
    for (const text of shown) {
      expect(html).toContain(text);
    }
  });

  test(`${path} is filled in with the keyboard, and saved`, async ({ page }) => {
    await visit(page, path);
    await email(page).fill("a@b.c");
    await plan(page).focus();
    await page.keyboard.press("ArrowDown");
    await expect(page.getByRole("listbox")).toBeVisible();
    await page.keyboard.press("f");
    await page.keyboard.press("Enter");
    await expect(plan(page)).toContainText("Flexible");

    await city(page).fill("ber");
    await expect(page.getByRole("option")).toHaveText([/Bergen/u, /Berlin/u, /Bern/u]);
    await page.getByRole("option", { name: "Berlin" }).click();
    await expect(city(page)).toHaveValue("Berlin");

    await book(page).click();
    await expect(page.locator("#saved")).toHaveText("a@b.c: flex to berlin");
    // The server's new form shows.
    await expect(plan(page)).toContainText("Basic");
    await expect(email(page)).toHaveValue("");
  });

  test(`${path} shows the server's error on the control that it is about`, async ({ page }) => {
    await visit(page, path);
    await expect(plan(page)).not.toHaveAttribute("aria-invalid", "true");
    await plan(page).click();
    await page.getByRole("option", { name: "First class" }).click();
    await expect(page.locator("#booking_plan_error")).toHaveText("is sold out");
    await expect(plan(page)).toHaveAttribute("aria-invalid", "true");
    await expect(plan(page)).toHaveAccessibleDescription("is sold out");
    // Not used yet, so not blamed.
    await expect(page.locator("#booking_city_error")).toHaveText("");
  });

  test(`${path} keeps what was chosen when the connection is lost`, async ({ page }) => {
    await visit(page, path);
    await plan(page).click();
    await page.getByRole("option", { name: "First class" }).click();
    await expect(page.locator("#booking_plan_error")).toHaveText("is sold out");
    const socket = page.waitForEvent("websocket");
    await page.evaluate(() => {
      window.liveSocket.disconnect(() => {
        window.liveSocket.connect();
      });
    });
    // A new process has mounted, which only the recovery tells what was chosen.
    await (
      await socket
    ).waitForEvent("framereceived", ({ payload }) => String(payload).includes('"rendered"'));
    await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible();
    await expect(plan(page)).toContainText("First class");
    await expect(page.locator("#booking_plan_error")).toHaveText("is sold out");
  });
}

test("a search that finds nothing says so, and leaving restores the choice", async ({ page }) => {
  await visit(page, "/");
  await city(page).fill("zzz");
  await expect(page.getByText("Nothing found")).toBeVisible();
  await page.keyboard.press("Escape");
  await email(page).focus();
  await expect(city(page)).toHaveValue("Oslo");
});

test("a dialog holds a LiveView form, and the server closes it", async ({ page }) => {
  await visit(page, "/dialog");
  const open = page.getByRole("button", { name: "Add a guest" });
  const dialog = page.getByRole("dialog", { name: "Add a guest" });
  // With the keyboard, because Safari does not focus a button that is clicked, and so nothing could get the focus back.
  await open.press("Enter");
  await expect(dialog).toBeVisible();
  await expect(page.getByLabel("Name")).toBeFocused();

  // LiveView patches the form while it is in the dialog.
  await page.keyboard.press("Enter");
  await expect(dialog.locator("#guest-error")).toHaveText("can't be blank");
  await page.getByLabel("Name").fill("Ann");
  await page.keyboard.press("Enter");
  await expect(dialog).toBeHidden();
  await expect(page.locator("#guests li")).toHaveText(["Ann"]);
  await expect(open).toBeFocused();

  // Closed in the browser, the server knows, so it can open it again.
  for (const close of ["Escape", "Cancel"]) {
    await open.click();
    await expect(dialog).toBeVisible();
    await (close === "Escape"
      ? page.keyboard.press("Escape")
      : dialog.getByRole("button", { name: "Cancel" }).click());
    await expect(dialog).toBeHidden();
  }
});

test("a dialog that is open when the page loads works", async ({ page }) => {
  await visit(page, "/dialog?open");
  const dialog = page.getByRole("dialog", { name: "Add a guest" });
  await expect(dialog).toBeVisible();
  await page.getByLabel("Name").fill("Bo");
  await page.keyboard.press("Enter");
  await expect(dialog).toBeHidden();
  await expect(page.locator("#guests li")).toHaveText(["Bo"]);
});
