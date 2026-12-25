// What a component leaves behind on the server: a promise that nobody catches, or a throw in a timer. Node ends the
// process for either. By then another page may be rendering, and it has no part in that. The render that caused it is
// over, or goes on without it.
import { AsyncLocalStorage } from "node:async_hooks";

import { leftBehind } from "./diagnostics.js";

// The island whose render started the work that is running, by how a message names it.
const island = new AsyncLocalStorage<string>();

/** Runs the render of an island, so that what it leaves behind is known to be that island's. */
export const within = <Result>(host: string, work: () => Result): Result => island.run(host, work);

/** Logs what an island left behind, and lets the process go on. `other` is given a failure of no island. */
export function surviveIslands(other: (cause: unknown) => void): void {
  const report = (cause: unknown): void => {
    const host = island.getStore();
    if (host === undefined) {
      other(cause);
    } else {
      const text = cause instanceof Error ? (cause.stack ?? cause.message) : String(cause);
      console.error(`${leftBehind(host)}\n${text}`);
    }
  };
  process.on("unhandledRejection", report);
  process.on("uncaughtException", report);
}
