import { hostState } from "./island.js";

/** What the hook uses of the `this` that LiveView gives it. */
interface HookContext {
  el: HTMLElement;
}

export interface IslandHook {
  mounted: (this: HookContext) => void;
  updated: (this: HookContext) => void;
  disconnected: (this: HookContext) => void;
  reconnected: (this: HookContext) => void;
  destroyed: (this: HookContext) => void;
}

function setOnline(host: HTMLElement, online: boolean): void {
  const state = hostState(host);
  state.online = online;
  state.runtime?.setConnected(online);
}

/**
 * The `Gizzard` hook. LiveView patches the prop attributes of an ignored host and then calls `updated`. The
 * island's lifecycle belongs to the custom element, not to this hook.
 */
export const hook: IslandHook = {
  mounted() {
    hostState(this.el).hook = this;
    setOnline(this.el, true);
    hostState(this.el).runtime?.sync();
  },
  updated() {
    hostState(this.el).runtime?.sync();
  },
  disconnected() {
    setOnline(this.el, false);
  },
  reconnected() {
    setOnline(this.el, true);
    hostState(this.el).runtime?.sync();
  },
  destroyed() {
    hostState(this.el).hook = undefined;
  },
};
