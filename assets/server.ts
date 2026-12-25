// The server build of the `gizzard` package, which the `node` export condition selects.
import { generateHydrationScript, renderToStream } from "@solidjs/web";
import type { AssetManifest, AssetResolver, ResolvedAssets } from "@solidjs/web";
import manifest from "virtual:solid-manifest";

import type { IslandContext } from "./context.js";
import { noCommands, noElement, staleServerBundle } from "./diagnostics.js";
import { hook, rowsHook } from "./hooks.js";
import { carried, NO_COMMAND, parseProp, parseRow } from "./json.js";
import type { Json, Props } from "./json.js";
import { loadIsland } from "./registry.js";
import type { Islands, Registry, Rendered, RenderInput, RenderOptions } from "./registry.js";
import { createSlotElement } from "./slot-element.js";
import { islandTree, renderIdOf } from "./tree.js";

export type { Commands, PushTarget } from "./host.js";
export { useLive, useServerEvent } from "./context.js";
export type { Live, NavigateOptions } from "./context.js";
export type { Json, Payload } from "./json.js";
export { Link } from "./link.js";
export type { LinkProps } from "./link.js";
export type { Async, LiveForm, LiveFormField, Page, StreamRow, Upload } from "./types.js";
export type {
  Island,
  Islands,
  Registry,
  Rendered,
  RenderInput,
  RenderOptions,
  RenderResult,
} from "./registry.js";

// There is no page and no LiveView here, so nothing an island says goes anywhere: an event is never replied to.
const unanswered = (): Promise<Json> => new Promise(() => {});
const inert = (): void => {};

const context: IslandContext = {
  live: {
    get el(): HTMLElement {
      throw new Error(noElement);
    },
    connected: () => false,
    generation: () => 0,
    pushEvent: unanswered,
    pushEventTo: unanswered,
    js: () => {
      throw new Error(noCommands);
    },
    navigate: inert,
    patch: inert,
  },
  subscribe: () => inert,
};

// The same props as the browser reads, so that the two trees match. Their functions do nothing.
function readProps({ attributes, rows = {} }: RenderInput): Props {
  const props: Props = {};
  for (const [attribute, value] of Object.entries(attributes)) {
    const found = carried(attribute);
    if (found === undefined) {
      continue;
    }
    const { kind, prop } = found;
    if (kind === "data") {
      props[prop] = parseProp(value);
    } else if (kind === "rows") {
      props[prop] = (rows[prop] ?? []).map(({ id, row }) => parseRow(id, row));
    } else if (kind === "event") {
      props[prop] = unanswered;
    } else if (kind === "slot") {
      // Empty: what fills it is LiveView's HTML, which the caller has.
      let element: ReturnType<typeof createSlotElement>;
      props[prop] = () => (element ??= createSlotElement(found.name));
    } else {
      props[prop] = value === NO_COMMAND ? null : inert;
    }
  }
  return props;
}

// A manifest can have a chunk under any key, so a key named `resolve` does not make it a resolver.
const isResolver = (found: AssetManifest | AssetResolver): found is AssetResolver =>
  typeof found.resolve === "function";

// Beside its chunks, a manifest holds `_base`, a string.
const isChunk = (
  entry: AssetManifest[string],
): entry is Exclude<AssetManifest[string], string | undefined> => typeof entry === "object";

// Adds the URL of the chunk of the module `key`, and of what it imports, to `urls`. The entry is left out: the
// page has it. In development the manifest is a resolver over Vite's module graph, and nothing is preloaded.
function addChunks(key: string, urls: Set<string>, seen: Set<string>): void {
  if (isResolver(manifest) || seen.has(key)) {
    return;
  }
  seen.add(key);
  const chunk = manifest[key];
  if (isChunk(chunk) && chunk.isEntry !== true) {
    urls.add((manifest._base ?? "/") + chunk.file);
    for (const imported of chunk.imports ?? []) {
      addChunks(imported, urls, seen);
    }
  }
}

// In development the manifest resolves modules to paths. With Vite on an origin of its own they need that origin,
// or the browser asks the application for them, and a `lazy` part renders again in the browser.
function assets(origin: string | undefined): AssetManifest | AssetResolver {
  if (origin === undefined || !isResolver(manifest)) {
    return manifest;
  }
  const resolver = manifest;
  const absolute = (found: ResolvedAssets | null | undefined) =>
    found && { ...found, js: found.js.map((url) => new URL(url, origin).href) };
  return {
    resolve: async (key) => absolute(await resolver.resolve(key)),
    resolveSync: (key) => absolute(resolver.resolveSync?.(key)),
  };
}

interface Outcome {
  rendered: Rendered;
  /** The component's module, if it was imported. */
  module?: string | undefined;
}

async function renderIsland(
  registry: Registry,
  input: RenderInput,
  { nonce, assetOrigin }: RenderOptions,
): Promise<Outcome> {
  const { id, name } = input;
  let module: string | undefined;
  try {
    const island = await loadIsland(registry, name);
    const { component } = island;
    module = island.module;
    const server = input.attributes["data-schema"];
    // The browser refuses to start an island whose digest differs, so its HTML would stay dead.
    if (server !== island.schema) {
      const host = `<.${name} id="${id}">`;
      const error = staleServerBundle({ host, server, bundle: island.schema });
      return { rendered: { ok: false, error }, module };
    }
    const props = readProps(input);
    // The island's error boundary turns a throw into a successful render of an empty fallback. The browser
    // would hydrate that and never try the component, so a rendered fallback is a failed island.
    let failed = false;
    let failure: unknown;
    const tree = () =>
      islandTree({
        component,
        props,
        context,
        fallback: () => {
          failed = true;
          return "";
        },
      });
    // Awaited, so that what an island reads under `<Loading>`, and its `lazy` components, are in the HTML.
    const html = await renderToStream(tree, {
      renderId: renderIdOf(id),
      manifest: assets(assetOrigin),
      nonce,
      // The fallback is given a sanitised error. Only this is given the real one.
      onError: (cause: unknown) => {
        failure = cause;
      },
    });
    const rendered: Rendered = failed
      ? { ok: false, error: describe(failure) }
      : { ok: true, html };
    return { rendered, module };
  } catch (error) {
    return { rendered: { ok: false, error: describe(error) }, module };
  }
}

// With its stack, which says where in the component's source it was thrown.
const describe = (cause: unknown): string =>
  cause instanceof Error ? (cause.stack ?? cause.message) : String(cause);

/** The server's `defineIslands`: it starts nothing, and `render` turns a page's islands into HTML. */
export function defineIslands(registry: Registry): Islands {
  return {
    hooks: { Gizzard: hook, GizzardRows: rowsHook },
    ready: Promise.resolve(),
    render: async (batch, options = {}) => {
      const outcomes = await Promise.all(
        batch.map(
          async (input) => [input.id, await renderIsland(registry, input, options)] as const,
        ),
      );
      const urls = new Set<string>();
      const seen = new Set<string>();
      for (const [, { module }] of outcomes) {
        if (module !== undefined) {
          addChunks(module, urls, seen);
        }
      }
      const { nonce } = options;
      return {
        script: generateHydrationScript({ nonce }),
        preload: [...urls],
        islands: Object.fromEntries(outcomes.map(([id, { rendered }]) => [id, rendered])),
      };
    },
  };
}
