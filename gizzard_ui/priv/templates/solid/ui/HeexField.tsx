// region: heex_field
import type { JSX } from "@solidjs/web";
import { createControl } from "gizzard";
import type { ControlProps } from "gizzard";

import { Labelled } from "./Labelled";

/** One field of a HEEx form. `children` renders the control, from its value and what changes it. */
export function HeexField(props: {
  readonly name: string;
  readonly value: string | null;
  readonly id: string;
  readonly label: string;
  readonly errors: ReadonlyArray<string>;
  readonly children: (field: {
    readonly value: () => string;
    readonly set: (value: string) => void;
    readonly control: () => ControlProps;
  }) => JSX.Element;
}) {
  const field = createControl(() => ({ name: props.name, value: props.value ?? "" }));
  const errorId = () => `${props.id}_error`;
  const control = (): ControlProps => ({
    id: props.id,
    ...(props.errors.length > 0 ? { "aria-invalid": "true", "aria-describedby": errorId() } : null),
  });
  return (
    <Labelled id={props.id} label={props.label} errorId={errorId()} errors={props.errors}>
      <select {...field.hidden()} />
      {props.children({ value: field.value, set: field.set, control })}
    </Labelled>
  );
}
// endregion
