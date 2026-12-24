// Shows every prop twice: as JSON, and as ordinary fine-grained DOM.
import { useLive } from "gizzard";
import { For } from "solid-js";

interface Row {
  readonly id: string;
  readonly name: string;
  readonly qty: number;
  readonly tags: ReadonlyArray<string>;
}

export interface ProbeProps {
  readonly currency: string;
  readonly count: number;
  readonly ratio: number;
  readonly flag: boolean;
  readonly mode: string;
  readonly note: string | null;
  readonly user: {
    readonly id: number;
    readonly name: string;
    readonly address: { readonly city: string; readonly zip: string | null };
  } | null;
  readonly items: ReadonlyArray<Row>;
  readonly open_items: ReadonlyArray<Pick<Row, "id" | "name">>;
  readonly title: string;
  readonly tags: ReadonlyArray<string>;
}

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
