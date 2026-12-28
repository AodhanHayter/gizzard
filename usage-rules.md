# Gizzard: SolidJS 2 islands in Phoenix LiveView

An island is a Solid component in `assets/solid/`, declared in Elixir with `use Gizzard`. The declaration is the
source of truth: it types the component, checks the call site, and is the list of what may leave the server.

## When not to use an island

Use HEEx for what the server can do: static content, `<.form>`, lists that only display, `JS` commands. Use an
island for state that must live in the browser: optimistic updates, drag and drop, charts, canvas, JS libraries.

## Solid 2 is not React, and not Solid 1

Props are read, never destructured. This reads once and never updates:

<!-- code: test/support/solid_rules.mjs#destructure_wrong -->
```js
const { name: first } = props;
```
<!-- /code -->

Read the prop where it is used:

<!-- code: test/support/solid_rules.mjs#destructure_right -->
```js
const greeting = createMemo(() => `Hello, ${props.name}`);
```
<!-- /code -->

`createEffect` takes two functions, a compute that tracks and an apply that acts. One function is an error:

<!-- code: test/support/solid_rules.mjs#effect_wrong -->
```js
createEffect(() => {
  console.log(count());
});
```
<!-- /code -->

<!-- code: test/support/solid_rules.mjs#effect_right -->
```js
createEffect(
  () => count(),
  (value) => {
    seen.push(value);
  },
);
```
<!-- /code -->

A write is read only after the next flush:

<!-- code: test/support/solid_rules.mjs#lag -->
```js
const [count, setCount] = createSignal(0);
setCount(1);
const before = count(); // still 0
flush();
const after = count(); // 1
```
<!-- /code -->

A store is written through its draft:

<!-- code: test/support/solid_rules.mjs#store -->
```js
const [store, setStore] = createStore({ user: { name: "A" } });
setStore((draft) => {
  draft.user.name = "B";
});
```
<!-- /code -->

Stores come from `solid-js`, DOM APIs from `@solidjs/web`; `solid-js/store` and `solid-js/web` do not exist. Gone:
`createResource` (async `createMemo` under `<Loading>`), `onMount` (`onSettled`), `Suspense` (`Loading`),
`ErrorBoundary` (`Errored`), `Index` (`<For keyed={false}>`), `batch`, `mergeProps` (`merge`), `splitProps`
(`omit`). Do not write signals in a component's body or in a computation. Render lists with `<For>`.

## Declare and write

<!-- code: examples/demo/lib/demo_web/islands.ex#cart -->
```elixir
@doc "The shopping cart. Renders assets/solid/Cart.tsx."
attr :items, {:list, {LineItem, [:id, :name, :qty, :price]}}, required: true
attr :currency, :string, values: ~w(EUR USD), default: "EUR"
event :remove, %{id: :string}
event :set_qty, %{id: :string, qty: :integer}, reply: %{qty: :integer}
push :highlight, %{id: :string}
solid :cart
```
<!-- /code -->

`mix gizzard.gen.island name attr:type ...` writes a declaration and its component. Name props, events and slots in
lowercase with underscores. Never edit `assets/solid/gizzard.gen.ts`: `mix compile` writes it, commit it.
An event is a prop `on_<name>` that returns a promise. Show a change before the server answers with `action` and
`createOptimisticStore(() => [...props.items], [])`, whose change is undone if the promise rejects.
Change the assign or the stream in the same `handle_event/3` that replies, not only through a broadcast, or the old
value shows for a moment.

## Security

- **Only declared fields leave the server.** Declare the fields of a struct; do not widen a type to `:map` to make
  an error go away.
- **Event payloads and form params are untrusted.** They arrive with string keys, as the browser sent them. Match
  and guard them, cast them with a changeset or an Ash action, and authorise the user.
- Send data to an island with `reply_<island>` and `push_<island>`, not with `push_event/3` or `{:reply, map, socket}`,
  which check nothing.
- Strip `<solid-island>` from HTML that a user supplies: server rendering renders every one that it finds.
- An error that a component throws during server rendering is logged as written: put no user data in it.

<!-- code: examples/demo/lib/demo_web/live/shop_live.ex#guard -->
```elixir
# The payload is untrusted: match and guard what you take.
def handle_event("set_qty", %{"id" => id, "qty" => qty}, socket)
    when is_binary(id) and is_integer(qty) and qty > 0 do
  socket
  |> update(:items, &set_qty(&1, id, qty))
  |> reply_cart(:set_qty, %{qty: qty})
end
```
<!-- /code -->

## Rules

- Pass props by name. `{@props}` or `{assigns}` sends every prop again on each change.
- Compute a derived list in an assign, not in the template.
- Keep an island that pushes events, listens for pushes or holds a stream out of a `phx-change` form.
- In a LiveComponent, add `phx-target={@myself}`.
- Do not use `phx-disable-with` on an element inside an island.

## Find your way around an application

`mix gizzard.list --json` and `Gizzard.Info.islands/1` give every island with its props, events, pushes, slots,
declaration and component file. Read them before you search the source:

<!-- code: examples/demo/test/demo_web/islands_test.exs#introspection -->
```elixir
# Every island of the application, as `mix gizzard.list --json` prints them.
cart = Enum.find(Gizzard.Info.islands(:demo), &(&1.name == :cart))

# Where it is declared, and the file of its component.
assert cart.file == "lib/demo_web/islands.ex"
assert cart.component == "assets/solid/Cart.tsx"

# What the component gets and what it can send.
assert Enum.map(cart.props, & &1.name) == [:items, :currency]
assert Enum.map(cart.events, & &1.name) == [:remove, :set_qty]
assert Enum.map(cart.pushes, & &1.name) == [:highlight]
```
<!-- /code -->

`mix gizzard.doctor --format json` checks the setup, one fix per failure. Every error starts with a `GZ` code.
