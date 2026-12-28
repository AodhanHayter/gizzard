import "vite/modulepreload-polyfill";
import "phoenix_html";

import { Socket } from "phoenix";
import { LiveSocket } from "phoenix_live_view";

import { hooks, ready } from "../solid/gizzard.gen";

const csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content");
const liveSocket = new LiveSocket("/live", Socket, { params: { _csrf_token: csrfToken }, hooks });

// Islands that the server rendered hydrate first. `ready` never rejects.
await ready;
liveSocket.connect();

window.liveSocket = liveSocket;
