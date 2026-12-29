import { hydrate, render } from "@solidjs/web";
import { createSignal, createStore, DEV, flush, reconcile } from "solid-js";

import { callEvent, commands, pushEvent, pushEventTo, withHook } from "./client-events.js";
import type { IslandContext } from "./context.js";
import { failed, notJson, staleServer, streamedAlone, unkeyedRows } from "./diagnostics.js";
import { hostState, partId } from "./host.js";
import { carried, isObject, NO_COMMAND, parseProp } from "./json.js";
import type { Callback, Carried, Props, PropValue } from "./json.js";
import type { LoadedIsland } from "./registry.js";
import { describeHost, report } from "./report.js";
import { RowMirror } from "./rows.js";
import { IslandSlot } from "./slots.js";
import { deliverQueued, subscribe } from "./server-events.js";
import { islandTree, renderIdOf } from "./tree.js";

// Two lists, or two objects with the same key. Solid throws when the identity of the reconciled value changes.
function canReconcile(current: PropValue | undefined, next: PropValue, key: string): boolean {
  if (Array.isArray(current)) {
    return Array.isArray(next);
  }
  return isObject(current) && isObject(next) && current[key] === next[key];
}

// Stream rows are identified by their DOM ids. Lists inside a row have none, and are matched by `id`.
const rowKey = (item: { __dom_id?: string; id?: string }) => item.__dom_id ?? item.id;

