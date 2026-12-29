// A form of a record of which the user may not see everything: what is hidden is neither sent to the browser nor
// overwritten by a submit. The page is `StaffLive`, whose hidden texts are all marked SECRET.
import type { Locator, Page } from "@playwright/test";

import { expect, open, test } from "./fixtures.js";

interface Server {
  role: "admin" | "clerk";
  saves: number;
  /** The names of the last params, without the markers of LiveView and AshPhoenix. */
  sent: Array<string>;
  /** The names of the stored values that are not what they were at first. */
  changed: Array<string>;
  name: string;
  office: string;
  desks: Array<string>;
}

async function server(page: Page): Promise<Server> {
  const value: unknown = JSON.parse((await page.locator("#server").textContent()) ?? "{}");
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- the test page wrote this text
  return value as Server;
}

// What a clerk may see, as a browser submits it.
const VISIBLE = ["desks.0.id", "desks.0.name", "desks.1.id", "desks.1.name", "name", "office.id"];
const inIsland = (page: Page, selector: string) => page.locator(`solid-island ${selector}`);
const idle = (page: Page) => expect(page.locator("#state")).toContainText("pending:false");
const count = (controls: Locator, what: "checked" | "name") =>
  controls.evaluateAll(
    (all: Array<HTMLInputElement>, key) => all.filter((one) => Boolean(one[key])).length,
    what,
  );

// Every control of a hidden field is disabled, holds nothing and has no name to be sent by.
async function expectHidden(page: Page): Promise<void> {
  const texts = inIsland(page, ":is(.salary, .motto, .home)");
  const boxes = inIsland(page, ":is(.level, .remote, .office-alarm, .desk-alarm)");
  await expect(texts).toHaveCount(3);
  await expect(boxes).toHaveCount(6);
  for (const control of [...(await texts.all()), ...(await boxes.all())]) {
    await expect(control).toBeDisabled();
  }
  for (const text of await texts.all()) {
    await expect(text).toHaveValue("");
  }
  await expect(inIsland(page, ".badges")).toBeDisabled();
  await expect(inIsland(page, ".badges")).toHaveValues([]);
  await expect(inIsland(page, ".cabin")).toHaveCount(0);
  expect(await count(boxes, "checked")).toBe(0);
  expect(await count(texts, "name")).toBe(0);
  expect(await count(boxes, "name")).toBe(0);
  await expect(page.locator("#available")).toHaveText(
    "[true,false,false,false,false,false,false,false]",
  );
  await expect(page.locator("#values")).toHaveText('["","","","",[],""]');
}

for (const [rendering, path] of [
  ["client-rendered", "/staff"],
  ["server-rendered", "/ssr/staff"],
] as const) {
  test(`a ${rendering} form leaves what the user may not see as it is, and out of the page`, async ({
    page,
  }) => {
    const frames: Array<string> = [];
    page.on("websocket", (socket) => {
      socket.on("framereceived", ({ payload }) => frames.push(payload.toString()));
      socket.on("framesent", ({ payload }) => frames.push(payload.toString()));
    });
    const response = await page.goto(path);
    const served = (await response?.text()) ?? "";
    await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible();
    await expect(page.locator("solid-island:not([gz-ready])")).toHaveCount(0);
    await expectHidden(page);

    await inIsland(page, ".name").fill("Bea");
    await inIsland(page, ".office").fill("Rome");
    await inIsland(page, ".desk-name").first().fill("1st");
    await expect.poll(async () => (await server(page)).sent).toEqual([...VISIBLE, "office.name"]);
    await idle(page);
    await expectHidden(page);
    await page.locator("#submit").click();

    await expect.poll(async () => (await server(page)).saves).toBe(1);
    expect(await server(page)).toMatchObject({
      sent: [...VISIBLE, "office.name"],
      changed: [],
      name: "Bea",
      office: "Rome",
      desks: ["1st", "two"],
    });
    await expectHidden(page);

    // What may be seen did arrive by both routes, so the searches below can fail.
    expect(served).toContain("Oslo");
    expect(frames.join("")).toContain("Rome");
    expect(served).not.toContain("SECRET");
    expect(await page.content()).not.toContain("SECRET");
    expect(frames.filter((frame) => frame.includes("SECRET"))).toEqual([]);
  });
}

test("a control that the component enables, and a list that it adds to, still send nothing", async ({
  page,
}) => {
  await open(page, "/staff");
  // Not `check()`: the runtime may take the tick away again, because the field holds nothing.
  await page.locator("#enabled-box").click();
  await page.locator("#enabled-text").fill("typed");
  await page.locator("#set-hidden").click();
  await page.locator("#add-cabin").click();
  await inIsland(page, ".name").fill("Bea");
  await expect.poll(async () => (await server(page)).sent).toContain("name");
  await idle(page);
  await page.locator("#submit").click();

  await expect.poll(async () => (await server(page)).saves).toBe(1);
  expect(await server(page)).toMatchObject({
    sent: [...VISIBLE, "office.name"],
    changed: [],
    name: "Bea",
  });
});

test("a field that becomes hidden drops what it showed and what was typed, and comes back", async ({
  page,
}) => {
  await open(page, "/staff?role=admin");
  await expect(inIsland(page, ".salary")).toHaveValue("SECRET-salary");
  await expect(inIsland(page, ".remote")).toBeChecked();
  await expect(inIsland(page, ".badges")).toHaveValues(["key"]);
  await expect(inIsland(page, ".cabin")).toHaveValue("SECRET-cabin");
  await inIsland(page, ".remote").uncheck();
  await inIsland(page, ".badges").selectOption(["car"]);
  await inIsland(page, ".salary").fill("typed");

  // Pushed without a click, so that the focus stays in the control.
  await page.evaluate(() => {
    const button = document.querySelector("#clerk");
    if (button !== null) {
      const command = ["push", { event: "show_to", value: { role: "clerk" } }];
      window.liveSocket.execJS(button, JSON.stringify([command]));
    }
  });
  await expect.poll(async () => (await server(page)).role).toBe("clerk");
  await expectHidden(page);
  await inIsland(page, ".name").fill("Bea");
  await expect.poll(async () => (await server(page)).sent).toContain("name");
  await idle(page);
  await page.locator("#submit").click();
  await expect.poll(async () => (await server(page)).saves).toBe(1);
  expect(await server(page)).toMatchObject({ changed: [], name: "Bea" });

  // The first record's values again, and not what was typed for them.
  await page.locator("#admin").click();
  await expect(inIsland(page, ".salary")).toBeEnabled();
  await expect(inIsland(page, ".salary")).toHaveValue("SECRET-salary");
  await expect(inIsland(page, ".remote")).toBeChecked();
  await expect(inIsland(page, ".badges")).toHaveValues(["key"]);
  await inIsland(page, ".salary").fill("less");
  await inIsland(page, ".remote").uncheck();
  await idle(page);
  await page.locator("#submit").click();
  await expect.poll(async () => (await server(page)).changed).toEqual(["remote", "salary"]);
});
