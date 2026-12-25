import { Socket } from "phoenix";
import { LiveSocket } from "phoenix_live_view";
import type { Hook } from "phoenix_live_view";

import { hooks, ready, render } from "../solid/gizzard.gen";
import { spikeHooks } from "./spikes";
import { mark } from "./trace";

declare global {
  interface Window {
    liveSocket: LiveSocket;
    /** Set once `ready` has resolved. */
    islandsReady?: boolean;
    /** With `?manual` in the URL, the test decides when the socket connects. */
    connect?: () => void;
    /** The server build's render, which the browser build refuses. */
    renderIslands?: typeof render;
  }
}

// LiveView's own behaviour around one push, for the ordering tests. It is shaped like an island's host: an
// ignored element whose hook pushes.
const Measure: Hook = {
  mounted() {
    this.handleEvent("measured", () => {
      mark("server push");
    });
    const measure = async () => {
      mark("push");
      await this.pushEvent("measure", {});
      mark("reply");
    };
    this.el.addEventListener("click", () => {
      void measure();
    });
  },
};

// A hook on an element inside a slot: what it was called with, in order.
const logHook = (call: string) => () => {
  window.hookLog = [...(window.hookLog ?? []), call];
};
const Count: Hook = {
  mounted: logHook("mounted"),
  updated: logHook("updated"),
  destroyed: logHook("destroyed"),
};

const csrfToken = document.querySelector<HTMLMetaElement>("meta[name=csrf-token]")?.content;
const liveSocket = new LiveSocket("/live", Socket, {
  params: { _csrf_token: csrfToken },
  hooks: { ...hooks, ...spikeHooks, Count, Measure },
});
window.liveSocket = liveSocket;
window.renderIslands = render;

await ready;
window.islandsReady = true;
const connect = () => {
  liveSocket.connect();
};
if (new URLSearchParams(location.search).has("manual")) {
  window.connect = connect;
} else {
  connect();
}
