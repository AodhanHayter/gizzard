// Shows what an island can say and hear: an event with a reply, one that may be left out, pushes, a JS command,
// every member of `useLive()` but the navigation, and the state of its LiveView.
import { useLive, useServerEvent } from "gizzard";
import type { Json } from "gizzard";
import { createSignal, For, Show } from "solid-js";

import type { PanelProps, PanelPushes } from "./gizzard.gen";

declare global {
  interface Window {
    /** What a panel's last call was refused with, for a panel that may be gone. */
    refused?: string;
    /** The last quantity a panel was replied, for a panel that may be gone. */
    replied?: number;
    /** The pushes that a panel's two listeners took, which share one function. */
    heard?: Array<string>;
  }
}

const hear = ({ note }: PanelPushes["highlight"]) => {
  window.heard = [...(window.heard ?? []), note];
};

// Listens for as long as it is rendered.
function Listener() {
  useServerEvent<PanelPushes>("highlight", hear);
  return null;
}

export default function Panel(props: PanelProps) {
  const live = useLive();
  const [said, setSaid] = createSignal("");
  const [notes, setNotes] = createSignal<ReadonlyArray<string>>([]);
  const [listening, setListening] = createSignal(true);

  useServerEvent<PanelPushes>("highlight", ({ note }) => {
    setNotes((all) => [...all, note]);
  });

  const say = async (answer: () => Promise<string>) => {
    try {
      setSaid(await answer());
    } catch (error) {
      window.refused = String(error);
      setSaid(String(error));
    }
  };
  const more = () =>
    void say(async () => {
      const { qty } = await props.on_set_qty({ qty: props.qty + 1 });
      window.replied = qty;
      return `replied ${qty}`;
    });
  const ping = (push: () => Promise<Json>) => void say(async () => JSON.stringify(await push()));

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
      <button type="button" class="more" onClick={more}>
        more
      </button>
      <Listener />
      <Show when={listening()}>
        <Listener />
      </Show>
      <button type="button" class="mute" onClick={() => setListening(false)}>
        mute
      </button>
      <button type="button" class="toggle" onClick={() => props.toggle?.()}>
        toggle
      </button>
      <button
        type="button"
        class="note"
        onClick={() => void props.on_note?.({ text: `from ${live.el.id}`, on: null })}
      >
        note
      </button>
      <button type="button" class="ping" onClick={() => ping(() => live.pushEvent("ping"))}>
        ping
      </button>
      <button
        type="button"
        class="ping-component"
        onClick={() => ping(() => live.pushEventTo("#component-root", "ping"))}
      >
        ping component
      </button>
      <button
        type="button"
        class="ping-all"
        onClick={() => ping(() => live.pushEventTo("solid-island", "ping"))}
      >
        ping all
      </button>
      <button
        type="button"
        class="ping-nothing"
        onClick={() => ping(() => live.pushEventTo("#nothing", "ping"))}
      >
        ping nothing
      </button>
      <button type="button" class="crash" onClick={() => ping(() => live.pushEvent("crash"))}>
        crash
      </button>
      <button type="button" class="js" onClick={() => live.js().addClass(live.el, "touched")}>
        js
      </button>
    </section>
  );
}
