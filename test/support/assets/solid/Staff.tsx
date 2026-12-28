import { createForm } from "gizzard";
import type { Field } from "gizzard";
import { For, Show } from "solid-js";

import type { StaffProps } from "./gizzard.gen";

export default function Staff(props: StaffProps) {
  const form = createForm(() => props.form);
  const name = form.field("name");
  const salary = form.field("salary");
  const motto = form.field("motto");
  const level = form.field("level");
  const remote = form.field("remote");
  const badges = form.field("badges");
  const home = form.field("home.name");
  const desks = form.list("desks");
  const cabins = form.list("cabins");
  const fields: ReadonlyArray<Field<unknown>> = [name, salary, motto, level, remote, badges, home];

  return (
    <section>
      <input class="name" autocomplete="off" {...name.input()} />
      <input class="salary" autocomplete="off" {...salary.input()} />
      <textarea class="motto" {...motto.input()} />
      <For each={["", "m"]}>
        {(option) => <input class="level" {...level.input({ type: "radio", value: option })} />}
      </For>
      <input class="remote" {...remote.input({ type: "checkbox" })} />
      <select class="badges" multiple {...badges.input()}>
        <option value="key">Key</option>
        <option value="car">Car</option>
      </select>
      <input class="office" autocomplete="off" {...form.field("office.name").input()} />
      <input class="office-alarm" {...form.field("office.alarm").input({ type: "checkbox" })} />
      <For each={desks.rows()}>
        {(desk) => (
          <fieldset class="desk">
            <input class="desk-name" autocomplete="off" {...desk.field("name").input()} />
            <input class="desk-alarm" {...desk.field("alarm").input({ type: "checkbox" })} />
          </fieldset>
        )}
      </For>
      <input class="home" autocomplete="off" {...home.input()} />
      <For each={cabins.rows()}>
        {(cabin) => <input class="cabin" autocomplete="off" {...cabin.field("name").input()} />}
      </For>
      <button type="button" id="add-cabin" onClick={() => cabins.add()}>
        Add a cabin
      </button>
      {/* A component that says itself when a control is disabled, and forgets this case. */}
      <Show when={!motto.available()}>
        <input {...remote.input({ type: "checkbox" })} id="enabled-box" disabled={false} />
        <input autocomplete="off" {...motto.input()} id="enabled-text" disabled={false} />
        <select {...badges.hidden()} data-id="enabled-carrier" disabled={false} />
        <select {...salary.hidden()} />
        <button
          type="button"
          id="set-hidden"
          onClick={() => {
            badges.set(["car"]);
            salary.set("typed");
          }}
        >
          Set
        </button>
      </Show>
      <button id="submit" {...form.submit()}>
        Save
      </button>
      <p id="state">
        dirty:{String(form.dirty())} pending:{String(form.pending())}
      </p>
      <p id="available">
        {JSON.stringify([...fields.map((field) => field.available()), cabins.available()])}
      </p>
      <p id="values">{JSON.stringify(fields.slice(1).map((field) => field.value()))}</p>
    </section>
  );
}
