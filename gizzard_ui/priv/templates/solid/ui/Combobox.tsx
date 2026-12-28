import { useAsyncOptions } from "@ui-sdk/solid/async-options";
import {
  Combobox,
  ComboboxContent,
  ComboboxEmpty,
  ComboboxInput,
  ComboboxItem,
  ComboboxItemIndicator,
  ComboboxList,
} from "@ui-sdk/solid/combobox";
import type { ControlProps } from "gizzard";
import { For } from "solid-js";

import type { Option } from "./option";

interface ComboboxProps {
  readonly value: string;
  readonly onChange: (value: string) => void;
  readonly control: ControlProps;
}

function Options(props: { readonly options: ReadonlyArray<Option> }) {
  return (
    <For each={props.options}>
      {(option) => (
        <ComboboxItem value={option.value} label={option.label}>
          {option.label}
          <ComboboxItemIndicator>✓</ComboboxItemIndicator>
        </ComboboxItem>
      )}
    </For>
  );
}

/** Has all its options, and filters them in the browser. */
export function OptionCombobox(props: ComboboxProps & { readonly options: ReadonlyArray<Option> }) {
  return (
    <Combobox
      items={[...props.options]}
      value={props.value || null}
      onValueChange={(value: string | null) => props.onChange(value ?? "")}
    >
      <ComboboxInput {...props.control} placeholder="Type to search" />
      <ComboboxContent>
        <ComboboxEmpty>Nothing found</ComboboxEmpty>
        <ComboboxList>
          <Options options={props.options} />
        </ComboboxList>
      </ComboboxContent>
    </Combobox>
  );
}

// region: search
/** Asks for its options as the user types. `chosen` is the option of `value`, for its label. */
export function SearchCombobox(
  props: ComboboxProps & {
    readonly chosen: Option | null;
    readonly search: (query: string) => Promise<ReadonlyArray<Option>>;
  },
) {
  // What was found before, because the option that is chosen may not be among the last results.
  const labels = new Map<string, string>();
  const results = useAsyncOptions(
    async (query: string) => {
      const found = await props.search(query);
      for (const option of found) {
        labels.set(option.value, option.label);
      }
      return [...found];
    },
    { debounce: 200, immediate: false },
  );
  const label = (value: string): string =>
    props.chosen?.value === value ? props.chosen.label : (labels.get(value) ?? value);

  return (
    <Combobox
      items={results.items}
      filter={false}
      status={results.status}
      onQueryChange={results.setQuery}
      itemToLabel={label}
      value={props.value || null}
      onValueChange={(value: string | null) => props.onChange(value ?? "")}
    >
      <ComboboxInput {...props.control} placeholder="Type to search" />
      <ComboboxContent>
        <ComboboxEmpty>
          {results.status === "error" ? "The search failed" : "Nothing found"}
        </ComboboxEmpty>
        <ComboboxList>
          <Options options={results.items} />
        </ComboboxList>
      </ComboboxContent>
    </Combobox>
  );
}
// endregion
