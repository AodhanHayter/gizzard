// Opens one page of a generated application in Chromium, as a user would, and fails if an island does not work.
//
//   node test/install/browser.mjs <url> <spec as JSON>
//
// The spec: `ssr` (whether the server renders the islands), `island` (the DOM id of the island to check), `text`
// (what it shows), and `click`, the label of a button and the label that it has after one click. `proxy` is an
// origin that a TLS proxy would serve in front of a release, whose pages name it in their asset URLs.
import { chromium } from "@playwright/test";

const [, , url, json] = process.argv;
const { ssr, island, text, click, proxy } = JSON.parse(json);

const fail = (message) => {
  throw new Error(`${url}: ${message}`);
};

const host = `solid-island[id="${island}"]`;

const response = await fetch(url);
const html = await response.text();
if (response.status !== 200) {
  fail(`answered ${response.status}`);
}
const tag = new RegExp(`<solid-island\\b[^>]*\\bid="${island}"[^>]*>`).exec(html)?.[0];
if (tag === undefined) {
  fail(`the response has no island ${island}`);
}
if (/<solid-island ssr\b/.test(tag) !== ssr) {
  fail(`expected ${ssr ? "a server-rendered" : "a client-rendered"} island, got ${tag}`);
}

const browser = await chromium.launch();
try {
  const page = await browser.newPage();
  if (proxy !== undefined) {
    await page.route(`${proxy}/**`, async (route) => {
      const { pathname, search } = new URL(route.request().url());
      const answer = await route.fetch({ url: new URL(pathname + search, url).href });
      await route.fulfill({
        response: answer,
        headers: { ...answer.headers(), "access-control-allow-origin": "*" },
      });
    });
  }
  const problems = [];
  page.on("console", (message) => {
    if (message.type() === "error" || message.text().includes("gizzard GZ")) {
      problems.push(message.text());
    }
  });
  page.on("pageerror", (error) => problems.push(String(error)));
  // The island's elements as the server sent them, before any module runs.
  await page.addInitScript((selector) => {
    new MutationObserver((_, observer) => {
      const button = document.querySelector(`${selector} [data-root] button`);
      if (button !== null) {
        globalThis.serverButton = button;
        observer.disconnect();
      }
    }).observe(document, { childList: true, subtree: true });
  }, host);

  await page.goto(url);
  await page.locator(`${host}[gz-ready]`).waitFor({ timeout: 30_000 });
  await page.waitForFunction(() => globalThis.liveSocket?.isConnected(), undefined, {
    timeout: 30_000,
  });
  await page.locator(host).getByText(text).waitFor();
  await page.locator(host).getByRole("button", { name: click[0] }).click();
  await page.locator(host).getByRole("button", { name: click[1] }).waitFor();

  if (ssr) {
    const kept = await page.evaluate(
      (selector) => globalThis.serverButton === document.querySelector(`${selector} button`),
      host,
    );
    if (!kept) {
      fail("the browser built the island again instead of hydrating the server's elements");
    }
  }
  if (problems.length > 0) {
    fail(`the page logged:\n${problems.join("\n")}`);
  }
  console.log(`ok ${url} ${island} ${ssr ? "hydrated" : "rendered in the browser"}`);
} finally {
  await browser.close();
}
