// The DOM side of a form's controls: what each holds, and writing to it. The server's values are written here and
// not through attributes, so that a control whose text the browser cannot parse keeps it, and a control that
// already holds its value is not touched.
import type { HiddenInput, InputValue } from "./types.js";

export type Control = HTMLInputElement | HTMLSelectElement | HTMLTextAreaElement;

/** The attribute that says which field of the form a control holds. */
export const FIELD = "data-gz-field";

/** Marks the hidden `<select>` that carries the value of a control that is no native one. */
export const CARRIER = "data-gz-carrier";

/** The attribute of such a control itself: which form and field it is for, as `controlMark` writes it. */
export const CONTROL = "data-gz-control";

export const controlMark = (form: string, field: string): string => `${form} ${field}`;

const TAGS = new Set(["INPUT", "SELECT", "TEXTAREA"]);

// By tag name, so that it also holds for an element of another window's document.
export const isControl = (target: EventTarget | null): target is Control =>
  target !== null && "nodeName" in target && TAGS.has(String(target.nodeName));

const isInput = (control: Control): control is HTMLInputElement => control.nodeName === "INPUT";
const isSelect = (control: Control): control is HTMLSelectElement => control.nodeName === "SELECT";

/**
 * The controls that joined the form with this DOM id, wherever in the page they are: a `<Portal>` can put one
 * outside the island.
 */
export function controlsOf(form: string, field?: string): Array<Control> {
  const marked = field === undefined ? `[${FIELD}]` : `[${FIELD}="${CSS.escape(field)}"]`;
  const joined = `:is(input, select, textarea)[form="${CSS.escape(form)}"]${marked}`;
  return Array.from(document.querySelectorAll<Control>(joined));
}

// The inputs that LiveView does not patch while they are focused, and the selects.
const TEXTUAL = new Set([
  "color",
  "date",
  "datetime-local",
  "email",
  "month",
  "number",
  "password",
  "range",
  "search",
  "select-multiple",
  "select-one",
  "tel",
  "text",
  "textarea",
  "time",
  "url",
  "week",
]);

/** The control that the user is typing into, or choosing in. */
export function focusedControl(): Control | undefined {
  const element = document.activeElement;
  return isControl(element) && TEXTUAL.has(element.type) ? element : undefined;
}

/**
 * The carrier of the control in which the user is editing text: in an input, or in an element that is
 * `contenteditable`. A button is none, as a native checkbox is none for `focusedControl`.
 */
export function editedCarrier(form: string): Control | undefined {
  const element = document.activeElement;
  const edits =
    focusedControl() !== undefined ||
    (element !== null && "isContentEditable" in element && element.isContentEditable === true);
  const mark = edits ? element?.closest(`[${CONTROL}]`)?.getAttribute(CONTROL) : undefined;
  return controlsOf(form).find(
    (control) =>
      control.hasAttribute(CARRIER) &&
      controlMark(form, control.getAttribute(FIELD) ?? "") === mark,
  );
}

/** Whether the browser leaves a control out of the form, by itself or through a `<fieldset>`. */
export const isDisabled = (control: Control): boolean => control.matches(":disabled");

/** What the controls of one field hold, read from the one that changed. */
export function readControl(control: Control): InputValue {
  if (isSelect(control) && control.multiple) {
    return Array.from(control.selectedOptions, (option) => option.value);
  }
  if (control.type !== "checkbox" || !isInput(control)) {
    return control.value;
  }
  if (!control.name.endsWith("[]")) {
    return control.checked;
  }
  return controlsOf(control.getAttribute("form") ?? "", control.getAttribute(FIELD) ?? "")
    .filter((box) => isInput(box) && box.checked)
    .map((box) => box.value);
}

/**
 * Makes a carrier hold `value`: one chosen option for each text. Its options say nothing else, so a form that is reset
 * keeps them.
 */
