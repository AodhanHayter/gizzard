// `createForm`: the fields of a `{:form, _}` prop, as controls that join LiveView's own `<form>` beside the
// island. LiveView sends their changes and submits; this keeps the text that the user is typing until the server
// has answered it.
import { isServer } from "@solidjs/web";
import { createEffect, createSignal, flush, onCleanup, untrack } from "solid-js";

import { useLive } from "./context.js";
import { hostState } from "./host.js";
import {
  CARRIER,
  changedSinceRender,
  CONTROL,
  controlMark,
  controlsOf,
  editedCarrier,
  fallbacks,
  FIELD,
  focusedControl,
  hiddenInput,
  isControl,
  isDisabled,
  lockControls,
  readControl,
  unlockControls,
  writeControl,
} from "./controls.js";
import type { Control } from "./controls.js";
import { noCarrier, unknownField } from "./diagnostics.js";
import type {
  FieldPath,
  HiddenInput,
  InputValue,
  ListPath,
  LiveForm,
  LiveFormField,
  LiveFormList,
  LiveFormNode,
  RowAt,
  TypeAt,
  ValueOf,
} from "./types.js";

export interface InputOptions {
  /** The input's type. Say it for a checkbox or a radio, which hold `checked` and not text. */
  type?: string;
  /** What a radio, or one of a group of checkboxes, stands for. */
  value?: string;
  /** How long LiveView waits before it sends a change. 300 by default, and none for a checkbox or a radio. */
  debounce?: number | "blur" | false;
}

/** The attributes of a control: spread them on an `<input>`, a `<select>` or a `<textarea>`. */
export interface InputProps {
  readonly id?: string;
  readonly form?: string;
  readonly name?: string;
  readonly type?: string;
  readonly value?: string;
  /** Only while the server renders. In the browser the runtime writes what a control holds. */
  readonly checked?: boolean;
  readonly disabled?: boolean;
  readonly "data-gz-field"?: string;
  readonly "phx-debounce"?: string;
  readonly "aria-invalid"?: "true";
  readonly "aria-describedby"?: string;
  readonly onInput?: (event: Event) => void;
}

/**
 * The attributes of the `<select>` that carries the value of a control that is no native one. It is not shown. LiveView
 * reads it as any control of the form, and unlike `<input type="hidden">` it is marked as unused until it changes.
 */
export interface HiddenProps {
  readonly hidden: true;
  readonly form?: string;
  readonly name?: string;
  readonly multiple?: boolean;
  readonly disabled?: boolean;
  readonly "data-gz-field"?: string;
  readonly "data-gz-carrier": "";
  readonly "phx-debounce"?: string;
  readonly ref?: (element: HTMLSelectElement) => void;
}

/** The attributes of the element that the user sees and operates, for a control that is no native one. */
export interface ControlProps {
  readonly id?: string;
  readonly disabled?: boolean;
  readonly "aria-invalid"?: "true";
  readonly "aria-describedby"?: string;
  readonly "data-gz-control"?: string;
}

export interface Field<Value> {
  /** The id of the control, for a `<label for>`. */
  readonly id: string;
  /** The id to give the element that shows the errors. */
  readonly errorId: string;
  /**
   * Whether the field is there for this user. It is not when the user may not see what is stored, as an Ash field
   * policy decides, or when the nested form that it is in is not there. Its control is then disabled and empty, and
   * nothing is submitted for it, so that the stored value stays. Reactive.
   */
  readonly available: () => boolean;
  /**
   * What the control holds: what the user typed, until the server's value replaces it. Empty for a field that is not
   * available: `""`, or `[]` for a list. Reactive.
   */
  readonly value: () => Value;
  /** The server's errors, for a field that the user has used. Reactive. */
  readonly errors: () => ReadonlyArray<string>;
  readonly input: (options?: InputOptions) => InputProps;
  /**
   * For a control that is no native one, such as a component library's: spread it on a `<select>` beside the control.
   * `debounce` is how long LiveView waits before it sends a change, none by default.
   */
  readonly hidden: (options?: { debounce?: number | undefined }) => HiddenProps;
  /**
   * Spread it on the element of such a control that the user operates. While the user edits text in it, the server's
   * value does not replace the field's.
   */
  readonly control: () => ControlProps;
  /**
   * Changes the field as a user does who operates a native control. Needs the `<select>` of `hidden()`. Does nothing for
   * a field that is not available.
   */
  // A method, so that a `Field<string>` is a `Field<unknown>` for a component that only shows its errors.
  set(value: Value): void;
}

