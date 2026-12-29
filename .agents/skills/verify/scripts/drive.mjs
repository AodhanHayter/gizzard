#!/usr/bin/env node
// Drives one page of Gizzard's test application, or of another application, in a real browser and writes the evidence.
//
// Usage: node .agents/skills/verify/scripts/drive.mjs <path> [options] [steps...]
//   --base <origin>         the application (default: the test application, http://127.0.0.1:4747)
//   --name <label>          names the evidence directory (default: the path)
//   --browser <engine>      chromium (default), firefox or webkit
//   --allow-problems        do not fail on console errors, console warnings or uncaught errors
// Steps run in the order given. A snapshot is taken after the page loads and after every step.
//   --click <css>           click the element
//   --fill <css>=<text>     fill an input
//   --type <css>=<text>     type into a control as a user does, 60 ms between keys
//   --choose <css>=<name>:<bytes>
//                           click the element and pick one file of that name and size in the file chooser
//   --value <css>=<text>    wait up to 5 s for the control's value to be <text>; fail if it never is
//   --expect <css>=<text>   wait up to 5 s for the element's text to be exactly <text>; fail if it never is
//   --absent <text>         fail if <text> is anywhere in the document or in a WebSocket frame so far
//   --disconnect            liveSocket.disconnect()
//   --connect               liveSocket.connect(), then wait for the LiveView to join
//   --back                  the browser's back button
//   --same-document         fail if the page was loaded anew since the first load
//
// Evidence: gizzard/tmp/verify/<time>-<name>/report.json and one screenshot per snapshot.
// Exit code: 0 passed, 1 a step or the problem check failed, 2 bad usage.

import { mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import process from "node:process";

import { chromium, firefox, webkit } from "@playwright/test";

let base = "http://127.0.0.1:4747";
const engines = { chromium, firefox, webkit };

const [path, ...rest] = process.argv.slice(2);
if (path === undefined || !path.startsWith("/")) {
  console.error("usage: drive.mjs <path> [--name label] [--browser engine] [--allow-problems] [steps...]");
  process.exit(2);
}

let name = path.replaceAll("/", "-").replace(/^-/u, "") || "root";
let engine = "chromium";
let allowProblems = false;
const steps = [];
for (let i = 0; i < rest.length; i += 1) {
  const flag = rest[i];
  if (flag === "--allow-problems") {
    allowProblems = true;
  } else if (["--disconnect", "--connect", "--back", "--same-document"].includes(flag)) {
    steps.push({ kind: flag.slice(2) });
  } else {
    const value = rest[(i += 1)];
    if (value === undefined) {
      console.error(`drive: ${flag} needs a value`);
      process.exit(2);
    }
    if (flag === "--name") name = value;
    else if (flag === "--browser") engine = value;
    else if (flag === "--base") base = value;
    else if (["--click", "--fill", "--type", "--choose", "--value", "--expect", "--absent"].includes(flag))
      steps.push({ kind: flag.slice(2), value });
    else {
      console.error(`drive: unknown option ${flag}`);
      process.exit(2);
    }
  }
}
if (engines[engine] === undefined) {
  console.error(`drive: unknown browser ${engine}`);
  process.exit(2);
}

const stamp = new Date().toISOString().replaceAll(":", "").slice(0, 17);
const dir = join(import.meta.dirname, "../../../../gizzard/tmp/verify", `${stamp}-${name}`);
mkdirSync(dir, { recursive: true });

const browser = await engines[engine].launch();
const page = await browser.newPage();
const problems = [];
const frames = [];
page.on("console", (message) => {
  if (message.type() === "error" || message.type() === "warning") problems.push(message.text());
});
page.on("pageerror", (error) => problems.push(`uncaught: ${error.message}`));
page.on("websocket", (socket) => {
  socket.on("framereceived", (frame) => frames.push(String(frame.payload)));
});

// What a user of the library can observe about each island: its host attributes and its rendered text.
const readIslands = () =>
  page.evaluate(() =>
    [...document.querySelectorAll("solid-island")].map((host) => ({
      id: host.id,
      name: host.dataset.name,
      ready: host.hasAttribute("gz-ready"),
      props: Object.fromEntries(
        [...host.attributes]
          .filter((attribute) => attribute.name.startsWith("data-p-"))
          .map((attribute) => [attribute.name.slice(7), JSON.parse(attribute.value)]),
      ),
      text: host.innerText,
    })),
  );

const joined = async () => {
  await page.locator("[data-phx-main].phx-connected").waitFor({ timeout: 10_000 });
  await page.waitForFunction(() => document.querySelector("solid-island:not([gz-ready])") === null, null, {
    timeout: 10_000,
  });
};

const snapshots = [];
const snapshot = async (label) => {
  const file = `${snapshots.length}-${label.replaceAll(/[^a-z0-9]+/giu, "-").slice(0, 40)}.png`;
  await page.screenshot({ path: join(dir, file), fullPage: true });
  snapshots.push({
    after: label,
    screenshot: file,
    url: page.url(),
    islands: await readIslands(),
    framesReceived: frames.length,
    bytesReceived: frames.reduce((sum, frame) => sum + frame.length, 0),
  });
};

// At the `=` that is not inside an attribute selector such as `[name="f[email]"]`.
const split = (value) => {
  let depth = 0;
  for (let at = 0; at < value.length; at += 1) {
    if (value[at] === "[") depth += 1;
    else if (value[at] === "]") depth -= 1;
    else if (value[at] === "=" && depth === 0) return [value.slice(0, at), value.slice(at + 1)];
  }
  return [value, ""];
};

const failures = [];
try {
  await page.goto(base + path);
  await joined();
  // A page load would lose this.
  await page.evaluate(() => {
    window.driveDocument = true;
  });
  await snapshot("loaded");

  for (const step of steps) {
    const label = `${step.kind} ${step.value ?? ""}`.trim();
    if (step.kind === "click") {
      await page.locator(step.value).click();
      // LiveView marks the clicked element, or the submitted form, while the event is unanswered.
      await page.waitForFunction(() => document.querySelector(".phx-click-loading, .phx-submit-loading") === null);
    } else if (step.kind === "fill") {
      const [css, text] = split(step.value);
      await page.locator(css).fill(text);
    } else if (step.kind === "type") {
      const [css, text] = split(step.value);
      await page.locator(css).pressSequentially(text, { delay: 60 });
    } else if (step.kind === "choose") {
      const [css, file] = split(step.value);
      const [fileName, size] = file.split(":");
      const chooser = page.waitForEvent("filechooser", { timeout: 5000 });
      await page.locator(css).click();
      await (await chooser).setFiles({
        name: fileName,
        mimeType: fileName.endsWith(".png") ? "image/png" : "text/plain",
        buffer: Buffer.alloc(Number(size), "a"),
      });
    } else if (step.kind === "value") {
      const [css, text] = split(step.value);
      const control = page.locator(css);
      const deadline = Date.now() + 5000;
      while ((await control.inputValue()) !== text && Date.now() < deadline) await page.waitForTimeout(50);
      const got = await control.inputValue();
      if (got !== text) failures.push(`${label}: got ${JSON.stringify(got)}`);
    } else if (step.kind === "expect") {
      const [css, text] = split(step.value);
      const seen = await page
        .waitForFunction(([selector, wanted]) => document.querySelector(selector)?.textContent?.trim() === wanted, [css, text], {
          timeout: 5000,
        })
        .then(() => true)
        .catch(() => false);
      if (!seen) {
        const got = await page.locator(css).first().textContent().catch(() => null);
        failures.push(`${label}: got ${JSON.stringify(got)}`);
      }
    } else if (step.kind === "absent") {
      const html = await page.content();
      if (html.includes(step.value)) failures.push(`${label}: found in the document`);
      if (frames.some((frame) => frame.includes(step.value))) failures.push(`${label}: found in a WebSocket frame`);
    } else if (step.kind === "disconnect") {
      await page.evaluate(() => window.liveSocket.disconnect());
    } else if (step.kind === "connect") {
      await page.evaluate(() => window.liveSocket.connect());
      await joined();
    } else if (step.kind === "back") {
      await page.goBack();
    } else if (step.kind === "same-document") {
      if (!(await page.evaluate(() => window.driveDocument === true))) failures.push(`${label}: the page was loaded anew`);
    }
    await snapshot(label);
  }
} catch (error) {
  failures.push(`stopped: ${error.message.split("\n")[0]}`);
  await snapshot("stopped").catch(() => {});
}

await browser.close();

if (!allowProblems && problems.length > 0) failures.push(`${problems.length} console problem(s)`);
const report = { path, browser: engine, passed: failures.length === 0, failures, problems, snapshots };
writeFileSync(join(dir, "report.json"), `${JSON.stringify(report, null, 2)}\n`);

for (const shot of snapshots) {
  const islands = shot.islands.map((island) => `${island.id}${island.ready ? "" : " (not ready)"} ${JSON.stringify(island.props)}`);
  console.log(`after ${shot.after}: ${shot.framesReceived} frames, ${shot.bytesReceived} bytes\n  ${islands.join("\n  ")}`);
}
for (const problem of problems) console.log(`problem: ${problem}`);
for (const failure of failures) console.log(`FAILED ${failure}`);
console.log(`${report.passed ? "passed" : "FAILED"}: evidence in ${dir}`);
process.exit(report.passed ? 0 : 1);
