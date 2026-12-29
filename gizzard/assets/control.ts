// `createControl`: an island that is one field of a form that HEEx renders. A hidden `<select>` in the island carries
// the value, and LiveView reads it as any control of that form.
import { createEffect, createSignal, deep, untrack } from "solid-js";

import { writeCarrier } from "./controls.js";
import { noCarrier } from "./diagnostics.js";
import type { HiddenProps } from "./form.js";
import type { InputValue } from "./types.js";

export interface ControlSource<Value> {
  /** The name of the field, as `@form[:color].name` gives it. */
  readonly name: string;
  /** The server's value: a text, a boolean, or a list of texts. */
  readonly value: Value;
}

export interface Control<Value> {
  /** What the user chose, until the server's value changes. Reactive. */
  readonly value: () => Value;
  /** Changes the value as a user does who operates a native control. */
  readonly set: (value: Value) => void;
  /** Spread it on a `<select>` in the island. */
  readonly hidden: () => HiddenProps;
}

const isList = (value: InputValue | null): value is ReadonlyArray<string> => Array.isArray(value);

// A `<select multiple>` with nothing chosen sends no param, and the server would keep what it had.
const carried = (value: InputValue | null): InputValue | null =>
  isList(value) && value.length === 0 ? [""] : value;

/**
 * One field of a form that HEEx renders, for an island inside that `<form>` whose control is no native one:
 *
 *     const color = createControl(() => ({ name: props.name, value: props.value }));
 *     <select {...color.hidden()} />
 *     <ColorPicker value={color.value()} onChange={color.set} />
 *
 * A value of the server's replaces what the user chose only when it differs from the one that it sent before. A list is
 * never `null`, which would not say that the field takes several values: give it `props.value ?? []`.
 */
export function createControl<Value extends string | boolean | null>(
  source: () => ControlSource<Value>,
): Control<Value>;
export function createControl(
  source: () => ControlSource<ReadonlyArray<string>>,
): Control<ReadonlyArray<string>>;
export function createControl<Value extends InputValue | null>(
  source: () => ControlSource<Value>,
): Control<Value> {
  // A list prop changes in place, so its items are read too.
  const given = (): Value => deep(source().value);
  const [value, setValue] = createSignal<Value>(given);
  let carrier: HTMLSelectElement | undefined;

  // LiveView sends the change of a reset in the next frame, and reads the carrier then.
  const reset = (event: Event): void => {
    if (carrier !== undefined && event.target === carrier.form && !event.defaultPrevented) {
      setValue(() => untrack(given));
    }
  };

  createEffect(
    () => carried(value()),
    (next) => {
      if (carrier !== undefined) {
        writeCarrier(carrier, next);
      }
    },
  );
  createEffect(
    () => undefined,
    () => {
      document.addEventListener("reset", reset);
      return () => {
        document.removeEventListener("reset", reset);
      };
    },
  );

  return {
    value,
    set: (next) => {
      if (carrier?.isConnected !== true) {
        throw new Error(noCarrier(source().name));
      }
      setValue(() => next);
      writeCarrier(carrier, carried(next));
      carrier.dispatchEvent(new Event("input", { bubbles: true }));
    },
    hidden: () => {
      const { name, value: given } = source();
      const multiple = isList(given);
      return {
        hidden: true,
        "data-gz-carrier": "",
        name: multiple && !name.endsWith("[]") ? `${name}[]` : name,
        ...(multiple ? { multiple } : null),
        ref: (element) => {
          carrier = element;
          writeCarrier(element, carried(untrack(value)));
        },
      };
    },
  };
}
