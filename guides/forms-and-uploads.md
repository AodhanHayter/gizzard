# Forms and uploads

Solid renders the controls of a form, and LiveView owns the `<form>`. So `_target`, `_unused_`, debouncing,
recovery after a reconnect and uploads are LiveView's own code, and your handlers are those of a HEEx form.

Declare the fields that the controls hold, and the uploads:

<!-- code: examples/demo/lib/demo_web/islands.ex#signup -->
```elixir
# A field typed {:write_only, type} is submitted and never sent back to the browser.
@signup %{email: :string, password: {:write_only, :string}, guests: {:list, %{name: :string}}}

@doc "A signup form, for an Ecto changeset or an AshPhoenix form. Renders assets/solid/Signup.tsx."
attr :form, {:form, @signup}, required: true
attr :photos, :upload, required: true
event :cancel, %{ref: :string}
solid :signup
```
<!-- /code -->

The shape names every field that leaves the server: a scalar or a list of scalars for a control,
`%{field: type}` for a nested form and `{:list, %{field: type}}` for a list of them. An island has one `:form`
attribute, and both kinds of attribute are `required: true`. Beside the values and errors of those fields, the
island gets what it needs to send the form back: the hidden fields that Phoenix, Ecto and AshPhoenix keep a form's
structure in, the primary key of each nested form and row (not of the form's own record), and a digest that changes
when a form or row is for another record. Nothing else of the form's data is sent.

## The LiveView

The call passes `phx-change` and `phx-submit`, as for `<.form>`, and `phx-target` in a LiveComponent:

<!-- code: examples/demo/lib/demo_web/live/signup_live.ex#live -->
```elixir
defmodule DemoWeb.SignupLive do
  @moduledoc "An island that renders a form of an Ecto changeset, with an upload."
  use DemoWeb, :live_view

  alias Demo.Signup

  def mount(_params, _session, socket) do
    socket = allow_upload(socket, :photos, accept: ~w(.jpg .png), max_entries: 3)
    {:ok, assign(socket, form: signup_form(%{}), saved: nil)}
  end

  # The handlers are those of a HEEx form.
  def handle_event("validate", %{"signup" => params}, socket),
    do: {:noreply, assign(socket, form: signup_form(params, :validate))}

  def handle_event("save", %{"signup" => params}, socket) do
    changeset = Signup.changeset(%Signup{}, params)

    case Ecto.Changeset.apply_action(changeset, :insert) do
      {:ok, signup} ->
        files =
          consume_uploaded_entries(socket, :photos, fn _meta, entry ->
            {:ok, entry.client_name}
          end)

        # A new form empties the island.
        {:noreply, assign(socket, form: signup_form(%{}), saved: saved(signup.email, files))}

      {:error, changeset} ->
        {:noreply, assign(socket, form: to_form(changeset, as: "signup"))}
    end
  end

  def handle_event("cancel", %{"ref" => ref}, socket) when is_binary(ref),
    do: {:noreply, cancel_upload(socket, :photos, ref)}

  def render(assigns) do
    ~H"""
    <.nav_bar current="signup" />
    <main class="p-4">
      <p :if={@saved} id="saved">{@saved}</p>
      <.signup
        form={@form}
        photos={@uploads.photos}
        phx-change="validate"
        phx-submit="save"
        on_cancel="cancel"
      />
    </main>
    """
  end

  defp saved(email, []), do: "Saved #{email}"
  defp saved(email, files), do: "Saved #{email} with #{Enum.join(files, ", ")}"

  defp signup_form(params, action \\ nil) do
    %Signup{}
    |> Signup.changeset(params)
    |> Map.put(:action, action)
    |> to_form(as: "signup")
  end
end
```
<!-- /code -->

With an Ecto changeset, rows are added, moved and removed with the params that `cast_embed/3` and `cast_assoc/3`
take as `sort_param:` and `drop_param:`. Name them `<field>_sort` and `<field>_drop`:

<!-- code: examples/demo/lib/demo/signup.ex#changeset -->
```elixir
defmodule Demo.Signup do
  @moduledoc "A signup, validated by an Ecto changeset."
  use Ecto.Schema

  import Ecto.Changeset

  embedded_schema do
    field(:email, :string)
    field(:password, :string, virtual: true)

    embeds_many :guests, Guest, on_replace: :delete do
      field(:name, :string)
    end
  end

  @doc "Checks the params of the signup form."
  def changeset(signup, params) do
    signup
    |> cast(params, [:email, :password])
    |> validate_required([:email])
    |> cast_embed(:guests,
      # The island's `lines.add()`, `move()` and `row.remove()` send these two params.
      with: fn guest, params -> guest |> cast(params, [:name]) |> validate_required([:name]) end,
      sort_param: :guests_sort,
      drop_param: :guests_drop
    )
  end
end
```
<!-- /code -->

**A `has_many` keeps a new order only if its rows record their position**, as `cast_assoc/3` documents. Preload
every association that the shape names, and do not leave a field that it names out of a `select:`. Ecto does not
say that a field was left out, so a submit overwrites it if its control is a checkbox or a multi-select. For Ash,
see [the Ash guide](ash.md).

## The component

<!-- code: examples/demo/assets/solid/Signup.tsx#component -->
```tsx
import { createForm, createUpload } from "gizzard";
import { For } from "solid-js";

import type { SignupProps } from "./gizzard.gen";

export default function Signup(props: SignupProps) {
  const form = createForm(() => props.form);
  const photos = createUpload(() => props.photos);
  const email = form.field("email");
  const password = form.field("password");
  const guests = form.list("guests");

  return (
    <section class="flex flex-col gap-2">
      <label for={email.id}>Email</label>
      <input type="email" class="input" {...email.input()} />
      <p id={email.errorId} class="text-error">
        {email.errors().join(", ")}
      </p>
      <label for={password.id}>Password</label>
      <input type="password" class="input" {...password.input()} />

      <For each={guests.rows()}>
        {(guest) => (
          <div class="flex gap-2">
            <input aria-label="Guest" class="input" {...guest.field("name").input()} />
            <button type="button" class="btn" onClick={() => guest.remove()}>
              Remove
            </button>
          </div>
        )}
      </For>
      <button type="button" class="btn" onClick={() => guests.add()}>
        Add a guest
      </button>

      <div {...photos.dropTarget()} class="border p-2">
        <button type="button" class="btn" onClick={() => photos.pick()}>
          Choose photos
        </button>
        <For each={photos.entries()}>
          {(entry) => (
            <p>
              {entry.client_name} {entry.progress}% {entry.errors.join(", ")}
              <button
                type="button"
                class="btn"
                onClick={() => void props.on_cancel({ ref: entry.ref })}
              >
                Cancel
              </button>
            </p>
          )}
        </For>
      </div>

      <button class="btn btn-primary" {...form.submit()}>
        Sign up
      </button>
    </section>
  );
}
```
<!-- /code -->

`field(path)` takes a path that the shape declares, such as `"email"` or `"address.city"`, and `tsc` refuses
another one:

<!-- code: examples/demo/assets/solid/Signup.tsx#field -->
```tsx
<label for={email.id}>Email</label>
<input type="email" class="input" {...email.input()} />
<p id={email.errorId} class="text-error">
  {email.errors().join(", ")}
</p>
```
<!-- /code -->

`input()` gives the attributes to spread on an `<input>`, a `<select>` or a `<textarea>`: give it
`{ type: "checkbox" }`, or `{ type: "radio", value: "s" }`, for those. `list(path)` has `rows()`, `add()` and
`move(from, to)`, and each row `field`, `list` and `remove()`:

<!-- code: examples/demo/assets/solid/Signup.tsx#list -->
```tsx
<For each={guests.rows()}>
  {(guest) => (
    <div class="flex gap-2">
      <input aria-label="Guest" class="input" {...guest.field("name").input()} />
      <button type="button" class="btn" onClick={() => guest.remove()}>
        Remove
      </button>
    </div>
  )}
</For>
<button type="button" class="btn" onClick={() => guests.add()}>
  Add a guest
</button>
```
<!-- /code -->

`valid()`, `dirty()`, `pending()` and `reset()` tell and change the state of the form, and `list().errors()` and
`field().errors()` what the server says.

## What a form does

- **The server's errors always apply.** An error is sent for a field that the user has used, and for every field
  after a submit. Errors are translated by `config :gizzard, :translate_error`, which the installer points at your
  `CoreComponents.translate_error/1`.
- **A value from the server replaces what the user typed, except in the focused control and while a newer change
  is unanswered.** So a slow reply never overwrites typing. After a submit, the server's form replaces every value:
  assign a new one to empty the form. A submit that an upload blocks, or that crashes, replaces nothing.
- **What the user typed belongs to the record it was typed for.** When you assign the form of another record,
  nothing typed for the first one is shown or submitted for it. A form of plain params has no record to tell: give
  it another `id:` when it becomes one for something else.
- **Adding, removing and moving rows each take a round trip**, as with `inputs_for`.
- **`submit()` has no reply.** It is a native submit button, disabled while the submit is unanswered. Your handler
  answers by assigning a form.
- **A write-only field is submitted and never sent back.** The control keeps what the user typed while the form
  still has it in its params.
- A disabled control sends nothing, as in any form.
- **Do not use `phx-disable-with` on an element in an island.** LiveView writes its text over the element's content,
  which Solid owns. Use `form.pending()`.
- Keep error text from moving the submit button under a click: a reply that removes a line between press and
  release loses the click, as in any LiveView page.
- **The params are untrusted input**, as with any LiveView form.

## Uploads

`:upload` takes `@uploads.name`. LiveView's own `live_file_input` is in the form beside the island, so
`allow_upload/3`, `consume_uploaded_entries/3`, auto upload, external uploaders and progress are LiveView's.

<!-- code: examples/demo/assets/solid/Signup.tsx#upload -->
```tsx
<div {...photos.dropTarget()} class="border p-2">
  <button type="button" class="btn" onClick={() => photos.pick()}>
    Choose photos
  </button>
  <For each={photos.entries()}>
    {(entry) => (
      <p>
        {entry.client_name} {entry.progress}% {entry.errors.join(", ")}
        <button
          type="button"
          class="btn"
          onClick={() => void props.on_cancel({ ref: entry.ref })}
        >
          Cancel
        </button>
      </p>
    )}
  </For>
</div>
```
<!-- /code -->

`createUpload` gives `entries()`, `errors()`, `pick()` (call it from a click), `add(files)` and `dropTarget()`. The
island gets each entry's ref, file name, progress and errors, never a path. To cancel an entry, declare an event
whose handler calls `cancel_upload/3`, as above.
