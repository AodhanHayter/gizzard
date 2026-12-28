// The checkout form with controls that are no native ones, as those of a component library are not.
import { createForm } from "gizzard";
import type { Field } from "gizzard";
import { createSignal, For, Show } from "solid-js";

import type { CustomCheckoutProps } from "./gizzard.gen";

// region: choice
function Choice(props: { readonly field: Field<string>; readonly options: ReadonlyArray<string> }) {
  return (
    <>
      <select {...props.field.hidden()} />
      <div role="radiogroup" {...props.field.control()}>
        <For each={props.options}>
          {(option) => (
            <button
              type="button"
              role="radio"
              aria-checked={props.field.value() === option ? "true" : "false"}
              disabled={!props.field.available()}
              onClick={() => props.field.set(option)}
            >
              {option}
            </button>
          )}
        </For>
      </div>
      <p id={props.field.errorId}>{props.field.errors().join(", ")}</p>
    </>
  );
}
// endregion

function Toggles(props: {
  readonly field: Field<ReadonlyArray<string>>;
  readonly options: ReadonlyArray<string>;
}) {
  const toggle = (option: string) => {
    const now = props.field.value();
    props.field.set(
      now.includes(option) ? now.filter((other) => other !== option) : [...now, option],
    );
  };
  return (
    <>
      <select {...props.field.hidden()} />
      <div role="group" {...props.field.control()}>
        <For each={props.options}>
          {(option) => (
            <button
              type="button"
              aria-pressed={props.field.value().includes(option) ? "true" : "false"}
              onClick={() => toggle(option)}
            >
              {option}
            </button>
          )}
        </For>
      </div>
    </>
  );
}

function Stepper(props: { readonly field: Field<string>; readonly debounce?: number }) {
  return (
    <>
      <select {...props.field.hidden({ debounce: props.debounce })} />
      <button
        type="button"
        role="spinbutton"
        aria-valuenow={Number(props.field.value())}
        {...props.field.control()}
        onClick={() => props.field.set(String(Number(props.field.value()) - 1))}
      >
        {props.field.value()}
      </button>
      <p id={props.field.errorId}>{props.field.errors().join(", ")}</p>
    </>
  );
}

// It is given no new text while it is there, so what the field holds is shown beside it.
function Editor(props: { readonly field: Field<string> }) {
  return (
    <>
      <select {...props.field.hidden({ debounce: 100 })} />
      <div {...props.field.control()}>
        <div
          role="textbox"
          tabindex="0"
          contenteditable="true"
          onInput={(event) => props.field.set(event.currentTarget.textContent ?? "")}
        />
      </div>
      <output>{props.field.value()}</output>
    </>
  );
}

export default function CustomCheckout(props: CustomCheckoutProps) {
  const form = createForm(() => props.form);
  const email = form.field("email");
  const express = form.field("express");
  const note = form.field("note");
  const lines = form.list("lines");
  const [failure, setFailure] = createSignal("");
  const [shown, setShown] = createSignal(true);

  return (
    <section>
      <input aria-label="Email" autocomplete="off" {...email.input()} />
      <p id={email.errorId}>{email.errors().join(", ")}</p>
      <select {...express.hidden()} />
      <button
        type="button"
        role="switch"
        aria-label="Express"
        aria-checked={express.value() ? "true" : "false"}
        {...express.control()}
        onClick={() => express.set(!express.value())}
      />
      <Show when={shown()}>
        <Choice field={form.field("size")} options={["s", "m", "l"]} />
      </Show>
      <button type="button" id="show-size" onClick={() => setShown((now) => !now)}>
        Show the size
      </button>
      <Toggles field={form.field("tags")} options={["a", "b", "c"]} />
      <Stepper field={form.field("count")} debounce={200} />
      <Editor field={form.field("country")} />
      <For each={lines.rows()}>
        {(line) => (
          <fieldset class="line">
            <input class="name" autocomplete="off" {...line.field("name").input()} />
            <Stepper field={line.field("qty")} />
          </fieldset>
        )}
      </For>
      {/* It renders nothing that carries the value, which is a mistake. */}
      <button
        type="button"
        id="lost"
        onClick={() => {
          try {
            note.set("lost");
          } catch (error) {
            setFailure(String(error));
          }
        }}
      >
        Set the note
      </button>
      <p id="failure">{failure()}</p>
      <button type="button" id="reset" onClick={() => form.reset()}>
        Reset
      </button>
      <button id="submit" {...form.submit()}>
        Order
      </button>
      <p id="state">
        valid:{String(form.valid())} dirty:{String(form.dirty())} pending:{String(form.pending())}
      </p>
    </section>
  );
}
