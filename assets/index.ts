// The browser build of the `gizzard` package.
import { defineElement } from "./element.js";
import type { Loader } from "./element.js";
import { hook } from "./hooks.js";
import { loadIsland } from "./registry.js";
import type { Islands, LoadedIsland, Registry } from "./registry.js";

export { useLive } from "./context.js";
export type { Live } from "./context.js";
export type { Async, LiveForm, LiveFormField, Page, StreamRow, Upload } from "./types.js";
export type { Island, Islands, Registry, Rendered, RenderInput, RenderResult } from "./registry.js";

const CHUNK_TIMEOUT_MS = 5000;

// Waits for one chunk, but not for ever: a chunk that hangs must not keep the socket closed.
async function settled(name: string, loading: Promise<LoadedIsland>): Promise<void> {
  const late = new Promise<"late">((resolve) => {
    setTimeout(resolve, CHUNK_TIMEOUT_MS, "late");
  });
  try {
    if ((await Promise.race([loading, late])) === "late") {
      console.error(`gizzard: the chunk for ${name} took over ${CHUNK_TIMEOUT_MS} ms to load`);
    }
  } catch (error) {
    console.error(`gizzard: the chunk for ${name} did not load`, error);
  }
}

// Hydrates the server-rendered islands. The socket connects after this, so that hydration reads the props of
// the render that produced the HTML.
async function start(loader: Loader): Promise<void> {
  try {
    const names = new Set(
      Array.from(
        document.querySelectorAll<HTMLElement>("solid-island[ssr]"),
        (host) => host.dataset["name"] ?? "",
      ),
    );
    await Promise.all(Array.from(names, (name) => settled(name, loader.load(name))));

    // The hydration script defines this. A Content-Security-Policy can block it, and `hydrate` needs it.
    const hydratable = "_$HY" in window;
    if (names.size > 0 && !hydratable) {
      console.error(
        "gizzard GZ402: the server rendered islands, but the hydration script did not run, so they render again in the browser. If a Content-Security-Policy blocked the script, give the plug its nonce: plug Gizzard.SSR, nonce: :csp_nonce",
      );
    }
    defineElement(loader, hydratable);
  } catch (error) {
    console.error("gizzard: could not start", error);
  }
}

/** Starts the islands of `registry`. Call it once, when the bundle loads. */
export function defineIslands(registry: Registry): Islands {
  const loaded = new Map<string, LoadedIsland>();
  const loading = new Map<string, Promise<LoadedIsland>>();

  async function importIsland(name: string): Promise<LoadedIsland> {
    const island = await loadIsland(registry, name);
    loaded.set(name, island);
    return island;
  }

  function load(name: string): Promise<LoadedIsland> {
    let island = loading.get(name);
    if (island === undefined) {
      island = importIsland(name);
      loading.set(name, island);
    }
    return island;
  }

  return {
    hooks: { Gizzard: hook },
    ready: start({ loaded, load }),
    render: () => Promise.reject(new Error("gizzard: render() runs only in the server bundle")),
  };
}