export interface FormRow<Fields> {
  /** Stays the same when the row is moved. A new row gets another one when it is saved. */
  readonly id: string;
  readonly field: <Path extends FieldPath<Fields>>(
    path: Path,
  ) => Field<ValueOf<TypeAt<Fields, Path>>>;
  readonly list: <Path extends ListPath<Fields>>(path: Path) => FormList<RowAt<Fields, Path>>;
  readonly remove: () => void;
}

export interface FormList<Fields> {
  /** One row for each nested form that the server has. The server owns them. */
  readonly rows: () => ReadonlyArray<FormRow<Fields>>;
  /** Whether the list is there for this user. If not, it has no rows, and adding one does nothing. Reactive. */
  readonly available: () => boolean;
  /** The errors of the list itself, such as one about its length. */
  readonly errors: () => ReadonlyArray<string>;
  /** Asks the server for one more row. Adding, removing and moving each take a round trip. */
  readonly add: () => void;
  /**
   * Moves the row at the place `from` to the place `to`, as the rows are now. Calls before the server has answered
   * add up: two that move a row up by one move it by two. A place outside the list does nothing.
   */
  readonly move: (from: number, to: number) => void;
}

export interface SubmitProps {
  readonly type: "submit";
  readonly form: string;
  readonly disabled: boolean;
}

export interface Form<Fields> {
  readonly field: <Path extends FieldPath<Fields>>(
    path: Path,
  ) => Field<ValueOf<TypeAt<Fields, Path>>>;
  readonly list: <Path extends ListPath<Fields>>(path: Path) => FormList<RowAt<Fields, Path>>;
  /** The attributes of a submit button. It is disabled while the submit is unanswered. */
  readonly submit: () => SubmitProps;
  /** Whether the server's form has no error. Reactive. */
  readonly valid: () => boolean;
  /** Whether a value differs from what the island first showed, or since the last valid submit. Reactive. */
  readonly dirty: () => boolean;
  /** Whether a change or a submit is unanswered. Reactive. */
  readonly pending: () => boolean;
  /** Drops what the user typed and shows the server's values. To empty a form, the server assigns a new one. */
  readonly reset: () => void;
}

/** What the server's form holds, flattened: what each field holds, and the hidden inputs. */
interface Snapshot {
  /** The record that the form is for. */
  key: string;
  /**
   * By field key, and without a `value` for a field that is unavailable. `held`: the server's form still has the
   * write-only value that it does not send back.
   */
  values: Map<string, { value: InputValue | undefined; held: boolean }>;
  hidden: Array<HiddenInput>;
  /** The keys of the rows of each list, by the list's name. */
  rows: Map<string, string>;
  valid: boolean;
}

/** What the user typed or chose in a field. */
interface Draft {
  readonly value: InputValue;
  /** Whether LiveView has sent it to the process that has the form now. */
  sent: boolean;
}

// A field of one record. Drafts are kept by it, and not by the control's DOM id, which says only where the field is:
// a form that the server assigns for another record, or a row that takes the place of another, has the same ids.
const fieldKey = (node: LiveFormNode, name: string): string => `${node.key}.${name}`;

const isList = (value: InputValue | undefined): value is ReadonlyArray<string> =>
  Array.isArray(value);

function collect(node: LiveFormNode | null | undefined, into: Snapshot): Snapshot {
  if (node === null || node === undefined) {
    return into;
  }
  for (const [name = "", value = ""] of node.hidden) {
    into.hidden.push([name, value]);
  }
  for (const [name, field] of Object.entries(node.fields)) {
    if (field !== undefined) {
      // A copy, so that the effect also reads each item of a list.
      const value = isList(field.value) ? [...field.value] : field.value;
      const held = field.unavailable !== true && field.held === true;
      into.values.set(fieldKey(node, name), { value, held });
    }
  }
  for (const child of Object.values(node.forms)) {
    collect(child, into);
  }
  for (const list of Object.values(node.lists)) {
    if (list !== null && list !== undefined) {
      into.rows.set(list.name, list.rows.map((row) => row.key).join(","));
      for (const row of list.rows) {
        collect(row, into);
      }
    }
  }
  return into;
}

