// `createForm`: the fields of a `{:form, _}` prop, as controls that join LiveView's own `<form>` beside the
// island. LiveView sends their changes and submits; this keeps the text that the user is typing until the server
// has answered it.
import { isServer } from "@solidjs/web";
import { createEffect, createSignal, flush, onCleanup, untrack } from "solid-js";

import { useLive } from "./context.js";
import {
  changedSinceRender,
  controlsOf,
  fallbacks,
  FIELD,
  focusedControl,
  hiddenInput,
  isControl,
  lockControls,
  readControl,
  unlockControls,
  writeControl,
} from "./controls.js";
import type { Control } from "./controls.js";
import { unknownField } from "./diagnostics.js";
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

export interface Field<Value> {
  /** The id of the control, for a `<label for>`. */
  readonly id: string;
  /** The id to give the element that shows the errors. */
  readonly errorId: string;
  /** What the control holds: what the user typed, until the server's value replaces it. Reactive. */
  readonly value: () => Value;
  /** The server's errors, for a field that the user has used. Reactive. */
  readonly errors: () => ReadonlyArray<string>;
  readonly input: (options?: InputOptions) => InputProps;
}

export interface FormRow<Fields> {
  /** Stays the same when the row is moved. */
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
  /** The errors of the list itself, such as one about its length. */
  readonly errors: () => ReadonlyArray<string>;
  /** Asks the server for one more row. Adding, removing and moving each take a round trip. */
  readonly add: () => void;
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
  values: Map<string, { value: InputValue; writeOnly: boolean }>;
  hidden: Array<HiddenInput>;
  /** The ids of the rows of each list, by the list's name. */
  rows: Map<string, string>;
  valid: boolean;
}

const isList = (value: InputValue): value is ReadonlyArray<string> => Array.isArray(value);

function collect(node: LiveFormNode | null | undefined, into: Snapshot): Snapshot {
  if (node === null || node === undefined) {
    return into;
  }
  for (const [name = "", value = ""] of node.hidden) {
    into.hidden.push([name, value]);
  }
  for (const field of Object.values(node.fields)) {
    if (field !== undefined) {
      // A copy, so that the effect also reads each item of a list.
      const value = isList(field.value) ? [...field.value] : field.value;
      into.values.set(field.id, { value, writeOnly: field.writeOnly === true });
    }
  }
  for (const child of Object.values(node.forms)) {
    collect(child, into);
  }
  for (const list of Object.values(node.lists)) {
    if (list !== undefined) {
      into.rows.set(list.name, list.rows.map((row) => row.id).join(","));
      for (const row of list.rows) {
        collect(row, into);
      }
    }
  }
  return into;
}

const snapshot = (node: LiveFormNode & { readonly valid: boolean }): Snapshot =>
  collect(node, { values: new Map(), hidden: [], rows: new Map(), valid: node.valid });

