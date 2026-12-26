// region: component
import { createSignal, Show } from "solid-js";

import type { PanelProps } from "./gizzard.gen";

export default function Panel(props: PanelProps) {
  const [open, setOpen] = createSignal(true);
  return (
    <section class="card border p-4">
      <button type="button" class="btn" onClick={() => setOpen((value) => !value)}>
        {props.title}
      </button>
      <Show when={open()}>
        {props.children}
        {props.footer}
      </Show>
    </section>
  );
}
// endregion