// The field key of a control whose nested form is not there. It holds nothing, also when it held something before.
const ABSENT = "";

const snapshot = (node: LiveFormNode & { readonly valid: boolean }): Snapshot =>
  collect(node, {
    key: node.key,
    values: new Map([[ABSENT, { value: undefined, held: false }]]),
    hidden: [],
    rows: new Map(),
    valid: node.valid,
  });

// The text of the values, to tell whether two sets of them differ.
function fingerprint(values: ReadonlyMap<string, InputValue | undefined>): string {
  const fields = Array.from(values.keys());
  fields.sort();
  return JSON.stringify(fields.map((field) => [field, values.get(field)]));
}

type NodeSource = () => LiveFormNode | null | undefined;

// The node that holds the last segment of `path`, through nested forms. `undefined` when a nested form is not
// there. A name that the shape does not declare is a mistake of the component's.
function holder(
  source: NodeSource,
  path: string,
  kind: "fields" | "lists",
): [LiveFormNode | undefined, string] {
  const names = path.split(".");
  const last = names.pop() ?? "";
  let node = source();
  for (const name of names) {
    if (node !== null && node !== undefined && !(name in node.forms)) {
      throw new Error(unknownField(path, Object.keys(node.forms)));
    }
    node = node?.forms[name];
  }
  if (node !== null && node !== undefined && !(last in node[kind])) {
    throw new Error(unknownField(path, Object.keys(node[kind])));
  }
  return [node ?? undefined, last];
}

// The params of one list operation, as `cast_assoc/3` or AshPhoenix reads them.
type Operation = "add" | "remove" | "move";

function params(
  list: LiveFormList,
  operation: Operation,
  from: number,
  to: number,
): Array<HiddenInput> {
  const indices = list.rows.map((row, position) =>
    Number(/\[(?<index>\d+)\]$/u.exec(row.name)?.groups?.["index"] ?? position),
  );
  const sequence = (order: ReadonlyArray<number>): Array<HiddenInput> =>
    order.map((index) => [list.sort, String(index)]);

  if (operation === "add") {
    const add = [list.add];
    return list.order === "sequence" ? [...sequence(indices), ...add] : add;
  }
  if (operation === "remove") {
    return [[list.drop, String(indices[from])]];
  }
  const order = [...indices];
  order.splice(to, 0, ...order.splice(from, 1));
  return list.order === "sequence"
    ? sequence(order)
    : indices.map((index) => [list.sort, String(order.indexOf(index))]);
}

interface Loading {
  change: boolean;
  submit: boolean;
}

// The class that LiveView keeps on the form from a submit until its answer, also while the submit waits for uploads.
const SUBMITTING = "phx-submit-loading";

// Everything that one form of one island keeps in the browser. docs/design/phase-6-notes.md has the rule for when a
// draft is kept and when it is dropped.
class FormState {
  readonly #host: HTMLElement;
  // The DOM id of the companion form, which stays the same for the island's life.
  readonly #form: string;
  // What the user has typed or chosen and the server has not replaced yet, by field key.
  readonly drafts = new Map<string, Draft>();
  // The drafts that were in the form when LiveView last read it. It may still not send what it read.
  #read: ReadonlyArray<Draft> | undefined;
  // The number of the last change or submit that LiveView put on the form.
  #ref: string | null = null;
  // The last submit event. LiveView has yet to handle it while it is at the form.
  #submission: Event | undefined;
  // Whether LiveView has sent the submit that is pending. One that an upload blocks is never sent.
  #submitted = false;
  // Whether the server has sent a form that has not taken the place of the drafts yet.
  #arrived = false;
  // Holds the hidden inputs, before every control in the document.
  readonly #hidden = document.createElement("div");
  // The field that each control was last written for.
  readonly #written = new WeakMap<Control, string>();
  // The controls at the last refresh, with what the hidden inputs depend on, to tell which changes of the page are
  // the form's.
  #seen: Array<[Control, string, boolean]> = [];
  // The controls that a pending submit has made read-only.
  #locked: Array<Control> = [];
  readonly #observers: Array<MutationObserver> = [];
  readonly #stopped = new AbortController();
  // Whether the server rendered the controls, whose text the user may have changed since.
  readonly #rendered: boolean;
  #snapshot: Snapshot = { key: "", values: new Map(), hidden: [], rows: new Map(), valid: true };
  #baseline: string | undefined;
  #loading: Loading = { change: false, submit: false };
  // Whether the LiveView has joined. Before that, LiveView sends no change and does not send it later either.
  #joined = false;
  // List operations are sent one at a time, so that each is made from the rows that the last one left.
  readonly #queue: Array<() => [string, Array<HiddenInput>] | undefined> = [];
  #operation: { list: string; rows: string; inputs: Array<HTMLInputElement> } | undefined;

