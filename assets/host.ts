// What the runtime keeps for one host element. LiveView's hook, the custom element and the island's runtime
// arrive in any order, so what one of them learns is kept here for the others.
// Type only. LiveView's types resolve under a bundler's module resolution, which is what an application uses.
import type { HookInterface } from "phoenix_live_view";

import type { IslandRuntime } from "./island.js";
import type { Json, Payload } from "./json.js";

/** An element, a selector, or a LiveComponent's id, as `pushEventTo` takes it. */
export type PushTarget = string | number | HTMLElement;

/** LiveView's JS commands as a hook has them. */
export type Commands = ReturnType<HookInterface["js"]>;

/**
 * What the runtime uses of the `this` that LiveView gives a hook. It is spelled out, so that it holds where
 * LiveView's own types do not resolve. A reply is what the server's JSON decodes to.
 */
export interface HookContext {
  el: HTMLElement;
  handleEvent: (event: string, callback: (detail: object) => void) => object;
  js: () => Commands;
  /** `hasPendingLink` is LiveView's own and not public, so it may be gone. */
  liveSocket: { hasPendingLink?: () => boolean };
  pushEvent: (event: string, payload: Payload) => Promise<Json | undefined>;
  pushEventTo: (
    target: PushTarget,
    event: string,
    payload: Payload,
  ) => Promise<Array<PromiseSettledResult<{ reply: Json | undefined }>>>;
  upload: (name: string, files: Array<File>) => void;
  uploadTo: (target: PushTarget, name: string, files: Array<File>) => void;
}

export interface Push {
  name: string;
  payload: Json;
}

export interface HostState {
  runtime?: IslandRuntime | undefined;
  /** LiveView's hook on the host, which lends the island LiveView's methods. */
  hook?: HookContext | undefined;
  online: boolean;
  /** How often the island's LiveView has joined again, each time as a new process on the server. */
  generation: number;
  /** Calls that wait for the hook. `undefined` tells them that the island was removed. */
  waiting: Set<(hook: HookContext | undefined) => void>;
  /** Told when the connection is lost, for the events that have no reply yet. */
  lost: Set<() => void>;
  /** Pushes that arrived before the island first rendered. `undefined` once it has. */
  queued: Array<Push> | undefined;
  /** What `useServerEvent` subscribed to, by push name. */
  listeners: Map<string, Set<(payload: Json) => void>>;
}

/** The DOM id of the template of the slot `name` of a host. `Gizzard.Island.part_id/2` makes the same one. */
export const partId = (host: Element, name: string): string => `gz:${host.id}:${name}`;

/** The host whose stream `name` has this container. */
export const hostOfPart = (container: Element, name: string): HTMLElement | null =>
  document.getElementById(container.id.slice("gz:".length, -`:${name}`.length));

const states = new WeakMap<Element, HostState>();

export function hostState(host: Element): HostState {
  let state = states.get(host);
  if (state === undefined) {
    state = {
      online: false,
      generation: 0,
      waiting: new Set(),
      lost: new Set(),
      queued: [],
      listeners: new Map(),
    };
    states.set(host, state);
  }
  return state;
}

/** Answers every call that waits for the hook. */
export function settleWaiting(state: HostState, hook: HookContext | undefined): void {
  for (const answer of state.waiting) {
    answer(hook);
  }
  state.waiting.clear();
}

// What LiveView patches on its own: the element of a LiveView, or a node that one sent through a portal.
const PATCHED = "[data-phx-session], [data-phx-teleported]";

/**
 * Whether LiveView would route the island's events to a LiveView: it is inside one, or in a portal that one
 * sent it to. This is the rule of LiveView's own `closestViewEl`.
 */
export function inLiveView(host: Element): boolean {
  return host.closest(PATCHED) !== null;
}

/**
 * The closest element around `el` that is locked, as `locked` tells, and so holds back LiveView's changes to `el`.
 * A lock outside a nested LiveView or a portal does not reach what is inside.
 */
export function closestLock(
  el: Element,
  locked: (around: Element) => boolean,
): Element | undefined {
  for (let around = el.parentElement; around !== null; around = around.parentElement) {
    if (locked(around)) {
      return around;
    }
    if (around.matches(PATCHED)) {
      return undefined;
    }
  }
  return undefined;
}
