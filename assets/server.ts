// The server build of the `gizzard` package, which the `node` export condition selects.
import { generateHydrationScript, renderToStream } from "@solidjs/web";
import manifest from "virtual:solid-manifest";

import type { IslandContext } from "./context.js";
import { noCommands, noElement } from "./diagnostics.js";
import { hook, rowsHook } from "./hooks.js";
import { carried, NO_COMMAND, parseProp, parseRow } from "./json.js";
import type { Json, Props } from "./json.js";
import { loadIsland } from "./registry.js";
import type { Islands, Registry, Rendered, RenderInput } from "./registry.js";
import { createSlotElement } from "./slot-element.js";
import { islandTree, renderIdOf } from "./tree.js";

export type { Commands, PushTarget } from "./host.js";
export { useLive, useServerEvent } from "./context.js";
export type { Live, NavigateOptions } from "./context.js";
export type { Json, Payload } from "./json.js";
export { Link } from "./link.js";
export type { LinkProps } from "./link.js";
export type { Async, LiveForm, LiveFormField, Page, StreamRow, Upload } from "./types.js";
export type { Island, Islands, Registry, Rendered, RenderInput, RenderResult } from "./registry.js";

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

async function renderIsland(registry: Registry, input: RenderInput): Promise<Rendered> {
  const { id, name } = input;
  try {
    const { component } = await loadIsland(registry, name);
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
      manifest,
      // The fallback is given a sanitised error. Only this is given the real one.
      onError: (cause: unknown) => {
        failure = cause;
      },
    });
    return failed ? { ok: false, error: String(failure) } : { ok: true, html };
  } catch (error) {
    return { ok: false, error: String(error) };
  }
}

/** The server's `defineIslands`: it starts nothing, and `render` turns a page's islands into HTML. */
export function defineIslands(registry: Registry): Islands {
  return {
    hooks: { Gizzard: hook, GizzardRows: rowsHook },
    ready: Promise.resolve(),
    render: async (batch) => {
      const rendered = await Promise.all(
        batch.map(async (input) => [input.id, await renderIsland(registry, input)] as const),
      );
      return { script: generateHydrationScript(), islands: Object.fromEntries(rendered) };
    },
  };
}
