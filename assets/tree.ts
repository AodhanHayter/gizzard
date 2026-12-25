import { createComponent } from "@solidjs/web";
import type { JSX } from "@solidjs/web";
import { Errored, Loading } from "solid-js";
import type { Component } from "solid-js";

import { LiveContext } from "./context.js";
import type { IslandContext } from "./context.js";
import type { Props } from "./json.js";

export interface IslandTree {
  component: Component<Props>;
  props: Props;
  context: IslandContext;
  /** What shows in place of an island that threw. */
  fallback: (cause: unknown) => JSX.Element;
}

/**
 * The Solid render id of the island whose host has this DOM id. Solid makes each hydration key, and each key of
 * the async data it serializes, from the render id and a counter in base 36. Without the `~`, the island `item-1`
 * would make the key `item-10`, which belongs to the island `item-10`. The browser collects an island's nodes by
 * this prefix, so it must not start the id of an island in a slot either: `-` or `_` would. `Gizzard.SSR.Page` lets
 * no DOM id with a `~` be rendered.
 */
export const renderIdOf = (domId: string): string => `${domId}~`;

/**
 * The owner tree of one island. The server and the browser both build it here, so that their hydration keys
 * match. The boundaries keep one island's error, or its async work, from reaching the others.
 */
export function islandTree({ component, props, context, fallback }: IslandTree): JSX.Element {
  return createComponent(LiveContext, {
    value: context,
    get children() {
      return createComponent(Errored, {
        fallback: (error) => fallback(error()),
        get children() {
          return createComponent(Loading, {
            get children() {
              return createComponent(component, props);
            },
          });
        },
      });
    },
  });
}
