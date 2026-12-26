// The example application as a user sees it: server-rendered, under a strict Content-Security-Policy, and every
// feature that it shows.
import { expect, test as base } from "@playwright/test";
import type { Page } from "@playwright/test";

// Each test fails on anything that the page logs as an error, such as a refusal of the policy or a `GZ` code.
const test = base.extend<{ problems: Array<string> }>({
  problems: [
    async ({ page }, use) => {
      const problems: Array<string> = [];
      page.on("console", (message) => {
        if (message.type() === "error" || message.text().includes("gizzard GZ")) {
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

const visit = async (page: Page, path: string): Promise<void> => {
  await page.goto(path);
  await expect(page.locator(".badge", { hasText: "live" })).toBeVisible();
};

for (const [path, island] of [
  ["/shop", "cart"],
  ["/feed", "feed"],
  ["/panel", "panel"],
  ["/signup", "signup"],
  ["/rsvp", "signup"],
] as const) {
  test(`${path} is rendered on the server and hydrates under the policy`, async ({ page }) => {
    const response = await page.request.get(path);
    expect(response.headers()["content-security-policy"]).toContain("script-src 'nonce-");
    expect(await response.text()).toMatch(new RegExp(`<solid-island ssr [^>]*id="${island}"`, "u"));

    await visit(page, path);
    await expect(page.locator(`#${island}[gz-ready]`)).toBeAttached();
  });
}

test("the installer's example counts its clicks", async ({ page }) => {
  await page.goto("/gizzard");
  await page.getByRole("button", { name: "Clicked 0 times" }).click();
  await expect(page.getByRole("button", { name: "Clicked 1 times" })).toBeVisible();
});

test("the cart removes a line at once, takes a reply and a push, and follows a patch link", async ({
  page,
}) => {
  await visit(page, "/shop");
  const cart = page.locator("#cart");

  await cart.getByRole("button", { name: "More Tea" }).click();
  await expect(cart.getByRole("status")).toHaveText("Now 3");

  await page.getByRole("button", { name: "Restock" }).click();
  await expect(cart.locator("li", { hasText: "Tea" })).toHaveClass(/bg-warning/u);

  await cart.getByRole("link", { name: "price" }).click();
  await expect(page).toHaveURL(/sort=price/u);
  await expect(cart.locator("li").first()).toContainText("Tea");
  await expect(cart.locator("li").nth(1)).toContainText("Cup");

  await cart.getByRole("button", { name: "Remove Cup" }).click();
  await expect(cart.locator("li")).toHaveCount(2);
});

test("the feed mirrors its stream", async ({ page }) => {
  await visit(page, "/feed");
  await page.getByLabel("Line").fill("Hello");
  await page.getByRole("button", { name: "Say" }).click();

  await expect(page.locator("#feed li")).toHaveText(["Hello", "Opened the feed"]);
});

test("the panel's slots are LiveView's, and fold with the panel", async ({ page }) => {
  await visit(page, "/panel");
  const panel = page.locator("#panel");

  await panel.getByRole("button", { name: "Add one" }).click();
  await expect(panel.getByText("1 orders")).toBeVisible();

  await panel.getByRole("button", { name: "Orders" }).click();
  await expect(panel.getByText("1 orders")).toBeHidden();
});

test("the signup validates, takes a guest and a photo, and saves", async ({ page }) => {
  await visit(page, "/signup");
  const signup = page.locator("#signup");

  await signup.getByLabel("Email").fill("a@b.c");
  await signup.getByLabel("Email").fill("");
  await expect(signup.getByText("can't be blank")).toBeVisible();
  await signup.getByLabel("Email").fill("a@b.c");

  await signup.getByRole("button", { name: "Add a guest" }).click();
  await signup.getByLabel("Guest").fill("Ann");

  const chooser = page.waitForEvent("filechooser");
  await signup.getByRole("button", { name: "Choose photos" }).click();
  await (
    await chooser
  ).setFiles({ name: "cat.png", mimeType: "image/png", buffer: Buffer.from("png") });
  await expect(signup.getByText("cat.png")).toBeVisible();

  await signup.getByRole("button", { name: "Sign up" }).click();
  await expect(page.locator("#saved")).toHaveText("Saved a@b.c with cat.png");
  await expect(signup.getByLabel("Email")).toHaveValue("");
});

test("the same island saves an AshPhoenix form", async ({ page }) => {
  await visit(page, "/rsvp");
  const signup = page.locator("#signup");

  await signup.getByLabel("Email").fill("c@d.e");
  await signup.getByRole("button", { name: "Add a guest" }).click();
  await signup.getByLabel("Guest").fill("Bea");
  await signup.getByRole("button", { name: "Sign up" }).click();

  await expect(page.locator("#saved")).toHaveText("Saved c@d.e");
});

test("the links of an island navigate without loading the page again", async ({ page }) => {
  await visit(page, "/");
  await page.evaluate(() => Object.assign(globalThis, { stayed: true }));

  await page.locator("#nav_bar").getByRole("link", { name: "shop" }).click();
  await expect(page.locator("#cart[gz-ready]")).toBeAttached();

  expect(await page.evaluate(() => "stayed" in globalThis)).toBe(true);
});
