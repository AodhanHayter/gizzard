// The two failures that have a message of their own. Neither may stop `liveSocket.connect()`.
import { expect, test } from "./fixtures";

for (const [rendering, path] of [
  ["client-rendered", "/stale"],
  ["server-rendered", "/ssr/stale"],
] as const) {
  test(`GZ403: a ${rendering} island from a stale bundle does not start`, async ({
    page,
    problems,
  }) => {
    problems.require(
      /gizzard GZ403: <counter id="stale"> was not started: the browser bundle was built from other declarations/u,
    );
    await page.goto(path);
    await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible();
    await expect(page.locator("#fresh[gz-ready]")).toBeVisible();

    await page.click("#inc");

    await expect(page.locator("#fresh .count")).toHaveText("2");
    await expect(page.locator("#stale[gz-ready]")).toHaveCount(0);
    // The server's HTML stays readable where there is some.
    if (rendering === "server-rendered") {
      await expect(page.locator("#stale .count")).toHaveText("1");
    } else {
      await expect(page.locator("#stale [data-root]")).toBeEmpty();
    }
  });
}

test("GZ402: without the hydration script the islands render in the browser", async ({
  page,
  problems,
}) => {
  problems.require(/gizzard GZ402: the server rendered islands, but the hydration script did not/u);
  // The Content-Security-Policy that stops the script, as each browser reports it.
  problems.allow(/Content.Security.Policy|script-src/u);
  await page.goto("/ssr?csp=1");
  await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible();
  await expect(page.locator("solid-island[gz-ready]")).toHaveCount(3);

  await expect(page.locator("#counter .count")).toHaveText("2");
  await expect(page.locator("#rows li")).toHaveText(["item 1 1", "item 2 2", "item 3 3"]);
  await page.locator("#counter button").click();
  await expect(page.locator("#counter button")).toHaveText("clicked 1");
});
