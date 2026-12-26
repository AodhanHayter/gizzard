# Gizzard

Gizzard is an Elixir library that puts [SolidJS](https://www.solidjs.com) 2 components, called islands, inside
[Phoenix LiveView](https://hexdocs.pm/phoenix_live_view) pages. The server owns the data, LiveView sends the
changes, and Solid updates only the parts of the DOM that changed.

> **Pre-release. Do not use it in an application.** Islands can be declared, encoded, type-checked and tested,
> they can talk to their LiveView, they take LiveView streams and HEEx slots, they can render forms and uploads,
> and they can be rendered on the server. There is no installer or Hex package yet.

## Declare an island

The declaration in Elixir is the source of truth. `use Gizzard` widens `attr` to the types of a browser, and
`solid` turns the attributes into a function component:

```elixir
defmodule MyAppWeb.Islands do
  use Gizzard

  @doc "A tally. Renders assets/solid/Tally.tsx."
  attr :label, :string, required: true
  attr :count, :integer, required: true
  solid :tally
end
```

Use it like any function component. LiveView warns at compile time about a misspelt, missing or mistyped
attribute:

```elixir
defmodule MyAppWeb.TallyLive do
  use Phoenix.LiveView
  import MyAppWeb.Islands

  def mount(_params, _session, socket), do: {:ok, assign(socket, count: 0)}

  def handle_event("add", _params, socket), do: {:noreply, update(socket, :count, &(&1 + 1))}

  def render(assigns) do
    ~H"""
    <button phx-click="add">Add one</button>
    <.tally label="Clicks" count={@count} />
    """
  end
end
```

Write the component against the generated types. `tsc` fails, naming the prop, if it disagrees with the
declaration:

```tsx
// assets/solid/Tally.tsx
import type { TallyProps } from "./gizzard.gen";

export default function Tally(props: TallyProps) {
  return (
    <p>
      {props.label}: {props.count}
    </p>
  );
}
```

A struct is sent only as the fields a type names, so that nothing else leaves the server. An Ash resource
may also be used bare, and sends its public attributes:

```elixir
attr :items, {:list, {MyApp.Shop.LineItem, [:id, :name, product: [:title]]}}, required: true
attr :user, MyApp.Accounts.User, required: true
```

[`Gizzard.Type`](lib/gizzard/type.ex) lists every type.

## Send events to the server

`event` declares what an island sends. The call site names a LiveView event for it, as for `phx-click`, and
warns at compile time if it does not:

```elixir
defmodule MyAppWeb.TodoIslands do
  use Gizzard

  @doc "A todo list. Renders assets/solid/Todos.tsx."
  attr :todos, {:list, %{id: :string, title: :string}}, required: true
  event :add, %{id: :string, title: :string}
  event :remove, %{id: :string}
  solid :todos
end
```

The events arrive in your own `handle_event/3`:

```elixir
defmodule MyAppWeb.TodoLive do
  use Phoenix.LiveView
  import MyAppWeb.TodoIslands

  def mount(_params, _session, socket), do: {:ok, assign(socket, todos: [])}

  def handle_event("add_todo", %{"id" => id, "title" => title}, socket)
      when is_binary(id) and is_binary(title) and title != "" do
    {:noreply, update(socket, :todos, &(&1 ++ [%{id: id, title: title}]))}
  end

  # Refused: the island's optimistic row goes away, because the list does not change.
  def handle_event("add_todo", _params, socket), do: {:noreply, socket}

  def handle_event("remove_todo", %{"id" => id}, socket) do
    {:noreply, update(socket, :todos, fn todos -> Enum.reject(todos, &(&1.id == id)) end)}
  end

  def render(assigns) do
    ~H"""
    <.todos todos={@todos} on_add="add_todo" on_remove="remove_todo" />
    """
  end
end
```

**The payload of an event is untrusted input.** Gizzard does not check or cast it on the server: it arrives with
string keys, as the browser sent it, and anyone can send anything. In `handle_event/3`, match and guard what you
take, cast it (for example with an Ecto changeset or an Ash action), and check that this user may do it.

In the component, `props.on_add(payload)` returns a promise. Solid's `action` and `createOptimisticStore` show a
change before the server has answered, and take it back if the server does not keep it:

```tsx
// assets/solid/Todos.tsx
import { action, createOptimisticStore, createSignal, For, Show } from "solid-js";

import type { TodosProps } from "./gizzard.gen";

export default function Todos(props: TodosProps) {
  // A copy, because props are read-only and the optimistic store is written to.
  const [todos, setTodos] = createOptimisticStore(() => [...props.todos], []);
  const [failed, setFailed] = createSignal(false);
  let input: HTMLInputElement | undefined;

  const add = action(function* (title: string) {
    const todo = { id: crypto.randomUUID(), title };
    setTodos((draft) => {
      draft.push(todo);
    });
    yield props.on_add(todo);
  });

  const remove = action(function* (id: string) {
    setTodos((draft) => {
      draft.splice(
        draft.findIndex((todo) => todo.id === id),
        1,
      );
    });
    yield props.on_remove({ id });
  });

  // An action fails when the event gets no reply, and its optimistic change is undone.
  const run = async (work: Promise<void>) => {
    setFailed(false);
    try {
      await work;
    } catch {
      setFailed(true);
    }
  };

  return (
    <section>
      <ul>
        <For each={todos}>
          {(todo) => (
            <li>
              <span>{todo.title}</span>
              <button type="button" onClick={() => void run(remove(todo.id))}>
                Remove
              </button>
            </li>
          )}
        </For>
      </ul>
      <input ref={input} aria-label="New todo" />
      <button type="button" class="add" onClick={() => void run(add(input?.value ?? ""))}>
        Add
      </button>
      <Show when={failed()}>
        <p role="alert">Not saved. Try again.</p>
      </Show>
    </section>
  );
}
```

## Reply, and push to one island

An event with `reply:` resolves with what the handler replies, and `push` declares what the server can send to
one island by its DOM id. Both generate functions whose guards let the Elixir compiler warn about a wrong payload
or a misspelt name:

```elixir
defmodule MyAppWeb.StepperIslands do
  use Gizzard

  attr :qty, :integer, required: true
  event :set_qty, %{qty: :integer}, reply: %{qty: :integer}
  push :highlight, %{note: :string}
  solid :stepper
end

defmodule MyAppWeb.StepperLive do
  use Phoenix.LiveView
  import MyAppWeb.StepperIslands

  def mount(_params, _session, socket), do: {:ok, assign(socket, qty: 1)}

  def handle_event("set_qty", %{"qty" => qty}, socket) when is_integer(qty) and qty > 0 do
    socket
    |> assign(qty: qty)
    |> push_stepper("stepper", :highlight, %{note: "saved"})
    |> reply_stepper(:set_qty, %{qty: qty})
  end

  def render(assigns) do
    ~H"""
    <.stepper qty={@qty} on_set_qty="set_qty" />
    """
  end
end
```

```tsx
// assets/solid/Stepper.tsx
import { useServerEvent } from "gizzard";
import { createSignal } from "solid-js";

import type { StepperProps, StepperPushes } from "./gizzard.gen";

export default function Stepper(props: StepperProps) {
  const [note, setNote] = createSignal("");
  useServerEvent<StepperPushes>("highlight", (push) => setNote(push.note));

  const more = async () => {
    try {
      const reply = await props.on_set_qty({ qty: props.qty + 1 });
      setNote(`now ${reply.qty}`);
    } catch {
      setNote("not saved");
    }
  };

  return (
    <button type="button" onClick={() => void more()}>
      {props.qty} {note()}
    </button>
  );
}
```

- `push_<island>` and `reply_<island>` send only declared fields. A key that the shape does not name, or a struct
  where it declares a map, raises `Gizzard.EncodeError`, and nothing is sent.
- In a LiveComponent, add `phx-target={@myself}` to the call, and the island's events go to the component.
- An island with several pushes names the one it listens for twice:
  `useServerEvent<CartPushes, "highlight">("highlight", ...)`.

### When an event's promise settles

It resolves once the changes that the same reply made are in the island's props, also while a surrounding
`phx-change` form is locked. It rejects if there is no reply: the LiveView is disconnected or crashes, the push
times out, or the island is not inside a LiveView (in the root layout or a controller's page). An event called
before the LiveView has joined waits for it.

**Keep an island that pushes events or listens for pushes out of a `phx-change` form**, for two reasons:

- LiveView locks such a form until the server has answered its last change. The reply to an event that the island
  pushes meanwhile ends that lock early, although the server has not seen the change yet. This is LiveView's rule:
  a reply acknowledges every earlier event of the same LiveView.
- A push is not held back by the lock, so it can arrive before the props that it talks about.

## Show a stream

Declare a list that the server does not keep as `{:stream, t}`, and pass `@streams.name`:

```elixir
defmodule MyAppWeb.FeedIslands do
  use Gizzard

  @doc "A feed. Renders assets/solid/Feed.tsx."
  attr :activity, {:stream, %{id: :string, text: :string}}, required: true
  solid :feed
end

defmodule MyAppWeb.FeedLive do
  use Phoenix.LiveView
  import MyAppWeb.FeedIslands

  def mount(_params, _session, socket), do: {:ok, stream(socket, :activity, [])}

  def handle_event("say", %{"text" => text}, socket) when is_binary(text) do
    line = %{id: Integer.to_string(System.unique_integer([:positive])), text: text}
    {:noreply, stream_insert(socket, :activity, line, at: 0, limit: 50)}
  end

  def render(assigns) do
    ~H"""
    <form phx-submit="say"><input name="text" /></form>
    <.feed activity={@streams.activity} />
    """
  end
end
```

The component gets the rows as a list. Each row has its DOM id in `__dom_id`:

```tsx
// assets/solid/Feed.tsx
import { For } from "solid-js";

import type { FeedProps } from "./gizzard.gen";

export default function Feed(props: FeedProps) {
  return (
    <ul>
      <For each={props.activity}>{(line) => <li>{line.text}</li>}</For>
    </ul>
  );
}
```

The rows are rendered into a hidden `phx-update="stream"` container beside the island, so `stream/4`,
`stream_insert/4` with `at:`, `limit:` and `update_only:`, `stream_delete/3` and `reset:` do what they do for any
stream. The island mirrors the container.

- A row is stricter than a prop: a key that the shape does not name, or a struct where you declared a shape,
  raises `Gizzard.EncodeError`. Declare `{MyApp.Activity, [:id, :text]}` to send fields of a struct.
- A stream that you leave out is an empty list, never `null`.
- **One stream feeds one island**, because the DOM ids of its rows are unique on the page. Make a second stream
  for a second island.
- A change to any row costs time in proportion to the number of rows. Keep a stream that feeds an island to a
  few thousand rows: with 10,000 one insert took 13 ms in Chromium, against 3 ms for a native stream
  ([measured](docs/design/phase-4-notes.md#cost-of-a-stream)).
- A server-rendered page sends the rows twice, as JSON for the browser and as HTML.

### A stream inside a locked form

**Keep an island with a stream out of a `phx-change` form.** LiveView 1.2 has a defect: while a form is waiting
for the server, an insert at the start or at an index, an insert with a limit, or an insert followed by a delete
or a reset leaves a stream inside it wrong for good. A native stream is wrong in the same way, and the island
mirrors it. [phoenix_live_view#4558](https://github.com/phoenixframework/phoenix_live_view/pull/4558) fixes it. It
was merged on 2026-12-24 and will be in LiveView 1.3, which is not released yet.

If the island has to be written inside such a form, render it through a portal to a target that is inside your
LiveView and outside the form. It is then right in every case:

```heex
<.portal id="feed-outside" target="#outside-the-form">
  <.feed activity={@streams.activity} />
</.portal>
```

## Put HEEx inside an island

A `slot` is HEEx that LiveView renders and keeps patching inside the island. The default slot arrives as
`props.children`, and a named slot as `props.<name>`:

```elixir
defmodule MyAppWeb.FoldIslands do
  use Gizzard

  @doc "A panel that folds. Renders assets/solid/Fold.tsx."
  attr :title, :string, required: true
  slot :inner_block, required: true
  slot :footer
  solid :fold
end

defmodule MyAppWeb.FoldLive do
  use Phoenix.LiveView
  import MyAppWeb.FoldIslands

  def mount(_params, _session, socket), do: {:ok, assign(socket, count: 0)}

  def handle_event("add", _params, socket), do: {:noreply, update(socket, :count, &(&1 + 1))}

  def render(assigns) do
    ~H"""
    <.fold title="Orders">
      <p>{@count} orders</p>
      <:footer><button type="button" phx-click="add">Add one</button></:footer>
    </.fold>
    """
  end
end
```

The component places each slot where it likes:

```tsx
// assets/solid/Fold.tsx
import { createSignal, Show } from "solid-js";

import type { FoldProps } from "./gizzard.gen";

export default function Fold(props: FoldProps) {
  const [open, setOpen] = createSignal(true);
  return (
    <section>
      <button type="button" onClick={() => setOpen((value) => !value)}>
        {props.title}
      </button>
      <Show when={open()}>
        {props.children}
        {props.footer}
      </Show>
    </section>
  );
}
```

The place can be outside the island too: in a dialog that Solid's `<Portal>` puts at the end of the page, for
example. `phx-click`, `phx-hook`, forms, LiveComponents and other islands work inside a slot, and LiveView keeps
their DOM nodes while the component hides, shows or moves the slot's place.

- **A slot is one element, and can be in one place.** Placing it twice logs `GZ416`.
- A slot takes no attributes. `solid` refuses a slot that declares them.
- **Do not write `:let` on a slot of an island.** The compiler does not warn about it, because LiveView tells
  Gizzard nothing of a `:let`. The component gives a slot no value, so a variable, as in `:let={row}`, is always
  `nil`, and a pattern, as in `:let={%{id: id}}`, raises when the page renders.
- As for any LiveView component, a call with a body gives the default slot, also when the body holds only named
  slots.
- **A hook in a slot that appears after the page has loaded runs `mounted()` before the content is in its
  place.** Measure layout in the hook's `updated()`, or a frame later.
- A slot does not wait for a locked form: it updates at once, while props wait for the acknowledgement. A slot, or
  an island with one, that the server adds to a locked form is shown at the acknowledgement. On LiveView 1.2 a
  hook in it is then mounted, destroyed and mounted again: the first time it is not on the page.
- Slots need a browser that knows the CSS selector `:has()`: Chrome 105, Safari 15.4, Firefox 121, or later.
- As in any LiveView input, the next patch resets the text of an input in a slot that does not have the focus.

## Put islands in a native stream

The slots and streams of an island, and the `<form>` of one with a form or an upload, are rendered beside it, not
inside. So when such an island is a row of a native stream, put one element around it, and give that element the row's DOM id:

```heex
<div id="orders" phx-update="stream">
  <div :for={{dom_id, order} <- @streams.orders} id={dom_id}>
    <.fold id={"fold-#{order.id}"} title={order.name}>...</.fold>
  </div>
</div>
```

Without that element, LiveView counts and removes the parts of a row one by one. With `limit: -3`, one insert then
removes the islands themselves. The browser logs `GZ417`.

DOM ids that start with `gz:` are Gizzard's own. Do not give one to an island or to another element.

## Render a form

Solid renders the controls of a form, and LiveView owns the `<form>`. So `_target`, `_unused_`, debouncing,
recovery after a reconnect and uploads are LiveView's own code, and your `handle_event/3` is the one that a
HEEx form would use. Declare the fields that the controls hold, and the uploads:

```elixir
defmodule MyAppWeb.SignupIslands do
  use Gizzard

  @signup %{email: :string, password: {:write_only, :string}, guests: {:list, %{name: :string}}}

  @doc "A signup form. Renders assets/solid/Signup.tsx."
  attr :form, {:form, @signup}, required: true
  attr :photos, :upload, required: true
  event :cancel, %{ref: :string}
  solid :signup
end
```

The shape names every field that leaves the server: a scalar or a list of scalars for a control,
`%{field: type}` for a nested form and `{:list, %{field: type}}` for a list of them. Beside the values of those
fields and their errors, the island gets what it needs to send the form back:

- the hidden fields that Phoenix, Ecto and AshPhoenix keep a form's structure in: `_persistent_id`, `_form_type`,
  `_touched`, `_index` and `_union_type`
- the primary key of each nested form and row, in a hidden input, so that the server finds the record again. **The
  primary key of the form's own record is not sent**, as `<.form>` does not send it
- for each form and row, a digest that changes when it is for another record. It is made with your endpoint's
  secret, so it does not tell the key
- for each write-only field, whether the server's form still has a value for it

Nothing else of the form's data is sent, and no hidden field that your application adds to the form. An island has
one `:form` attribute, and both kinds of attribute are `required: true`.

The call passes `phx-change` and `phx-submit`, as for `<.form>`, and `phx-target` in a LiveComponent. The
component reads the fields from `createForm`:

```tsx
// assets/solid/Signup.tsx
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
    <section>
      <label for={email.id}>Email</label>
      <input type="email" {...email.input()} />
      <p id={email.errorId}>{email.errors().join(", ")}</p>
      <label for={password.id}>Password</label>
      <input type="password" {...password.input()} />

      <For each={guests.rows()}>
        {(guest) => (
          <div>
            <input aria-label="Guest" {...guest.field("name").input()} />
            <button type="button" onClick={() => guest.remove()}>
              Remove
            </button>
          </div>
        )}
      </For>
      <button type="button" onClick={() => guests.add()}>
        Add a guest
      </button>

      <div {...photos.dropTarget()}>
        <button type="button" onClick={() => photos.pick()}>
          Choose photos
        </button>
        <For each={photos.entries()}>
          {(entry) => (
            <p>
              {entry.client_name} {entry.progress}% {entry.errors.join(", ")}
              <button type="button" onClick={() => void props.on_cancel({ ref: entry.ref })}>
                Cancel
              </button>
            </p>
          )}
        </For>
      </div>

      <button {...form.submit()}>Sign up</button>
    </section>
  );
}
```

`field(path)` takes a path that the shape declares, such as `"email"` or `"address.city"`, and `tsc` refuses
another one. `input()` gives the attributes to spread on an `<input>`, a `<select>` or a `<textarea>`: give it
`{ type: "checkbox" }`, or `{ type: "radio", value: "s" }`, for those. `valid()`, `dirty()`, `pending()` and
`reset()` tell and change the state of the form.

### With an Ecto changeset

```elixir
defmodule MyApp.Signup do
  use Ecto.Schema
  import Ecto.Changeset

  embedded_schema do
    field :email, :string
    field :password, :string, virtual: true

    embeds_many :guests, Guest, on_replace: :delete do
      field :name, :string
    end
  end

  def changeset(signup, params) do
    signup
    |> cast(params, [:email, :password])
    |> validate_required([:email])
    |> cast_embed(:guests,
      with: fn guest, params -> guest |> cast(params, [:name]) |> validate_required([:name]) end,
      sort_param: :guests_sort,
      drop_param: :guests_drop
    )
  end
end

defmodule MyAppWeb.SignupLive do
  use Phoenix.LiveView
  import MyAppWeb.SignupIslands

  def mount(_params, _session, socket) do
    socket = allow_upload(socket, :photos, accept: ~w(.jpg .png), max_entries: 3)
    {:ok, assign(socket, form: signup_form(%{}), saved: nil)}
  end

  def handle_event("validate", %{"signup" => params}, socket),
    do: {:noreply, assign(socket, form: signup_form(params, :validate))}

  def handle_event("save", %{"signup" => params}, socket) do
    changeset = MyApp.Signup.changeset(%MyApp.Signup{}, params)

    case Ecto.Changeset.apply_action(changeset, :insert) do
      {:ok, signup} ->
        files = consume_uploaded_entries(socket, :photos, fn _meta, entry -> {:ok, entry.client_name} end)
        # Save `signup` and `files` here. A new form empties the island.
        {:noreply, assign(socket, form: signup_form(%{}), saved: {signup.email, files})}

      {:error, changeset} ->
        {:noreply, assign(socket, form: to_form(changeset, as: "signup"))}
    end
  end

  def handle_event("cancel", %{"ref" => ref}, socket),
    do: {:noreply, cancel_upload(socket, :photos, ref)}

  def render(assigns) do
    ~H"""
    <p :if={@saved}>Saved {elem(@saved, 0)}</p>
    <.signup form={@form} photos={@uploads.photos} phx-change="validate" phx-submit="save" on_cancel="cancel" />
    """
  end

  defp signup_form(params, action \\ nil) do
    %MyApp.Signup{}
    |> MyApp.Signup.changeset(params)
    |> Map.put(:action, action)
    |> to_form(as: "signup")
  end
end
```

Rows are added, moved and removed with the params that `cast_assoc/3` and `cast_embed/3` take as `sort_param:`
and `drop_param:`. Name them `<field>_sort` and `<field>_drop`. **A `has_many` keeps a new order only if its
rows record their position**, as `cast_assoc/3` documents: give `with:` a function of three arguments and put
the position. Preload every association that the shape names, and do not leave a field that it names out of a
`select:`. Ecto does not say that a field was left out, so a submit overwrites it if its control is a checkbox or a
multi-select.

### With AshPhoenix

The same island takes an `AshPhoenix.Form`. Configure its nested forms, here with `forms: [auto?: true]`:

```elixir
defmodule MyApp.Events do
  use Ash.Domain, validate_config_inclusion?: false

  resources do
    resource MyApp.Events.Rsvp
  end
end

defmodule MyApp.Events.Guest do
  use Ash.Resource, data_layer: :embedded

  attributes do
    attribute :name, :string, public?: true, allow_nil?: false
  end
end

defmodule MyApp.Events.Rsvp do
  use Ash.Resource, domain: MyApp.Events, data_layer: Ash.DataLayer.Ets

  actions do
    create :create do
      accept [:email, :guests]
      argument :password, :string, sensitive?: true
    end
  end

  attributes do
    uuid_primary_key :id
    attribute :email, :string, public?: true, allow_nil?: false
    attribute :guests, {:array, MyApp.Events.Guest}, public?: true, default: []
  end
end

defmodule MyAppWeb.RsvpLive do
  use Phoenix.LiveView
  import MyAppWeb.SignupIslands

  def mount(_params, _session, socket) do
    socket = allow_upload(socket, :photos, accept: ~w(.jpg .png), max_entries: 3)
    {:ok, assign(socket, form: new_form(), saved: nil)}
  end

  def handle_event("validate", %{"rsvp" => params}, socket) do
    form = AshPhoenix.Form.validate(socket.assigns.form.source, params)
    {:noreply, assign(socket, form: to_form(form))}
  end

  def handle_event("save", %{"rsvp" => params}, socket) do
    case AshPhoenix.Form.submit(socket.assigns.form.source, params: params) do
      {:ok, rsvp} ->
        {:noreply, assign(socket, form: new_form(), saved: rsvp.email)}

      {:error, form} ->
        {:noreply, assign(socket, form: to_form(form))}
    end
  end

  def handle_event("cancel", %{"ref" => ref}, socket),
    do: {:noreply, cancel_upload(socket, :photos, ref)}

  def render(assigns) do
    ~H"""
    <p :if={@saved}>Saved {@saved}</p>
    <.signup form={@form} photos={@uploads.photos} phx-change="validate" phx-submit="save" on_cancel="cancel" />
    """
  end

  defp new_form do
    MyApp.Events.Rsvp
    |> AshPhoenix.Form.for_create(:create, forms: [auto?: true], as: "rsvp")
    |> to_form()
  end
end
```

**Load the relationships that the shape names.** AshPhoenix gives no nested forms for one that was not loaded.
`<.inputs_for>` then shows an empty list, and a submit through `manage_relationship(type: :direct_control)` deletes
every record that the list did not show. Gizzard raises `Gizzard.EncodeError`, which names the relationship to load.
It raises the same for an attribute that was not selected.

**A field that a field policy hides from the actor is unavailable**, and so is a hidden nested form or list. Its value
is not sent, its control is disabled and empty, and a submit leaves the stored value as it is. To hide the control,
ask `form.field("salary").available()` or `form.list("lines").available()`. After a save, read the record again as
the actor: Ash returns it from the action without the field policies of its embedded resources.

**Give an embedded resource a public primary key** (`uuid_primary_key :id, public?: true`) when it has attributes
that the shape does not name, or a write-only field. `Guest` above has none, which is enough for its one field.
Without a key, AshPhoenix builds each row again from what was submitted, so an attribute that was not in the form
becomes `nil`, and what the user is typing in a row stays with the row's place when the server puts another row there.

### What a form does

- **The server's errors always apply.** An error is sent for a field that the user has used, as `<.input>` shows
  it, and for every field after a submit. Errors are translated by `config :gizzard, :translate_error,
  {MyAppWeb.CoreComponents, :translate_error}`, and without it only interpolated.
- **A value from the server replaces what the user typed, except in the focused control and while a newer
  change is unanswered.** So a slow reply never overwrites typing, and invalid text stays. After a submit the
  server's form replaces every value. To empty or reset a form, assign a new one. A submit that an upload blocks, or
  that crashes the LiveView, replaces nothing.
- **What the user typed belongs to the record it was typed for**, which its struct and primary key tell. When you
  assign the form of another record, such as after a `patch`, nothing that was typed for the first one is shown or
  submitted for it. A row keeps its text and its place in the page when another row appears in front of it. A new
  record becomes another one when it gets its key, so text that was not sent by then is dropped.
- **A form of plain params has no record to tell.** When it becomes one for something else, give it another id:
  `to_form(params, as: "search", id: "search-#{id}")`.
- **Adding, removing and moving rows each take a round trip.** The server owns the rows, as with `inputs_for`. Clicks
  that come before the answer are done one after another, each on the row that was clicked.
- **`submit()` has no reply.** It is a native submit button, disabled while the submit is unanswered, when the
  text controls are read-only too. Your handler answers by assigning a form.
- **A write-only field is submitted and never sent back**, so the server cannot fill it in. The control keeps
  what the user typed while your form still has it in its params. So it is kept when a submit is refused, and it is
  emptied when you assign a new form after one that succeeded.
- **A disabled control sends nothing and is left as it is**, as in any form. In a group of radios or checkboxes where
  only some are disabled, a disabled one that is chosen stays chosen until the user chooses another radio.
- **The params are untrusted input**, as with any LiveView form: cast them with a changeset or an Ash action,
  and check that this user may do it.
- The browser's own validation applies: an empty `required` control or a malformed `type="email"` blocks a
  submit before it reaches the server.
- **Do not use `phx-disable-with` on an element in an island.** LiveView writes its text over the element's
  content, which Solid owns. Use `form.pending()`.
- A control may be outside the island's element, such as in a dialog that Solid's `<Portal>` puts at the end of
  the page.
- A server-rendered form shows its values before JavaScript runs, and text typed before the island hydrates is
  kept.

### Uploads

`:upload` takes `@uploads.name`. LiveView's own `live_file_input` is rendered in the form beside the island, so
`allow_upload/3`, `consume_uploaded_entries/3`, auto upload, external uploaders and progress are LiveView's.
`createUpload` gives `entries()`, `errors()`, `pick()` (call it from a click), `add(files)` and `dropTarget()`.
The island gets each entry's ref, file name, progress and errors, and never a path or what an uploader keeps.
To cancel an entry, declare an event whose handler calls `cancel_upload/3`, as above. An island with uploads
and no form also gets the companion form, and needs `phx-change` and `phx-submit`.

### Test a form

The controls are not inside the `<form>` in the HTML that `Phoenix.LiveViewTest` sees, so send their params to
the event, and read the form from the island:

```elixir
render_change(view, "validate", %{"signup" => %{"email" => ""}})
assert %{"fields" => %{"email" => %{"errors" => [_ | _]}}} = props(island(view, "signup"))["form"]
```

## Render on the server

With server rendering, a page shows its islands before any JavaScript runs, and the browser adopts that HTML
instead of building it again. `Gizzard.SSR` is a plug that fills the islands of the finished response, so no
component and no call site changes. Add it to the pipeline of your pages:

```elixir
# lib/my_app_web/router.ex
pipeline :browser do
  plug Gizzard.SSR
end
```

The plug does nothing until `config :gizzard, :ssr` names an adapter. Gizzard's application starts it.

**In development**, the Vite development server renders, with your components as they are now and no build step:

```elixir
# config/dev.exs
config :gizzard, :ssr, {Gizzard.SSR.Vite, url: "http://localhost:5173"}
```

When your pages come from Phoenix and the modules from Vite on a port of its own, tell Vite its origin, or an
island with a `lazy()` part renders again in the browser:

```ts
// assets/vite.config.ts
import solid from "@solidjs/vite-plugin";
import gizzard from "gizzard/vite";
import { defineConfig } from "vite";

export default defineConfig({
  server: { origin: "http://localhost:5173" },
  plugins: [gizzard(solid)],
});
```

The development server answers this only for requests from its own machine, under the name `localhost`.

**In a release**, a pool of Node processes runs the server bundle:

```elixir
# config/prod.exs
config :gizzard, :ssr, {Gizzard.SSR.Node, bundle: {:my_app, "priv/ssr/server.mjs"}}
```

- `vite build`, with the `gizzard(solid)` plugin and `assets/` as its root, writes `priv/ssr/server.mjs` beside the
  browser bundle. Run it before `mix release`, for example from your `assets.deploy` alias.
- **The machine or image that runs the release needs Node 24 or later on `PATH`**, and no other program. Only this
  adapter needs Node at run time. The bundle holds its dependencies, so no `node_modules` is needed there.
- [`Gizzard.SSR.Node`](lib/gizzard/ssr/node.ex) has options for the size of the pool and the time budget of a
  page, which is 1 second. A page waits at most half of that for a free process. When all are busy for longer, it
  is sent without server rendering, and the log says `GZ603`: raise `pool_size:`.

### A Content-Security-Policy

The plug writes inline scripts. If your policy does not allow them, give it the conn assign that holds the
request's nonce:

```elixir
# lib/my_app_web/router.ex. A plug of yours assigns :csp_nonce and sets the policy.
plug Gizzard.SSR, nonce: :csp_nonce
```

and put the nonce in the root layout, on your script tag and where Vite reads it for the tags that it adds:

```heex
<meta property="csp-nonce" nonce={@conn.assigns[:csp_nonce]} />
<script type="module" src={~p"/assets/app.js"} nonce={@conn.assigns[:csp_nonce]}>
</script>
```

### What is rendered on the server

Rendered: the islands of the first response, in a LiveView, a nested LiveView, the root and app layouts, and a
controller's page, with their props, the rows of their streams, the content of their slots, and the islands in
those slots. What a component reads under `<Loading>`, and its `lazy()` parts, are in the HTML.

Rendered in the browser instead:

- islands that appear later: after live navigation, or added by a patch;
- an island with `ssr={false}` on its call, or declared `solid :name, ssr: false`;
- an island in `<noscript>`, in a `<template>`, or in a `<.portal>` of your own;
- an island whose DOM id holds anything but the letters a to z and A to Z, digits, `-`, `_`, `:` and `.`;
- every island of a response that is chunked, sent with `send_file`, or already compressed.

Write a component so that it renders without a browser:

- **Do not read `window` or `document`** while it renders, or at the top of its module.
- **Do not wait for an event's reply while it renders.** There is no LiveView yet, so `props.on_<name>()`,
  `pushEvent` and `pushEventTo` reject at once, and the browser renders the island. Pass what the first render needs
  as a prop, and send events from an effect or an event handler.
- **Return plain data from an async memo.** Solid sends it to the browser, and cannot send a function, a class
  instance, a symbol or a module.
- **Keep state in the component.** What you keep in a module's own variables is shared by every request that one
  Node process serves.
- Solid's `createUniqueId()` gives ids such as `cart~0000001` in a server-rendered island. They work in `for`, `aria-*`
  and `getElementById`. In a CSS selector `~` has a meaning, so write `querySelector("#" + CSS.escape(id))`.

**Strip `<solid-island>` from HTML that a user supplies**: the plug renders every island that
it finds.

### When something goes wrong

A page never fails because of server rendering, and neither does your application: if the renderer cannot start or
keeps crashing, pages are sent without it. A component that throws is rendered in the browser and the others
stay server-rendered. When the adapter is down, busy or over its time budget, the page is sent as it was. Each
failure is logged with a [code](docs/codes.md), and the `[:gizzard, :ssr]` telemetry span reports the code. In the
browser, a component's chunk that fails to load is asked for once more, and then its island stays as the server
sent it until the page is loaded again.

**The log holds the error of a component as the component wrote it.** Gizzard's own messages hold no props, but
`throw new Error("no price for " + props.email)` puts the address in your log. Telemetry holds only names, codes and
counts.

If your application sets an `etag`, the plug makes it weak on a page that it filled.

**Cost:** on an Apple M4 Max, a 100 KB page with 20 small islands took 1.6 ms longer and a 1 MB page 10 ms,
most of it finding the islands, and a page without islands took 0.1 ms per 100 KB longer
([measured](docs/design/phase-5-notes.md#cost)).

## The rest of the LiveView

```tsx
import { Link, useLive } from "gizzard";
```

- `<Link navigate="/orders">` and `<Link patch="/orders?page=2">` are live navigation, as `<.link>`.
  A URL that `<.link>` refuses, such as a `javascript:` one, leaves a link that leads nowhere, and an error with
  the code `GZ415` in the console.
- `useLive()` gives `connected()`, `generation()` (it changes when a new process on the server answers),
  `pushEvent`, `pushEventTo`, `js()`, `navigate` and `patch`.
- A JS command is a prop: `attr :close, Phoenix.LiveView.JS` arrives as a function, and
  `<.dialog close={JS.hide(to: "#dialog")} />` passes it.

## Set it up

There is no installer yet. By hand, in the Mix project:

```elixir
# mix.exs
def project do
  [compilers: [:phoenix_live_view] ++ Mix.compilers() ++ [:gizzard], ...]
end

# config/dev.exs, so that a change of a declaration rewrites gizzard.gen.ts while the server runs
config :my_app, MyAppWeb.Endpoint,
  reloadable_compilers: [:phoenix_live_view, :gettext, :elixir, :app, :gizzard]

# .formatter.exs
[import_deps: [:gizzard, ...]]
```

In the assets, add the `gizzard(solid)` plugin of `gizzard/vite`, and in `app.js`:

```js
import { hooks as islands, ready } from "../solid/gizzard.gen";

const liveSocket = new LiveSocket("/live", Socket, {
  params: { _csrf_token: csrfToken },
  hooks: { ...islands },
});
await ready; // server-rendered islands hydrate first; it never rejects
liveSocket.connect();
```

In a Dockerfile, copy the assets before `mix compile`, which reads them. The file that
`mix phx.gen.release --docker` writes copies them after, and then every island warns that its component does not
exist:

```dockerfile
COPY lib lib
COPY assets assets
RUN mix compile
```

An island that you declare in `test/support/` needs its own `test/support/assets/solid/` directory for its
component and its `gizzard.gen.ts`, because no other environment compiles it.

## Work with it

| Command | What it does |
|---|---|
| `mix gizzard.types` | Writes `assets/solid/gizzard.gen.ts` |
| `mix gizzard.types --check` | Fails, with the difference, if that file is stale. For CI |
| `mix gizzard.list [--json]` | Lists every island with its component and props |

In a test, `Gizzard.Test` reads what an island receives, without a browser:

```elixir
import Gizzard.Test

{:ok, view, _html} = live(conn, ~p"/todos")
assert %{"todos" => []} = props(island(view, "todos"))

emit(island(view, "todos"), :add, %{id: "1", title: "Tea"})
assert %{"todos" => [%{"title" => "Tea"}]} = props(island(view, "todos"))
```

`emit/3` checks the event and its payload against the declaration and then sends it as the component would,
and `assert_push(island(view, "stepper"), :highlight, %{note: note})` waits for a push.

`props/1` includes the rows of a stream, and `slot_html(island(view, "fold"), :footer)` reads a slot, which
`Phoenix.LiveViewTest` cannot see inside: it is a portal. To click there, call `render_click(view, "add")`. Both are
rendered beside the island, so give `island/2` the view, or an element around the island, but not the island's own
element.

Every error and warning has a code, listed in [docs/codes.md](docs/codes.md).

The design is in [docs/design/core.md](docs/design/core.md). What the code does differently, what no test
covers and what is still at risk are in the notes of [phase 1](docs/design/phase-1-notes.md),
[phase 2](docs/design/phase-2-notes.md), [phase 3](docs/design/phase-3-notes.md),
[phase 4](docs/design/phase-4-notes.md), [phase 5](docs/design/phase-5-notes.md) and
[phase 6](docs/design/phase-6-notes.md).

## Run all the tests

You need [devenv](https://devenv.sh), which supplies Elixir, and Node 24 or later on your `PATH`, which it does
not supply. Ports 4747, 4748 and 4749 must be free.

```sh
devenv shell -- mix test.all
```

From a clean checkout, that command:

1. fetches the Elixir dependencies;
2. installs the npm packages, which some Elixir tests use to type-check generated files;
3. compiles the JavaScript package to `priv/static/` and builds the test application, whose server bundle some
   Elixir tests render with;
4. runs the Elixir tests;
5. installs the Chromium, Firefox and WebKit builds that Playwright drives;
6. compiles the package again, runs `npm run lint` (oxlint, which also type-checks) and `npm run fmt:check`
   (oxfmt), builds the test application and runs the browser suite against it in the three browsers.

## Run one part

| Command (inside `devenv shell`) | What it does |
|---|---|
| `mix test` | The Elixir tests. Run `npm ci`, `npm run build` and `npm run build:test-app` first |
| `mix test.browser` | Steps 2, 5 and 6 |
| `npm run lint` | Lint and type-check every TypeScript file |
| `npm run fmt` | Format every TypeScript and JavaScript file |
| `npx playwright test hydrate` | One browser spec. Run `npm run build` and `npm run build:test-app` first |

## Run the tests against LiveView's `main` branch

```sh
GIZZARD_LIVE_VIEW=main devenv shell -- mix test.all
```

`GIZZARD_LIVE_VIEW=main` works with every command above. It takes LiveView, both its Elixir code and its JavaScript
client, from the `main` branch on GitHub. The dependencies, the build, the lock file and the bundles of that run are
under `tmp/live_view_main/`, so your normal setup does not change. The lock file there keeps the commit of the first
run. To take a newer one, run `GIZZARD_LIVE_VIEW=main devenv shell -- mix deps.update phoenix_live_view`.

## Repeat a property test

The property test in `test/browser/probe.spec.ts` picks a new seed on each run. A failure prints it. To run the
same sequence again, set `GIZZARD_SEED` to that number.
