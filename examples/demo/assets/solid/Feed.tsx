// region: component
import { For } from "solid-js";

import type { FeedProps } from "./gizzard.gen";

export default function Feed(props: FeedProps) {
  // The rows of the stream, in LiveView's order. Each has its DOM id in `__dom_id`.
  return (
    <ul>
      <For each={props.activity}>{(line) => <li>{line.text}</li>}</For>
    </ul>
  );
}
// endregion