/** One island: its store of props, and its Solid root. */
export class IslandRuntime {
  readonly #host: HTMLElement;
  readonly #island: LoadedIsland;
  // The last seen text of each attribute that carries a prop.
  readonly #raw = new Map<string, string>();
  // The function of each `on_<name>` and JS command prop, so that one prop is one function for the island's life.
  readonly #functions = new Map<string, Callback>();
  // The stream props, each mirrored from its container.
  readonly #streams = new Map<string, RowMirror>();
  // The slot props that the host has carried, each with the element it keeps for the island's life.
  readonly #slots = new Map<string, IslandSlot>();
  readonly #store;
  readonly #connected;
  readonly #generation;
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
    this.#store = createStore<Props>(
      Object.fromEntries(
        Array.from(initial).filter((entry): entry is [string, PropValue] => entry[1] !== undefined),
      ),
    );
    this.#connected = createSignal(hostState(host).online);
    this.#generation = createSignal(hostState(host).generation);
    this.#syncClass();
  }

  /** Whether the server has declarations that this component was not built for. */
  get stale(): boolean {
    return this.#stale !== undefined;
  }

  /** Builds the island in its root. `hydrate` adopts the server's nodes, `render` replaces them. */
  start(how: "hydrate" | "render"): void {
    const root = this.#host.querySelector<HTMLElement>(":scope > [data-root]");
    if (root === null) {
      throw new Error("the host has no <div data-root></div> child");
    }
    const parent = this.#host.parentElement;
    const hasForm = document.getElementById(partId(this.#host, "_form")) !== null;
    if (
      parent?.getAttribute("phx-update") === "stream" &&
      (hasForm || this.#slots.size + this.#streams.size > 0)
    ) {
      console.error(streamedAlone(describeHost(this.#host), parent.id));
    }

    const options = {
      renderId: renderIdOf(this.#host.id),
      onError: (cause: unknown) => {
        report(failed(describeHost(this.#host)), cause);
      },
    };
    const context = this.#context();
    const tree = () =>
      islandTree({
        component: this.#island.component,
        props: this.#store[0],
        context,
        fallback: (cause) => this.#errorBox(cause),
      });

    if (how === "hydrate") {
      this.#dispose = hydrate(tree, root, options);
    } else {
      // LiveView's slot nodes can be in the server's HTML, and must outlive it.
      for (const slot of this.#slots.values()) {
        slot.keep();
      }
      // In the same task as the render, so the server's HTML stays readable until then.
      root.replaceChildren();
      this.#dispose = render(tree, root, undefined, options);
    }
    flush();
    this.#placeSlots();
    this.#host.removeAttribute("ssr");
    this.#host.setAttribute("gz-ready", "");
    deliverQueued(this.#host);
  }

  /**
   * Applies the props whose attributes or stream rows changed, all in one update. Safe to call at any time, any
   * number of times.
   */
  sync(): void {
    if (this.#outOfDate()) {
      return;
    }
    this.#syncClass();
    const changed = this.#readChanged();
    if (changed.size > 0) {
      this.#apply(changed);
    }
    // LiveView may have teleported a slot's node into the host without a prop changing.
    this.#placeSlots();
  }

  #apply(changed: Map<string, PropValue | undefined>): void {
    this.#warnUnkeyed(changed);

    this.#store[1]((draft) => {
      for (const [name, next] of changed) {
        if (next === undefined) {
          delete draft[name];
          continue;
        }
        const key = this.#key(name);
        const current = draft[name];
        if (canReconcile(current, next, key)) {
          reconcile(next, this.#streams.has(name) ? rowKey : key)(current);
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

  setGeneration(generation: number): void {
    this.#generation[1](generation);
    flush();
  }

  stop(): void {
    for (const mirror of this.#streams.values()) {
      mirror.stop();
    }
    this.#dispose?.();
  }

  #context(): IslandContext {
    const host = this.#host;
    return {
      live: {
        el: host,
        connected: this.#connected[0],
        generation: this.#generation[0],
        pushEvent: (event, payload) => pushEvent(host, event, payload),
        pushEventTo: (target, event, payload) => pushEventTo(host, target, event, payload),
        js: () => commands(host),
        navigate: (href, options) => {
          void withHook(host, (hook) => {
            hook.js().navigate(href, options);
          });
        },
        patch: (href, options) => {
          void withHook(host, (hook) => {
            hook.js().patch(href, options);
          });
        },
      },
      subscribe: (name, handler) => subscribe(host, name, handler),
    };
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

  #placeSlots(): void {
    for (const slot of this.#slots.values()) {
      slot.place();
    }
  }

  #slot(prop: string, name: string): IslandSlot {
    const slot = this.#slots.get(prop) ?? new IslandSlot(this.#host, prop, name);
    this.#slots.set(prop, slot);
    return slot;
  }

  #key(prop: string): string {
    return this.#streams.has(prop) ? "__dom_id" : (this.#island.keys[prop] ?? "id");
  }

  #mirror(prop: string, container: string): void {
    if (!this.#streams.has(prop)) {
      const mirror = new RowMirror(container, describeHost(this.#host), () => {
        this.sync();
      });
      this.#streams.set(prop, mirror);
    }
  }

  // The props whose attributes or rows changed. `undefined` is a prop that the host no longer carries.
  #readChanged(): Map<string, PropValue | undefined> {
    const changed = new Map<string, PropValue | undefined>();
    for (const { name, value } of this.#host.attributes) {
      const attribute = carried(name);
      if (attribute === undefined || this.#raw.get(name) === value) {
        continue;
      }
      this.#raw.set(name, value);
      if (attribute.kind === "rows") {
        this.#mirror(attribute.prop, value);
        continue;
      }
      try {
        changed.set(attribute.prop, this.#propValue(attribute, name, value));
      } catch (error) {
        report(notJson(describeHost(this.#host), name), error);
      }
    }
    // `data-e-*` and `data-s-*` go away, when a call no longer passes an optional event or a slot.
    for (const name of this.#raw.keys()) {
      const attribute = carried(name);
      if (attribute !== undefined && !this.#host.hasAttribute(name)) {
        this.#raw.delete(name);
        changed.set(attribute.prop, undefined);
      }
    }
    for (const [prop, mirror] of this.#streams) {
      const rows = mirror.read();
      if (rows !== undefined) {
        changed.set(prop, rows);
      }
    }
    return changed;
  }

  #propValue({ kind, name, prop }: Carried, attribute: string, value: string): PropValue {
    if (kind === "data") {
      return parseProp(value);
    }
    if (kind === "event") {
      return this.#function(prop, (payload) => callEvent(this.#host, name, payload));
    }
    if (kind === "slot") {
      return this.#slot(prop, name).value;
    }
    if (value === NO_COMMAND) {
      return null;
    }
    return this.#function(prop, () => {
      void withHook(this.#host, (hook) => {
        // Read when it runs, so that a command that changed since is the one that runs.
        const command = this.#host.getAttribute(attribute);
        if (command !== null && command !== NO_COMMAND) {
          hook.js().exec(command);
        }
      });
    });
  }

  #function(prop: string, create: Callback): Callback {
    const known = this.#functions.get(prop) ?? create;
    this.#functions.set(prop, known);
    return known;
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
  #warnUnkeyed(changed: Map<string, PropValue | undefined>): void {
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
