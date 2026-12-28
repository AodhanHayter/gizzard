// A field that holds a list, in a form that HEEx renders.
import { createControl } from "gizzard";
import { For } from "solid-js";

import type { TagPickerProps } from "./gizzard.gen";

export default function TagPicker(props: TagPickerProps) {
  const tags = createControl(() => ({ name: props.name, value: props.value }));
  const toggle = (option: string) => {
    const now = tags.value();
    tags.set(now.includes(option) ? now.filter((other) => other !== option) : [...now, option]);
  };
  return (
    <>
      <select {...tags.hidden()} />
      <For each={props.options}>
        {(option) => (
          <button
            type="button"
            aria-pressed={tags.value().includes(option) ? "true" : "false"}
            onClick={() => toggle(option)}
          >
            {option}
          </button>
        )}
      </For>
    </>
  );
}