  constructor(
    host: HTMLElement,
    form: string,
    readonly touch: () => void,
    readonly loadingChanged: (loading: Loading) => void,
  ) {
    this.#host = host;
    this.#form = form;
    this.#rendered = host.hasAttribute("ssr");
    this.#hidden.hidden = true;
    host.prepend(this.#hidden);
    hostState(host).lost.add(this.#lose);
    this.#watch();
  }

  // The process that was sent the drafts is gone, and with it the answer to a pending submit.
  readonly #lose = (): void => {
    for (const draft of this.drafts.values()) {
      draft.sent = false;
    }
    this.#submitted = false;
  };

  // Whether the form has other controls than at the last refresh, or one of another name, or one that was disabled or
  // enabled since.
  #changedControls(): boolean {
    const now = controlsOf(this.#form);
    return (
      now.length !== this.#seen.length ||
      now.some((control, position) => {
        const [seen, name, disabled] = this.#seen[position] ?? [];
        return control !== seen || control.name !== name || isDisabled(control) !== disabled;
      })
    );
  }

  #watch(): void {
    // The whole body: a control can be in a `<Portal>`, outside the island.
    const controls = new MutationObserver(() => {
      if (this.#changedControls()) {
        this.#refresh();
      }
    });
    controls.observe(document.body, {
      childList: true,
      subtree: true,
      attributeFilter: ["name", "disabled", FIELD],
    });
    this.#observers.push(controls);

    const form = document.getElementById(this.#form);
    if (form !== null) {
      const lock = new MutationObserver(() => {
        this.#readLoading(form);
      });
      // LiveView numbers each push on the form, which its loading classes do not show for a second change.
      lock.observe(form, { attributeFilter: ["class", "data-phx-ref-loading"] });
      this.#observers.push(lock);

      const { signal } = this.#stopped;
      const starts = (event: Event) => {
        this.#submission = event;
        this.#read = undefined;
      };
      form.addEventListener("submit", starts, { capture: true, signal });
      const reads = () => {
        this.#wasRead(form);
      };
      form.addEventListener("formdata", reads, { signal });
      this.#readLoading(form);
    }
  }

  // LiveView makes a `FormData` of the form for each change and submit that it sends, and the browser says so.
  #wasRead(form: Element): void {
    // Its debounce also reads the form in a listener on the form itself, which sends nothing.
    if (this.#submission?.eventPhase === Event.AT_TARGET) {
      return;
    }
    this.#read = Array.from(this.drafts.values());
    // A submit gets its number when it starts, and is read and sent only once its files are uploaded.
    if (form.classList.contains(SUBMITTING) && hostState(this.#host).online) {
      this.#wasSent(form);
    }
  }

  #wasSent(form: Element): void {
    for (const draft of this.#read ?? []) {
      draft.sent = true;
    }
    this.#read = undefined;
    this.#submitted ||= form.classList.contains(SUBMITTING);
  }

