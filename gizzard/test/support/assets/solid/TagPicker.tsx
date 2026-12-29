// A field that holds a list, in a form that HEEx renders.
import { createControl } from "gizzard";
import { createSignal, For, Show } from "solid-js";

import type { TagPickerProps } from "./gizzard.gen";

export default function TagPicker(props: TagPickerProps) {
  const tags = createControl(() => ({ name: props.name, value: props.value }));
  const [carried, setCarried] = createSignal(true);
  const [failure, setFailure] = createSignal("");
  const toggle = (option: string) => {
    const now = tags.value();
    try {
      tags.set(now.includes(option) ? now.filter((other) => other !== option) : [...now, option]);
    } catch (error) {
      setFailure(String(error));
    }
  };
  return (
    <>
      {/* Without it nothing carries the value, which is a mistake. */}
      <Show when={carried()}>
        <select {...tags.hidden()} />
      </Show>
      <button type="button" id="carry" onClick={() => setCarried((now) => !now)}>
        Carry the tags
      </button>
      <p id="failure">{failure()}</p>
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
