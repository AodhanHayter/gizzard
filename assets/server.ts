// The server build of the `gizzard` package, which the `node` export condition selects.
import { generateHydrationScript, renderToString } from "@solidjs/web";

import type { Live } from "./context.js";
import { noElement } from "./diagnostics.js";
import { hook } from "./hooks.js";
import { parseProp, PROP_PREFIX } from "./json.js";
import type { Props } from "./json.js";
import { loadIsland } from "./registry.js";
import type { Islands, Registry, Rendered, RenderInput } from "./registry.js";
import { islandTree } from "./tree.js";

export { useLive } from "./context.js";
export type { Live } from "./context.js";
export type { Async, LiveForm, LiveFormField, Page, StreamRow, Upload } from "./types.js";
export type { Island, Islands, Registry, Rendered, RenderInput, RenderResult } from "./registry.js";

const live: Live = {
  get el(): HTMLElement {
    throw new Error(noElement);
  },
  connected: () => false,
};

function readProps(attributes: RenderInput["attributes"]): Props {
  return Object.fromEntries(
    Object.entries(attributes)
      .filter(([name]) => name.startsWith(PROP_PREFIX))
      .map(([name, text]) => [name.slice(PROP_PREFIX.length), parseProp(text)]),
  );
}

async function renderIsland(
  registry: Registry,
  { id, name, attributes }: RenderInput,
): Promise<Rendered> {
  try {
    const { component } = await loadIsland(registry, name);
    const props = readProps(attributes);
    // The island's error boundary turns a throw into a successful render of an empty fallback. The browser
    // would hydrate that and never try the component, so a rendered fallback is a failed island.
    let failed = false;
    let failure: unknown;
    const tree = () =>
      islandTree({
        component,
        props,
        live,
        fallback: () => {
          failed = true;
          return "";
        },
      });
    const html = renderToString(tree, {
      renderId: id,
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
    hooks: { Gizzard: hook },
    ready: Promise.resolve(),
    render: async (batch) => {
      const rendered = await Promise.all(
        batch.map(async (input) => [input.id, await renderIsland(registry, input)] as const),
      );
      return { script: generateHydrationScript(), islands: Object.fromEntries(rendered) };
    },
  };
}
