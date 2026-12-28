// region: select
import {
  Select,
  SelectContent,
  SelectItem,
  SelectItemIndicator,
  SelectTrigger,
} from "@ui-sdk/solid/select";
import type { ControlProps } from "gizzard";
import { For } from "solid-js";

export interface Option {
  readonly value: string;
  readonly label: string;
}

export function OptionSelect(props: {
  readonly value: string;
  readonly onChange: (value: string) => void;
  readonly options: ReadonlyArray<Option>;
  readonly control: ControlProps;
}) {
  return (
    <Select
      items={[...props.options]}
      value={props.value || null}
      onValueChange={(value: string | null) => props.onChange(value ?? "")}
      placeholder="Choose one"
    >
      <SelectTrigger {...props.control} />
      <SelectContent>
        <For each={props.options}>
          {(option) => (
            <SelectItem value={option.value}>
              {option.label}
              <SelectItemIndicator>✓</SelectItemIndicator>
            </SelectItem>
          )}
        </For>
      </SelectContent>
    </Select>
  );
}
// endregion
