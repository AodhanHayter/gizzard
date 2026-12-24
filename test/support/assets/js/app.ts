import { Socket } from "phoenix";
import { LiveSocket } from "phoenix_live_view";

import { hooks, ready } from "../solid/gizzard.gen";

declare global {
  interface Window {
    liveSocket: LiveSocket;
    /** Set once `ready` has resolved. */
    islandsReady?: boolean;
    /** With `?manual` in the URL, the test decides when the socket connects. */
    connect?: () => void;
  }
}

const csrfToken = document.querySelector<HTMLMetaElement>("meta[name=csrf-token]")?.content;
const liveSocket = new LiveSocket("/live", Socket, { params: { _csrf_token: csrfToken }, hooks });
window.liveSocket = liveSocket;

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
