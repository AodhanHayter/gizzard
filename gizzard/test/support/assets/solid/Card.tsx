import { createSignal, For, Show } from "solid-js";

import type { CardProps } from "./gizzard.gen";

export default function Card(props: CardProps) {
  const [shown, setShown] = createSignal(true);
  const [order, setOrder] = createSignal(["before", "slot", "after"]);
  const [twice, setTwice] = createSignal(false);
  return (
    <section>
      <h4>{props.title}</h4>
      <button type="button" class="show" onClick={() => setShown((value) => !value)}>
        show
      </button>
      <button
        type="button"
        class="rotate"
        onClick={() => setOrder((keys) => [...keys.slice(1), ...keys.slice(0, 1)])}
      >
        rotate
      </button>
      <button type="button" class="twice" onClick={() => setTwice(true)}>
        twice
      </button>
      <header>{props.header}</header>
      <div class="children">{props.children}</div>
      <Show when={shown()}>
        <div class="footer">
          <For each={order()}>
            {(key) => (key === "slot" ? <article>{props.footer}</article> : <hr class={key} />)}
          </For>
        </div>
      </Show>
      <Show when={twice()}>
        <aside>{props.footer}</aside>
      </Show>
    </section>
  );
}
