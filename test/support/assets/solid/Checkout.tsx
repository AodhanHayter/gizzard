import { Portal } from "@solidjs/web";
import { createForm, createUpload } from "gizzard";
import type { Field, FormRow, Upload } from "gizzard";
import { createSignal, For, Show } from "solid-js";

import type { CheckoutProps } from "./gizzard.gen";

type Line = NonNullable<CheckoutProps["form"]["~shape"]>["lines"][number];

// Its height is kept when it is empty. An error that a reply removes would otherwise move what is below it,
// between the press and the release of a click.
function Errors(props: { readonly of: Field<unknown> }) {
  return (
    <p class="errors" id={props.of.errorId} style={{ "min-height": "1.2em" }}>
      {props.of.errors().join(", ")}
    </p>
  );
}

function Files(props: {
  readonly id: string;
  readonly upload: Upload;
  readonly cancel: (ref: string) => void;
}) {
  const upload = createUpload(() => props.upload);
  return (
    <fieldset id={props.id} {...upload.dropTarget()}>
      <legend>{props.id}</legend>
      <button type="button" class="pick" onClick={() => upload.pick()}>
        Choose {props.id}
      </button>
      <button
        type="button"
        class="add"
        onClick={() => upload.add([new File(["added"], "added.txt", { type: "text/plain" })])}
      >
        Add a file
      </button>
      <ul>
        <For each={upload.entries()}>
          {(entry) => (
            <li>
              <span>{entry.client_name}</span> <progress max="100" value={entry.progress} />{" "}
              <span class="percent">{entry.progress}</span>{" "}
              <span class="errors">{entry.errors.join(", ")}</span>{" "}
              <button type="button" onClick={() => props.cancel(entry.ref)}>
                Cancel
              </button>
            </li>
          )}
        </For>
      </ul>
      <p class="errors">{upload.errors().join(", ")}</p>
    </fieldset>
  );
}

function LineFields(props: {
  readonly line: FormRow<Line>;
  readonly up: () => void;
  readonly front: () => void;
}) {
  const name = props.line.field("name");
  const qty = props.line.field("qty");
  const parts = props.line.list("parts");
  return (
    <fieldset class="line">
      <input class="name" autocomplete="off" {...name.input()} />
      <Errors of={name} />
      <input class="qty" type="number" {...qty.input()} />
      <Errors of={qty} />
      <input class="pin" type="password" autocomplete="off" {...props.line.field("pin").input()} />
      <For each={parts.rows()}>
        {(part, index) => (
          <span class="part">
            <input class="label" autocomplete="off" {...part.field("label").input()} />
            <button type="button" class="part-up" onClick={() => parts.move(index(), index() - 1)}>
              Part up
            </button>
            <button type="button" class="part-remove" onClick={() => part.remove()}>
              Remove part
            </button>
          </span>
        )}
      </For>
      <button type="button" class="add-part" onClick={() => parts.add()}>
        Add part
      </button>
      <button type="button" class="remove" onClick={() => props.line.remove()}>
        Remove
      </button>
      <button type="button" class="up" onClick={() => props.up()}>
        Up
      </button>
      <button type="button" class="front" onClick={() => props.front()}>
        To front
      </button>
    </fieldset>
  );
}

export default function Checkout(props: CheckoutProps) {
  const form = createForm(() => props.form);
  const email = form.field("email");
  const note = form.field("note");
  const count = form.field("count");
  const due = form.field("due");
  const express = form.field("express");
  const size = form.field("size");
  const country = form.field("country");
  const tags = form.field("tags");
  const password = form.field("password");
  const city = form.field("address.city");
  const lines = form.list("lines");
  const [dialog, setDialog] = createSignal(false);
  const [locked, setLocked] = createSignal(false);
  const [lockedM, setLockedM] = createSignal(false);

  return (
    <section>
      <label for={email.id}>Email</label>
      <input autocomplete="off" {...email.input()} />
      <Errors of={email} />
      <label for={note.id}>Note</label>
      {/* The same field in a dialog at the end of the page, outside the island. */}
      <button type="button" id="dialog" onClick={() => setDialog((open) => !open)}>
        In a dialog
      </button>
      <Show when={dialog()} fallback={<textarea {...note.input()} />}>
        <Portal>
          <dialog open>
            <textarea {...note.input()} />
          </dialog>
        </Portal>
      </Show>
      <Errors of={note} />
      <label for={count.id}>Count</label>
      <input type="number" {...count.input()} />
      <Errors of={count} />
      <label for={due.id}>Due</label>
      <input type="date" {...due.input()} />
      <button type="button" id="lock" onClick={() => setLocked((now) => !now)}>
        Lock the choices
      </button>
      <button type="button" id="lock-m" onClick={() => setLockedM((now) => !now)}>
        Lock size m
      </button>
      <label>
        <input {...express.input({ type: "checkbox" })} disabled={locked()} /> Express
      </label>
      <For each={["s", "m", "l"]}>
        {(option) => (
          <label>
            <input
              {...size.input({ type: "radio", value: option })}
              disabled={locked() || (option === "m" && lockedM())}
            />{" "}
            {option}
          </label>
        )}
      </For>
      <Errors of={size} />
      <label for={country.id}>Country</label>
      <select {...country.input()}>
        <option value="">-</option>
        <option value="no">Norway</option>
        <option value="ie">Ireland</option>
      </select>
      <label for={tags.id}>Tags</label>
      {/* Not a sibling of the lines, which the verify recipes find by `fieldset.line:nth-of-type()`. */}
      <div>
        <fieldset disabled={locked()}>
          <select multiple {...tags.input()}>
            <option value="a">A</option>
            <option value="b">B</option>
            <option value="c">C</option>
          </select>
        </fieldset>
      </div>
      <label for={password.id}>Password</label>
      <input type="password" autocomplete="off" {...password.input()} />
      <Errors of={password} />
      <label for={city.id}>City</label>
      <input autocomplete="off" {...city.input()} />
      <Errors of={city} />
      <For each={lines.rows()}>
        {(line, index) => (
          <LineFields
            line={line}
            up={() => lines.move(index(), index() - 1)}
            front={() => lines.move(index(), 0)}
          />
        )}
      </For>
      <button type="button" id="add-line" onClick={() => lines.add()}>
        Add line
      </button>
      <Files
        id="photos"
        upload={props.photos}
        cancel={(ref) => void props.on_cancel_upload({ upload: "photos", ref })}
      />
      <Files
        id="docs"
        upload={props.docs}
        cancel={(ref) => void props.on_cancel_upload({ upload: "docs", ref })}
      />
      <button type="button" id="reset" onClick={() => form.reset()}>
        Reset
      </button>
      <button id="submit" {...form.submit()}>
        Order
      </button>
      <p id="state">
        valid:{String(form.valid())} dirty:{String(form.dirty())} pending:{String(form.pending())}
      </p>
      <p id="values">
        {JSON.stringify([email.value(), express.value(), size.value(), tags.value()])}
      </p>
    </section>
  );
}
