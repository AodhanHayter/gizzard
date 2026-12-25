// The Node process that `Gizzard.SSR.Node` runs, one per worker: `node runner.js <server bundle>`. A frame on
// stdin or stdout is a 4-byte big-endian length and that many bytes of JSON, which is Erlang's `{packet, 4}`.
// It takes one render at a time. A thread of its own reads stdin: see `stdin.ts`.
import { once } from "node:events";
import { pathToFileURL } from "node:url";
import { Worker } from "node:worker_threads";

import { leftBehindByModule } from "./diagnostics.js";
import { surviveIslands, within } from "./left-behind.js";
import type { Islands, RenderInput } from "./registry.js";

interface Request {
  islands: ReadonlyArray<RenderInput>;
  nonce: string | null;
}

interface ServerBundle {
  render: Islands["render"];
}

// Only the BEAM writes to stdin, so the shape is checked no further than what tells the frame apart.
function isRequest(value: unknown): value is Request {
  return (
    typeof value === "object" &&
    value !== null &&
    "islands" in value &&
    Array.isArray(value.islands) &&
    "nonce" in value
  );
}

function isServerBundle(value: unknown): value is ServerBundle {
  return (
    typeof value === "object" &&
    value !== null &&
    "render" in value &&
    typeof value.render === "function"
  );
}

const describe = (cause: unknown): string =>
  cause instanceof Error ? (cause.stack ?? cause.message) : String(cause);

// stdout carries the protocol, so whatever a component writes there, `console.log` included, goes to stderr.
const stdout = process.stdout.write.bind(process.stdout);
process.stdout.write = process.stderr.write.bind(process.stderr);
// The BEAM is gone.
process.stdout.on("error", () => {
  process.exit(1);
});

surviveIslands((cause) => {
  console.error(`${leftBehindByModule}\n${describe(cause)}`);
});

function send(message: object): void {
  const body = Buffer.from(JSON.stringify(message));
  const length = Buffer.alloc(4);
  length.writeUInt32BE(body.length);
  stdout(Buffer.concat([length, body]));
}

async function answer(render: Islands["render"], frame: string): Promise<void> {
  try {
    const request: unknown = JSON.parse(frame);
    if (!isRequest(request)) {
      throw new Error("not a render request");
    }
    const { islands, nonce } = request;
    send({ ok: await render(islands, { nonce: nonce ?? undefined, within }) });
  } catch (error) {
    send({ error: describe(error) });
  }
}

const stdin = new Worker(new URL("./stdin.js", import.meta.url));
// Without that thread nothing could end this process.
stdin.on("error", (error) => {
  console.error(error);
  process.exit(1);
});
// Before the bundle, which can be in a loop itself.
await once(stdin, "online");

try {
  const bundle: unknown = await import(pathToFileURL(process.argv[2] ?? "").href);
  if (!isServerBundle(bundle)) {
    throw new Error("it exports no render function. Build it with the gizzard/vite plugin");
  }
  const { render } = bundle;
  stdin.on("message", (frame: string) => {
    void answer(render, frame);
  });
  send({ ready: true });
} catch (error) {
  // The pool ends the process when it reads this.
  send({ boot_error: describe(error) });
}