// The text of the values, to tell whether two sets of them differ.
function fingerprint(values: ReadonlyMap<string, InputValue>): string {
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

// Everything that one form of one island keeps in the browser.
class FormState {
  // The DOM id of the companion form, which stays the same for the island's life.
  readonly #form: string;
  // What the user has typed or chosen and the server has not replaced yet, by field id.
  readonly drafts = new Map<string, InputValue>();
  // The fields edited since the last submit was sent.
  readonly #edited = new Set<string>();
  // The fields edited since LiveView last sent the form, such as by a change that it still debounces.
  readonly #unsent = new Set<string>();
  // The number of the last change or submit that LiveView sent the form with.
  #sent: string | null = null;
  // Holds the hidden inputs, before every control in the document.
  readonly #hidden = document.createElement("div");
  readonly #written = new WeakSet<Control>();
  // The controls and their names at the last refresh, to tell which changes of the page are the form's.
  #seen: Array<[Control, string]> = [];
  // The controls that a pending submit has made read-only.
  #locked: Array<Control> = [];
  readonly #observers: Array<MutationObserver> = [];
  // Whether the server rendered the controls, whose text the user may have changed since.
  readonly #rendered: boolean;
  #snapshot: Snapshot = { values: new Map(), hidden: [], rows: new Map(), valid: true };
  #baseline: string | undefined;
  #loading: Loading = { change: false, submit: false };
  // List operations are sent one at a time, so that each is made from the rows that the last one left.
  readonly #queue: Array<() => [string, Array<HiddenInput>] | undefined> = [];
  #operation: { list: string; rows: string; inputs: Array<HTMLInputElement> } | undefined;

  constructor(
    host: HTMLElement,
    form: string,
    readonly touch: () => void,
    readonly loadingChanged: (loading: Loading) => void,
  ) {
    this.#form = form;
    this.#rendered = host.hasAttribute("ssr");
    this.#hidden.hidden = true;
    host.prepend(this.#hidden);
    this.#watch();
  }

  // Whether the form has other controls than at the last refresh, or one of another name.
  #changedControls(): boolean {
    const now = controlsOf(this.#form);
    return (
      now.length !== this.#seen.length ||
      now.some((control, position) => {
        const [seen, name] = this.#seen[position] ?? [];
        return control !== seen || control.name !== name;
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
      attributeFilter: ["name", FIELD],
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
      this.#readLoading(form);
    }
  }

  stop(): void {
    for (const observer of this.#observers) {
      observer.disconnect();
    }
    this.#hidden.remove();
  }

  // Whether LiveView holds a change or a submit of the form that the server has not answered.
  #readLoading(form: Element): void {
    const sent = form.getAttribute("data-phx-ref-loading");
    if (sent !== null && sent !== this.#sent) {
      // It holds every control's value as it is now.
      this.#unsent.clear();
    }
    this.#sent = sent;
    const last = this.#loading;
    const next = {
      change: form.classList.contains("phx-change-loading"),
      submit: form.classList.contains("phx-submit-loading"),
    };
    if (next.change === last.change && next.submit === last.submit) {
      return;
    }
    this.#loading = next;
    this.loadingChanged(next);
    if (next.submit && !last.submit) {
      this.#edited.clear();
      this.#locked = lockControls(this.#form);
    }
    if (!next.submit && last.submit) {
      unlockControls(this.#locked);
    }
    if (next.change || next.submit) {
      return;
    }
    // Everything is answered. What a submit was answered with replaces the drafts, the focused one too, unless
    // the user has typed since.
    if (last.submit) {
      this.#release((field) => this.#edited.has(field));
      if (this.#snapshot.valid) {
        this.#forgetWriteOnly();
        this.#baseline = fingerprint(this.#current(this.#snapshot));
      }
    } else {
      this.#release((field) => this.#held(field));
    }
    this.#finishOperation();
    this.#apply();
    this.touch();
  }

  /** Takes the server's new form. */
  receive(next: Snapshot): void {
    this.#pin(next);
    this.#snapshot = next;
    this.#baseline ??= fingerprint(this.#current(next));
    if (!this.#loading.change && !this.#loading.submit) {
      this.#release((field) => this.#held(field));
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
    if (control === undefined || field === undefined) {
      return;
    }
    const value = readControl(control);
    const server = next.values.get(field)?.value;
    if (this.#written.has(control) && !this.drafts.has(field) && String(value) !== String(server)) {
      this.drafts.set(field, value);
    }
  }

  // The focused control, if it is one of this form's.
  #focusedControl(): Control | undefined {
    const control = focusedControl();
    return control?.getAttribute("form") === this.#form ? control : undefined;
  }

  // A draft that a server value does not replace: the focused control's, and one that no change has carried.
  #held(field: string): boolean {
    return this.#unsent.has(field) || this.#focusedControl()?.getAttribute(FIELD) === field;
  }

  // The drafts of fields that are gone, and every one that `keep` does not hold. A write-only field has no value
  // from the server, so its draft stays.
  #release(keep: (field: string) => boolean): void {
    for (const field of this.drafts.keys()) {
      const server = this.#snapshot.values.get(field);
      if (server === undefined || (!server.writeOnly && !keep(field))) {
        this.drafts.delete(field);
      }
    }
  }

  #forgetWriteOnly(): void {
    for (const [field, { writeOnly }] of this.#snapshot.values) {
      if (writeOnly && !this.#edited.has(field)) {
        this.drafts.delete(field);
      }
    }
  }

  #current(of: Snapshot): Map<string, InputValue> {
    return new Map(
      Array.from(of.values, ([field, { value }]) => [field, this.drafts.get(field) ?? value]),
    );
  }

  dirty(node: LiveFormNode & { readonly valid: boolean }): boolean {
    const current = fingerprint(this.#current(snapshot(node)));
    return this.#baseline !== undefined && current !== this.#baseline;
  }

  edit(control: Control): void {
    const field = control.getAttribute(FIELD);
    if (field !== null) {
      this.#draft(control, field);
      this.touch();
    }
  }

  #draft(control: Control, field: string): void {
    this.drafts.set(field, readControl(control));
    this.#edited.add(field);
    this.#unsent.add(field);
  }

  reset(): void {
    this.drafts.clear();
    this.#apply();
    this.touch();
  }

  // Writes to each control what it is to hold.
  #apply(): void {
    for (const control of controlsOf(this.#form)) {
      const field = control.getAttribute(FIELD) ?? "";
      const server = this.#snapshot.values.get(field);
      if (server === undefined) {
        continue;
      }
      if (this.#rendered && !this.#written.has(control) && this.#baseline !== undefined) {
        this.#adopt(control, field);
      }
      writeControl(control, this.drafts.get(field) ?? server.value);
      this.#written.add(control);
    }
  }

  // Text that the user typed into a server-rendered control before the island took it over.
  #adopt(control: Control, field: string): void {
    if (control.isConnected && changedSinceRender(control)) {
      this.#draft(control, field);
    }
  }

  #refresh(): void {
    this.#apply();
    const form = this.#form;
    this.#hidden.replaceChildren(
      ...this.#snapshot.hidden.map((entry) => hiddenInput(entry, form)),
      ...fallbacks(form),
      ...(this.#operation?.inputs ?? []),
    );
    this.#seen = controlsOf(form).map((control) => [control, control.name]);
  }

  enqueue(operation: () => [string, Array<HiddenInput>] | undefined): void {
    this.#queue.push(operation);
    this.#send();
  }

  // Sends the next list operation as a change of hidden inputs, which stay until the server has answered, so that
  // a submit or a recovery meanwhile asks for the same.
  #send(): void {
    while (this.#operation === undefined) {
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
    for (const input of this.#operation.inputs) {
      input.remove();
    }
    this.#operation = undefined;
    // Not while LiveView applies the patch that answered this one.
    setTimeout(() => {
      this.#send();
    }, 0);
  }
}

