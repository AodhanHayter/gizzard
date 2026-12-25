import { expect, open, test } from "./fixtures";

test("islands that throw, in a render or in an effect, leave the others updating", async ({
  page,
  problems,
}) => {
  // One island throws as it first renders, one when an update renders it again, one in an effect.
  for (const island of ['boom_render id="boom-now"', 'boom_render id="boom-later"']) {
    problems.require(new RegExp(`gizzard GZ405: <.${island}> failed`, "u"));
  }
  problems.require(/gizzard GZ405: <\.boom_effect id="boom_effect"> failed/u);
  await open(page, "/isolation");
  await expect(page.locator("#boom-now [data-root]")).toBeEmpty();
  await expect(page.locator("#boom-later")).toHaveText("rendered 0");
  await expect(page.locator("#boom_effect")).toHaveText("effect 0");

  // The islands that fail now come before the good one, so LiveView updates them first.
  await page.click("#inc");
  await expect(page.locator("#good .count")).toHaveText("1");
  await expect(page.locator("#boom-later [data-root]")).toBeEmpty();
  await expect(page.locator("#boom_effect [data-root]")).toBeEmpty();

  await page.click("#inc");
  await expect(page.locator("#good .count")).toHaveText("2");
  await page.locator("#good button").click();
  await expect(page.locator("#good button")).toHaveText("clicked 1");
});
