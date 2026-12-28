// The browser build of the `gizzard` package.
import {
  chunkFailed,
  chunkSlow,
  couldNotStart,
  noHydrationScript,
  serverOnly,
} from "./diagnostics.js";
import { defineElement } from "./element.js";
import type { Loader } from "./element.js";
import { hook, rowsHook } from "./hooks.js";
import { loadIsland } from "./registry.js";
import type { Islands, LoadedIsland, Registry } from "./registry.js";

export type { Commands, PushTarget } from "./host.js";
export { useLive, useServerEvent } from "./context.js";
export type { Live, NavigateOptions } from "./context.js";
export type { Json, Payload } from "./json.js";
export { createControl } from "./control.js";
export type { Control, ControlSource } from "./control.js";
export { createForm } from "./form.js";
export type {
  ControlProps,
  Field,
  Form,
  FormList,
  FormRow,
  HiddenProps,
  InputOptions,
  InputProps,
  SubmitProps,
} from "./form.js";
export { createUpload } from "./upload.js";
export type { UploadControls } from "./upload.js";
export { Link } from "./link.js";
export type { LinkProps } from "./link.js";
export type * from "./types.js";
export type {
  Island,
  Islands,
  Registry,
  Rendered,
  RenderInput,
  RenderOptions,
  RenderResult,
} from "./registry.js";

const CHUNK_TIMEOUT_MS = 5000;
const RETRY_MS = 500;

// A browser asks for a failed module again, so a passing fault costs one short wait. Where it does not, as for a
// failed import that the chunk makes itself in WebKit, the second attempt fails as the first did.
async function importTwice<Module>(load: () => Promise<Module>): Promise<Module> {
  try {
    return await load();
  } catch {
    await new Promise<void>((resolve) => {
      setTimeout(resolve, RETRY_MS);
    });
    return load();
  }
}

// Waits for one chunk, but not for ever: a chunk that hangs must not keep the socket closed.
async function settled(name: string, loading: Promise<LoadedIsland>): Promise<void> {
  const late = new Promise<"late">((resolve) => {
    setTimeout(resolve, CHUNK_TIMEOUT_MS, "late");
  });
  try {
    if ((await Promise.race([loading, late])) === "late") {
      console.error(chunkSlow(name, CHUNK_TIMEOUT_MS));
    }
  } catch (error) {
    console.error(chunkFailed(name), error);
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
      console.error(noHydrationScript);
    }
    defineElement(loader, hydratable);
  } catch (error) {
    console.error(couldNotStart, error);
  }
}

/** Starts the islands of `registry`. Call it once, when the bundle loads. */
export function defineIslands(registry: Registry): Islands {
  const loaded = new Map<string, LoadedIsland>();
  const loading = new Map<string, Promise<LoadedIsland>>();

  async function importIsland(name: string): Promise<LoadedIsland> {
    const island = await loadIsland(registry, name, importTwice);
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
    hooks: { Gizzard: hook, GizzardRows: rowsHook },
    ready: start({ loaded, load }),
    render: () => Promise.reject(new Error(serverOnly)),
  };
}
