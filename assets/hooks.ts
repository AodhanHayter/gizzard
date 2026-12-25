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

export interface RowsHook {
  mounted: (this: HookContext) => void;
  updated: (this: HookContext) => void;
}

// The container of the stream `lines` of the island `feed` has the id `feed-lines`.
function syncIsland(this: HookContext): void {
  const { el } = this;
  const stream = el.dataset["rows"] ?? "";
  const host = document.getElementById(el.id.slice(0, -stream.length - 1));
  if (host !== null) {
    hostState(host).runtime?.sync();
  }
}

/** The `GizzardRows` hook, on a stream's container. It tells the island to read its rows again. */
export const rowsHook: RowsHook = { mounted: syncIsland, updated: syncIsland };

function setOnline(host: HTMLElement, online: boolean): void {
  const state = hostState(host);
  state.online = online;
  state.runtime?.setConnected(online);
}

// Refuses the events that have no reply yet.
function loseReplies(lost: Iterable<() => void>): void {
  for (const lose of lost) {
    lose();
  }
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
    loseReplies(hostState(this.el).lost);
  },
  reconnected() {
    const state = hostState(this.el);
    state.generation += 1;
    setOnline(this.el, true);
    state.runtime?.sync();
    state.runtime?.setGeneration(state.generation);
  },
  // An island that was removed alone is outside its LiveView now, and LiveView still brings its replies. One that
  // is inside went with its LiveView: a link was followed, or the parent of a nested LiveView disconnected or
  // crashed. Nothing answers then, and `disconnected` is not called. The hook is kept, because it still runs JS
  // commands and refuses an event at once.
  destroyed() {
    if (!inLiveView(this.el)) {
      return;
    }
    setOnline(this.el, false);
    // An island in a portal is inside even when it was removed alone, maybe by the reply to its own event, which
    // is delivered later in this task.
    setTimeout(loseReplies, 0, [...hostState(this.el).lost]);
  },
};
