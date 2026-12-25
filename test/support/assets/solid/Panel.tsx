// Shows what an island can say and hear: an event with a reply, pushes, a JS command and the state of its
// LiveView.
import { useLive, useServerEvent } from "gizzard";
import { createSignal, For } from "solid-js";

import type { PanelProps, PanelPushes } from "./gizzard.gen";

export default function Panel(props: PanelProps) {
  const live = useLive();
  const [said, setSaid] = createSignal("");
  const [notes, setNotes] = createSignal<ReadonlyArray<string>>([]);

  useServerEvent<PanelPushes>("highlight", ({ note }) => {
    setNotes((all) => [...all, note]);
  });

  const more = async () => {
    try {
      const { qty } = await props.on_set_qty({ qty: props.qty + 1 });
      setSaid(`replied ${qty}`);
    } catch (error) {
      setSaid(String(error));
    }
  };

  return (
    <section>
      <p class="qty">{props.qty}</p>
      <p class="said">{said()}</p>
      <p class="status">
        {live.connected() ? "online" : "offline"} {live.generation()}
      </p>
      <ul class="notes">
        <For each={notes()}>{(note) => <li>{note}</li>}</For>
      </ul>
      <button type="button" class="more" onClick={() => void more()}>
        more
      </button>
      <button type="button" class="toggle" onClick={() => props.toggle?.()}>
        toggle
      </button>
    </section>
  );
}
