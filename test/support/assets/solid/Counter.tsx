import { isServer } from "@solidjs/web";
import { createSignal, onCleanup, untrack } from "solid-js";

declare global {
  interface Window {
    /** The labels of the counters whose cleanup ran. */
    cleanups?: Array<string>;
  }
}

export interface CounterProps {
  readonly label: string;
  readonly count: number;
}

export default function Counter(props: CounterProps) {
  const [clicks, setClicks] = createSignal(0);
  const label = untrack(() => props.label);
  onCleanup(() => {
    if (!isServer) {
      window.cleanups = [...(window.cleanups ?? []), label];
    }
  });

  return (
    <section>
      <h4>{props.label}</h4>
      <p class="count">{props.count}</p>
      <button type="button" onClick={() => setClicks((n) => n + 1)}>
        clicked {clicks()}
      </button>
    </section>
  );
}
