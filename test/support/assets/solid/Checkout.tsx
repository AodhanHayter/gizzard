import { createForm } from "gizzard";
import type { Field, FormRow } from "gizzard";
import { For } from "solid-js";

import type { CheckoutProps } from "./gizzard.gen";

type Line = NonNullable<CheckoutProps["form"]["~shape"]>["lines"][number];

function Errors(props: { readonly of: Field<unknown> }) {
  return (
    <p class="errors" id={props.of.errorId}>
      {props.of.errors().join(", ")}
    </p>
  );
}

function LineFields(props: {
  readonly line: FormRow<Line>;
  readonly up: () => void;
  readonly front: () => void;
}) {
  const name = props.line.field("name");
  const qty = props.line.field("qty");
  return (
    <fieldset class="line">
      <input class="name" autocomplete="off" {...name.input()} />
      <Errors of={name} />
      <input class="qty" type="number" {...qty.input()} />
      <Errors of={qty} />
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

  return (
    <section>
      <label for={email.id}>Email</label>
      <input autocomplete="off" {...email.input()} />
      <Errors of={email} />
      <label for={note.id}>Note</label>
      <textarea {...note.input()} />
      <Errors of={note} />
      <label for={count.id}>Count</label>
      <input type="number" {...count.input()} />
      <Errors of={count} />
      <label for={due.id}>Due</label>
      <input type="date" {...due.input()} />
      <label>
        <input {...express.input({ type: "checkbox" })} /> Express
      </label>
      <For each={["s", "m", "l"]}>
        {(option) => (
          <label>
            <input {...size.input({ type: "radio", value: option })} /> {option}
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
      <select multiple {...tags.input()}>
        <option value="a">A</option>
        <option value="b">B</option>
        <option value="c">C</option>
      </select>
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
