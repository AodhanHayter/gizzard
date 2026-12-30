// The label and the errors around a control. `data-slot` is what the stylesheet of UI SDK goes by.
import type { JSX } from "@solidjs/web";

export function Labelled(props: {
  readonly id: string;
  readonly label: string;
  readonly errorId: string;
  readonly errors: ReadonlyArray<string>;
  readonly children: JSX.Element;
}) {
  return (
    <div data-slot="field">
      <label for={props.id} data-slot="field-label">
        {props.label}
      </label>
      {props.children}
      {/* Its height is kept when it is empty, so that no button below it moves under a click. */}
      <p id={props.errorId} data-slot="field-error" style={{ "min-height": "1lh" }}>
        {props.errors.join(", ")}
      </p>
    </div>
  );
}
