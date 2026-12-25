import { createContext, onCleanup, useContext } from "solid-js";

import type { Commands, PushTarget } from "./host.js";
import type { Json, Payload } from "./json.js";

export interface NavigateOptions {
  /** Replaces the current entry of the browser's history, in place of adding one. */
  replace?: boolean;
}

/** What an island can learn about the LiveView it lives in, and say to it. */
export interface Live {
  /** The `<solid-island>` element. */
  readonly el: HTMLElement;
  /** Whether the island's LiveView is connected. Reactive. */
  readonly connected: () => boolean;
  /**
   * Counts how often the LiveView has joined again. Each time a new process on the server answers, so state that
   * the component keeps about the old one no longer holds. Reactive.
   */
  readonly generation: () => number;
  /**
   * Pushes an event to the LiveView. Resolves with the reply, once what the same message changed is in the
   * island, and rejects if there is none. Inside a LiveComponent, `props.on_<name>` and `pushEventTo` reach it.
   */
  readonly pushEvent: (event: string, payload?: Payload) => Promise<Json>;
  /** As `pushEvent`, to the one LiveView or LiveComponent that `target` matches. */
  readonly pushEventTo: (target: PushTarget, event: string, payload?: Payload) => Promise<Json>;
  /** LiveView's JS commands, from the island's hook. */
  readonly js: () => Commands;
  /** Live navigation to another LiveView, as `<.link navigate>`. */
  readonly navigate: (href: string, options?: NavigateOptions) => void;
  /** Live navigation within the LiveView, as `<.link patch>`. */
  readonly patch: (href: string, options?: NavigateOptions) => void;
}

export interface IslandContext {
  live: Live;
  subscribe: (name: string, handler: (payload: Json) => void) => () => void;
}

export const LiveContext = createContext<IslandContext>();

/** The current island's link to its LiveView. Throws outside an island. */
export function useLive(): Live {
  return useContext(LiveContext).live;
}

/**
 * Calls `handler` with each push of this name that the server sends to this island, until the component is
 * cleaned up: `useServerEvent<CartPushes>("highlight", ({ id }) => ...)`. Pushes that arrive before the island
 * first renders are delivered after it has.
 *
 * TypeScript cannot take one type argument and infer the other. So for an island with several pushes of
 * different shapes, name the push twice: `useServerEvent<CartPushes, "highlight">("highlight", ...)`.
 */
export function useServerEvent<Pushes, Name extends keyof Pushes & string = keyof Pushes & string>(
  name: Name,
  handler: (payload: Pushes[Name]) => void,
): void;
export function useServerEvent(name: string, handler: (payload: Json) => void): void {
  onCleanup(useContext(LiveContext).subscribe(name, handler));
}
