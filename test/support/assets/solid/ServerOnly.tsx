// Behaves badly while the server renders it, and well in the browser.
import { isServer } from "@solidjs/web";
import { createSignal, untrack } from "solid-js";

import type { ServerOnlyProps } from "./gizzard.gen";

export default function ServerOnly(props: ServerOnlyProps) {
  if (isServer) {
    const until = Date.now() + untrack(() => props.ms);
    let now = Date.now();
    while (now < until) {
      now = Date.now();
    }
    if (untrack(() => props.fail)) {
      throw new Error("thrown on the server");
    }
  }
  const [clicks, setClicks] = createSignal(0);

  return (
    <section>
      <p class="count">{props.count}</p>
      <button type="button" onClick={() => setClicks((n) => n + 1)}>
        clicked {clicks()}
      </button>
    </section>
  );
}
