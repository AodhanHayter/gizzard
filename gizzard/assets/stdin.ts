// The thread of a Node process of `Gizzard.SSR.Node` that owns its stdin: `runner.ts` starts it. It gives the main
// thread the text of each frame, and ends the process when stdin closes. That is how the pool kills a process, and
// what happens when the BEAM is gone. The main thread cannot do either while a component is in a loop.
import { Socket } from "node:net";
import { parentPort } from "node:worker_threads";

let pending = Buffer.alloc(0);

const stdin = new Socket({ fd: 0, readable: true, writable: false });
stdin.on("data", (chunk) => {
  pending = Buffer.concat([pending, chunk]);
  while (pending.length >= 4 && pending.length >= 4 + pending.readUInt32BE(0)) {
    const end = 4 + pending.readUInt32BE(0);
    parentPort?.postMessage(pending.toString("utf8", 4, end));
    pending = pending.subarray(end);
  }
});
// `close` comes after an error too.
stdin.on("error", () => {});
stdin.on("close", () => {
  process.kill(process.pid, "SIGKILL");
});
