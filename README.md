# Gizzard

Gizzard is an Elixir library that puts [SolidJS](https://www.solidjs.com) 2 components, called islands, inside
[Phoenix LiveView](https://hexdocs.pm/phoenix_live_view) pages. The server owns the data, LiveView sends the
changes, and Solid updates only the parts of the DOM that changed.

> **Pre-release. Do not use it in an application.** Islands can be declared, encoded, type-checked and tested,
> and they can talk to their LiveView. There are no streams, slots, forms, uploads, production server
> rendering, installer or Hex package yet.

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

A push is not held back by a locked form, so it can arrive before the props that it talks about. Keep an island
that listens for pushes out of a `phx-change` form.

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

In the assets, add the `gizzard()` plugin of `gizzard/vite`, and in `app.js`:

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

Every error and warning has a code, listed in [docs/codes.md](docs/codes.md).

The design is in [docs/design/core.md](docs/design/core.md). What the code does differently, what no test
covers and what is still at risk are in the notes of [phase 1](docs/design/phase-1-notes.md),
[phase 2](docs/design/phase-2-notes.md) and
[phase 3](docs/design/phase-3-notes.md).

## Run all the tests

You need [devenv](https://devenv.sh), which supplies Elixir, and Node 24 or later on your `PATH`, which it does
not supply. Port 4747 must be free.

```sh
devenv shell -- mix test.all
```

From a clean checkout, that command:

1. fetches the Elixir dependencies;
2. installs the npm packages, which some Elixir tests use to type-check generated files;
3. runs the Elixir tests;
4. installs the Chromium, Firefox and WebKit builds that Playwright drives;
5. compiles the JavaScript package to `priv/static/`, runs `npm run lint` (oxlint, which also type-checks) and
   `npm run fmt:check` (oxfmt), builds the test application and runs the browser suite against it in the three
   browsers.

## Run one part

| Command (inside `devenv shell`) | What it does |
|---|---|
| `mix test` | The Elixir tests. Run `npm ci` first |
| `mix test.browser` | Steps 2, 4 and 5 |
| `npm run lint` | Lint and type-check every TypeScript file |
| `npm run fmt` | Format every TypeScript and JavaScript file |
| `npx playwright test hydrate` | One browser spec. Run `npm run build` and `npm run build:test-app` first |

The property test in `test/browser/probe.spec.ts` picks a new seed on each run. A failure prints it. To run the
same sequence again, set `GIZZARD_SEED` to that number.
