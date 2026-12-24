// TEST SUPPORT ONLY. Runs the test application's server bundle for Gizzard.TestApp.SSRPlug. Each line on stdin
// is a batch of islands; each line on stdout is its result. Node strips the types itself.
import { createInterface } from "node:readline";
import { pathToFileURL } from "node:url";

import type { Islands, RenderInput } from "gizzard";

interface ServerBundle {
  render: Islands["render"];
}

function isServerBundle(value: unknown): value is ServerBundle {
  return (
    typeof value === "object" &&
    value !== null &&
    "render" in value &&
    typeof value.render === "function"
  );
}

function isInput(value: unknown): value is RenderInput {
  return (
    typeof value === "object" &&
    value !== null &&
    "id" in value &&
    "name" in value &&
    "attributes" in value
  );
}

function isBatch(value: unknown): value is Array<RenderInput> {
  return Array.isArray(value) && value.every(isInput);
}

// stdout carries the protocol, so a component's own logging goes to stderr.
console.log = console.error;
console.info = console.error;
console.debug = console.error;

const bundle: unknown = await import(pathToFileURL(process.argv[2] ?? "").href);
if (!isServerBundle(bundle)) {
  throw new Error("not a server bundle");
}
const { render } = bundle;

async function answer(line: string): Promise<void> {
  const batch: unknown = JSON.parse(line);
  if (!isBatch(batch)) {
    throw new Error("not a batch of islands");
  }
  process.stdout.write(`${JSON.stringify(await render(batch))}\n`);
}

createInterface({ input: process.stdin }).on("line", (line) => {
  void answer(line);
});
