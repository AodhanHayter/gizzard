// The client runtime's diagnostics in a browser. None may stop `liveSocket.connect()`. Their full texts are in
// messages.spec.ts.
import type { Page } from "@playwright/test";

import { expect, open, test } from "./fixtures";

// What a server built from newer declarations than the bundle would send: another digest on one island. It is
// written before the first module script runs, as if the server had sent it.
async function serveStale(page: Page): Promise<void> {
  await page.addInitScript(() => {
    document.addEventListener("readystatechange", () => {
      if (document.readyState === "interactive") {
        document.querySelector("#stale")?.setAttribute("data-schema", "0");
      }
    });
  });
}

for (const [rendering, path] of [
  ["client-rendered", "/stale"],
  ["server-rendered", "/ssr/stale"],
] as const) {
  test(`GZ403: a ${rendering} island from a stale bundle does not start`, async ({
    page,
    problems,
  }) => {
    const refusal =
      /gizzard GZ403: <\.counter id="stale"> was not started: the browser bundle was built from other declarations/u;
    problems.require(refusal);
    await serveStale(page);
    // The island is refused before the socket connects, so the join cannot bring the real digest first.
    const refused = page.waitForEvent("console", (message) => refusal.test(message.text()));
    await page.goto(`${path}?manual`);
    await refused;
    await page.evaluate(() => window.connect?.());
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
  await page.goto("/ssr?csp=block");
  await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible();
  await expect(page.locator("solid-island[gz-ready]")).toHaveCount(3);

  await expect(page.locator("#counter .count")).toHaveText("2");
  await expect(page.locator("#rows li")).toHaveText(["item 1 1", "item 2 2", "item 3 3"]);
  await page.locator("#counter button").click();
  await expect(page.locator("#counter button")).toHaveText("clicked 1");
});

// Rewrites one declaration digest in what the server sends over the socket, as a server built from newer
// declarations would, from when `stale` is called.
async function newerServer(page: Page): Promise<(digest: string | undefined) => void> {
  let stale: string | undefined;
  await page.routeWebSocket(/\/live\/websocket/u, (socket) => {
    const server = socket.connectToServer();
    server.onMessage((message) => {
      const text = message.toString();
      socket.send(stale === undefined ? text : text.replaceAll(stale, "0"));
    });
  });
  return (digest) => {
    stale = digest;
  };
}

async function rejoin(page: Page) {
  await page.evaluate(() => {
    window.liveSocket.disconnect();
  });
  await expect(page.locator("[data-phx-main].phx-connected")).toHaveCount(0);
  await page.evaluate(() => {
    window.liveSocket.connect();
  });
  await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible();
}

test("GZ403: a running island that rejoins newer declarations stops updating", async ({
  page,
  problems,
}) => {
  for (const id of ["stays", "late"]) {
    problems.require(new RegExp(`gizzard GZ403: <.counter id="${id}"> stopped updating`, "u"));
  }
  const stale = await newerServer(page);
  await open(page, "/toggle");
  await page.click("#inc");
  await page.click("#inc");
  await expect(page.locator("#stays .count")).toHaveText("3");

  stale((await page.locator("#stays").getAttribute("data-schema")) ?? "");
  await rejoin(page);

  // The new LiveView mounts afresh, and its values reach the host but not the component.
  await expect(page.locator("#stays")).toHaveAttribute("data-schema", "0");
  await expect(page.locator("#stays")).toHaveAttribute("data-p-count", "1");
  await page.click("#inc");
  await expect(page.locator("#stays")).toHaveAttribute("data-p-count", "2");
  await expect(page.locator("#stays .count")).toHaveText("3");
  await expect(page.locator("#late .count")).toHaveText("3");
  // The island is otherwise alive.
  await page.locator("#stays button").click();
  await expect(page.locator("#stays button")).toHaveText("clicked 1");

  // A server that sends the bundle's declarations again is followed again.
  stale(undefined);
  await rejoin(page);
  await expect(page.locator("#stays .count")).toHaveText("1");
});

test("GZ404: an island that the registry does not name leaves the others working", async ({
  page,
  problems,
}) => {
  problems.require(/gizzard GZ404: <\.nope id="stays"> did not load/u);
  await page.addInitScript(() => {
    document.addEventListener("readystatechange", () => {
      if (document.readyState === "interactive") {
        document.querySelector("#stays")?.setAttribute("data-name", "nope");
      }
    });
  });
  await page.goto("/toggle");
  await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible();

  await expect(page.locator("#late .count")).toHaveText("1");
  await expect(page.locator("#stays [data-root]")).toBeEmpty();
});

test("GZ406: a prop that is not JSON keeps the island's last value", async ({ page, problems }) => {
  const refusal = /gizzard GZ406: <\.counter id="stays"> kept the last value of data-p-count/u;
  problems.require(refusal);
  await page.addInitScript(() => {
    document.addEventListener("readystatechange", () => {
      if (document.readyState === "interactive") {
        document.querySelector("#stays")?.setAttribute("data-p-count", "{");
      }
    });
  });
  const reported = page.waitForEvent("console", (message) => refusal.test(message.text()));
  await page.goto("/toggle?manual");
  await reported;
  await page.evaluate(() => window.connect?.());
  await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible();

  // The join sends the value again.
  await expect(page.locator("#stays .count")).toHaveText("1");
});

test("GZ401: a chunk that does not load leaves its island as the server sent it", async ({
  page,
  problems,
}) => {
  problems.require(/gizzard GZ401: the chunk for counter did not load/u);
  problems.require(/gizzard GZ404: <\.counter id="counter"> did not load/u);
  // What the browser itself says about the failed request.
  problems.allow(/Counter|Failed to load resource|Loading failed|error loading/iu);
  await page.route(/\/assets\/Counter-[^/]*\.js$/u, (route) => route.abort());
  await page.goto("/ssr");
  await expect(page.locator("[data-phx-main].phx-connected")).toBeVisible();

  await expect(page.locator("#counter .count")).toHaveText("1");
  await expect(page.locator("#rows li")).toHaveText(["item 1 1", "item 2 2", "item 3 3"]);
  await expect(page.locator("#slow .data")).toHaveText("data");
});
