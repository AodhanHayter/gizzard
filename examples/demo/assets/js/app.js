import "vite/modulepreload-polyfill";
import "phoenix_html";

import { Socket } from "phoenix";
// region: hooks_import
import { LiveSocket } from "phoenix_live_view";
import { hooks as islands, ready } from "../solid/gizzard.gen";
// endregion
import { hooks as colocatedHooks } from "phoenix-colocated/demo";
import topbar from "topbar";

const csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content");
// region: connect
const liveSocket = new LiveSocket("/live", Socket, {
  longPollFallbackMs: 2500,
  params: { _csrf_token: csrfToken },
  hooks: { ...colocatedHooks, ...islands },
});

// Islands that the server rendered hydrate first. `ready` never rejects.
await ready;
liveSocket.connect();
// endregion

topbar.config({ barColors: { 0: "#29d" }, shadowColor: "rgba(0, 0, 0, .3)" });
window.addEventListener("phx:page-loading-start", () => topbar.show(300));
window.addEventListener("phx:page-loading-stop", () => topbar.hide());

// For `liveSocket.enableDebug()` and `enableLatencySim(1000)` in the console.
window.liveSocket = liveSocket;
