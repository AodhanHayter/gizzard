// region: ui_select
import type { UiSelectProps } from "./gizzard.gen";
import { HeexField } from "./ui/HeexField";
import { OptionSelect } from "./ui/Select";

export default function UiSelect(props: UiSelectProps) {
  return (
    <HeexField
      name={props.name}
      value={props.value}
      id={props.control_id}
      label={props.label}
      errors={props.errors}
    >
      {(field) => (
        <OptionSelect
          value={field.value()}
          onChange={field.set}
          options={props.options}
          control={field.control()}
        />
      )}
    </HeexField>
  );
}
// endregion
