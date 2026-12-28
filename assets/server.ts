// The server build of the `gizzard` package, which the `node` export condition selects.
import { generateHydrationScript, renderToStream } from "@solidjs/web";
import type { AssetManifest, AssetResolver, ResolvedAssets } from "@solidjs/web";
import manifest from "virtual:solid-manifest";

import type { IslandContext } from "./context.js";
import {
  abandoned,
  noCommands,
  noElement,
  noEvents,
  notJsonOnServer,
  staleServerBundle,
} from "./diagnostics.js";
import { hook, rowsHook } from "./hooks.js";
import { carried, NO_COMMAND, parseProp, parseRow } from "./json.js";
import type { Carried, Json, Props } from "./json.js";
import { loadIsland } from "./registry.js";
import type { Islands, Registry, Rendered, RenderInput, RenderOptions } from "./registry.js";
import { createSlotElement } from "./slot-element.js";
import { islandTree, renderIdOf } from "./tree.js";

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

const inert = (): void => {};

// There is no LiveView here. A promise that never settles would keep the whole page waiting for an island that
// reads the reply, so it is rejected. One that ignores the reply loses nothing, so that is no unhandled rejection.
function refuse(event: string): Promise<Json> {
  const refused = Promise.reject<Json>(new Error(noEvents(event)));
  refused.catch(inert);
  return refused;
}

const context: IslandContext = {
  live: {
    get el(): HTMLElement {
      throw new Error(noElement);
    },
    connected: () => false,
    generation: () => 0,
    pushEvent: refuse,
    pushEventTo: (_target, event) => refuse(event),
    js: () => {
      throw new Error(noCommands);
    },
    navigate: inert,
    patch: inert,
  },
  subscribe: () => inert,
};

function readProp({ kind, name, prop }: Carried, value: string, { rows = {} }: RenderInput) {
  if (kind === "data") {
    return parseProp(value);
  }
  if (kind === "rows") {
    return (rows[prop] ?? []).map(({ id, row }) => parseRow(id, row));
  }
  if (kind === "event") {
    return () => refuse(name);
  }
  if (kind === "slot") {
    // Empty: what fills it is LiveView's HTML, which the caller has.
    let element: ReturnType<typeof createSlotElement>;
    return () => (element ??= createSlotElement(name));
  }
  return value === NO_COMMAND ? null : inert;
}

// The same props as the browser reads, so that the two trees match. Their functions do nothing.
function readProps(input: RenderInput): Props {
  const props: Props = {};
  for (const [attribute, value] of Object.entries(input.attributes)) {
    const found = carried(attribute);
    if (found !== undefined) {
      try {
        props[found.prop] = readProp(found, value, input);
      } catch {
        // The parser's error quotes the text, which is the user's data and does not belong in a log.
        throw diagnosed(notJsonOnServer(hostOf(input), attribute));
      }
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

// A failure whose message says everything. The stack is what is logged of an error.
function diagnosed(message: string): Error {
  const error = new Error(message);
  error.stack = message;
  return error;
}

const hostOf = ({ id, name }: RenderInput): string => `<.${name} id="${id}">`;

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
  let module: string | undefined;
  try {
    // Once: Node keeps the error of a module that threw, so to ask again changes nothing.
    const island = await loadIsland(registry, input.name, (load) => load());
    const { component } = island;
    module = island.module;
    const server = input.attributes["data-schema"];
    // The browser refuses to start an island whose digest differs, so its HTML would stay dead.
    if (server !== island.schema) {
      throw diagnosed(staleServerBundle({ host: hostOf(input), server, bundle: island.schema }));
    }
    const props = readProps(input);
    // The island's error boundary turns a throw into a successful render of an empty fallback. The browser
    // would hydrate that and never try the component, so a rendered fallback is a failed island.
    let failed = false;
    let failure: { cause: unknown } | undefined;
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
      renderId: renderIdOf(input.id),
      manifest: assets(assetOrigin),
      nonce,
      // The fallback is given a sanitised error. Only this is given the real one.
      onError: (cause: unknown) => {
        failure = { cause };
      },
    });
    // Solid gives up a render whose data it cannot serialize, and then resolves with what it has: nothing.
    if (failed || (failure !== undefined && html === "")) {
      const error = describe(failure?.cause);
      return { rendered: { ok: false, error: failed ? error : abandoned(error) }, module };
    }
    return { rendered: { ok: true, html }, module };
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
      const { within = (_host, work) => work() } = options;
      const outcomes = await Promise.all(
        batch.map(async (input) => {
          const outcome = within(hostOf(input), () => renderIsland(registry, input, options));
          return [input.id, await outcome] as const;
        }),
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
