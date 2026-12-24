import { hydrate, render } from "@solidjs/web";
import { createSignal, createStore, DEV, flush, reconcile } from "solid-js";

import { failed, notJson, staleServer, unkeyedRows } from "./diagnostics.js";
import type { IslandHook } from "./hooks.js";
import { isObject, parseProp, PROP_PREFIX } from "./json.js";
import type { Json, Props } from "./json.js";
import type { LoadedIsland } from "./registry.js";
import { describeHost, report } from "./report.js";
import { islandTree } from "./tree.js";

/** What the runtime keeps for one host element. The hook can arrive before the island has started. */
export interface HostState {
  runtime?: IslandRuntime | undefined;
  /** LiveView's hook on the host, which lends the island LiveView's methods. */
  hook?: ThisType<IslandHook> | undefined;
  online: boolean;
}

const states = new WeakMap<Element, HostState>();

export function hostState(host: Element): HostState {
  let state = states.get(host);
  if (state === undefined) {
    state = { online: false };
    states.set(host, state);
  }
  return state;
}

// Two lists, or two objects with the same key. Solid throws when the identity of the reconciled value changes.
function canReconcile(current: Json | undefined, next: Json, key: string): boolean {
  if (Array.isArray(current)) {
    return Array.isArray(next);
  }
  return isObject(current) && isObject(next) && current[key] === next[key];
}

/** One island: its store of props, and its Solid root. */
export class IslandRuntime {
  readonly #host: HTMLElement;
  readonly #island: LoadedIsland;
  // The last seen text of each prop attribute.
  readonly #raw = new Map<string, string>();
  readonly #store;
  readonly #connected;
  #classes: Array<string> = [];
  #dispose: (() => void) | undefined;
  // The last digest reported as stale.
  #stale: string | undefined;

  constructor(host: HTMLElement, island: LoadedIsland) {
    this.#host = host;
    this.#island = island;
    const initial = this.#readChanged();
    this.#warnUnkeyed(initial);
    // The store is created with its props. Solid holds writes while any island waits for async data, so a store
    // that is created empty and then written can be hydrated empty, and its rows then appear twice.
    this.#store = createStore<Props>(Object.fromEntries(initial));
    this.#connected = createSignal(hostState(host).online);
    this.#syncClass();
  }

  /** Builds the island in its root. `hydrate` adopts the server's nodes, `render` replaces them. */
  start(how: "hydrate" | "render"): void {
    const root = this.#host.querySelector<HTMLElement>(":scope > [data-root]");
    if (root === null) {
      throw new Error("the host has no <div data-root></div> child");
    }

    const options = {
      renderId: this.#host.id,
      onError: (cause: unknown) => {
        report(failed(describeHost(this.#host)), cause);
      },
    };
    const tree = () =>
      islandTree({
        component: this.#island.component,
        props: this.#store[0],
        live: { el: this.#host, connected: this.#connected[0] },
        fallback: (cause) => this.#errorBox(cause),
      });

    if (how === "hydrate") {
      this.#dispose = hydrate(tree, root, options);
    } else {
      // In the same task as the render, so the server's HTML stays readable until then.
      root.replaceChildren();
      this.#dispose = render(tree, root, undefined, options);
    }
    flush();
    this.#host.removeAttribute("ssr");
    this.#host.setAttribute("gz-ready", "");
  }

  /** Applies the props whose attributes changed. Safe to call at any time, any number of times. */
  sync(): void {
    if (this.#outOfDate()) {
      return;
    }
    this.#syncClass();
    const changed = this.#readChanged();
    if (changed.size === 0) {
      return;
    }
    this.#warnUnkeyed(changed);

    this.#store[1]((draft) => {
      for (const [name, next] of changed) {
        const key = this.#key(name);
        const current = draft[name];
        if (canReconcile(current, next, key)) {
          reconcile(next, key)(current);
        } else {
          draft[name] = next;
        }
      }
    });
    // Per island, so that one island's async work does not hold back the next island's update.
    flush();
  }

  setConnected(online: boolean): void {
    this.#connected[1](online);
    flush();
  }

  stop(): void {
    this.#dispose?.();
  }

  // A rejoin can reach a server with newer declarations, which updates `data-schema`. Its values must not reach
  // the component built for the old ones. A server that sends the bundle's digest again is applied again.
  #outOfDate(): boolean {
    const server = this.#host.dataset["schema"];
    if (server === this.#island.schema) {
      this.#stale = undefined;
      return false;
    }
    if (server !== this.#stale) {
      this.#stale = server;
      const host = describeHost(this.#host);
      console.error(staleServer({ host, server, bundle: this.#island.schema }));
    }
    return true;
  }

  #key(prop: string): string {
    return this.#island.keys[prop] ?? "id";
  }

  #readChanged(): Map<string, Json> {
    const changed = new Map<string, Json>();
    for (const { name, value } of this.#host.attributes) {
      if (!name.startsWith(PROP_PREFIX) || this.#raw.get(name) === value) {
        continue;
      }
      this.#raw.set(name, value);
      try {
        changed.set(name.slice(PROP_PREFIX.length), parseProp(value));
      } catch (error) {
        report(notJson(describeHost(this.#host), name), error);
      }
    }
    return changed;
  }

  // LiveView updates only data-* attributes on an ignored element, so `class` arrives as a copy. Only the names
  // that came from the server are removed, so a class that LiveView adds to the element survives.
  #syncClass(): void {
    const next = this.#host.dataset["class"]?.split(/\s+/u).filter(Boolean) ?? [];
    this.#host.classList.remove(...this.#classes);
    this.#host.classList.add(...next);
    this.#classes = next;
  }

  // Development only. Rows without their key are matched by position, so local state moves to another row.
  #warnUnkeyed(changed: Map<string, Json>): void {
    if (DEV === undefined) {
      return;
    }
    for (const [name, value] of changed) {
      const key = this.#key(name);
      if (Array.isArray(value) && value.some((row) => isObject(row) && row[key] === undefined)) {
        console.warn(unkeyedRows(describeHost(this.#host), name, key));
      }
    }
  }

  // In development the failed island says what happened. In production it is empty; the console has the error.
  #errorBox(cause: unknown): HTMLElement | undefined {
    if (DEV === undefined) {
      return undefined;
    }
    const box = document.createElement("pre");
    box.textContent = `${failed(describeHost(this.#host))}: ${String(cause)}`;
    return box;
  }
}
