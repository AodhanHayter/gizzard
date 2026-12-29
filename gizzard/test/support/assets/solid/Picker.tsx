// One field of a form that HEEx renders, as a control that is no native one.
import { createControl } from "gizzard";
import { For } from "solid-js";

import type { PickerProps } from "./gizzard.gen";

export default function Picker(props: PickerProps) {
  const picked = createControl(() => ({ name: props.name, value: props.value }));
  return (
    <>
      <select {...picked.hidden()} />
      <div role="radiogroup" aria-label={props.label}>
        <For each={props.options}>
          {(option) => (
            <button
              type="button"
              role="radio"
              aria-checked={picked.value() === option ? "true" : "false"}
              onClick={() => picked.set(option)}
            >
              {option}
            </button>
          )}
        </For>
      </div>
    </>
  );
}