  stop(): void {
    for (const observer of this.#observers) {
      observer.disconnect();
    }
    this.#stopped.abort();
    hostState(this.#host).lost.delete(this.#lose);
    this.#hidden.remove();
  }

  // Whether LiveView holds a change or a submit of the form that the server has not answered.
  #readLoading(form: Element): void {
    const ref = form.getAttribute("data-phx-ref-loading");
    if (ref !== null && ref !== this.#ref && this.#read !== undefined) {
      this.#wasSent(form);
    }
    this.#ref = ref;
    const last = this.#loading;
    const next = {
      change: form.classList.contains("phx-change-loading"),
      submit: form.classList.contains(SUBMITTING),
    };
    if (next.change === last.change && next.submit === last.submit) {
      return;
    }
    this.#loading = next;
    this.loadingChanged(next);
    if (next.submit && !last.submit) {
      this.#locked = lockControls(this.#form);
    }
    if (!next.submit && last.submit) {
      unlockControls(this.#locked);
    }
    if (next.change || next.submit) {
      return;
    }
    // Nothing is unanswered now. A submit was answered only if it was sent, and if the connection was not lost since.
    const answered = this.#submitted;
    this.#submitted = false;
    this.#settle(answered);
    if (answered && this.#snapshot.valid) {
      this.#baseline = fingerprint(this.#current(this.#snapshot));
    }
    this.#finishOperation();
    this.#refresh(answered);
    this.touch();
  }

  /** Takes the server's new form. */
  receive(next: Snapshot): void {
    this.#pin(next);
    // What was typed for a field that the user may not see any more could only overwrite what is stored.
    for (const [field, { value }] of next.values) {
      if (value === undefined) {
        this.drafts.delete(field);
      }
    }
    if (next.key !== this.#snapshot.key) {
      this.#baseline = undefined;
      this.#queue.length = 0;
      this.#endOperation();
    }
    this.#snapshot = next;
    this.#arrived = true;
    this.#baseline ??= fingerprint(this.#current(next));
    if (!this.#loading.change && !this.#loading.submit) {
      this.#settle(false);
    }
    const operation = this.#operation;
    if (operation !== undefined && next.rows.get(operation.list) !== operation.rows) {
      this.#finishOperation();
    }
    this.#refresh();
    this.touch();
  }

  // The focused control keeps its text, also when the user has not typed since it last took the server's.
  #pin(next: Snapshot): void {
    const control = this.#focusedControl();
    const field = control?.getAttribute(FIELD) ?? undefined;
    // A control that shows another record's field now holds nothing for this one.
    if (control === undefined || field === undefined || this.#written.get(control) !== field) {
      return;
    }
    const value = readControl(control);
    const server = next.values.get(field)?.value;
    if (!this.drafts.has(field) && String(value) !== String(server)) {
      this.drafts.set(field, { value, sent: true });
    }
  }

