import type { Component } from "solid-js";

import { unknownIsland } from "./diagnostics.js";
import type { IslandHook, RowsHook } from "./hooks.js";
import type { Props } from "./json.js";

/** One island as the registry names it. `Island<CartProps>` checks that a component takes those props. */
export interface Island<ComponentProps extends object = never> {
  /** Imports the component, so that each island can be a chunk of its own. */
  load: () => Promise<{ default: Component<ComponentProps>; $$moduleUrl?: string }>;
  /** The digest of the server's declaration, as `Gizzard.Island.schema/1` gives it. */
  schema: string;
  /** For a list prop whose rows are not identified by `id`: the field that does identify them. */
  keys?: { [prop: string]: string };
}

export type Registry = { [name: string]: Island };

/** An island whose component has been imported. */
export interface LoadedIsland {
  component: Component<Props>;
  schema: string;
  keys: { [prop: string]: string };
  /** The component's key in Vite's client manifest. Only the server build's modules say it. */
  module: string | undefined;
}

/** One island of a server-rendered page: what its host element carries. */
export interface RenderInput {
  id: string;
  name: string;
  attributes: { [name: string]: string };
  /** The rows of each stream prop, as its container holds them: DOM id and `data-row` text. */
  rows?: { [prop: string]: ReadonlyArray<{ id: string; row: string }> };
}

export type Rendered = { ok: true; html: string } | { ok: false; error: string };

export interface RenderResult {
  /** The hydration script, which the page needs once, before the bundle. */
  script: string;
  /** The URLs of the chunks that the islands need, for the page to preload. */
  preload: Array<string>;
  islands: { [id: string]: Rendered };
}

export interface RenderOptions {
  /** The Content-Security-Policy nonce of the page's inline scripts. */
  nonce?: string | undefined;
  /**
   * In development, the origin of the server that serves the modules, when it is not the page's own. It is
   * Vite's `server.origin`.
   */
  assetOrigin?: string | undefined;
}

/** What `defineIslands` returns. */
export interface Islands {
  /** For `new LiveSocket(..., { hooks })`. */
  hooks: { Gizzard: IslandHook; GizzardRows: RowsHook };
  /** Resolves once server-rendered islands have hydrated. It never rejects. */
  ready: Promise<void>;
  /** Renders islands to HTML. Only the server bundle can. */
  render: (batch: ReadonlyArray<RenderInput>, options?: RenderOptions) => Promise<RenderResult>;
}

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

export async function loadIsland(registry: Registry, name: string): Promise<LoadedIsland> {
  const island = Object.hasOwn(registry, name) ? registry[name] : undefined;
  if (island === undefined) {
    throw new Error(unknownIsland(name));
  }

  const imported = await importTwice(island.load);
  return {
    // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- these props are what the server's declaration sends, which the schema digest checks and TypeScript cannot
    component: imported.default as Component<Props>,
    schema: island.schema,
    keys: island.keys ?? {},
    module: imported.$$moduleUrl,
  };
}
