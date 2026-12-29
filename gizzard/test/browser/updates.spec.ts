// What an update costs: on the wire, in the DOM, and when an island is removed.
import { expect, open, test } from "./fixtures";

test("changing one field of one row changes one text node and replaces no element", async ({
  page,
}) => {
  await open(page, "/rows");
  const watch = await page.evaluateHandle(() => {
    const root = document.querySelector("#rows [data-root]")!;
    const elements = Array.from(root.querySelectorAll("*"));
    const records: Array<MutationRecord> = [];
    const observer = new MutationObserver((batch) => records.push(...batch));
    observer.observe(root, {
      subtree: true,
      childList: true,
      characterData: true,
      attributes: true,
    });
    return { root, elements, records, observer };
  });

  await page.click("#rename");
  await expect(page.locator("#rows li b").nth(1)).toHaveText("renamed");

  const changes = await watch.evaluate(({ root, elements, records, observer }) => {
    records.push(...observer.takeRecords());
    const nodes = records.flatMap((record) => Array.from(record.addedNodes));
    const gone = records.flatMap((record) => Array.from(record.removedNodes));
    return {
      sameElements: Array.from(root.querySelectorAll("*")).every((el, i) => el === elements[i]),
      elementsAddedOrRemoved: [...nodes, ...gone].filter((node) => node.nodeType === 1).length,
      attributes: records.filter((record) => record.type === "attributes").length,
      // A changed text node, whether its data was rewritten or the node swapped.
      textNodes:
        records.filter((record) => record.type === "characterData").length +
        nodes.filter((node) => node.nodeType === 3).length,
    };
  });

  expect(changes).toEqual({
    sameElements: true,
    elementsAddedOrRemoved: 0,
    attributes: 0,
    textNodes: 1,
  });
});

test("a reordered row keeps its element, matched by id or by the declared key", async ({
  page,
}) => {
  await open(page, "/rows");
  const islands = ["#rows", "#coded_rows"];
  const firstRows = await Promise.all(
    islands.map((island) => page.locator(`${island} li`).first().elementHandle()),
  );

  await page.click("#reverse");

  for (const [index, island] of islands.entries()) {
    await expect(page.locator(`${island} li`)).toHaveText(["item 3 3", "item 2 2", "item 1 1"]);
    // The row that was first moved to the end, and was not rewritten where it stood.
    expect(
      await firstRows[index]?.evaluate((row) => row === row.parentElement?.lastElementChild),
    ).toBe(true);
  }
});

test("a change to one prop sends that prop and no other", async ({ page }) => {
  const frames: Array<string> = [];
  page.on("websocket", (socket) => {
    socket.on("framereceived", ({ payload }) => frames.push(String(payload)));
  });
  await open(page, "/toggle");
  const from = frames.length;

  await page.click("#inc");
  await expect(page.locator("#stays .count")).toHaveText("2");

  const sent = frames.slice(from).join("");
  expect(sent).toContain("2");
  // The island's other prop, `label`, did not change.
  expect(sent).not.toContain("stays");
});

test("an island removed by :if cleans up at once, and one added later renders", async ({
  page,
}) => {
  await open(page, "/toggle");
  await expect(page.locator("#late .count")).toHaveText("1");

  // Whether the cleanup had run by the first task after the element left the page.
  const cleanedUp = page.evaluate(
    () =>
      new Promise<boolean>((resolve) => {
        const observer = new MutationObserver(() => {
          if (document.querySelector("#late") === null) {
            observer.disconnect();
            setTimeout(() => {
              resolve(window.cleanups?.includes("late") === true);
            });
          }
        });
        observer.observe(document.body, { childList: true, subtree: true });
      }),
  );
  await page.click("#toggle");

  expect(await cleanedUp).toBe(true);
  expect(await page.evaluate(() => window.cleanups)).toEqual(["late"]);

  await page.click("#inc");
  await page.click("#toggle");

  await expect(page.locator("#late .count")).toHaveText("2");
  await page.locator("#late button").click();
  await expect(page.locator("#late button")).toHaveText("clicked 1");
});
