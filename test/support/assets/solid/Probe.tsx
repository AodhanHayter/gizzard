// Shows every prop twice: as JSON, and as ordinary fine-grained DOM.
import { useLive } from "gizzard";
import { For } from "solid-js";

import type { ProbeProps } from "./gizzard.gen";

export default function Probe(props: ProbeProps) {
  const live = useLive();

  return (
    <section>
      <output data-testid="json">{JSON.stringify(props)}</output>
      <p data-testid="connected">{live.connected() ? "online" : "offline"}</p>
      <dl>
        <dd>{props.currency}</dd>
        <dd>{props.count}</dd>
        <dd>{props.ratio}</dd>
        <dd>{String(props.flag)}</dd>
        <dd>{props.mode}</dd>
        <dd>{props.note ?? "-"}</dd>
        <dd>{props.user === null ? "-" : `${props.user.id}:${props.user.name}`}</dd>
        <dd>{props.user?.address.city ?? "-"}</dd>
        <dd>{props.user?.address.zip ?? "-"}</dd>
        <dd>{props.title}</dd>
        <dd>{props.tags.join(",")}</dd>
      </dl>
      <ul data-testid="items">
        <For each={props.items}>
          {(item) => (
            <li>
              {item.id}|{item.name}|{item.qty}|{item.tags.join(",")}
            </li>
          )}
        </For>
      </ul>
      <ul data-testid="open">
        <For each={props.open_items}>
          {(item) => (
            <li>
              {item.id}|{item.name}
            </li>
          )}
        </For>
      </ul>
    </section>
  );
}
