// The three states of an `{:async, _}` prop.
import { For, Show } from "solid-js";

import type { AsyncListProps } from "./gizzard.gen";

export default function AsyncList(props: AsyncListProps) {
  return (
    <section>
      <p class="state">
        {props.items.failed ? "failed" : props.items.loading ? "loading" : "done"}
      </p>
      <Show when={props.items.ok}>
        <ul>
          <For each={props.items.result}>{(item) => <li>{item}</li>}</For>
        </ul>
      </Show>
    </section>
  );
}
