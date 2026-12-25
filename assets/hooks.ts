import type { HookContext } from "./host.js";
import { hostState, inLiveView, settleWaiting } from "./host.js";
import { isPush } from "./json.js";
import { receive } from "./server-events.js";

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
    const { el } = this;
    const state = hostState(el);
    state.hook = this;
    // `push_event` reaches every hook, so the DOM id says which island a push is for.
    this.handleEvent(`gz:${el.id}`, (detail) => {
      if (isPush(detail)) {
        receive(el, detail);
      }
    });
    // A page without a LiveView mounts hooks too, and it is never connected.
    setOnline(el, inLiveView(el));
    state.runtime?.sync();
    settleWaiting(state, this);
  },
  updated() {
    hostState(this.el).runtime?.sync();
  },
  disconnected() {
    setOnline(this.el, false);
    const state = hostState(this.el);
    for (const lose of state.lost) {
      lose();
    }
    state.lost.clear();
  },
  reconnected() {
    const state = hostState(this.el);
    state.generation += 1;
    setOnline(this.el, true);
    state.runtime?.sync();
    state.runtime?.setGeneration(state.generation);
  },
  destroyed() {
    const state = hostState(this.el);
    state.hook = undefined;
    settleWaiting(state, undefined);
  },
};
