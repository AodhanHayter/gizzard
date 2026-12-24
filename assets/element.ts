import { hostState, IslandRuntime } from "./island.js";
import type { LoadedIsland } from "./registry.js";
import { describeHost, report } from "./report.js";

export interface Loader {
  loaded: ReadonlyMap<string, LoadedIsland>;
  load: (name: string) => Promise<LoadedIsland>;
}

function begin(host: HTMLElement, island: LoadedIsland, how: "hydrate" | "render"): void {
  if (host.dataset["schema"] !== island.schema) {
    console.error(
      `gizzard GZ403: ${describeHost(host)} was not started: the browser bundle was built from other declarations (server ${host.dataset["schema"]}, bundle ${island.schema}). Rebuild the assets.`,
    );
    return;
  }

  try {
    const runtime = new IslandRuntime(host, island);
    hostState(host).runtime = runtime;
    runtime.start(how);
  } catch (error) {
    report(host, "did not start", error);
  }
}

/** Defines `<solid-island>`, which starts and stops the island it holds. */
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
      report(host, "did not load", error);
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
      });
    }
  }

  customElements.define("solid-island", SolidIsland);
  passOpen = false;
}