export function writeCarrier(
  carrier: HTMLSelectElement,
  value: InputValue | null | undefined,
): void {
  const texts: ReadonlyArray<string> = Array.isArray(value) ? value : [String(value ?? "")];
  const { options } = carrier;
  if (
    options.length !== texts.length ||
    texts.some((text, position) => options[position]?.value !== text)
  ) {
    carrier.replaceChildren(...texts.map((text) => new Option(text, text, true, true)));
  }
}

/**
 * Makes a control hold `value`, or nothing when there is none. Text that is not a number yet, such as "1e", reads as
 * "": it stays while the value is "" too, unless `replace` says that it is not the user's any more.
 */
export function writeControl(
  control: Control,
  value: InputValue | undefined,
  replace: boolean,
): void {
  if (isSelect(control) && control.hasAttribute(CARRIER)) {
    writeCarrier(control, value);
    return;
  }
  if (isSelect(control) && control.multiple) {
    const chosen = new Set(Array.isArray(value) ? value : [String(value ?? "")]);
    for (const option of control.options) {
      option.selected = chosen.has(option.value);
    }
    return;
  }
  if (isInput(control)) {
    if (control.type === "checkbox") {
      control.checked = Array.isArray(value)
        ? value.includes(control.value)
        : value === true || value === control.value;
      return;
    }
    if (control.type === "radio") {
      control.checked = value !== undefined && String(value) === control.value;
      return;
    }
    if (control.type === "file") {
      return;
    }
  }
  const text = String(value ?? "");
  if (control.value !== text || (replace && control.validity.badInput)) {
    control.value = text;
  }
}

/** Whether the user changed a control from what the server rendered, before the island took it over. */
export function changedSinceRender(control: Control): boolean {
  if (isSelect(control)) {
    const options = Array.from(control.options);
    return (
      options.some((option) => option.defaultSelected) &&
      options.some((option) => option.selected !== option.defaultSelected)
    );
  }
  if (isInput(control) && /^(?:checkbox|radio)$/u.test(control.type)) {
    return control.checked !== control.defaultChecked;
  }
  return control.value !== control.defaultValue;
}

// LiveView makes the inputs of a submitted form read-only until the reply, but none inside an ignored element.
// With files to upload, it reads the form only after them, so what is typed meanwhile would be submitted.
export function lockControls(form: string): Array<Control> {
  const locked = controlsOf(form).filter((control) => "readOnly" in control && !control.readOnly);
  for (const control of locked) {
    control.setAttribute("readonly", "");
  }
  return locked;
}

export function unlockControls(locked: ReadonlyArray<Control>): void {
  for (const control of locked) {
    control.removeAttribute("readonly");
  }
}

export function hiddenInput([name = "", value = ""]: HiddenInput, form: string): HTMLInputElement {
  const input = document.createElement("input");
  input.type = "hidden";
  input.name = name;
  input.value = value;
  input.setAttribute("form", form);
  return input;
}

// A control with nothing chosen sends no param, and the server would keep what it had. A hidden input of the
// same name, before the control in the document, sends "nothing" in its place. The browser leaves a disabled control
// out, so one that stands alone gets no such input. In a group with others that the user can change, what is chosen
// in the disabled ones is sent in place of "nothing", or it would be taken away. A control without a name is one of an
// unavailable field, for which nothing is sent.
export function fallbacks(form: string): Array<HTMLInputElement> {
  const groups = new Map<string, Array<Control>>();
  for (const control of controlsOf(form)) {
    if (control.name !== "" && /^(?:radio|checkbox|select-multiple)$/u.test(control.type)) {
      groups.set(control.name, [...(groups.get(control.name) ?? []), control]);
    }
  }
  return Array.from(groups).flatMap(([name, group]) => {
    if (group.every(isDisabled)) {
      return [];
    }
    const fixed = group.filter((one) => isInput(one) && one.checked && isDisabled(one));
    const nothing = group[0]?.type === "checkbox" && !name.endsWith("[]") ? "false" : "";
    const values = fixed.length > 0 ? fixed.map((one) => one.value) : [nothing];
    return values.map((value) => hiddenInput([name, value], form));
  });
}
