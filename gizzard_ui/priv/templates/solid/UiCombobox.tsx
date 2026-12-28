import type { UiComboboxProps } from "./gizzard.gen";
import { OptionCombobox } from "./ui/Combobox";
import { HeexField } from "./ui/HeexField";

export default function UiCombobox(props: UiComboboxProps) {
  return (
    <HeexField
      name={props.name}
      value={props.value}
      id={props.control_id}
      label={props.label}
      errors={props.errors}
    >
      {(field) => (
        <OptionCombobox
          value={field.value()}
          onChange={field.set}
          options={props.options}
          control={field.control()}
        />
      )}
    </HeexField>
  );
}