  // The focused control, if it is one of this form's. For one that is not native, what carries its value.
  #focusedControl(): Control | undefined {
    const control = focusedControl();
    return control?.getAttribute("form") === this.#form ? control : editedCarrier(this.#form);
  }

  // Puts the server's form in the place of the drafts, once nothing is unanswered. After a change, only a form that
  // the server has sent since: without one, it has said nothing about what was typed. A draft stays while its field is
  // there and
  //
  //   - the server was not sent it, or lost it, and has another value,
  //   - or the server's form has it and does not send it back, as a write-only value,
  //   - or it is the focused control's, except after a submit.
  #settle(submitted: boolean): void {
    if (!submitted && !this.#arrived) {
      return;
    }
    this.#arrived = false;
    const focused = submitted ? undefined : this.#focusedControl()?.getAttribute(FIELD);
    for (const [field, { value, sent }] of this.drafts) {
      const server = this.#snapshot.values.get(field);
      const missing = server !== undefined && !sent && String(value) !== String(server.value);
      if (server === undefined || !(missing || server.held || field === focused)) {
        this.drafts.delete(field);
      }
    }
  }

  #current(of: Snapshot): Map<string, InputValue | undefined> {
    return new Map(
      Array.from(of.values, ([field, { value }]) => [
        field,
        this.drafts.get(field)?.value ?? value,
      ]),
    );
  }

  dirty(node: LiveFormNode & { readonly valid: boolean }): boolean {
    const current = fingerprint(this.#current(snapshot(node)));
    return this.#baseline !== undefined && current !== this.#baseline;
  }

  edit(control: Control): void {
    const field = control.getAttribute(FIELD);
    if (field !== null) {
      this.drafts.set(field, { value: readControl(control), sent: false });
      this.touch();
    }
  }

  /** Changes a field that a hidden `<select>` carries. `false` if none does. */
  choose(field: string, value: InputValue): boolean {
    const carrier = controlsOf(this.#form, field).find((control) => control.hasAttribute(CARRIER));
    if (carrier === undefined) {
      return false;
    }
    this.drafts.set(field, { value, sent: false });
    this.#refresh();
    this.touch();
    carrier.dispatchEvent(new Event("input", { bubbles: true }));
    return true;
  }

  reset(): void {
    this.drafts.clear();
    this.#refresh(true);
    this.touch();
  }

  // Writes to each control what it is to hold.
  #apply(replace: boolean): void {
    for (const control of controlsOf(this.#form)) {
      const field = control.getAttribute(FIELD) ?? "";
      const server = this.#snapshot.values.get(field);
      if (server === undefined) {
        continue;
      }
      const written = this.#written.get(control);
      const first = written === undefined && this.#baseline !== undefined;
      if (this.#rendered && first && server.value !== undefined) {
        this.#adopt(control, field);
      }
      const draft = this.drafts.get(field);
      const another = written !== undefined && written !== field;
      writeControl(
        control,
        draft?.value ?? server.value,
        draft === undefined && (replace || another),
      );
      this.#written.set(control, field);
    }
  }

  // Text that the user typed into a server-rendered control before the island took it over.
  #adopt(control: Control, field: string): void {
    if (control.isConnected && changedSinceRender(control)) {
      this.drafts.set(field, { value: readControl(control), sent: false });
    }
  }

  // Makes the controls and the hidden inputs hold what the form does. `replace`: what has no draft is not the user's
  // any more, also when the browser does not say what it is.
  #refresh(replace = false): void {
    this.#apply(replace);
    const form = this.#form;
    this.#hidden.replaceChildren(
      ...this.#snapshot.hidden.map((entry) => hiddenInput(entry, form)),
      ...fallbacks(form),
      ...(this.#operation?.inputs ?? []),
    );
    this.#seen = controlsOf(form).map((control) => [control, control.name, isDisabled(control)]);
  }

  /** The LiveView has joined, or joined again. */
  joined(): void {
    this.#joined = true;
    // Not while LiveView applies the join. A recovery has asked for an operation that was pending, and is answered.
    setTimeout(() => {
      if (!this.#loading.change && !this.#loading.submit) {
        this.#endOperation();
      }
      this.#send();
    }, 0);
  }

  enqueue(operation: () => [string, Array<HiddenInput>] | undefined): void {
    this.#queue.push(operation);
    this.#send();
  }

  // Sends the next list operation as a change of hidden inputs, which stay until the server has answered, so that
  // a submit or a recovery meanwhile asks for the same.
  #send(): void {
    while (this.#joined && this.#operation === undefined) {
      const next = this.#queue.shift();
      if (next === undefined) {
        return;
      }
      const operation = next();
      if (operation !== undefined) {
        const [list, entries] = operation;
        const inputs = entries.map((entry) => hiddenInput(entry, this.#form));
        this.#operation = { list, rows: this.#snapshot.rows.get(list) ?? "", inputs };
        this.#hidden.append(...inputs);
        inputs[0]?.dispatchEvent(new Event("input", { bubbles: true }));
      }
    }
  }

  #finishOperation(): void {
    if (this.#operation === undefined) {
      return;
    }
    this.#endOperation();
    // Not while LiveView applies the patch that answered this one.
    setTimeout(() => {
      this.#send();
    }, 0);
  }

  #endOperation(): void {
    for (const input of this.#operation?.inputs ?? []) {
      input.remove();
    }
    this.#operation = undefined;
  }
}

interface Internals {
  state: FormState | undefined;
  version: () => number;
  ref: () => string;
}

// The value of a list field is a list, which only the `<select multiple>` that the server renders reads. The public
// type says a string, because one type cannot be spread on every kind of control.
type Attributes = Omit<InputProps, "value"> & { readonly value?: InputValue };
type AnyField = Omit<Field<InputValue>, "input"> & {
  readonly input: (options?: InputOptions) => Attributes;
};

const errorProps = (field: LiveFormField): ControlProps =>
  field.errors.length > 0
    ? { "aria-invalid": "true", "aria-describedby": `${field.id}_error` }
    : {};