interface Internals {
  state: FormState | undefined;
  version: () => number;
  ref: () => string;
}

function fieldOf(internals: Internals, source: NodeSource, path: string): Field<InputValue> {
  const current = (): LiveFormField | undefined => {
    const [node, name] = holder(source, path, "fields");
    return node?.fields[name];
  };
  const id = () => current()?.id ?? `${internals.ref()}_${path}`;
  const value = (): InputValue => {
    internals.version();
    const field = current();
    return field === undefined ? "" : (internals.state?.drafts.get(field.id) ?? field.value);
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
    value,
    errors: () => current()?.errors ?? [],
    input: (options = {}) => {
      const field = current();
      if (field === undefined) {
        return { disabled: true };
      }
      const { type, value: option } = options;
      const chooses = type === "checkbox" || type === "radio";
      const debounce = options.debounce ?? (chooses ? false : 300);
      const invalid = field.errors.length > 0;
      const stands = option ?? "true";
      const attributes: InputProps = {
        ...(type === undefined ? null : { type }),
        id: chooses && option !== undefined ? `${field.id}_${option}` : field.id,
        form: internals.ref(),
        name: field.name,
        "data-gz-field": field.id,
        ...(debounce === false ? null : { "phx-debounce": String(debounce) }),
        ...(invalid ? { "aria-invalid": "true", "aria-describedby": `${field.id}_error` } : null),
        ...(chooses ? { value: stands } : null),
        onInput: edit,
      };
      // In the browser the runtime writes what the control holds; the server renders it as attributes.
      if (!isServer) {
        return attributes;
      }
      if (!chooses) {
        return { ...attributes, value: String(field.value) };
      }
      const checked = Array.isArray(field.value)
        ? field.value.includes(stands)
        : field.value === true || field.value === stands;
      return { ...attributes, checked };
    },
  };
}

interface Row {
  readonly id: string;
  readonly field: (path: string) => Field<InputValue>;
  readonly list: (path: string) => List;
  readonly remove: () => void;
}

interface List {
  readonly rows: () => ReadonlyArray<Row>;
  readonly errors: () => ReadonlyArray<string>;
  readonly add: () => void;
  readonly move: (from: number, to: number) => void;
}

function listOf(internals: Internals, source: NodeSource, path: string): List {
  const current = (): LiveFormList | undefined => {
    const [node, name] = holder(source, path, "lists");
    return node?.lists[name];
  };
  const send = (operation: Operation, from: () => number, to = 0) => {
    internals.state?.enqueue(() => {
      const list = current();
      const index = from();
      return list === undefined || index < 0
        ? undefined
        : [list.name, params(list, operation, index, to)];
    });
  };
  // One object for each row, so that `<For>` keeps the row's elements when it moves.
  const rows = new Map<string, Row>();
  const row = (id: string): Row => {
    let known = rows.get(id);
    if (known === undefined) {
      const node = () => current()?.rows.find((candidate) => candidate.id === id);
      known = {
        id,
        field: (name) => fieldOf(internals, node, name),
        list: (name) => listOf(internals, node, name),
        remove: () => {
          send("remove", () => current()?.rows.findIndex((candidate) => candidate.id === id) ?? -1);
        },
      };
      rows.set(id, known);
    }
    return known;
  };

  return {
    rows: () => current()?.rows.map((node) => row(node.id)) ?? [],
    errors: () => current()?.errors ?? [],
    add: () => {
      send("add", () => 0);
    },
    move: (from, to) => {
      send("move", () => from, to);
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
  // Also on the server, where it never runs: an effect takes a hydration id, and both builds must take as many.
  createEffect(
    () => (state === undefined ? undefined : snapshot(form())),
    (next) => {
      if (next !== undefined) {
        state?.receive(next);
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
