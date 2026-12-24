import { For } from "solid-js";

export interface RowsProps {
  readonly items: ReadonlyArray<{ readonly name: string; readonly qty: number }>;
}

export default function Rows(props: RowsProps) {
  return (
    <ul>
      <For each={props.items}>
        {(item) => (
          <li>
            <b>{item.name}</b> <i>{item.qty}</i>
          </li>
        )}
      </For>
    </ul>
  );
}
