// The Node process that `Gizzard.SSR.Node` runs, one per worker: `node runner.js <server bundle>`. A frame on
// stdin or stdout is a 4-byte big-endian length and that many bytes of JSON, which is Erlang's `{packet, 4}`.
// It takes one render at a time.
import { pathToFileURL } from "node:url";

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
    send({ ok: await render(request.islands, { nonce: request.nonce ?? undefined }) });
  } catch (error) {
    send({ error: describe(error) });
  }
}

function listen(render: Islands["render"]): void {
  let pending = Buffer.alloc(0);
  process.stdin.on("data", (chunk) => {
    pending = Buffer.concat([pending, chunk]);
    while (pending.length >= 4 && pending.length >= 4 + pending.readUInt32BE(0)) {
      const end = 4 + pending.readUInt32BE(0);
      const frame = pending.toString("utf8", 4, end);
      pending = pending.subarray(end);
      void answer(render, frame);
    }
  });
  // The BEAM is gone.
  process.stdin.on("end", () => {
    process.exit(0);
  });
}

try {
  const bundle: unknown = await import(pathToFileURL(process.argv[2] ?? "").href);
  if (!isServerBundle(bundle)) {
    throw new Error("it exports no render function. Build it with the gizzard/vite plugin");
  }
  listen(bundle.render);
  send({ ready: true });
} catch (error) {
  send({ boot_error: describe(error) });
  process.exitCode = 1;
}
