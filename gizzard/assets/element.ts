import { didNotLoad, didNotStart, staleBundle } from "./diagnostics.js";
import { hostState, settleWaiting } from "./host.js";
import { IslandRuntime } from "./island.js";
import type { LoadedIsland } from "./registry.js";
import { describeHost, report } from "./report.js";
import { dropPushes } from "./server-events.js";
import { defineSlot } from "./slots.js";

export interface Loader {
  loaded: ReadonlyMap<string, LoadedIsland>;
  load: (name: string) => Promise<LoadedIsland>;
}

function begin(host: HTMLElement, island: LoadedIsland, how: "hydrate" | "render"): void {
  const server = host.dataset["schema"];
  if (server !== island.schema) {
    console.error(staleBundle({ host: describeHost(host), server, bundle: island.schema }));
    dropPushes(host);
    return;
  }

  try {
    const runtime = new IslandRuntime(host, island);
    hostState(host).runtime = runtime;
    runtime.start(how);
  } catch (error) {
    report(didNotStart(describeHost(host)), error);
    dropPushes(host);
  }
}

/** Defines `<gz-slot>`, and `<solid-island>`, which starts and stops the island it holds. */
export function defineElement({ loaded, load }: Loader, hydratable: boolean): void {
  // True only while `define` upgrades the hosts that are already on the page. Solid hydrates them in that one
  // synchronous pass. A host that misses it must not hydrate later: a late hydrate is a silent client render.
  let passOpen = hydratable;

  // A client render never starts inside `connectedCallback`: another island's effect may be what connected
  // this element, and Solid refuses a new root inside an effect.
  async function renderWhenLoaded(host: HTMLElement, name: string): Promise<void> {
    try {
      const island = await load(name);
      if (host.isConnected && hostState(host).runtime === undefined) {
        begin(host, island, "render");
      }
    } catch (error) {
      report(didNotLoad(describeHost(host)), error);
      dropPushes(host);
    }
  }

  class SolidIsland extends HTMLElement {
    connectedCallback(): void {
      // A move, not an addition.
      if (hostState(this).runtime !== undefined) {
        return;
      }
      const name = this.dataset["name"] ?? "";
      const island = loaded.get(name);
      if (island !== undefined && passOpen && this.hasAttribute("ssr")) {
        begin(this, island, "hydrate");
      } else {
        void renderWhenLoaded(this, name);
      }
    }

    disconnectedCallback(): void {
      // Moving an element disconnects it too, and it is connected again by the next microtask.
      queueMicrotask(() => {
        if (this.isConnected) {
          return;
        }
        const state = hostState(this);
        state.runtime?.stop();
        state.runtime = undefined;
        // A page without a LiveView has no hook to say so.
        settleWaiting(state, undefined);
      });
    }
  }

  // First, so that the elements that islands place are upgraded.
  defineSlot();
  customElements.define("solid-island", SolidIsland);
  passOpen = false;
}
