// Shows its slot in a dialog that a Solid `<Portal>` puts at the end of `<body>`, outside the island's host.
import { Portal } from "@solidjs/web";
import { createSignal, Show } from "solid-js";

import type { DialogProps } from "./gizzard.gen";

export default function Dialog(props: DialogProps) {
  const [open, setOpen] = createSignal(true);
  return (
    <>
      <button type="button" class="toggle" onClick={() => setOpen((value) => !value)}>
        toggle
      </button>
      <Show when={open()}>
        <Portal>
          <div role="dialog">{props.children}</div>
        </Portal>
      </Show>
    </>
  );
}
