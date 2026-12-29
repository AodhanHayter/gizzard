// Ash data in the browser: what a private attribute, a forbidden field, an embedded private attribute and a
// page's `rerun` hold is in no document and no WebSocket frame. The values are all marked SECRET.
import { expect, test } from "./fixtures";

for (const [rendering, path] of [
  ["client-rendered", "/ash"],
  ["server-rendered", "/ssr/ash"],
] as const) {
  test(`no private or forbidden Ash value reaches a ${rendering} page`, async ({ page }) => {
    const frames: Array<string> = [];
    page.on("websocket", (socket) => {
      socket.on("framereceived", ({ payload }) => frames.push(payload.toString()));
      socket.on("framesent", ({ payload }) => frames.push(payload.toString()));
    });
    const response = await page.goto(path);
    const served = (await response?.text()) ?? "";
    await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible();
    await expect(page.locator("#person_card[gz-ready]")).toBeVisible();

    await expect(page.locator("#person_card h4")).toHaveText("Ann");
    await page.click("#rename");
    await expect(page.locator("#person_card h4")).toHaveText("Bea");
    await expect(page.locator("#person_card .city")).toHaveText("Oslo");
    await expect(page.locator("#person_card .page")).toHaveText("1");

    // The values that may be seen did arrive by both routes, so the searches below can fail.
    expect(served).toContain("Oslo");
    expect(frames.join("")).toContain("Bea");

    expect(served).not.toContain("SECRET");
    expect(await page.content()).not.toContain("SECRET");
    expect(frames.join("")).not.toContain("SECRET");
  });
}