function fieldOf(internals: Internals, source: NodeSource, path: string): AnyField {
  const found = (): [LiveFormField, string] | undefined => {
    const [node, name] = holder(source, path, "fields");
    const field = node?.fields[name];
    return node === undefined || field === undefined ? undefined : [field, fieldKey(node, name)];
  };
  const current = (): LiveFormField | undefined => found()?.[0];
  const id = () => current()?.id ?? `${internals.ref()}_${path}`;
  const value = (): InputValue => {
    internals.version();
    const [field, key] = found() ?? [];
    if (field === undefined || key === undefined) {
      return "";
    }
    const empty = field.name.endsWith("[]") ? [] : "";
    return internals.state?.drafts.get(key)?.value ?? field.value ?? empty;
  };
  const edit = (event: Event) => {
    if (isControl(event.target)) {
      internals.state?.edit(event.target);
    }
  };

  return {
    get id() {
      return id();
    },
    get errorId() {
      return `${id()}_error`;
    },
    available: () => {
      const field = current();
      return field !== undefined && field.unavailable !== true;
    },
    value,
    errors: () => current()?.errors ?? [],
    input: (options = {}) => {
      const [field, key = ABSENT] = found() ?? [];
      const { type, value: option } = options;
      const chooses = type === "checkbox" || type === "radio";
      const stands = option ?? "true";
      const common: Attributes = {
        ...(type === undefined ? null : { type }),
        form: internals.ref(),
        "data-gz-field": key,
        ...(chooses ? { value: stands } : null),
      };
      // Without a name, so that the browser leaves the control out also when the component enables it again.
      if (field === undefined) {
        return { ...common, disabled: true };
      }
      const controlId = chooses && option !== undefined ? `${field.id}_${option}` : field.id;
      if (field.unavailable === true) {
        return { ...common, id: controlId, disabled: true };
      }
      const debounce = options.debounce ?? (chooses ? false : 300);
      const attributes: Attributes = {
        ...common,
        id: controlId,
        name: field.name,
        ...(debounce === false ? null : { "phx-debounce": String(debounce) }),
        ...errorProps(field),
        onInput: edit,
      };
      // In the browser the runtime writes what the control holds; the server renders it as attributes.
      if (!isServer) {
        return attributes;
      }
      if (!chooses) {
        return {
          ...attributes,
          value: isList(field.value) ? [...field.value] : String(field.value),
        };
      }
      const checked = Array.isArray(field.value)
        ? field.value.includes(stands)
        : field.value === true || field.value === stands;
      return { ...attributes, checked };
    },
    hidden: ({ debounce } = {}) => {
      const [field, key = ABSENT] = found() ?? [];
      const common: HiddenProps = {
        hidden: true,
        form: internals.ref(),
        "data-gz-field": key,
        "data-gz-carrier": "",
      };
      // Without a name, as in `input()`.
      if (field === undefined || field.unavailable === true) {
        return { ...common, disabled: true };
      }
      return {
        ...common,
        name: field.name,
        ...(field.name.endsWith("[]") ? { multiple: true } : null),
        ...(debounce === undefined ? null : { "phx-debounce": String(debounce) }),
      };
    },
    control: () => {
      const [field, key = ABSENT] = found() ?? [];
      if (field === undefined) {
        return { disabled: true };
      }
      return field.unavailable === true
        ? { id: field.id, disabled: true }
        : {
            id: field.id,
            [CONTROL]: controlMark(internals.ref(), key),
            ...errorProps(field),
          };
    },
    set: (next) => {
      const [field, key] = found() ?? [];
      if (field === undefined || key === undefined || field.unavailable === true) {
        return;
      }
      if (internals.state?.choose(key, next) === false) {
        throw new Error(noCarrier(path));
      }
    },
  };
}

interface Row {
  readonly id: string;
  readonly field: (path: string) => AnyField;
  readonly list: (path: string) => List;
  readonly remove: () => void;
}

interface List {
  readonly rows: () => ReadonlyArray<Row>;
  readonly available: () => boolean;
  readonly errors: () => ReadonlyArray<string>;
  readonly add: () => void;
  readonly move: (from: number, to: number) => void;
}

const rowKeys = (list: LiveFormList | undefined): ReadonlyArray<string> =>
  list?.rows.map((row) => row.key) ?? [];

