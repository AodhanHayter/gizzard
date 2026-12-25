// Which destinations `Link` takes: those that LiveView's `<.link>` takes. The page asks `<.link>` itself about each.
import type { Page } from "@playwright/test";

import { expect, open, test } from "./fixtures";

declare global {
  interface Window {
    /** Set by a `javascript:` URL that ran. */
    ran?: boolean;
  }
}

type Kind = "href" | "navigate" | "patch";
type Links = ReadonlyArray<readonly [Kind, string]>;

const script = "javascript:window.ran=true";
const unsafe = [
  script,
  "JavaScript:window.ran=true",
  "JAVASCRIPT:window.ran=true",
  // Browsers drop leading blanks and control characters, and tabs and newlines anywhere.
  ` ${script}`,
  `\n${script}`,
  `\t${script}`,
  `\u0001${script}`,
  `\u001F ${script}`,
  "java\nscript:window.ran=true",
  "java\tscript:window.ran=true",
  "javascript\n:window.ran=true",
  "javascript://%0Awindow.ran=true",
  "data:text/html,<script>opener.ran=true</script>",
  " DATA:text/html,hello",
  "vbscript:msgbox(1)",
  "VbScript:msgbox(1)",
  "blob:http://127.0.0.1:4747/1",
  "file:///etc/passwd",
  "custom:thing",
];
const paths = [
  "/nav/other",
  "nav/other",
  "?tab=two",
  "#part",
  "",
  "/at/12:30",
  "?at=12:30",
  "#a:b",
  "http://127.0.0.1:4747/nav/other",
  "https://example.com/a?b=c#d",
  // Another origin, but not a script. `<.link>` takes these too.
  "//example.com/a",
];

const of = (kind: Kind, destinations: ReadonlyArray<string>): Links =>
  destinations.map((to) => [kind, to] as const);

const refused: Links = [
  ...of("href", [...unsafe, "HTTPS://example.com"]),
  ...of("navigate", [...unsafe, "mailto:ann@example.com", "tel:123"]),
  ...of("patch", [...unsafe, "mailto:ann@example.com", "tel:123"]),
];
const taken: Links = [
  ...of("href", [...paths, "mailto:ann@example.com", "tel:123", "ftp://example.com/a"]),
  ...of("navigate", [...paths, "HTTPS://example.com"]),
  ...of("patch", [...paths, "HTTPS://example.com"]),
];

const address = (path: string, links: Links, more = "") =>
  `${path}?links=${encodeURIComponent(JSON.stringify(links))}${more}`;

// What the island's anchors say, and what `<.link>` would.
const ours = (page: Page) =>
  page
    .locator("solid-island a")
    .evaluateAll((all) =>
      all.map((a) => [a.getAttribute("href"), a.getAttribute("data-phx-link")]),
    );
const theirs = (page: Page) =>
  page.locator("#theirs li").evaluateAll((all) => all.map((li) => li.getAttribute("data-href")));

const messages = (page: Page) => {
  const seen: Array<string> = [];
  page.on("console", (message) => {
    if (message.text().includes("GZ415")) {
      seen.push(message.text());
    }
  });
  return seen;
};

const phxLink = { href: null, navigate: "redirect", patch: "patch" };

for (const [build, path, more] of [
  ["in the browser", "/links", ""],
  ["in the development build", "/links", "&dev=1"],
  ["on the server", "/ssr/links", ""],
] as const) {
  test(`Link takes what <.link> takes, rendered ${build}`, async ({ page }) => {
    await open(page, address(path, taken, more));

    expect(await theirs(page)).toEqual(taken.map(([, to]) => to));
    expect(await ours(page)).toEqual(taken.map(([kind, to]) => [to, phxLink[kind]]));
  });

  test(`Link refuses what <.link> refuses, rendered ${build}`, async ({ page, problems }) => {
    problems.require(/^gizzard GZ415: /u);
    const said = messages(page);
    await open(page, address(path, refused, more));

    expect(await theirs(page)).toEqual(refused.map(() => null));
    expect(await ours(page)).toEqual(refused.map(() => [null, null]));
    // One message for each, which names the island, the kind of link and the scheme.
    await expect.poll(() => said.length).toBe(refused.length);
    expect(said[0]).toBe(
      'gizzard GZ415: <.links id="links"> gave <Link href> a URL that starts with "javascript:", which <.link href> refuses too, so the link leads nowhere. Give it a path or an https: URL.',
    );
  });
}

test("the server's HTML has no refused destination", async ({ page }) => {
  const response = await page.request.get(address("/ssr/links", refused));
  const html = await response.text();

  expect(html).toContain('id="link-0"');
  expect(html).not.toMatch(/<a[^>]* href=/u);
});

for (const kind of ["href", "navigate", "patch"] as const) {
  // Before the socket connects LiveView does not take the click, so the browser follows the link.
  test(`a click on a refused ${kind} does nothing`, async ({ page, problems }) => {
    problems.require(/^gizzard GZ415: /u);
    await page.goto(address("/links", of(kind, unsafe), "&manual"));
    await expect(page.locator("#links[gz-ready]")).toBeVisible();
    const before = page.url();

    const links = await page.locator("solid-island a").all();
    expect(links).toHaveLength(unsafe.length);
    for (const link of links) {
      await link.click();
    }
    await page.waitForTimeout(100);

    expect(await page.evaluate(() => window.ran)).toBeUndefined();
    expect(page.url()).toBe(before);
  });
}

test("a link loses its destination with a refused one, and gets it back", async ({
  page,
  problems,
}) => {
  problems.require(/^gizzard GZ415: /u);
  await open(page, address("/links", [["navigate", "/nav"]]));
  const link = page.locator("#link-0");
  await expect(link).toHaveAttribute("href", "/nav");

  await page.click("#spoil");
  await expect(link).not.toHaveAttribute("href");
  await expect(link).not.toHaveAttribute("data-phx-link");
  await expect(link).not.toHaveAttribute("data-phx-link-state");

  await page.click("#mend");
  await expect(link).toHaveAttribute("href", "/nav/other");
  await link.click();
  await expect(page.locator("#page")).toHaveText("other");
});
