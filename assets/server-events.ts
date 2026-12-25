// What the server says to one island: the pushes that `push_<island>` sends to it.
import { flush } from "solid-js";

import { failed } from "./diagnostics.js";
import { hostState } from "./host.js";
import type { Push } from "./host.js";
import type { Json } from "./json.js";
import { describeHost, report } from "./report.js";

function deliver(host: HTMLElement, { name, payload }: Push): void {
  // New payloads must not reach a component that was built for other declarations.
  if (hostState(host).runtime?.stale === true) {
    return;
  }
  for (const handler of hostState(host).listeners.get(name) ?? []) {
    try {
      handler(payload);
    } catch (error) {
      report(failed(describeHost(host)), error);
    }
  }
  flush();
}

/** Takes one `gz:<id>` event from LiveView. */
export function receive(host: HTMLElement, push: Push): void {
  const { queued } = hostState(host);
  if (queued === undefined) {
    deliver(host, push);
  } else {
    queued.push(push);
  }
}

/** Delivers what arrived before the island's first render. */
export function deliverQueued(host: HTMLElement): void {
  const state = hostState(host);
  const { queued = [] } = state;
  state.queued = undefined;
  for (const push of queued) {
    deliver(host, push);
  }
}

/** For an island that will not start: what it was sent is dropped. */
export function dropPushes(host: HTMLElement): void {
  hostState(host).queued = undefined;
}

export function subscribe(
  host: HTMLElement,
  name: string,
  handler: (payload: Json) => void,
): () => void {
  const { listeners } = hostState(host);
  const handlers = listeners.get(name) ?? new Set();
  // Two subscriptions may share one handler, and a `Set` would keep it once.
  const entry = (payload: Json) => {
    handler(payload);
  };
  listeners.set(name, handlers.add(entry));
  return () => {
    handlers.delete(entry);
  };
}
