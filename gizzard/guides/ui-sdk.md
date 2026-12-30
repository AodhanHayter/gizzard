# UI SDK components

[UI SDK](https://ui-sdk.dev) has the behaviour of components such as a select, a combobox and a dialog: the keyboard,
the focus and what a screen reader hears. It works with Solid 2, so its components work in an island. This guide has
three of them, which you copy into your application and change as you like. You can use them in two ways:

- **from Solid**, in an island that renders a whole form,
- **from HEEx**, as a function component such as `<.select_field field={@form[:plan]} />`.

Gizzard does not depend on UI SDK, and what it does for these components it does for
[any other control](forms-and-uploads.md#controls-that-are-not-native). UI SDK is in beta. The code on this page is the
application in `examples/ui_sdk` of Gizzard's repository, which is tested with version 0.1.0-beta.26.

## Install

[Install Gizzard](getting-started.md) first. The package [`gizzard_ui`](https://hexdocs.pm/gizzard_ui) then copies the
components of this page into your application, for you to change. Add
`{:gizzard_ui, "~> 0.1.0-alpha.1", only: :dev, runtime: false}` to `deps` in `mix.exs`, and run:

<!-- code: ../examples/ui_sdk/commands.sh#add -->
```sh
mix deps.get
mix gizzard_ui.add select combobox dialog
```
<!-- /code -->

### By hand

Add the two npm packages. Keep the exact version, because a beta version can change the API:

<!-- code: ../examples/ui_sdk/commands.sh#install -->
```sh
(cd assets && npm install --save-exact @ui-sdk/solid @ui-sdk/core)
```
<!-- /code -->

The components have no styles of their own. UI SDK has a stylesheet to start from. With Tailwind, the top of
`assets/css/app.css` becomes as follows. Tailwind is not needed: without it, leave its line out, and import any
stylesheet that resets the browser's styles in its place.

<!-- code: ../examples/ui_sdk/assets/css/app.css#imports -->
```css
@import "@ui-sdk/core/layer.css";
@import "tailwindcss" source(none);
@import "@ui-sdk/core/web.css" layer(components);
```
<!-- /code -->

## A select

This component knows nothing of forms. It takes a value, what to do when it changes, and the attributes of the element
that the user operates:

<!-- code: ../examples/ui_sdk/assets/solid/ui/Select.tsx#select -->
```tsx
import {
  Select,
  SelectContent,
  SelectItem,
  SelectItemIndicator,
  SelectTrigger,
} from "@ui-sdk/solid/select";
import type { ControlProps } from "gizzard";
import { For } from "solid-js";

import type { Option } from "./option";

export function OptionSelect(props: {
  readonly value: string;
  readonly onChange: (value: string) => void;
  readonly options: ReadonlyArray<Option>;
  readonly control: ControlProps;
}) {
  return (
    <Select
      items={[...props.options]}
      value={props.value || null}
      onValueChange={(value: string | null) => props.onChange(value ?? "")}
      placeholder="Choose one"
    >
      <SelectTrigger {...props.control} />
      <SelectContent>
        <For each={props.options}>
          {(option) => (
            <SelectItem value={option.value}>
              {option.label}
              <SelectItemIndicator />
            </SelectItem>
          )}
        </For>
      </SelectContent>
    </Select>
  );
}
```
<!-- /code -->

Give `items` as data, and not only as `<SelectItem>`s. The server then renders the label of the chosen option, and not
its value.

### In a form that Solid renders

`hidden()`, `control()` and `set()` of a field connect it to the form. `Labelled` is a small component of the example
that shows a label and the errors:

<!-- code: ../examples/ui_sdk/assets/solid/Booking.tsx#booking -->
```tsx
import { createForm } from "gizzard";

import type { BookingProps } from "./gizzard.gen";
import { SearchCombobox } from "./ui/Combobox";
import { Labelled } from "./ui/Labelled";
import { OptionSelect } from "./ui/Select";

export default function Booking(props: BookingProps) {
  const form = createForm(() => props.form);
  const email = form.field("email");
  const plan = form.field("plan");
  const city = form.field("city");

  return (
    <section class="grid gap-4">
      <Labelled id={email.id} label="Email" errorId={email.errorId} errors={email.errors()}>
        <input type="email" data-slot="input" {...email.input()} />
      </Labelled>

      <Labelled id={plan.id} label="Plan" errorId={plan.errorId} errors={plan.errors()}>
        <select {...plan.hidden()} />
        <OptionSelect
          value={plan.value()}
          onChange={(value) => plan.set(value)}
          options={props.plans}
          control={plan.control()}
        />
      </Labelled>

      <Labelled id={city.id} label="City" errorId={city.errorId} errors={city.errors()}>
        <select {...city.hidden()} />
        <SearchCombobox
          value={city.value()}
          onChange={(value) => city.set(value)}
          chosen={props.city}
          search={async (query) => (await props.on_search({ query })).cities}
          control={city.control()}
        />
      </Labelled>

      <button data-slot="button" {...form.submit()}>
        Book
      </button>
    </section>
  );
}
```
<!-- /code -->

### In a form that HEEx renders

Here the island is one field, and [`createControl`](forms-and-uploads.md#an-island-in-a-heex-form) connects it. What
every such field needs is in one component:

<!-- code: ../examples/ui_sdk/assets/solid/ui/HeexField.tsx#heex_field -->
```tsx
import type { JSX } from "@solidjs/web";
import { createControl } from "gizzard";
import type { ControlProps } from "gizzard";

import { Labelled } from "./Labelled";

/** One field of a HEEx form. `children` renders the control, from its value and what changes it. */
export function HeexField(props: {
  readonly name: string;
  readonly value: string | null;
  readonly id: string;
  readonly label: string;
  readonly errors: ReadonlyArray<string>;
  readonly children: (field: {
    readonly value: () => string;
    readonly set: (value: string) => void;
    readonly control: () => ControlProps;
  }) => JSX.Element;
}) {
  const field = createControl(() => ({ name: props.name, value: props.value ?? "" }));
  const errorId = () => `${props.id}_error`;
  const control = (): ControlProps => ({
    id: props.id,
    ...(props.errors.length > 0 ? { "aria-invalid": "true", "aria-describedby": errorId() } : null),
  });
  return (
    <Labelled id={props.id} label={props.label} errorId={errorId()} errors={props.errors}>
      <select {...field.hidden()} />
      {props.children({ value: field.value, set: field.set, control })}
    </Labelled>
  );
}
```
<!-- /code -->

So the island itself is short:

<!-- code: ../examples/ui_sdk/assets/solid/UiSelect.tsx#ui_select -->
```tsx
import type { UiSelectProps } from "./gizzard.gen";
import { HeexField } from "./ui/HeexField";
import { OptionSelect } from "./ui/Select";

export default function UiSelect(props: UiSelectProps) {
  return (
    <HeexField
      name={props.name}
      value={props.value}
      id={props.control_id}
      label={props.label}
      errors={props.errors}
    >
      {(field) => (
        <OptionSelect
          value={field.value()}
          onChange={field.set}
          options={props.options}
          control={field.control()}
        />
      )}
    </HeexField>
  );
}
```
<!-- /code -->

<!-- code: ../examples/ui_sdk/lib/ui_kit_web/components/ui/select.ex#ui_select -->
```elixir
@doc "The select, which `select_field/1` gives its field. Renders assets/solid/UiSelect.tsx."
attr :name, :string, required: true
attr :value, :string
attr :control_id, :string, required: true
attr :label, :string, required: true
attr :options, {:list, %{value: :string, label: :string}}, required: true, key: :value
attr :errors, {:list, :string}, required: true
solid :ui_select
```
<!-- /code -->

A function component takes the field of the form apart, as the `<.input>` of Phoenix does:

<!-- code: ../examples/ui_sdk/lib/ui_kit_web/components/ui/select.ex#select_field -->
```elixir
@doc """
A select for a field of a form. `options` is a list of `%{value: "pro", label: "Pro"}`.

    <.select_field field={@form[:plan]} label="Plan" options={@plans} />
"""
attr :field, Phoenix.HTML.FormField, required: true
attr :label, :string, required: true
attr :options, :list, required: true

def select_field(assigns) do
  ~H"""
  <.ui_select
    id={"#{@field.id}_island"}
    control_id={@field.id}
    name={@field.name}
    value={Field.value(@field)}
    label={@label}
    options={Field.options(@options)}
    errors={Field.errors(@field)}
  />
  """
end
```
<!-- /code -->

`Field` makes texts of the value and the options, because a schema can have an atom or an integer, and translates the
errors once the user has used the field:

<!-- code: ../examples/ui_sdk/lib/ui_kit_web/components/ui/field.ex -->
```elixir
defmodule UiKitWeb.UI.Field do
  @moduledoc "What the fields of HEEx forms share."

  alias UiKitWeb.CoreComponents

  @doc "The value as the text that a control holds. A schema can have an atom or an integer."
  def value(%Phoenix.HTML.FormField{value: nil}), do: nil
  def value(%Phoenix.HTML.FormField{value: value}), do: to_string(value)

  @doc "The options with the same texts."
  def options(options),
    do: Enum.map(options, &%{value: to_string(&1.value), label: to_string(&1.label)})

  @doc "The translated errors of a form's field, once the user has used it."
  def errors(%Phoenix.HTML.FormField{} = field) do
    if Phoenix.Component.used_input?(field),
      do: Enum.map(field.errors, &CoreComponents.translate_error/1),
      else: []
  end
end
```
<!-- /code -->

The form then reads like any other, and its `phx-change` and `phx-submit` handlers do not change:

<!-- code: ../examples/ui_sdk/lib/ui_kit_web/live/heex_live.ex#form -->
```elixir
<.form for={@form} id="booking" phx-change="validate" phx-submit="save" class="grid gap-4">
  <label for={@form[:email].id}>Email</label>
  <input
    id={@form[:email].id}
    name={@form[:email].name}
    value={@form[:email].value}
    type="email"
    data-slot="input"
  />
  <.select_field field={@form[:plan]} label="Plan" options={@plans} />
  <.combobox_field field={@form[:city]} label="City" options={@cities} />
  <button data-slot="button">Book</button>
</.form>
```
<!-- /code -->

## A combobox

With all its options in the browser, a combobox differs from the select only in its parts. `<.combobox_field>` above is
one: see `assets/solid/ui/Combobox.tsx` in the example.

If there are too many options, let the server search. Declare an event with a reply. `@options` is the type
`{:list, %{value: :string, label: :string}}`:

<!-- code: ../examples/ui_sdk/lib/ui_kit_web/islands.ex#booking -->
```elixir
@doc "A booking, whose controls are Solid components. Renders assets/solid/Booking.tsx."
attr :form, {:form, %{email: :string, plan: :string, city: :string}}, required: true
attr :plans, @options, required: true, key: :value
# The city of the form, with the label that its code alone does not give.
attr :city, {:nullable, %{value: :string, label: :string}}, required: true
event :search, %{query: :string}, reply: %{cities: @options}
solid :booking
```
<!-- /code -->

<!-- code: ../examples/ui_sdk/lib/ui_kit_web/live/solid_live.ex#search -->
```elixir
def handle_event("search", %{"query" => query}, socket) when is_binary(query),
  do: reply_booking(socket, :search, %{cities: Booking.search_cities(query)})
```
<!-- /code -->

`useAsyncOptions` waits until the user stops typing, and drops a reply that comes too late:

<!-- code: ../examples/ui_sdk/assets/solid/ui/Combobox.tsx#search -->
```tsx
/** Asks for its options as the user types. `chosen` is the option of `value`, for its label. */
export function SearchCombobox(
  props: ComboboxProps & {
    readonly chosen: Option | null;
    readonly search: (query: string) => Promise<ReadonlyArray<Option>>;
  },
) {
  // What was found before, because the option that is chosen may not be among the last results.
  const labels = new Map<string, string>();
  const results = useAsyncOptions(
    async (query: string) => {
      const found = await props.search(query);
      for (const option of found) {
        labels.set(option.value, option.label);
      }
      return [...found];
    },
    { debounce: 200, immediate: false },
  );
  const label = (value: string): string =>
    props.chosen?.value === value ? props.chosen.label : (labels.get(value) ?? value);

  return (
    <Combobox
      items={results.items}
      filter={false}
      status={results.status}
      onQueryChange={results.setQuery}
      itemToLabel={label}
      value={props.value || null}
      onValueChange={(value: string | null) => props.onChange(value ?? "")}
    >
      <ComboboxInput {...props.control} placeholder="Type to search" />
      <ComboboxContent>
        <ComboboxEmpty>
          {results.status === "error" ? "The search failed" : "Nothing found"}
        </ComboboxEmpty>
        <ComboboxList>
          <Options options={results.items} />
        </ComboboxList>
      </ComboboxContent>
    </Combobox>
  );
}
```
<!-- /code -->

The form holds only the value of the option, so the page also gives the island the label of the one that is stored:

<!-- code: ../examples/ui_sdk/lib/ui_kit_web/live/solid_live.ex#render -->
```elixir
def render(assigns) do
  ~H"""
  <p :if={@saved} id="saved">{@saved.email}: {@saved.plan} to {@saved.city}</p>
  <.booking
    form={@form}
    plans={@plans}
    city={Enum.find(Booking.cities(), &(&1.value == @form[:city].value))}
    on_search="search"
    phx-change="validate"
    phx-submit="save"
  />
  """
end
```
<!-- /code -->

**Do not put a combobox that searches on the server in a HEEx `<.form>`.** An island that pushes events does not belong
inside a form with `phx-change`: the reply to the search ends the lock that keeps a late reply to the form from
overwriting what the user does. The form of `createForm` stands beside the island, so there it is safe.

## A dialog

The content of the dialog is a slot, so it stays LiveView's: `phx-click`, forms and updates work in it as on the rest
of the page. The server says when the dialog is open:

<!-- code: ../examples/ui_sdk/assets/solid/UiDialog.tsx#ui_dialog -->
```tsx
import {
  Dialog,
  DialogBackdrop,
  DialogClose,
  DialogContent,
  DialogTitle,
} from "@ui-sdk/solid/dialog";
import { createSignal } from "solid-js";

import type { UiDialogProps } from "./gizzard.gen";

export default function UiDialog(props: UiDialogProps) {
  // The server opens it. It closes at once, and the server hears of it.
  const [open, setOpen] = createSignal(() => props.open);
  const change = (next: boolean) => {
    setOpen(next);
    if (!next) {
      void props.on_close({});
    }
  };
  return (
    <Dialog open={open()} onOpenChange={change}>
      <DialogBackdrop />
      <DialogContent>
        <DialogTitle>{props.title}</DialogTitle>
        {props.children}
        <DialogClose>Cancel</DialogClose>
      </DialogContent>
    </Dialog>
  );
}
```
<!-- /code -->

<!-- code: ../examples/ui_sdk/lib/ui_kit_web/components/ui/dialog.ex#ui_dialog -->
```elixir
@doc """
A dialog, which is open while `open` is true. The event `on_close` says that the user closed it: assign false then.
Renders assets/solid/UiDialog.tsx.

    <.ui_dialog open={@adding} title="Add a guest" on_close="close">...</.ui_dialog>
"""
attr :open, :boolean, required: true
attr :title, :string, required: true
event :close, %{}
slot :inner_block, required: true
solid :ui_dialog
```
<!-- /code -->

<!-- code: ../examples/ui_sdk/lib/ui_kit_web/live/dialog_live.ex#call -->
```elixir
<button type="button" phx-click="open" data-slot="button">Add a guest</button>

<.ui_dialog open={@adding} title="Add a guest" on_close="close">
  <form id="guest" phx-submit="add" class="grid gap-4">
    <label for="guest-name">Name</label>
    <input id="guest-name" name="name" data-slot="input" autocomplete="off" />
    <p id="guest-error">{@error}</p>
    <button data-slot="button">Add</button>
  </form>
</.ui_dialog>
```
<!-- /code -->

<!-- code: ../examples/ui_sdk/lib/ui_kit_web/live/dialog_live.ex#events -->
```elixir
def handle_event("open", _params, socket), do: {:noreply, assign(socket, adding: true)}
def handle_event("close", _params, socket), do: {:noreply, assign(socket, adding: false)}

def handle_event("add", %{"name" => ""}, socket),
  do: {:noreply, assign(socket, error: "can't be blank")}

def handle_event("add", %{"name" => name}, socket) do
  guests = socket.assigns.guests ++ [name]
  {:noreply, assign(socket, guests: guests, error: nil, adding: false)}
end
```
<!-- /code -->

The focus goes back to the element that had it when the dialog opened. Safari does not focus a button that is clicked,
so there it goes back only if the user opened the dialog with the keyboard. To send it to a certain element, pass
`finalFocus` to `<DialogContent>`.

## Test

In a test, read what the island gets with `Gizzard.Test`, and send the params of the form as usual:

<!-- code: ../examples/ui_sdk/test/ui_kit_web_test.exs#test -->
```elixir
test "a select of a HEEx form gets the errors of its field, once it is used" do
  {:ok, view, _html} = live(build_conn(), "/heex")
  assert %{"value" => "basic", "errors" => []} = props(island(view, "booking_plan_island"))

  params = %{"email" => "", "_unused_email" => "", "plan" => "first"}
  render_change(view, "validate", %{"booking" => params})

  assert %{"value" => "first", "errors" => ["is sold out"]} =
           props(island(view, "booking_plan_island"))
end
```
<!-- /code -->

What the components do in the browser needs a browser test. The example has some in `browser/ui-sdk.spec.ts`.

## More components

The other components of UI SDK follow the same two patterns: spread `control()` on the part that the user operates,
such as the trigger or the input, show `value()`, and call `set()` when the component says that its value changed. UI SDK
also has a skill that teaches an agent to build components of your own from its parts:

<!-- code: ../examples/ui_sdk/commands.sh#skill -->
```sh
npx skills@latest add vercel-labs/ui --skill ui-sdk
```
<!-- /code -->

The first select or combobox on a page loads the part of UI SDK that they share, and each island loads only when a page
has it.
