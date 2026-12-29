// Behaves badly while the server renders it, and well in the browser.
import { isServer } from "@solidjs/web";
import { useLive } from "gizzard";
import { createMemo, createSignal, createUniqueId, untrack } from "solid-js";

import type { ServerOnlyProps } from "./gizzard.gen";

export default function ServerOnly(props: ServerOnlyProps) {
  const live = useLive();
  if (isServer) {
    const until = Date.now() + untrack(() => props.ms);
    let now = Date.now();
    while (now < until) {
      now = Date.now();
    }
    const fail = untrack(() => props.fail);
    if (fail === "throw") {
      throw new Error("thrown on the server");
    }
    if (fail === "event" || fail === "data") {
      const data = createMemo(async () =>
        fail === "event" ? live.pushEvent("load") : () => "a function",
      );
      return <p>{String(data())}</p>;
    }
    if (fail === "forget") {
      void Promise.reject(new Error("forgotten on the server"));
    }
  }
  const [clicks, setClicks] = createSignal(0);
  const count = createUniqueId();

  return (
    <section>
      <p class="count" id={count}>
        {props.count}
      </p>
      <button type="button" aria-describedby={count} onClick={() => setClicks((n) => n + 1)}>
        clicked {clicks()}
      </button>
    </section>
  );
}