// Finds the rows of an operation when its turn comes, because the ones before it change the list: from where and to
// where, or nothing if there is nothing left to do.
type Places = (rows: ReadonlyArray<string>) => [from: number, to: number] | undefined;

function listOf(internals: Internals, source: NodeSource, path: string): List {
  const current = (): LiveFormList | undefined => {
    const [node, name] = holder(source, path, "lists");
    return node?.lists[name] ?? undefined;
  };
  const send = (operation: Operation, places: Places) => {
    internals.state?.enqueue(() => {
      const list = current();
      const found = places(rowKeys(list));
      return list === undefined || found === undefined
        ? undefined
        : [list.name, params(list, operation, ...found)];
    });
  };
  // One object for each record, so that `<For>` keeps the row's elements, and the focus, with it when it moves.
  const rows = new Map<string, Row>();
  const row = (key: string): Row => {
    let known = rows.get(key);
    if (known === undefined) {
      const node = () => current()?.rows.find((candidate) => candidate.key === key);
      known = {
        id: key,
        field: (name) => fieldOf(internals, node, name),
        list: (name) => listOf(internals, node, name),
        remove: () => {
          send("remove", (now) => (now.includes(key) ? [now.indexOf(key), 0] : undefined));
        },
      };
      rows.set(key, known);
    }
    return known;
  };

  return {
    rows: () => rowKeys(current()).map(row),
    available: () => current() !== undefined,
    errors: () => current()?.errors ?? [],
    add: () => {
      send("add", () => [0, 0]);
    },
    move: (from, to) => {
      const seen = rowKeys(current());
      const moved = seen[from];
      if (moved === undefined || seen[to] === undefined) {
        return;
      }
      // The user moves the row past others, and some of those may be gone by then.
      const past = to < from ? seen.slice(to, from) : seen.slice(from + 1, to + 1);
      send("move", (now) => {
        const at = now.indexOf(moved);
        const steps = past.filter((key) => now.includes(key)).length;
        const goal = to < from ? Math.max(at - steps, 0) : Math.min(at + steps, now.length - 1);
        return at === -1 || goal === at ? undefined : [at, goal];
      });
    },
  };
}

/**
 * The fields of a form prop, for controls that join the `<form>` that LiveView renders beside the island:
 *
 *     const form = createForm(() => props.form);
 *     const email = form.field("email");
 *     <input type="email" {...email.input()} />
 *
 * The server's errors always apply. A value from the server replaces what the user typed, except in the focused
 * control and while a newer change is unanswered. Rows are added, removed and moved by the server.
 */
export function createForm<Fields>(form: () => LiveForm<Fields>): Form<Fields>;
export function createForm(
  form: () => LiveFormNode & { readonly ref: string; readonly valid: boolean },
): object {
  const [version, setVersion] = createSignal(0);
  const [loading, setLoading] = createSignal<Loading>({ change: false, submit: false });
  const internals: Internals = { state: undefined, version, ref: () => form().ref };

  const state = isServer
    ? undefined
    : new FormState(
        useLive().el,
        untrack(internals.ref),
        () => {
          setVersion((count) => count + 1);
        },
        (next) => {
          setLoading(next);
          flush();
        },
      );
  internals.state = state;
  const live = useLive();
  // Also on the server, where it never runs: an effect takes a hydration id, and both builds must take as many.
  createEffect(
    () => (state === undefined ? undefined : snapshot(form())),
    (next) => {
      if (next !== undefined) {
        state?.receive(next);
      }
    },
  );
  createEffect(
    () => live.connected(),
    (connected) => {
      if (connected) {
        state?.joined();
      }
    },
  );
  onCleanup(() => {
    state?.stop();
  });

  return {
    field: (path: string) => fieldOf(internals, form, path),
    list: (path: string) => listOf(internals, form, path),
    submit: () => ({
      type: "submit",
      form: form().ref,
      get disabled() {
        return loading().submit;
      },
    }),
    valid: () => form().valid,
    dirty: () => {
      version();
      return internals.state?.dirty(form()) ?? false;
    },
    pending: () => loading().change || loading().submit,
    reset: () => {
      internals.state?.reset();
    },
  };
}
