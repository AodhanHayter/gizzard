// How far the lock of a `phx-change` form reaches. LiveView patches a slot, which it teleports, and a nested
// LiveView at once, whatever form is around them, and so do the islands in there.
import { expect, open, test } from "./fixtures";
import { holdFormEvents, send } from "./stream-page";

const LOCKED = "#form[data-phx-ref-lock]";

test("a stream in a slot or in a nested LiveView follows at once, though a form around it is locked", async ({
  page,
}) => {
  const form = await holdFormEvents(page);
  await open(page, "/form-boundaries");
  await expect(page.locator("#nested-live.phx-connected")).toBeVisible();
  await expect(page.locator("#slot-feed li")).toHaveCount(3);
  await expect(page.locator("#nested-feed li")).toHaveCount(3);
  await form.lock();

  // The rows go away and nothing else changes, so LiveView calls no hook: only the mirror's observer sees it.
  await send(page, [{ op: "clear" }]);

  await expect(page.locator("#nested-feed li")).toHaveCount(0);
  await expect(page.locator("#slot-feed li")).toHaveCount(0);
  await expect(page.locator(LOCKED)).toHaveCount(1);
  await form.release();
});

test("an event of an island in a slot resolves though a form around it is locked", async ({
  page,
}) => {
  const form = await holdFormEvents(page);
  await open(page, "/form-boundaries");

  // The reply takes 500 ms, and the form is locked before it comes.
  await page.click("#in-slot .more");
  await form.lock();

  await expect(page.locator("#in-slot .said")).toHaveText("replied 2");
  await expect(page.locator("#in-slot .qty")).toHaveText("2");
  await expect(page.locator(LOCKED)).toHaveCount(1);
  // The same prop of the island that is in the form itself waits.
  await expect(page.locator("#held .qty")).toHaveText("1");
  await form.release();
  await expect(page.locator("#held .qty")).toHaveText("2");
});

test("an event of an island in a held form ends the form's lock before the server has its change", async ({
  page,
}) => {
  const form = await holdFormEvents(page);
  await open(page, "/form-boundaries");
  await form.lock();

  await page.click("#held .more");

  // The change event is still held back, and never reached the server.
  await expect(page.locator("#held .said")).toHaveText("replied 2");
  await expect(page.locator("#held .qty")).toHaveText("2");
  await expect(page.locator(LOCKED)).toHaveCount(0);
  await expect(page.locator("#form.phx-change-loading")).toHaveCount(0);
  await form.release();
});
