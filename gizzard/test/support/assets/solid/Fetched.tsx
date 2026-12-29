// Reads data that it fetches itself, from its own prop, as an island that calls an API would.
import { isServer } from "@solidjs/web";
import { createMemo, createSignal, Loading, untrack } from "solid-js";

import type { FetchedProps } from "./gizzard.gen";

declare global {
  interface Window {
    /** The label of each fetch that the browser made. A hydrated island makes none until its label changes. */
    fetched?: Array<string>;
  }
}

export default function Fetched(props: FetchedProps) {
  const [clicks, setClicks] = createSignal(0);
  const nested = untrack(() => props.nested);
  // Hydration runs this once with `fetch` and `Promise` replaced by ones that never settle, to learn what it
  // reads. So a fetch is what comes back: whatever follows the `await`.
  const load = async () => {
    const label = props.label;
    await new Promise<void>((resolve) => {
      setTimeout(resolve, 20);
    });
    if (!isServer) {
      window.fetched = [...(window.fetched ?? []), label];
    }
    return `data for ${label}`;
  };
  // `nested` puts the async memo one owner deeper, so that its key is one digit longer. The outer memo gives the
  // inner one itself, so that the reads happen under `<Loading>`.
  const outer = nested ? createMemo(() => createMemo(load)) : undefined;
  const own = nested ? undefined : createMemo(load);
  const fetch = (): string | undefined => outer?.()() ?? own?.();

  return (
    <section>
      <button type="button" onClick={() => setClicks((n) => n + 1)}>
        clicked {clicks()}
      </button>
      <Loading fallback={<i>waiting</i>}>
        {/* A click writes the memo's value again: hydration alone leaves the server's text, whatever the value. */}
        <p class="data">{clicks() > 0 ? `${fetch()} again` : fetch()}</p>
      </Loading>
    </section>
  );
}
