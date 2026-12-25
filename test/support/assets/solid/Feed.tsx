import { useLive } from "gizzard";
import { createEffect, createSignal, For } from "solid-js";

import type { FeedProps } from "./gizzard.gen";

declare global {
  interface Window {
    /** Every state that a `Feed` island has shown: its id, then `v` and each row. */
    feedStates?: Array<string>;
  }
}

// The clicks are local state, which lasts as long as the row's component does.
function Line(props: { line: FeedProps["lines"][number] }) {
  const [clicks, setClicks] = createSignal(0);
  return (
    <li data-dom={props.line.__dom_id}>
      <span>{props.line.text}</span>
      <button type="button" onClick={() => setClicks((count) => count + 1)}>
        {clicks()}
      </button>
    </li>
  );
}

export default function Feed(props: FeedProps) {
  const live = useLive();
  createEffect(
    () => [props.v, ...props.lines.map((line) => `${line.__dom_id}=${line.text}`)].join("|"),
    (state) => {
      window.feedStates = [...(window.feedStates ?? []), `${live.el.id}|${state}`];
    },
  );
  return (
    <section>
      <b class="v">{props.v}</b>
      <ul>
        <For each={props.lines}>{(line) => <Line line={line} />}</For>
      </ul>
    </section>
  );
}
