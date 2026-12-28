// The label and the errors around a control.
import type { JSX } from "@solidjs/web";

export function Labelled(props: {
  readonly id: string;
  readonly label: string;
  readonly errorId: string;
  readonly errors: ReadonlyArray<string>;
  readonly children: JSX.Element;
}) {
  return (
    <div class="grid gap-1">
      <label for={props.id}>{props.label}</label>
      {props.children}
      {/* Its height is kept when it is empty, so that no button below it moves under a click. */}
      <p id={props.errorId} class="min-h-5 text-sm text-red-700">
        {props.errors.join(", ")}
      </p>
    </div>
  );
}
