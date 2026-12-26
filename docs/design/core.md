# Gizzard core design

> **Status: revised after phase 0.** Five throwaway spikes tested the mechanisms that this design rests on, and the text below describes what they support. **Verified in Chromium 151:** one attribute per prop (spike A), the stream mirror with a lock-aware observer (B), slots through `<.portal>` (C), and server rendering in a plug with awaited chunks (D). **Verified with the Elixir 1.20.5 compiler:** the macros and the native diagnostics (E). **Not verified:** Firefox and Safari, the parts running together as one runtime, forms and uploads, Ash on current versions, the Vite adapter and a Node pool. Section 11 gives each verdict and links to its record. The Rationale lists what is still assumed.
>
> **Built so far: phases 1 to 4.** Where the code differs from this document, the phase notes are right: [phase 1](phase-1-notes.md), [phase 2](phase-2-notes.md), [phase 3](phase-3-notes.md), [phase 4](phase-4-notes.md). Notable differences: slot portals target the slot node's current parent and derived ids are `gz:<id>:<name>` (phase 4); push and reply payloads are strict, and a refused `Link` renders without an address (phase 3); error messages never quote a string's content (phase 2).
>
> This is the merged result of a two-candidate design arena. The base is candidate 1. Grafts from candidate 2 and fixes from the independent judge are marked **[graft]**. The record, including the judge's dissent on the choice of base, is in [README.md](README.md).

Gizzard embeds SolidJS 2 components ("islands") in Phoenix LiveView.

**The idea the whole design rests on.** LiveView already has a differ, a list protocol, DOM it can own inside foreign subtrees, and a form engine. The four existing libraries rebuild each of these in JSON next to LiveView, and most of their bugs live in the rebuilt parts. Gizzard hands each job back:

| Job | Existing libraries | Gizzard |
|---|---|---|
| Send only changed props | JSON Patch in one attribute, plus flags | One `data-p-*` attribute per prop. LiveView diffs attributes |
| Lists the server does not keep | Patch operations read from private `LiveStream` fields | A real `phx-update="stream"` container that the island mirrors |
| Slots | Base64 HTML and `innerHTML` | `<.portal>` into the island. LiveView keeps patching it |
| Forms and uploads | A client copy of the form engine | A real LiveView `<form>`. Solid renders the fields |
| Server rendering | A call inside the component, plus a `socket` prop | A Plug that fills islands in the finished HTML |

What remains for Gizzard is the declaration, the encoder, the island runtime and the tooling.

**Evidence labels.** `[RUN]`: executed by the research. `[RUN: spike X]`: executed in phase 0, spikes A to E. The browser spikes ran in Chromium 151. `[SRC]`: read in pinned source, by the research or for this document (LiveView 1.2.18). `NEEDS SPIKE`: assumed.

**Citations.** `SYN` = `docs/research/README.md`, `HYD` = `experiments/hydration.md`, `LSJ`, `EL`, `CL`, `LV-V`, `LV-R`, `LV-S` = the `live_solidjs`, `elixir-landscape`, `client-landscape`, `live_vue`, `live_react`, `live_svelte` reports. `lv:` = `phoenix_live_view` 1.2.18, with JS files under `assets/js/phoenix_live_view/`.

---

## 1. The experience

### 1.1 Declare

`attr`, `slot` and `def` work as they do in any function component. Gizzard widens the types `attr` accepts and adds three words: `event` (browser to server), `push` (server to browser) and `solid` (the component itself).

```elixir
# lib/my_app_web/islands.ex
defmodule MyAppWeb.Islands do
  use Gizzard

  alias MyApp.Shop.LineItem

  @doc "The shopping cart. Renders assets/solid/Cart.tsx."
  attr :items, {:list, {LineItem, [:id, :name, :qty, :subtotal]}}, required: true
  attr :currency, :string, values: ~w(EUR USD), default: "EUR"
  attr :activity, {:stream, %{id: :string, text: :string}}, required: true
  event :remove, %{id: :string}
  event :set_qty, %{id: :string, qty: :integer}, reply: %{qty: :integer}
  push :highlight, %{id: :string}
  slot :footer
  solid :cart

  @doc "Checkout form. Renders assets/solid/OrderForm.tsx."
  attr :form, {:form, %{email: :string, lines: {:list, %{name: :string, qty: :integer}}}},
    required: true
  solid :order_form
end
```

`{LineItem, [...]}` names the fields that may leave the server. It reads like an Ash `load` or an Ecto `select`, and it is the allow-list.

### 1.2 Write the Solid component

```tsx
// assets/solid/Cart.tsx
import { For, action, createOptimisticStore, createSignal } from "solid-js";
import { useServerEvent } from "gizzard";
import type { CartProps, CartPushes } from "./gizzard.gen";

export default function Cart(props: CartProps) {
  const [items, setItems] = createOptimisticStore(() => props.items, []);
  const [lit, setLit] = createSignal<string>();
  const [failed, setFailed] = createSignal(false);

  useServerEvent<CartPushes>("highlight", ({ id }) => setLit(id));

  const remove = action(function* (id: string) {
    setItems((draft) => {
      draft.splice(draft.findIndex((item) => item.id === id), 1);
    });
    yield props.on_remove({ id }); // rejects when offline: the row comes back
  });

  return (
    <section>
      <For each={items}>
        {(item) => (
          <div class={{ lit: lit() === item.id }}>
            {item.name} × {item.qty} = {item.subtotal} {props.currency}
            <button onClick={() => remove(item.id).catch(() => setFailed(true))}>Remove</button>
          </div>
        )}
      </For>
      <p hidden={!failed()}>Could not remove the item.</p>
      <ul>
        <For each={props.activity}>{(line) => <li>{line.text}</li>}</For>
      </ul>
      {props.footer}
    </section>
  );
}
```

The optimistic row comes back if the push rejects. Solid does this; Gizzard adds nothing (`CL §2.8`, `CL §8` item 2 `[RUN]`). Inside a locked `phx-change` form the order can differ (section 5.6).

### 1.3 Use it from HEEx

```elixir
defmodule MyAppWeb.CartLive do
  use MyAppWeb, :live_view
  import MyAppWeb.Islands
  alias MyApp.Shop

  def render(assigns) do
    ~H"""
    <.cart items={@items} activity={@streams.activity} on_remove="remove_item" on_set_qty="set_qty">
      <:footer><.link navigate={~p"/checkout"}>Check out</.link></:footer>
    </.cart>
    """
  end

  def mount(_params, _session, socket) do
    {:ok, socket |> assign(items: load_items(socket)) |> stream(:activity, [])}
  end

  def handle_event("remove_item", %{"id" => id}, socket) do
    Shop.remove_item!(id, actor: socket.assigns.current_user)
    entry = %{id: Ash.UUID.generate(), text: "Removed an item"}
    {:noreply, socket |> assign(items: load_items(socket)) |> stream_insert(:activity, entry, at: 0)}
  end

  def handle_event("set_qty", %{"id" => id, "qty" => qty}, socket) do
    item = Shop.set_qty!(id, qty, actor: socket.assigns.current_user)
    socket |> assign(items: load_items(socket)) |> reply_cart(:set_qty, %{qty: item.qty})
  end

  def handle_info({:restocked, id}, socket) do
    {:noreply, push_cart(socket, "cart", :highlight, %{id: id})}
  end

  defp load_items(socket) do
    Shop.list_items!(actor: socket.assigns.current_user, load: [:subtotal])
  end
end
```

There is no `socket={@socket}`, no component name in a string, no encoder to derive, and no hook to register. `on_remove="remove_item"` reads like `phx-click="remove_item"`. In a LiveComponent, add `phx-target={@myself}`.

`push_cart/4` and `reply_cart/3` are generated. Their guards let the Elixir 1.20 type checker see mistakes, also with several clauses (`[RUN: spike E]` for `push_*`; `reply_*` was not run).

### 1.4 A form, with AshPhoenix

```elixir
def mount(_params, _session, socket) do
  form = AshPhoenix.Form.for_create(MyApp.Shop.Order, :create, forms: [auto?: true])
  {:ok, assign(socket, form: to_form(form))}
end

def render(assigns) do
  ~H|<.order_form form={@form} phx-change="validate" phx-submit="save" />|
end

def handle_event("validate", %{"form" => params}, socket) do
  {:noreply, assign(socket, form: to_form(AshPhoenix.Form.validate(socket.assigns.form.source, params)))}
end
```

```tsx
// assets/solid/OrderForm.tsx
import { For } from "solid-js";
import { createForm } from "gizzard";
import type { OrderFormProps } from "./gizzard.gen";

export default function OrderForm(props: OrderFormProps) {
  const form = createForm(() => props.form);
  const email = form.field("email");
  const lines = form.list("lines");
  return (
    <div>
      <label for={email.id}>Email</label>
      <input type="email" {...email.input()} />
      <p id={email.errorId}>{email.errors().join(", ")}</p>
      <For each={lines.rows()}>
        {(line) => (
          <div>
            <input {...line.field("name").input()} />
            <input type="number" {...line.field("qty").input()} />
            <button type="button" onClick={() => line.remove()}>Remove</button>
          </div>
        )}
      </For>
      <button type="button" onClick={() => lines.add()}>Add line</button>
      <button {...form.submit()}>Order</button>
    </div>
  );
}
```

The handler is what a HEEx form would use. An Ecto changeset works the same: `to_form(changeset)`.

### 1.5 The generated TypeScript

One file, written by `mix compile` in dev and committed:

```ts
// assets/solid/gizzard.gen.ts
// Generated by Gizzard from MyAppWeb.Islands. Do not edit.
import type { JSX } from "@solidjs/web";
import { defineIslands, type Island, type LiveForm, type StreamRow } from "gizzard";

/** The shopping cart. Renders assets/solid/Cart.tsx. */
export interface CartProps {
  readonly items: ReadonlyArray<{
    readonly id: string;
    readonly name: string;
    readonly qty: number;
    readonly subtotal: string; // Decimal
  }>;
  readonly currency: "EUR" | "USD";
  readonly activity: ReadonlyArray<StreamRow<{ readonly id: string; readonly text: string }>>;
  readonly on_remove: (payload: { id: string }) => Promise<void>;
  readonly on_set_qty: (payload: { id: string; qty: number }) => Promise<{ qty: number }>;
  readonly footer?: JSX.Element;
}
export interface CartPushes {
  highlight: { id: string };
}
export interface OrderFormProps {
  readonly form: LiveForm<{ email: string; lines: { name: string; qty: number }[] }>;
}

export const { hooks, ready, render } = defineIslands({
  cart: { load: () => import("./Cart") } satisfies Island<CartProps>,
  order_form: { load: () => import("./OrderForm") } satisfies Island<OrderFormProps>,
});
```

`satisfies Island<CartProps>` makes `tsc` check `Cart.tsx` against the declaration even if its author never wrote `CartProps`.

Names cross unchanged (`on_set_qty`, not `onSetQty`), so one search finds a prop on both sides. They must be lowercase, because the browser lowercases attribute names: `firstName` arrives as `firstname` (`[RUN: spike A]`). Gizzard refuses other names at compile time.

### 1.6 Setup, once

```ts
// assets/js/app.ts: the three marked lines are all that Gizzard needs
import { hooks as islands, ready } from "../solid/gizzard.gen"; // (1)

const liveSocket = new LiveSocket("/live", Socket, {
  params: { _csrf_token: csrfToken },
  hooks: { ...colocatedHooks, ...islands }, // (2)
});
await ready; // (3) hydrate server-rendered islands first; never rejects
liveSocket.connect();
```

Server rendering is one line in the router: `plug Gizzard.SSR`.

### 1.7 When it goes wrong

Every message says what was received, what was expected, and what to do. "Native" means LiveView, Elixir or TypeScript prints it because Gizzard emitted real `attr`s, functions and types. The native LiveView and Elixir texts below are the compiler's own output from spike E, on Elixir 1.20.5 and LiveView 1.2.18, so their paths are the spike's test files.

**Misspelt prop** (native, at compile time). Two warnings, in either order:

```text
    warning: undefined attribute "itms" for component MyAppWeb.Islands.cart/1
    │
  7 │     <.cart itms={@items} on_remove="remove_item" />
    │     ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
    │
    └─ callsites/misspelt_prop.ex:7: (file)

    warning: missing required attribute "items" for component MyAppWeb.Islands.cart/1
```

Every native HEEx warning shows its source line and location in this way. The other examples give the first line only.

**Wrong literal prop type** (native, at compile time):

```text
    warning: attribute "items" in component MyAppWeb.Islands.cart/1 must be a :list, got: "none"
    warning: attribute "currency" in component MyAppWeb.Islands.cart/1 must be one of ["EUR", "USD"], got: "GBP"
```

**Wrong computed prop type** (Gizzard, at render). HEEx cannot see types of expressions (`EL §1.1` E3 `[RUN]`), so the encoder checks them:

```text
** (Gizzard.EncodeError) <.cart id="cart"> cannot send prop `items`.

  at:       items[0].qty
  expected: :integer
  got:      "2"

The type is declared at lib/my_app_web/islands.ex:8.
```

**Unknown component** (native Elixir for the function, Gizzard for the file). The native error also points at the `end` of the calling function (`broken/undefined_component/case.ex:5:1: MyAppWeb.Crat.render/1`), not at the tag:

```text
    error: undefined function crat/1 (expected MyAppWeb.Crat to define such a function or for it to be imported, but none are available)

warning: solid :cart has no Solid component. Looked for assets/solid/Cart.tsx.
Create it with `mix gizzard.gen.island cart`, or name another file: `solid :cart, from: "shop/Cart.tsx"`.
  lib/my_app_web/islands.ex:15: MyAppWeb.Islands (module)
```

**Unhandled event.** An event that the call site does not wire is a native compile warning, because `event` emits a required attribute:

```text
    warning: missing required attribute "on_remove" for component MyAppWeb.Islands.cart/1
```

An event that is wired to a name nobody handles behaves as `phx-click` does. The LiveView crashes with a `FunctionClauseError` in `handle_event/3`, and `emit/3` (section 9.6) shows it in a test. An event the declaration does not know fails in `tsc`:

```text
assets/solid/Cart.tsx(18,17): error TS2551: Property 'on_remov' does not exist on type 'CartProps'. Did you mean 'on_remove'?
```

**Wrong push payload** (native, from the 1.20 checker). The expected types are numbered, one per `push`. A payload held in a variable also warns, and the message adds where the variable got its type. An unknown push name gives the same warning with `-:highlihgt-` marked. The compiler ends with the type of `socket` and the location, left out here:

```text
    warning: incompatible types given to MyAppWeb.Islands.push_cart/4:

        MyAppWeb.Islands.push_cart(socket, "cart", :highlight, %{id: 1})

    given types:

        dynamic(), binary(), :highlight, -%{id: integer()}-

    but expected one of:

        #1
        term(), binary(), :highlight, %{..., id: binary()}

        #2
        term(), binary(), :rename, %{..., id: binary(), item: %{..., name: binary(), qty: integer()}}
```

**Unencodable struct.** Declared without a field list, at compile time:

```text
** (CompileError) lib/my_app_web/islands.ex:8: attr :user has type MyApp.Accounts.User, which does not say
which fields may be sent to the browser. List them:

    attr :user, {MyApp.Accounts.User, [:id, :name]}

Only Ash resources can be used bare, because they mark their public attributes.
```

Hidden inside an untyped value, at render:

```text
** (Gizzard.EncodeError) <.report id="report"> cannot send prop `data`.

  at:  data.owner
  got: a %MyApp.Accounts.User{} struct inside a value typed :map

Structs cross to the browser only when the declaration names their fields:

    attr :data, %{owner: {MyApp.Accounts.User, [:id, :name]}}
```

The message prints the struct's module and never its contents, which may be secret.

**Mistakes that stay silent at compile time.** The silence was run in spike E. The second column follows from the design, and only its last row was run:

| Mistake | What happens instead |
|---|---|
| An extra key in a push payload. Map patterns are open | `to_plain!/3` sends only the declared fields |
| A push payload whose type the checker does not know: `String.length(name)`, `socket.assigns.count`, event params | The guard refuses it when the push runs |
| A missing required prop or event when the call has a spread, `{@props}`. LiveView documents this | The encoder gets `nil` and raises, because `nil` does not match a required type. A missing event is not reported |
| A literal plain map given to a `{Mod, fields}` prop | `Gizzard.EncodeError` at render |

A wrong type inside a payload with several fields does warn, but nothing marks the wrong field.

---

## 2. The source of truth

**The Elixir declaration module is the only source.** TypeScript is generated from it. The `.tsx` file is an implementation that `tsc` checks against the generated types.

Why Elixir and not `.tsx`:

1. **Security.** The declaration is the allow-list for what leaves the server. It must exist where the data is, and it must not depend on a client file.
2. **Checks at the call site.** `attr` gives HEEx warnings only if it exists when Elixir compiles. Deriving it from TypeScript would put Node inside `mix compile`.
3. **Types already live there.** Ash resources and Ecto schemas can supply field types. TypeScript cannot supply `Decimal` or `ForbiddenField`.

### 2.1 What is generated, and when

| Artefact | From | When |
|---|---|---|
| `attr`, `slot`, `def cart/1` with its HEEx template | `solid :cart` | Elixir compile |
| `push_cart/4`, `reply_cart/3` with guards | `push`, `event ... reply:` | Elixir compile |
| `__gizzard__/0`, returning `[%Gizzard.Island{}]` | the whole module | Elixir compile |
| `assets/solid/gizzard.gen.ts` | `__gizzard__/0` of every module in the app | `:gizzard` Mix compiler, after `:elixir`, in dev |
| Client bundle and server bundle | `gizzard.gen.ts` | Vite. The same file is the entry for both |

The Mix compiler uses `Mix.Task.Compiler.after_compiler(:elixir, ...)`, as LiveView does for its own manifests (`lv:lib/mix/tasks/compile/phoenix_live_view.ex`). It writes only when the content changes, so Vite does not reload needlessly.

### 2.2 How `solid` works

`solid :cart` reads the accumulated declaration and defines `cart/1` from a HEEx template that it builds. One attribute per prop, written out statically, is what lets LiveView diff each prop alone:

```elixir
def cart(assigns) do
  ~H"""
  <div id={"#{@id}-activity"} data-rows="activity" phx-update="stream" phx-hook="GizzardRows" hidden>
    <i :for={{dom_id, row} <- assigns[:activity]} id={dom_id} data-row={"#{Wire.encode!(row, ...)}"}></i>
  </div>
  <solid-island id={@id} class={@class} phx-hook="Gizzard" phx-update="ignore" phx-target={assigns[:"phx-target"]}
    data-name="cart" data-class={@class} data-target={assigns[:"phx-target"]}
    data-p-items={"#{Wire.encode!(assigns[:items], ...)}"} data-p-currency={"#{Wire.encode!(assigns[:currency], ...)}"}
    data-e-remove={assigns[:on_remove]} data-e-set_qty={assigns[:on_set_qty]}
    data-s-footer={@footer != []}><div data-root></div></solid-island>
  <.portal :if={@footer != []} id={"#{@id}-footer"} target={"[id='#{@id}']"}>{render_slot(@footer)}</.portal>
  """
end
```

- Each interpolated attribute compiles to its own dynamic part (`lv:tag_engine/compiler.ex`, `handle_tag_expr_attrs`; `lv:html_engine.ex:124-150` `[SRC]`), and the engine skips a part whose assigns did not change. Changing one prop ran `Wire.encode!` once and sent that attribute alone (`[RUN: spike A]`). Section 5.2 lists the two exceptions.
- Props and events are read with `assigns[:name]`, not `@name`. An attr with neither `required` nor `default` has no key in `assigns`, and LiveView refuses a generated `default: nil` beside `values:` (`[RUN: spike E]`).
- `Gizzard.attr/3` lowers rich types to native ones, because LiveView rejects unknown types (`EL §2.1`): `{:list, t}` to `:list`, a shape to `:map`, `{Mod, fields}` to `:map`, `{:nullable, t}` to `:any` (`[RUN: spike E]`).
  - `{Mod, fields}` does not become `Mod`. For a required struct LiveView puts a pattern in the function head, so a wrong value would raise `FunctionClauseError` before `Gizzard.EncodeError` can explain it. Cost: a literal plain map no longer warns.
  - `{:nullable, t}` does not become `t`, because a correct `note={nil}` would then warn.
- `solid` reads the declaration when the module body runs, not when the macro expands. Otherwise types held in module attributes, such as `@line_item`, are lost.
- `push_*` has no catch-all clause. With one, the type checks would go silent (inferred, not run).
- The quoted `def` must resolve to LiveView's `def`, not `Kernel`'s, so the module that defines `solid` needs `use Phoenix.Component` itself (`[RUN: spike E]`).
- An `@on_definition` callback clears the accumulated types, so ordinary function components may sit in the same module and keep their own warnings (`[RUN: spike E]`).

### 2.3 How the two sides stay in sync

| Drift | Caught by |
|---|---|
| Declaration changed, `gizzard.gen.ts` not regenerated | The Mix compiler. Outside dev it writes nothing and warns `assets/solid/gizzard.gen.ts is stale. Run mix gizzard.types and commit it.` |
| `.tsx` disagrees with the declaration | `tsc --noEmit`, through `satisfies Island<CartProps>` |
| `.tsx` renamed or missing | A compile warning. The path is an `@external_resource`, so creating the file recompiles the module |
| Call site disagrees with the declaration | HEEx attribute checks |

CI is `mix compile --warnings-as-errors && mix test && npm --prefix assets exec tsc -- --noEmit`. The Gizzard compiler honours `--warnings-as-errors` itself.

---

## 3. Public API

**Core** ships in the first release. **Later** is a layer that the core does not need to know about.

### 3.1 Elixir

| API | Contract | Status |
|---|---|---|
| `use Gizzard` | `use Phoenix.Component`, with Gizzard's `attr`, plus `event`, `push`, `solid` | core |
| `attr name, type, opts` | As `Phoenix.Component.attr/3`, with the types in 3.2 and `key:` for the list identity field (default `:id`). Prop, event and slot names must be lowercase | core |
| `slot name, opts` | `Phoenix.Component.slot/2`, unchanged. The default slot is `:inner_block` and arrives as `props.children` | core |
| `event name, shape, opts` | Adds the required attribute `on_<name>`, whose value is an event name. `reply: shape` types the reply. `required: false` makes it optional | core |
| `push name, shape` | Adds a clause to `push_<island>/4` | core |
| `solid name, opts` | Defines the component. `from:` overrides the file, `ssr: false` opts out of server rendering | core |
| `push_<island>(socket, id, name, payload)` | Generated. Encodes, then sends to the one island with that DOM id. Returns the socket | core |
| `reply_<island>(socket, event, payload)` | Generated. Returns `{:reply, encoded, socket}` | core |
| `Gizzard.Type` | Behaviour for custom scalars: `encode/1` and `typescript/0`. Example: a money type | core |
| `Gizzard.SSR` | Plug. Fills islands in HTML responses. Option: `nonce:`, the conn assign that holds the CSP nonce. Needs `lazy_html`, which Gizzard depends on itself | core |
| `Gizzard.SSR.Adapter` | Behaviour: `child_spec/1`, `render/2` | core |
| `Gizzard.SSR.Vite`, `Gizzard.SSR.Node` | Dev and production adapters | core |
| `Gizzard.Info.islands(app)` | Every declaration, as plain structs | core |
| `Gizzard.Test` | Section 9.6 | core |
| `Gizzard.EncodeError` | The exception shown in 1.7 | core |
| `Gizzard.Test.Browser` | Playwright helpers | later |
| `Gizzard.SSR.QuickBEAM` | SSR with no Node process | later |

Attributes every island accepts: `id` (default: the island's name), `class`, `ssr`, `phx-target`. An island with a `:form` or `:upload` attr also requires `phx-change` and `phx-submit`.

### 3.2 Types

| Declared | Accepts | TypeScript |
|---|---|---|
| `:string` `:boolean` `:integer` `:float` `:atom` | that scalar | `string`, `boolean`, `number`, `number`, `string` |
| any of these with `values:` | one of them | a literal union |
| `Date`, `Time`, `DateTime`, `NaiveDateTime`, `Decimal`, `URI` | that struct | `string` |
| `%{field: type}` | a map or struct. Only these fields are sent | an object |
| `{Mod, [:a, :b, rel: [:c]]}` | a struct of `Mod`. Only these fields are sent | an object, with types read from Ecto or Ash |
| `Mod`, an Ash resource | its public attributes | an object |
| `{:list, t}`, `{:map, t}`, `{:nullable, t}` | | `ReadonlyArray<T>`, `Record<string, T>`, `T \| null` |
| `{:stream, t}` | `@streams.x` | `ReadonlyArray<StreamRow<T>>` |
| `{:async, t}` | `%AsyncResult{}` | `Async<T>` |
| `{:form, %{...}}` | `%Phoenix.HTML.Form{}` | `LiveForm<T>` |
| `{:page, t}` | an Ash page | `Page<T>` |
| `:upload` | `@uploads.x` | `Upload` |
| `Phoenix.LiveView.JS` | a `%JS{}` command | `() => void` |
| `:map`, `:list`, `:any` | plain JSON values. Structs raise | `Record<string, unknown>`, `unknown[]`, `unknown` |
| a module implementing `Gizzard.Type` | what it says | what it says |

An attribute with neither `required` nor `default` is `T | null`. It is always `null` and never `undefined`, so a rejoin cannot change its meaning (the `LV-S §5.7` bug). A call site that passes `nil` explicitly needs `{:nullable, t}`, because LiveView warns when a typed attr gets a literal `nil`.

### 3.3 Mix tasks and configuration

| Task | Contract | Status |
|---|---|---|
| `mix gizzard.install` | Igniter installer. A second run changes nothing | core |
| `mix gizzard.gen.island NAME [attr:type ...]` | Adds a declaration and a `.tsx` file that uses it | core |
| `mix gizzard.types` | Writes `gizzard.gen.ts` | core |
| `mix gizzard.doctor` | One line per check, one fix per failure, non-zero exit | core |
| `mix gizzard.list [--json]` | Prints `Gizzard.Info.islands/1` | core |
| `mix compile.gizzard` | The Mix compiler, added to `compilers:` | core |

| Config key | Meaning | Default |
|---|---|---|
| `config :gizzard, :ssr` | Adapter module, or `{module, opts}`. With `nil`, the plug does nothing | `nil` |
| `config :gizzard, :translate_error` | `{module, function}` for form errors. The installer points it at `CoreComponents.translate_error/1`, which every Phoenix app has | interpolation only |

There is no key for paths, diffing, debug logging or default SSR per island.

### 3.4 JavaScript, package `gizzard`

| Export | Contract | Status |
|---|---|---|
| `defineIslands(registry)` | Returns `{ hooks, ready, render }`. Only the generated file calls it | core |
| `useLive()` | `{ el, connected(), generation(), pushEvent, pushEventTo, js, navigate, patch }`. **[graft]** `generation()` changes when the server side is new (rejoin after a crash), so an island can drop local state that no longer matches the server. for the current island. Throws outside one | core |
| `useServerEvent<Pushes>(name, fn)` | Subscribes to a declared `push`, and unsubscribes on cleanup | core |
| `Link` | `<Link href \| patch \| navigate replace>`. LiveView's own link attributes on an `<a>` | core |
| `createForm(() => props.form)` | Fields, lists, errors, submit. Section 7.5 | core |
| `createUpload(() => props.photos)` | Entries, errors, `pick()`, `add(files)`, `dropTarget()` | core |
| Types `Island`, `StreamRow`, `Async`, `LiveForm`, `Page`, `Upload` | Used by the generated file | core |
| `useUnsavedGuard(() => dirty())` | Cancels `phx:before-navigate` | later |

`gizzard/vite` exports one plugin, `gizzard(solid)`, with **no options**. The application gives it the plugin of `@solidjs/vite-plugin`, which a package in `deps/` cannot import. It applies that plugin with `ssr: true`, dedupes `solid-js`, bundles dependencies into the server build, and serves dev SSR. There is no stylesheet.

`gizzard` resolves to a server build under the `node` export condition. There `useLive` is inert and `defineIslands` returns a working `render`. The server build reports a rendered outer error fallback as a failure, and it needs Vite's client manifest, without which Solid's `lazy` throws (section 8). `solid-js` and `@solidjs/web` are peer dependencies. The Hex package ships compiled JS with `.d.ts` files, because raw source broke users' `tsc` and Node's loader (`LSJ §5`).

---

## 4. Modules and state ownership

### 4.1 Modules

| Module | Responsibility | State it owns | Who may call it |
|---|---|---|---|
| `Gizzard` | The four macros | Accumulators while compiling | User declaration modules |
| `Gizzard.Island` | The declaration struct | none | Everything below |
| `Gizzard.Template` | Declaration to HEEx source | none | `Gizzard` |
| `Gizzard.Wire` | Value and type to JSON. The only encoder | none | Templates, `push_*`, `reply_*` |
| `Gizzard.Wire.Ash`, `.Form` | Ash values; `FormData` walk | none | `Gizzard.Wire` |
| `Gizzard.TypeScript` | Declarations to `gizzard.gen.ts` | The generated file | `compile.gizzard`, `gizzard.types` |
| `Gizzard.SSR` | Find islands in HTML, call the adapter, splice the result | none | The user's router |
| `Gizzard.SSR.Node` / `.Vite` | Run the server bundle | Node pool, restart backoff / none | `Gizzard.SSR` |
| `Gizzard.Info`, `Gizzard.Test` | Introspection, test helpers | none | Users, agents, tests |
| JS `island.ts` | One island: start, sync, stop, place slots, watch stream holders | The Solid root, the store, last-seen raw attributes, which slots are present | `element.ts`, `hooks.ts` |
| JS `element.ts` | `<solid-island>` and `<gz-slot>` lifecycle | One flag: the hydration pass is open | The browser |
| JS `hooks.ts` | `Gizzard` and `GizzardRows` hooks | none | LiveView |
| JS `form.ts`, `upload.ts` | Form and upload primitives | Form drafts | User components |
| JS `server.ts` | `render(batch)` | none | The adapters |

### 4.2 Who owns each piece of state

| State | Owner | Note |
|---|---|---|
| Prop values | The LiveView's assigns | |
| **Last-sent props** | **LiveView's change tracking** | Gizzard keeps nothing on the server: no process dictionary, no LiveComponent |
| **Payload version** | **Nobody. There is none** | Attributes are state, not deltas. Spike A found no case where a version helps (section 5.3) |
| Island store | `island.ts`, one per host element | Written only by `sync()` |
| Solid root | `island.ts` | Created in the synchronous hydration pass, or in a microtask for a client render. Disposed after `disconnectedCallback` |
| LiveView hook | LiveView | Lends the island `pushEvent`. `island.ts` holds a reference between `mounted` and `destroyed` |
| Component registry | `gizzard.gen.ts` | Generated; both bundles import it |
| SSR runtime | The configured adapter | |
| Stream rows | The hidden `phx-update="stream"` element, owned by LiveView | The store holds a copy that can always be rebuilt |
| Slot DOM | LiveView, through `<.portal>` | Solid places `<gz-slot>`. The runtime moves LiveView's wrapper node in and out of it |
| Form params, errors, validity | The server's form | |
| Text being typed | `createForm`'s draft store | Until the server's value replaces it (section 7.5) |
| The `<form>` element, file inputs, hidden inputs | LiveView | |
| Upload entries and progress | `@uploads` on the server, LiveView's uploader in the browser | |
| Optimistic values | The user's `createOptimisticStore` | |

---

## 5. Wire protocol

### 5.1 Markup

What one `<.cart>` produces:

```html
<div id="cart-activity" data-rows="activity" phx-update="stream" phx-hook="GizzardRows" hidden>
  <i id="activity-9f2" data-row='{"id":"9f2","text":"Removed an item"}'></i>
</div>

<solid-island id="cart" phx-hook="Gizzard" phx-update="ignore" data-name="cart"
  data-p-items='[{"id":"a1","name":"Tea","qty":2,"subtotal":"7.80"}]' data-p-currency='"EUR"'
  data-e-remove="remove_item" data-e-set_qty="set_qty" data-s-footer>
  <div data-root></div>
</solid-island>

<template id="cart-footer" data-phx-portal="[id='cart']">…</template>
```

| Attribute | Content |
|---|---|
| `data-p-<prop>` | The whole prop as JSON. `null` is written as `null` |
| `data-j-<prop>` | An encoded `%JS{}` command. It becomes a function |
| `data-e-<event>` | The LiveView event name that `on_<event>` pushes |
| `data-s-<slot>` | Present when the slot was given |
| `data-target`, `data-class` | Copies of `phx-target` and `class`. LiveView updates only `data-*` on an ignored element (`lv:dom.ts mergeAttrs`; the frozen `class` bug, `LV-S §7.2` `[RUN]`), so the runtime reads the copies |
| `data-schema` | **[graft]** A digest of this island's declaration. The generated registry carries the same digest. On a mismatch the island does not start, and it reports `GZ403`: the browser bundle was built from other declarations, so rebuild the assets |
| `ssr` | Added by `Gizzard.SSR` when it filled the island. It is not `data-ssr`, which the join would strip (`HYD`) |

The holder comes before the host, so its rows exist when the host's `connectedCallback` runs. `data-root` separates Solid's DOM from slot nodes, which LiveView appends to the host.

### 5.2 How an update travels

1. An assign changes. LiveView re-renders only the attributes that read it.
2. The diff carries those attributes. Changing `currency` does not resend `items`: beside a list of 1,000 rows, the frame was 63 bytes (`[RUN: spike A]`, UTF-8 length of the WebSocket frame).
3. LiveView patches `data-*` on the ignored host and leaves its children alone (`lv:dom_patch.ts`, ignored branch), then calls the hook's `updated()`.
4. `sync()` compares each raw attribute with the last raw string, parses the changed ones, writes them all in one store update, and calls `flush()`.

Two call styles send more than the change. They cost bytes and never correctness (`[RUN: spike A]`):

- **A spread resends every prop.** With `{@props}` or `{assigns}`, LiveView turns change tracking off for the whole call. One scalar change sent all 7 props: 698 bytes with 3 rows.
- **A computed prop is resent when its source changes, even if its result is the same.** A change to a row that `Enum.filter(@items, ...)` drops still sent the filtered list. Compute an expensive list in an assign instead, because `assign/3` compares values. Assigning the same rows again, as new terms, sent no frame.

`__changed__` is used only by LiveView, as a yes/no signal. For `items={Enum.filter(@items, & &1.open)}` it holds the wrong old value (`SYN` finding 2). Gizzard never reads it, so it cannot build a wrong patch from it.

### 5.3 Why attributes, and why there is no version

A delta must arrive exactly once and in order. LiveView does not promise that for attributes: while a parent form is locked, two patches become one, and live_svelte's client showed `a b c e` for `a b c d e` (`LV-S §5.3` `[RUN]`; seen again in a browser in spike A). A version number would detect that loss. Sending state removes it: the last value is the right value, however many were skipped.

**The wire has no version, and the evidence is measured.** Spike A ran this wire beside candidate 2's: one attribute that holds a versioned snapshot, assembled from encoded cells kept in an internal LiveComponent. A third wire, a full snapshot with no version, was the control.

| `[RUN: spike A]` | This design | Candidate 2 | Snapshot, no version |
|---|---|---|---|
| Client equal to server in 11 lock, rejoin and crash scenarios | 11 | 11 | 11 |
| Wrong results in 1,200 random strict comparisons and 120 rounds under a lock | 0 | 0 | 0 |
| Frame for one scalar, 1,000-row list beside it | 63 bytes | 110 bytes | 143,721 bytes |
| Frame for one field of one row in that list | 143,458 bytes | 143,504 bytes | 143,717 bytes |
| Frame for one scalar with `{@props}`, 3 rows | 698 bytes | 122 bytes | 809 bytes |
| Encoder runs for one scalar change, 7 props | 1 | 7 | 7 |
| Off-heap binary per LiveView, 1,000 rows | 7 bytes | 73,421 bytes | 7 bytes |

The version number never changed an outcome: the snapshot without one passed every check that candidate 2 passed. Candidate 2 sends less for spreads and unchanged computed props, but it keeps each island's encoded props on the server, 7.3 MB for 100 sessions. The 1,000-row frames are medians of 10. Memory is the median of 500 processes after forced garbage collection. A planted delta wire lost data in all 5 scenarios that only lock the form, so the check can fail.

| Transport | Rejected because |
|---|---|
| One `data-props` with everything | Any change resends all props |
| One `data-props` with only changed props | It is a delta, and is lost under a lock |
| JSON Patch in an attribute | Same, plus the server must keep old props |
| `push_event` | A function component has no socket. It also arrives apart from the DOM patch, and a rejoin would need its own snapshot |

### 5.4 Failure handling

| Failure | What happens |
|---|---|
| An update is skipped or coalesced | The next attribute value is complete. Nothing to repair (`[RUN: spike A]`) |
| Out of order | Not possible within one LiveView: one channel, applied in order |
| A parent `phx-change` form is locked | The island shows no new props or rows until the acknowledgement, then catches up. Streams have a further limit (section 5.5). Slot content is not held back (section 5.7). A lock that the island's own push takes does not hold back its props (`[RUN: spikes A, B, C]`) |
| Disconnect, rejoin, server crash | LiveView re-renders in full. `sync()` applies what differs (`[RUN: spike A]`). Local Solid state stays (`HYD`). `useLive().connected()` tells the component |
| The connected render differs from the dead render | The island hydrated from the dead attributes. `mounted()` calls `sync()`, which applies the rest |
| `sync()` runs twice, or for no reason | A no-op. It is idempotent, so every hook callback may call it |
| Malformed JSON | Cannot come from `Wire`. The island logs the error and keeps its last good value |

**Remaining cost: size.** A changed list is resent whole. For 1,000 rows, one changed field sent a frame of 143,458 bytes. HTML escaping makes the JSON 1.95 times larger (73,404 bytes before it). Raw deflate brought the same frame to 6,461 bytes, so `compress: true` on the socket should help, but the rows were repetitive and a compressed socket was not run (`[RUN: spike A]`). For a large list the answer is a stream, which sends one row. If that proves too little, the later `rows: true` option renders an ordinary list as a keyed `:for` of the same hidden rows. LiveView then diffs per row (`lv:diff.ex process_keyed` `[SRC]`), and the client reads it as it reads streams. The core needs no change for this.

### 5.5 Streams

The holder is a normal LiveView stream container, so `at`, `limit`, `update_only`, `reset`, delete and rejoin are LiveView's own code acting on real elements (`lv:dom_patch.ts` `addChild`, `isJoinPatch`). The four libraries read `%LiveStream{}`'s private fields instead (`EL §2.6`). Gizzard reads none. With the observer described below, the island equalled a native stream rendered beside it after every step outside a lock (`[RUN: spike B]`).

`sync()` walks the holder's children. Each child's parsed row is cached against its element and raw string, so only changed rows are parsed. Rows carry `__dom_id` and are keyed by it.

`GizzardRows.updated()` calls `sync()`, but that is not enough. LiveView removes stream rows before it compares elements, and then skips the hook when the old and new containers are equal (`lv:dom_patch.ts:500-512`, `lv:view.ts:669`). Two empty containers are equal, so `reset: []` left the old rows on the island. A `MutationObserver` on each holder closes the gap:

```ts
#watchRows(holder: HTMLElement) { // sync() calls this each time, so a replaced holder is picked up
  if (this.#observers.has(holder)) return;
  const observer = new MutationObserver(() => {
    const lock = holder.closest("[data-phx-ref-lock]");
    if (lock) observer.observe(lock, { attributeFilter: ["data-phx-ref-lock"] }); // wait for the unlock
    else this.sync();
  });
  observer.observe(holder, { childList: true, subtree: true, attributeFilter: ["data-row"] });
  this.#observers.set(holder, observer);
}
```

The observer must wait for the unlock. LiveView applies deletes and resets to the live document even under a lock. An observer that did not wait committed states that the server never had, and rows lost their local state (`[RUN: spike B]`).

`sync()` always reads the attributes and every holder together. All hook callbacks run after the whole patch, so the first call applies everything and later calls find nothing. A prop and a stream that change together never tore, also while the island's own push was unanswered (`[RUN: spike B]`).

**A stream inside a locked form can end up wrong, and the cause is a LiveView defect.** After the acknowledgement, LiveView's own native stream differed from what the server intended in 5 of 11 lock cases, and the mirror copies it. One insert with `at: 0` during one keystroke is enough to misplace a row for good. The unlock patch has no stream data, so new rows are appended whatever `at` said, and deleted rows can return (`lv:view.ts:1629`, `lv:dom_patch.ts:209-212`, `:502-507` `[SRC]`). It has not been reported upstream yet.

**Known upstream.** Validated on 2026-12-24 with a single-file reproduction and no Gizzard code: on LiveView 1.2.18, 1.1.36 and `main` (`535aa6e9`), an insert at the start or at an index, an insert with a limit, and an insert followed by a delete or a reset went wrong in 90 of 90 locked runs and 0 of 45 unlocked runs, in Chromium, with a busy server, the latency simulator or a slow network. Pull request [phoenix_live_view#4558](https://github.com/phoenixframework/phoenix_live_view/pull/4558), merged on 2026-12-24 for v1.3, fixes it: built locally, 0 of 90 went wrong. Its changelog entry is under v1.3, so the defect stays in 1.2. Nothing was reported upstream, because it would duplicate that pull request. Gizzard's suite also runs against LiveView `main` (`GIZZARD_LIVE_VIEW=main mix test.all`) and passes there. The reproduction is kept outside this repository at `/Users/aodhan/development/gizzard-proto/lv-stream-lock`.

**Workaround.** Keep the holder out of the form: render it through `<.portal>` to a target that is inside the LiveView but outside the form. Rows were then right in every lock and rejoin case. The caveat is that rows run ahead of props while the form is locked. The target must not be `body`, where a rejoin leaves old rows behind; `[data-phx-main]` works, but only for the main LiveView. Gizzard does not do this by default.

**Cost.** One insert at the start of 1,000 rows took 3.9 ms from frame to finished DOM, against 1.6 ms for a native stream. At 10,000 rows it took 19.6 ms against 6.2 ms (`[RUN: spike B]`, production bundle, Apple M4 Max, medians over 7 page loads with 5 inserts each).

As with native streams, row ids are DOM ids, so one stream can feed only one island on a page.

### 5.6 Events, replies and pushes

| Direction | Path |
|---|---|
| `props.on_remove(payload)` | `hook.pushEvent(event, payload)`, or `pushEventTo(target, ...)` if `data-target` is set. Resolves with the reply, after LiveView has applied the diff (`CL §4.2`), except under a locked parent form (below). Rejects on disconnect, timeout or error. **[graft]** `pushEventTo` resolves with an array of settled results, not a reply, so the runtime requires exactly one fulfilled result and rejects otherwise |
| Called before the join | Waits for the hook, then pushes. Rejects if the island is removed first |
| `push_cart(socket, "cart", :highlight, payload)` | `push_event(socket, "gz:cart", %{name: "highlight", payload: encoded})`. `push_event` reaches every hook, so the DOM id scopes it |
| A push before the component's chunk loads | Queued on the island, delivered after its first render |

**Under a locked parent form, events overtake props** (`[RUN: spike A]`). LiveView applies the patch to a hidden copy of the form, but it delivers replies and `push_event` at once. So `await props.on_remove()` can resolve while `items` still holds the removed row, and a push can name a row that the island does not have yet. The props follow at the acknowledgement. An optimistic row would therefore come back until the unlock (`NEEDS SPIKE`: inferred, no optimistic store was run). The core documents this behaviour and does not delay promises or pushes. The remedy is to keep an island that pushes out of a `phx-change` form.

The event name is read when the callback runs, so changing `on_remove` between renders works (live_vue ignores it, `LV-V §7.1` D).

**Payloads from the browser are untrusted.** `tsc` checks the component's author, not an attacker. `handle_event/3` receives ordinary string-keyed params and must authorise and cast them, as with any LiveView event.

**An island in a dead view or the root layout** cannot push (`HYD`). The promise rejects with: `<.cart id="cart"> is not inside a LiveView, so "remove_item" cannot be pushed. Render it from a LiveView, or from a sticky one in the layout.`

### 5.7 JS commands and slots

A `JS`-typed attr runs through the hook's public `js().exec()`. It takes no payload. An event goes to the server; a `JS` attr acts on the page.

A slot is a `<.portal>` that targets the host. LiveView teleports the content into the host and patches it there. On later patches it moves the node back only if the target does not *contain* it (`lv:dom_patch.ts:904-910`), so Solid may place the node anywhere inside the island. Hooks, LiveComponents, `phx-click` and nested islands inside a slot are therefore ordinary LiveView DOM. All of them kept the same nodes, and a hook mounted once, across hydration, the join, updates, a Solid `<Show>`, reorders, a rejoin and a crash (`[RUN: spike C]`).

- `props.footer` returns one stable `<gz-slot>` element, which belongs to Solid. The runtime never moves it. Parking it failed: Solid builds new DOM detached, so the callback took the element out of the tree that Solid was building.
- The runtime moves only LiveView's wrapper node, `_lv_portal_wrap_<id>`: into `<gz-slot>` when that element connects, and into a hidden element inside the host when it disconnects. The second move happens inside `disconnectedCallback`, so LiveView never sees the node detached.
- This parking is required. LiveView finds the node with `getElementById`, which cannot see a detached node, so an update to a hidden slot would create a second copy.
- Before the join there is no teleport. The runtime clones the template's content into `<gz-slot>` with the same id. LiveView finds that id and adopts the node.
- A slot can appear in one place only. Rendering it twice logs an error that says so.

**Slots differ from props** (`[RUN: spike C]`). A slot ignores a locked form: its content updates at once, while props wait for the acknowledgement. When a slot is added after the page has loaded, its hooks run `mounted()` before the content reaches its final place. The next patch clears typed text in an unfocused slot input, as in any LiveView input. A focused input keeps its text, caret and focus.

**The fallback was tested and is not needed.** A `data-s-footer` attribute holding UTF-8 HTML, written with `innerHTML`, works for static content only. A hook in it mounts once, at the join, and never updates. Any change replaces every node in the slot, which loses the hook, focus and typed text. A LiveComponent in it crashes the page.

---

## 6. Encoding

**The rule: a struct crosses to the browser only where a declared type names its fields.** Encoding is driven by the type, not by the value. There is no `Encoder` protocol and no `@derive`, so there is no second place where a field can be let out.

```elixir
@spec encode!(term, Gizzard.Type.t(), path) :: String.t()  # props, stream rows
@spec to_plain!(term, Gizzard.Type.t(), path) :: term      # pushes, replies
```

`encode!/3` is `to_plain!/3` followed by `JSON.encode!/1`. Pushes and replies stop at the plain term because Phoenix's serializer encodes them with its own library and would skip Gizzard's rules (`EL §1.2`).

| Value | Result |
|---|---|
| Scalars | Checked against the type. A mismatch raises `EncodeError` with the path |
| Integers beyond ±2^53 | Raise, and suggest `:string`. JavaScript would round them silently |
| `Date`, `DateTime`, `Decimal`, `URI` | Strings |
| Map or struct typed `%{...}` or `{Mod, fields}` | Exactly those fields. A missing key raises |
| `%Ecto.Association.NotLoaded{}` in a named field | Raises: `lines is not loaded. Add preload: [:lines] to the query.` |
| Tuple, pid, function, reference | Raises |
| `%AsyncResult{}` | `{ok, loading, failed, result}`. `failed` is a boolean. The reason stays on the server, since it can hold raw exit terms (`EL §2.6`) |
| `%JS{}` | LiveView's own JSON encoding, public since 1.2 |
| `UploadConfig` | `ref`, `name`, `accept`, `max_entries`, `max_file_size`, entries with progress and errors. Errors come from the public `upload_errors/1,2` |

**[graft]** The output of a `Gizzard.Type` and the operations of a `%JS{}` command pass through the same walker again, so a custom type or a command argument cannot carry a struct out. A shape (`%{...}`) applied to an Ash resource is checked against the resource's public fields, like `{Resource, fields}`.

The rule behaves the same in every environment, so the tested path is the production path. A wrong type raises in production too.

### 6.1 Ash

Compiled only when `Code.ensure_loaded?(Ash)`. Evidence: `EL §5.3`, experiments E6 and E7.

| Value | Rule |
|---|---|
| Resource, bare | Public attributes only. Never private ones, `__meta__`, `aggregates` or `calculations` |
| `{Resource, fields}` | Attributes, calculations, aggregates and nested relationships, by name. Naming a field that is not public is a compile error |
| `%Ash.NotLoaded{}` in a named field | Raises with the exact fix: `add load: [:subtotal]`. Encoding never loads data, because that would hide queries and choose an actor |
| `%Ash.ForbiddenField{}` | `null`. `original_value` is never read. If the resource has field policies, the generated type is `T \| null` |
| `%Ash.Page.Offset{}`, `Keyset{}` | `{results, hasMore, count, limit, offset}` or `{…, before, after}`. Built by hand, because `rerun` holds the actor |
| `%Ash.CiString{}`, `%Ash.Union{}` | Unwrapped string; `{type, value}` |

TypeScript types come from `Ash.Info.Manifest`, which is documented and in Ash core (`EL §4.1`). `NEEDS SPIKE`: E1 to E7 ran on Ash 3.33.3, not 3.42.1.

### 6.2 Forms

The declared shape drives a walk over the public `Phoenix.HTML.FormData` protocol: `to_form/4` for a nested field, `input_value/2` for a leaf. Ecto changesets, plain maps and `AshPhoenix.Form` all implement it (`ash_phoenix` 2.3.27 `form.ex:6335-6406` and `phoenix_ecto` `html.ex` `[SRC]`). **One walk serves all of them, and it never touches `form.data`, `form.source` or `form.opts`,** which is where live_vue's encoder raises or leaks (`EL §5.1` E7 `[RUN]`).

```json
{ "id": "form", "valid": false,
  "fields": { "email": { "id": "form_email", "name": "form[email]", "value": "x", "errors": ["is invalid"] } },
  "lists":  { "lines": { "name": "form[lines]", "rows": [{ "id": "form_lines_0", "fields": {} }] } } }
```

Errors are sent only when `Phoenix.Component.used_input?/1` is true, as Phoenix's own `<.input>` does. Names and ids come from the form, so params nest correctly. (live_solidjs 0.0.2 built `f[owner.name]`, which Plug does not nest.)

**[graft]** The hidden inputs of the companion form (section 7.5) follow the same allow-list: declared fields, plus the structural keys that the form source needs (`_persistent_id`, `_form_type`, `_touched`, `_index`, `_union_type`, and primary keys of declared nested forms). No other hidden field is rendered.

### 6.3 One rule on every path

| Path | Guarded by |
|---|---|
| Props, stream rows | The template. No other route exists |
| `push_cart`, `reply_cart` | `to_plain!/3` with the declared shape |
| SSR input | It *is* the already encoded attributes (section 8) |
| Raw `push_event/3` or `{:reply, map, socket}` in user code | **Not guarded.** This is LiveView's API. The usage rules say to use the generated functions |

---

## 7. Client runtime

### 7.1 Start

`defineIslands` runs when the bundle loads:

1. Find every `solid-island[ssr]` on the page and import those components' chunks.
2. Open the hydration pass and call `customElements.define("solid-island", ...)`. The browser upgrades all hosts at once, in document order. Hosts with `ssr` hydrate in that single synchronous pass, which Solid needs (`HYD`; `CL §2.7`). Then close the pass.
3. Resolve `ready`. The app then calls `liveSocket.connect()`.

```ts
let passOpen = false; // true only while define() upgrades the hosts already on the page

class SolidIsland extends HTMLElement {
  runtime?: IslandRuntime;
  connectedCallback() {
    if (this.runtime) return; // moved, not added
    const def = loaded.get(this.dataset.name!);
    if (def && passOpen && this.hasAttribute("ssr")) return begin(this, def, "hydrate");
    load(this.dataset.name!).then( // a promise callback, so a client render never starts inside another island's effect
      (def) => { if (this.isConnected && !this.runtime) begin(this, def, "render"); },
      (error) => report(this, error), // the server HTML stays readable
    );
  }
}

passOpen = Boolean(window._$HY); // false when the hydration script did not run, for example under a CSP
customElements.define("solid-island", SolidIsland);
passOpen = false;
```

**A client-rendered island starts in a microtask, and hydration stays synchronous.** When another island's effects connect the element, Solid's development build refuses a new root inside the effect (`PRIMITIVE_IN_EFFECT_CALLBACK`) and the island stays empty. For the same reason, code that custom element callbacks can reach must not read the Solid store (`[RUN: spike C]`).

**[graft]** An island that misses the hydration pass must not hydrate late, because a late `hydrate()` silently becomes a client render over stale HTML (`HYD`). The runtime clears its server HTML in the same task as `render`, and not before, so the user keeps readable content until then. A late chunk behaved this way (`[RUN: spike D]`). The application entry calls `liveSocket.connect()` in a `finally` block, so no startup error can stop the socket.

`ready` never rejects. It waits at most 5 seconds for a chunk, then logs an error. A page with no server-rendered islands resolves at once, so it never delays the socket. Islands added later (`:if`, live navigation) load their chunk and `render`.

- **Preload links are required.** `Gizzard.SSR` adds one `modulepreload` link per island chunk. On Fast 4G the wait for chunks was 176 ms without the links and 3 ms with them (`[RUN: spike D]`, Chrome's throttling preset, production bundle, medians of 5 loads). One chunk that hangs still delays `connect()` for the full 5 seconds (5,037 ms measured).
- **A failed chunk leaves its island inert until the page is reloaded.** Its server HTML stays readable, but it does not respond or follow server updates. The other islands work. Chromium does not request a failed module again: a second `import()` of the same URL fails at once. A changed URL (`?retry=1`) loaded (`[RUN: spike D]`). `NEEDS SPIKE`: one retry with a changed URL inside the runtime, and what Firefox and Safari do.

Code splitting is the default, because the registry holds dynamic imports. Vite hashes the files and `phx.digest` must not touch them, or the app loads twice (`LV-R §5.12`, seen live). No buffering is needed while a chunk loads: the island reads its attributes when it starts, and they are current.

### 7.2 One island

```ts
export class IslandRuntime {
  #raw = new Map<string, string>(); // last-seen attribute strings
  #observers = new Map<HTMLElement, MutationObserver>(); // one per stream holder
  #store: ReturnType<typeof createStore<Record<string, unknown>>>;
  #dispose?: () => void;
  hook?: ViewHook;

  constructor(readonly host: HTMLElement, readonly def: LoadedIsland) {
    // Created with its props, never empty. Before connect() these are the dead render's props.
    this.#store = createStore(Object.fromEntries(this.#readChanged()));
  }

  get props() { return this.#store[0]; }

  start(how: "hydrate" | "render") { // in the same task as the constructor
    const root = this.host.querySelector<HTMLElement>(":scope > [data-root]")!;
    const options = { renderId: this.host.id, onError: (e: unknown) => report(this.host, e) };
    const tree = () => IslandTree({ runtime: this }); // shared with the server build
    if (how === "render") root.replaceChildren(); // never render over server HTML
    this.#dispose = how === "hydrate" ? hydrate(tree, root, options) : render(tree, root, undefined, options);
    this.host.removeAttribute("ssr");
    this.#attach();
  }

  sync() {
    const changed = this.#readChanged(); // Map<prop, value>: attributes and stream holders
    if (changed.size > 0) {
      const [, setProps] = this.#store;
      setProps((draft) => {
        for (const [name, next] of changed) {
          const key = this.def.keys?.[name] ?? "id";
          if (canReconcile(draft[name], next, key)) reconcile(next, key)(draft[name]);
          else draft[name] = next;
        }
      });
      flush(); // one island's async work must not hold back the next island
    }
    this.#attach();
  }

  #attach() { // idempotent: a slot (5.7) or a holder (5.5) can appear with any patch
    this.placeSlots();
    for (const holder of this.#holders()) this.#watchRows(holder);
  }

  stop() { this.#observers.forEach((observer) => observer.disconnect()); this.#dispose?.(); }
}
```

- **The store is created with its props.** When an earlier island on the page waits for async data or `lazy`, Solid holds store writes. An island whose store was created empty and then written hydrated from the empty store, and its list showed `item 1,2,3,1,2,3`. The production bundle printed nothing. The old order damaged 12 of 52 combinations, and this one damaged none (`[RUN: spike D]`).
- **One store per island, reconciled per prop.** `reconcile` with a key does the same DOM work as patches (`CL §3.1` `[RUN]`). It is never applied to the props root, where a changed prop named `id` throws (`CL §2.2` `[RUN]`).
- `canReconcile` is true for two arrays, or for two objects with the same key value. When `user` changes from id 1 to id 2, the object is replaced, which avoids the same throw one level down.
- In development, a list of objects without its key field logs a warning that names the prop and `key:`.
- `NEEDS SPIKE`: this class as a whole. Spikes A to D each ran a part of it with their own runtime. The listing omits `#readChanged`, `#holders`, `placeSlots` and `park`.

`IslandTree` provides the live context, `<Errored>` and `<Loading>` around the component. Both builds use it, so the owner trees match. On the server it also reports when its own error fallback rendered (section 8).

### 7.3 Isolation

All Solid roots share one scheduler. An uncaught error stops every island, and one island's async read can hold another's update (`CL §2.4` `[RUN]`). Every island therefore gets `<Errored>`, `<Loading>`, `onError` and its own `flush()`.

In development the error fallback is a box with the island's name, id and message. In production the island is empty and the error goes to `console.error`. A component that wants a retry button uses its own `<Errored>`.

### 7.4 Stop

`disconnectedCallback` waits one microtask, then disposes if the host is still detached, because moving an element fires it too (`HYD`). It does not wait for `phx:page-loading-stop`, which never fires for `:if` (`SYN` finding 8).

### 7.5 Forms

For an island with a `:form` attr, the template also renders this before the host:

```heex
<.form for={@form} id={"#{@id}-form"} phx-change={...} phx-submit={...} phx-target={...} hidden>
  <%!-- hidden inputs of every nested form; a live_file_input per :upload attr --%>
</.form>
```

The Solid inputs join it with the standard `form="order_form-form"` attribute, which `field().input()` supplies. LiveView uses `input.form` and `form.elements`, and explicitly supports controls outside the element (`lv:dom.ts findUploadInputs`; `lv:view.ts getFormsForRecovery` `[SRC]`). So `_target`, `_unused_`, debounce, submit locking, recovery after a reconnect and uploads are LiveView's own code. live_vue's hook sends no `_target` or `_unused_` (`LV-V §5.7`).

`createForm` is left with little to do:

| Member | Contract |
|---|---|
| `field(path)` | `{ id, errorId, value(), errors(), input(opts?) }`. Paths are typed from the declared shape |
| `input(opts?)` | Attributes to spread: `form`, `id`, `name`, `value` or `checked`, `phx-debounce` (300 by default), `aria-invalid`, `aria-describedby`, `onInput` |
| `list(path)` | `{ rows(), add(), move(from, to) }`. Each row has `field`, `list`, `remove()` |
| `submit()` | `{ type: "submit", form }` for the button |
| `valid()`, `dirty()`, `pending()`, `reset()` | State. `pending()` is true while a change is in flight |

**Who wins.** Errors from the server always apply. A value from the server replaces the draft, except in the focused input or while a newer change is in flight. That is LiveView's rule for native inputs, so a slow reply cannot overwrite typing. "In flight" is LiveView's documented `phx-change-loading` class on the form.

**Lists are server-owned.** `add`, `remove` and `move` send the params that Phoenix developers already configure (`lines_sort` and `lines_drop` for Ecto; `_add_lines`, `_drop_lines` and `_sort_lines` for Ash), and the new rows come back in the form prop. This costs one round trip per operation, as `inputs_for` does, and row indexes can never disagree with the server.

The companion form stands beside the island, never around it, because an island inside a locked form shows nothing new until the acknowledgement (section 5.4). That limit also applies to an island inside an application's own `phx-change` form.

`NEEDS SPIKE`: external controls inside an ignored element, Enter to submit, recovery, and the Ash list params. **Fallback:** Solid renders the `<form>`, and Gizzard triggers recovery itself.

### 7.6 Everything else

| Need | How |
|---|---|
| Uploads | `createUpload` wraps the real `<.live_file_input>`. `pick()` clicks it. `add(files)` calls the hook's public `upload(name, files)`. `dropTarget()` returns `phx-drop-target`. To cancel, declare an event that calls `cancel_upload/3`. No private `data-phx-*` attributes are written |
| Links | `Link` renders LiveView's link attributes, so its click handling applies (`LV-R §5.11`). `useLive().navigate/patch` use the public `js()` commands |
| `phx-click` in Solid JSX | Works. LiveView listens on `window` |
| Connection state | `useLive().connected()` |
| Optimistic updates | Solid's `action` and `createOptimisticStore`, as in 1.2 |
| Pending state | `isPending`, or an optimistic flag inside the action |
| Async props | `{:async, t}` is a union to match on. A helper that lets it suspend into `<Loading>` is later (`CL §8` item 11, inferred) |
| Shared state | A module-level signal works across islands in the browser. On the server it leaks between requests, and the usage rules say so. Context across islands through a page owner is later (`CL §2.5`, inferred) |

---

## 8. Server rendering

**SSR is a Plug.** `Gizzard.SSR` registers a `before_send` callback, finds the islands in the finished HTML, renders them in one batch and puts the result back. Phoenix's own live reloader edits responses the same way (`phoenix_live_reload` `before_send_inject_reloader` `[SRC]`). The 13 hydration scenarios gave the same results through the plug as in `HYD`, in the development and the production bundle, 30 rows of 30 (`[RUN: spike D]`).

```elixir
def call(conn, opts) do
  register_before_send(conn, fn conn ->
    with adapter when adapter != nil <- Application.get_env(:gizzard, :ssr),
         true <- html?(conn) and conn.resp_body != nil and get_resp_header(conn, "content-encoding") == [],
         body = IO.iodata_to_binary(conn.resp_body),
         [_ | _] = hosts <- Gizzard.SSR.Page.hosts(body),
         {:ok, rendered} <- render(adapter, hosts, opts) do
      # A content-length set earlier describes the old body.
      %{conn | resp_body: Gizzard.SSR.Page.fill(body, hosts, rendered)} |> delete_resp_header("content-length")
    else
      _ -> conn
    end
  end)
end
```

What this position gives, by construction:

| Problem in the existing libraries | Why it cannot occur |
|---|---|
| SSR also runs on the connected render, or needs `socket={@socket}` | A WebSocket render never passes through a Plug. No private key detects the connection (`HYD` had to use one) |
| Hydrating with props that differ from the HTML, silently | The renderer reads the same `data-p-*` bytes that the browser hydrates from |
| A missing hydration script kills the bundle | The plug inserts the script and the `ssr` markers together, or neither |
| One runtime call per island | One call per page |
| Dead views, layouts and nested LiveViews need special cases | All of them are in the response |
| Stream items need private fields | The rows are in the HTML |

**Input.** `[{id, name, attributes, rows, slots}]`, from the page. **Render id:** the host's DOM id. The island's server HTML goes into `<div data-root>`, and slot HTML is copied from its `<template>` into `<gz-slot>`. Spike D's plug passed `data-p-*` props only. Spikes B and C filled rows and slots with a smaller plug that found them by text. `NEEDS SPIKE`: rows and slot content as input to the plug described here.

**[graft] Finding islands.** The plug parses the response with LazyHTML. LiveView lists that package as optional, so Gizzard depends on it itself. A text scan is not safe: its first match was inside a comment, so the hydration script never ran and every island lost its server HTML. A parse alone is not enough either, because a LazyHTML node does not know its position, and `LazyHTML.to_html` dropped the doctype and rewrote quotes. So the plug numbers every candidate in a copy, parses the copy, and splices the original bytes (`[RUN: spike D]`):

```elixir
def hosts(body) do
  # The lookahead keeps <solid-islands> out.
  found = Regex.scan(~r/<solid-island(?=[\s>\/])/, body, return: :index)
  if found == [], do: [], else: found |> Enum.map(fn [{at, len}] -> at + len end) |> parse(body)
end

defp parse(offsets, body) do
  offsets
  |> number(body) # a copy with ` gz-n=0 `, ` gz-n=1 ` after each candidate. Unquoted, or it would end an attribute value
  |> LazyHTML.from_document()
  |> LazyHTML.query("solid-island[gz-n]:not(noscript *)") # a browser with scripting on sees text in noscript
  |> LazyHTML.attributes()
  |> Enum.map(&host(&1, offsets)) # gz-n picks the offset into the original bytes
  |> Enum.sort_by(& &1.at)
end
```

- **Cost.** Finding 20 islands took 0.16 ms in a 10 KB page, 0.64 ms at 100 KB and 5.1 ms at 1 MB (medians of 7 rounds). A page without islands never reaches the parser. The whole request took 0.8, 1.3 and 5.2 ms longer (loopback, medians of 100, small islands). No explicit marker is needed for speed.
- **A host inside a `<template>` is not filled there.** That covers every island in a `<.portal>` slot, which is client-rendered. Spike C's own plug filled islands in the slot copy inside `<gz-slot>`, and a nested island then hydrated. `NEEDS SPIKE`: whether this plug should do the same.
- **Untrusted HTML.** A `<solid-island>` element in user-supplied raw HTML is rendered like any other. An application that prints untrusted HTML must strip the tag.
- **Splicing.** The hydration script and the preload links go inside the first filled host, before `data-root`. No `<head>` has to be found, and the join never removes them. With `nonce:`, a CSP of only `script-src 'nonce-…'` allowed the script and the island chunks (`[RUN: spike D]`).
- **When it does not run:** no plug, no adapter configured, `ssr: false` on the island or the call, a page without islands, or a response that is not HTML, chunked, sent with `send_file`, or already compressed. Those islands are client-rendered. Bandit compresses after the callback, so its compression still works.
- **Stream rows are sent twice:** as `data-row` JSON in the holder and as the rendered HTML. With 1,000 rows of 60 characters the page was 315 KiB, against 85 KiB for a native list (20.5 against 7.4 KiB with gzip) (`[RUN: spike B]`).

**Failure policy**, the same in dev and production:

| Failure | Result |
|---|---|
| One component throws | That island is client-rendered. The others keep their HTML. The log names the island, the error and the source line |
| A component's own `<Errored>` catches the throw | The render succeeds, and the browser keeps that fallback, because Solid replays the server's error. The guides say not to read `window` while rendering |
| A render takes over 1 second | The page is sent as it was. The Node process is killed, because a synchronous render cannot be interrupted |
| The adapter is down | The page is sent as it was. Logged once a minute, with telemetry each time. The adapter restarts the process with a backoff, so a bundle that fails at boot does not restart in a loop |

**A thrown error must be detected.** `IslandTree`'s `<Errored>` catches it, so `renderToString` succeeds and returns the error box, which the browser would hydrate. The server build therefore treats a rendered outer fallback as a failed island. The fallback receives a sanitised "Internal Server Error". Only `renderToString`'s `onError` gets the real error, which the log needs (`[RUN: spike D]`).

Telemetry: a `[:gizzard, :ssr]` span with the island names, count and errors.

**Adapters** implement `render(batch, opts) :: {:ok, %{script: _, islands: %{id => {:ok, html} | {:error, message}}}} | {:error, term}`.

| Adapter | Use |
|---|---|
| `Gizzard.SSR.Vite` | Dev. Posts to the Vite plugin's endpoint. No build step. `NEEDS SPIKE` |
| `Gizzard.SSR.Node` | Production. A pool of Node processes with restart backoff. If it uses the `nodejs` package, version 3.1.4 or later (CVE-2026-33872). `NEEDS SPIKE` |
| `Gizzard.SSR.QuickBEAM` | Later, if the spike passes |

- **Why a pool.** One Node process is one queue. In spike D, a normal page requested 200 ms after a slow one waited 874 ms and was sent without island HTML. The spike ran one process behind a port, with no pool and no backoff. The renderer sends `console.log` to stderr, because stdout carries the protocol.
- **Async data.** Rendering uses `renderToString`. A component that reads async data sends its `<Loading>` fallback, and the browser renders the content (`[RUN: spike D]`). `await renderToStream` kept every server node and did not fetch the data again, and it needs no change to the adapter contract. The time budget then also covers the wait. `NEEDS SPIKE`: `renderToStream` with concurrent requests, with a slow source, and with data that never settles.
- **`lazy` components.** Solid's `lazy` throws on the server without Vite's client manifest, so the adapter passes it. With `renderToString`, lazy content is missing from the first render after a boot and present from the second (`[RUN: spike D]`).

---

## 9. Tooling and agent experience

Setup and SSR make up 49% of live_svelte's issues, and 54% with deployment and version support (`LV-S §7.4`). This section matters as much as the runtime.

### 9.1 Installer

`mix igniter.install gizzard` runs `phoenix_vite.install`, then:

| File | Change |
|---|---|
| `mix.exs` | `:gizzard` in `compilers:` |
| `lib/my_app_web/islands.ex`, `assets/solid/Hello.tsx` | One working example |
| `lib/my_app_web.ex` | `import MyAppWeb.Islands` in `html_helpers` |
| `assets/package.json`, `tsconfig.json` | Merged as JSON: `solid-js`, `@solidjs/web`, `@solidjs/vite-plugin`, `jsxImportSource: "@solidjs/web"`. Never `vite-plugin-solid`, which is Solid 1 (`CL §1.1`) |
| `assets/vite.config.*`, `assets/js/app.*`, `assets/css/app.css` | `gizzard(solid)` and its two imports; the three lines of 1.6; `@source "../solid"` for Tailwind |
| `router.ex`, config | `plug Gizzard.SSR` and adapters, with `--ssr` |

Igniter cannot parse JavaScript (`EL §6.1`), so those edits are text edits. If the expected text is missing, the installer changes nothing in that file and prints the exact lines to add. It never skips silently. CI runs it on a fresh `phx.new` app, twice, and loads the page.

### 9.2 `mix gizzard.doctor`

```text
$ mix gizzard.doctor
ok    compilers: :gizzard is listed
ok    assets/solid/gizzard.gen.ts matches MyAppWeb.Islands
FAIL  assets/js/app.ts connects before islands hydrate
      Put `await ready;` above `liveSocket.connect()`.
FAIL  two copies of solid-js are installed (2.0.6, 1.9.21)
      Run `npm --prefix assets ls solid-js`, then remove the package that needs 1.x.
2 problems
```

It also checks the package versions, `jsxImportSource`, the Vite plugin, hook registration, that each island has a file, that `phx.digest` skips Vite's output, that Vite writes the client manifest, and that the SSR adapter renders one island.

### 9.3 Error standard

Every raise and warning has four parts: the call as the user wrote it, the path to the value, expected and received, and a line to paste. A test holds the full text of each one, so a change to a message is a visible diff.

**[graft]** Each Gizzard diagnostic also has a stable code (`GZ101` unknown component file, `GZ301` unencodable value, `GZ402` missing hydration script, and so on). `mix gizzard.doctor --format json` and the compiler diagnostics print the code, file, line, island, expected value and fix as data, so an agent can act on them without parsing prose.

### 9.4 Introspection

`Gizzard.Info.islands(:my_app)` returns the `%Gizzard.Island{}` structs: attributes, events, pushes, slots, docs, and Elixir and TSX locations. `mix gizzard.list --json` prints them. An agent using Tidewave can call the function with no integration work (`EL §6.3`). In the browser, the current props are readable on the host element in devtools.

### 9.5 Docs that cannot drift

- Guides hold no typed-in code. Each snippet is a marked region of the `examples/` app, inserted when the docs are built. The app is compiled with warnings as errors, checked by `tsc`, and driven in a browser.
- `usage-rules.md` stays under 150 lines, with sub-rules for forms, streams, Ash, SSR and testing. `mix usage_rules.validate` runs in CI.
- The rules open with what agents trained on React get wrong: do not destructure props, `createEffect` takes two functions, use `<For>`. They also say when *not* to use an island.
- They then state the limits that phase 0 found. Pass props by name, not with `{@props}` or `{assigns}`. Compute an expensive derived list in an assign. Keep islands and streams out of `phx-change` forms. Do not read `window` while rendering. Strip `<solid-island>` from untrusted HTML.

### 9.6 Tests

Without a browser:

```elixir
import Gizzard.Test

{:ok, view, _html} = live(conn, ~p"/cart")
cart = island(view, "cart")

assert %{"items" => [%{"name" => "Tea"}], "activity" => []} = props(cart)
emit(cart, :remove, %{id: "a1"})
assert %{"items" => [], "activity" => [%{"text" => "Removed an item"}]} = props(island(view, "cart"))
assert_push cart, :highlight, %{id: "a1"}
```

- `props/1` reads the real attributes and rows. No patches are replayed, and nothing is switched off for tests (live_vue needs that, `EL §7.2`).
- `emit/3` checks the event and its payload against the declaration, then calls LiveView's `render_hook/3`, which honours `phx-target`.
- `slot_html/2` reads a slot, because `LiveViewTest` cannot see inside a portal (`[RUN: spike C]`). For the same reason `element/2` cannot click inside a slot, so call `render_click/2` on the view with the event name. `with_target(view, "#lc")` on a LiveComponent in a slot sends the event to the parent LiveView, which crashed in the spike.

With a browser (later): `await_island(session, "cart")` waits for `gz-ready`, a plain attribute, because LiveView strips `data-*` attributes it did not render from an ignored element (`HYD`). The runtime sets it after an island starts.

---

## 10. Parity map

Numbers are items in `LSJ §10`. Phases are in section 11.

| Group | Items | In this design | Phase |
|---|---|---|---|
| Rendering | 1-4, 7-16 | Generated component; `id`, `class`; dead views, layouts, `:if`; unknown names fail at compile time | 1, 2 |
| Generated ids | 5, 6 | The default id is the island's name, stable in both renders. A repeated island needs an `id`; LiveViewTest and LiveView's debug mode report duplicates | 2 |
| Props | 17-22, 30 | Per-prop attributes, `sync()`, `reconcile` | 1 |
| Struct encoding | 23-29 | Declared fields, `Gizzard.Type`, built-ins, `{:async, t}` | 2 |
| Flash | 31, 42 | `attr :flash, {:map, :string}`; `useLive().pushEvent("lv:clear-flash", { key })` | 3 |
| Events | 32-41 | `phx-*` in JSX, `on_*` callbacks, `useLive`, `useServerEvent` | 3 |
| Streams | 43-58 | Mirrored native container | 4 |
| Slots | 59-65, 137 | Portals, default and named | 4 |
| Navigation | 66-72, 144 | `Link`, `useLive().navigate/patch` | 3 |
| Forms | 74-88, 90, 91, 94-97 | `{:form, _}`, `createForm` | 6 |
| Uploads | 98-108 | `:upload`, `createUpload` | 6 |
| SSR | 109-118, 149 | `Gizzard.SSR`; preload links from the Vite manifest | 5 |
| Tooling | 119-129, 150 | `phoenix_vite`, `gizzard/vite`, installer, generator | 1, 7 |
| Testing | 130-132 | `Gizzard.Test` | 2 |
| Diffing | 134 | LiveView's, always on | 1 |
| Generated components, schema, TypeScript | 139, 140 | The declaration module | 2 |
| Actions, events, replies, connection | 141-143, 145, 147 | `push_*`, `useServerEvent`, promise callbacks, `useLive()` | 3 |
| Inline components | 138 | Colocated `.tsx` | 8 |
| Shared context | 146 | Page-level owner | 8 |

**Deliberately not carried over:**

Each row below is a difference from live_solidjs that the owner must accept, because the target is the combined feature set. Candidate 2 kept most of them ([arena/candidate-2.md](arena/candidate-2.md) section 10).

| Item | Why |
|---|---|
| `<.solid name="X">` with arbitrary props (1, 2) | Undeclared props cannot be checked or allow-listed. Spreading a map into a declared island still works (3) |
| `socket={@socket}` (11) | Its absence broke SSR and streams silently (`LSJ` W3). Nothing needs it now |
| `@derive`, `Protocol.derive`, `defimpl` for the encoder (24-27) | They let a field out everywhere at once. The declaration does it per use |
| `nillify_not_loaded` (79) | It turns a missing `preload` into silent `null` |
| `<Link>` from HEEx (73) | `<.link>` exists |
| `prepareData` (89), reply from `submit()` (92), `{reset: true}` (93) | The native submit has no reply. The server resets a form by assigning a new one |
| Fixed `cancel-upload` event (106) | Replaced by a declared event |
| `handlers` in test results (133) | Never worked. `emit/3` covers the need |
| `s-diff`, `s-once`, `s-debug` (134, 135, 148) | Nothing to switch off; an unchanged attribute is never resent; the wire is readable in devtools |
| `s-on:` with `$event` templates (136) | Typed payloads replace string templates |
| Cancel and transform in `useEventReply` (143) | Callbacks return promises. Solid's `action` and `isPending` cover loading |

---

## 11. Delivery plan

Riskiest first. Each phase ends with a check that a machine runs.

### Phase 0: spikes that could change the wire (done)

Five throwaway spikes ran on 2026-12-24. The browser spikes drove Chromium 151. The lead agent reran their checks and got the same results. No spike needed its fallback.

| Spike | Verdict | Record |
|---|---|---|
| **A. Attributes and change tracking** | Verified. The client equalled the server in every lock, rejoin and random case. A frame holds only the changed attributes, except for spreads and unchanged computed props. No version is needed | [wire-and-macros](../research/experiments/wire-and-macros.md) |
| **B. Stream mirror** | Verified after adding a lock-aware `MutationObserver`. After a lock it equals LiveView's native stream, which is itself wrong in 5 of 11 cases | [streams-and-slots](../research/experiments/streams-and-slots.md) |
| **C. Portal slots** | Verified with two corrections: `<gz-slot>` is never parked, and client renders start in a microtask | [streams-and-slots](../research/experiments/streams-and-slots.md) |
| **D. SSR in a plug** | Verified. 30 of 30 rows equal the hydration experiment. The store must be created with its props, and a failed chunk leaves its island inert | [ssr-plug](../research/experiments/ssr-plug.md) |
| **E. The macro arrangement** | Verified. Every native message that the spike covered appears, with small differences in the text | [wire-and-macros](../research/experiments/wire-and-macros.md) |

### Phases 1 to 8

| Phase | Delivers | Check |
|---|---|---|
| **1. Skeleton** | Host element, the whole runtime of 7.1 and 7.2, `Wire` for scalars, lists and shapes, `gizzard/vite`, a hand-written registry | Browser property test: for any sequence of assigns, client props equal server props. Spike A's lock and rejoin cases, in Chromium, Firefox and WebKit. One throwing island leaves the others working. `:if` runs `onCleanup` at once |
| **2. Declaration** | Macros, all types, Ash and Ecto encoding, TypeScript, Mix compiler, `Gizzard.Test`. **Rerun E6 and E7 on current Ash first** (experiment 7). Run the types that spike E left out: `{:stream, _}`, `{:form, _}`, `{:async, _}`, `:upload`, Ash resources | Every message in 1.7 matches a stored text. A property test puts a secret in every undeclared field and never finds it in the output. `tsc` fails on a wrong `.tsx` |
| **3. Events** | `event`, `push`, replies, `useLive`, `useServerEvent`, `Link`, `JS` attrs. **Spike the optimistic row under a locked form first**, and check the guards of `reply_*` | Browser: an optimistic change is confirmed, and reverts when the socket is down. A push reaches only its island. A test pins the order of replies, pushes and props under a lock |
| **4. Streams and slots** | Spikes B and C, made real. Report the locked-stream defect to LiveView, after checking its `main` branch | Their scripts become the suite. Every `stream/4` option is compared with a native stream. Add nested LiveViews, several slots on several islands, and a form inside a slot |
| **5. SSR** | Plug, Vite adapter, Node pool with restart backoff, preload links, nonce. **Spike first:** rows, slots and nested slot islands as plug input; a retry of a failed chunk with a changed URL; `renderToStream` | Spike D's table on development and production bundles. A thrown error, a stopped Node pool, a bundle that fails at boot and a timeout each still give a working page |
| **6. Forms and uploads** | `createForm`, `createUpload`. **Spike external controls and Ash list params first** | One browser suite runs against Ecto and AshPhoenix: nested errors, typing with 500 ms latency, reconnect recovery, drag and drop |
| **7. Release** | Installer, doctor, generator, guides, usage rules | A fresh `phx.new` app installs with no prompts, renders with SSR in dev and in a release, and a second install changes nothing |
| **8. Later layers** | Below | Each starts with its own spike |

Phase 7 is last because it packages the others, but its smoke test starts in phase 1 with a manual setup script, so that toolchain problems show early.

**Phase 8, in order of expected value:**

1. **Row transport** (`rows: true`) for large ordinary lists. Measure frame size and process memory with 1,000 rows and 100 sessions first, because LiveView keeps each keyed row's variables. Spike A measured candidate 2's retained cells, which do not help a changed list.
2. **QuickBEAM SSR** (experiment 6): does Solid's server build run in it, and how does it compare with a Node pool?
3. **Colocated `.tsx`** (experiment 4) through the public `ColocatedJS` options `extension` and `manifest`. It adds a source for `solid`'s file and changes nothing else.
4. Page-level context, suspending async props, an unsaved-changes guard, browser test helpers, Volt.

---

## 12. Open questions

| Question | Current answer |
|---|---|
| Should a wrong type raise in production? | Yes. One behaviour everywhere. The cost is a crashed LiveView where a page might have limped on |
| Is a server-rendered page allowed to delay `connect()` until its chunks load? | Yes, for at most 5 seconds, with preload links, which cut the wait to 3 ms on Fast 4G (`[RUN: spike D]`). Hydrating after the join is not safe |
| Should islands be told that the LiveView crashed? | Only through `connected()`. Local state is kept, as in the experiment |
| Should `null` be told apart from "forbidden"? | Not in the core. `Ash.can_see_fields/4` can answer it as an ordinary prop |
| **[graft]** May an Ash resource be used bare? | Yes for now: its public attributes are Ash's own allow-list. The judge prefers a field list always, so a newly public attribute is never sent by accident |
| **[graft]** Should Gizzard check incoming event payloads against the declaration before `handle_event/3`? | Not in the core. Candidate 2 does it with a `handle_event` hook and generated handler names, which also gives a compile error for an unhandled event, at the cost of a second way to write handlers. Lifecycle hooks do not run for LiveComponents |
| **[graft]** Is a payload version needed after all? | No, for props. Answered by spike A: candidate 2's version number never changed an outcome, and a snapshot without one passed the same checks. For one scalar, candidate 2's wire sent 110 bytes where this one sent 63. It kept 73,421 bytes of off-heap binary per LiveView with 1,000 rows, against 7. Section 5.3 has the table |

---

## Rationale

### Major choices

| Choice | Alternatives | Why this one |
|---|---|---|
| **Elixir declaration as the source** | Types read from `.tsx`; colocated source; a Spark DSL | The allow-list must live with the data. Deriving from TypeScript puts Node in `mix compile`. Spark ties the core to Ash's toolchain and completes only in ElixirLS (`EL §8`) |
| **Extend `attr` instead of adding `prop`** | A separate `prop` macro (`EL §3`) | Developers and agents already know `attr`, `slot` and their warnings, and spike E got those warnings from the extended `attr`. Risk: a reader may not notice that `attr` here accepts more |
| **One attribute per prop** | Versioned snapshots in one attribute (the synthesis position); JSON Patch; `push_event` | It keeps the synthesis's goals (no wrong base, no lost update) with no version, resync or server memory, and spike A measured it against candidate 2. Cost: every prop in a spread is resent, and so is a computed prop whose source changed |
| **Streams as mirrored DOM** | Operations built from `%LiveStream{}` | Only public API, and state instead of deltas. In spike B, operations in an attribute lost rows under a lock. Operations by `push_event` were right there, but arrived after the props of the same render. Cost: one inert element per row, and LiveView's own stream defect under a lock |
| **Slots through `<.portal>`** | Base64 or UTF-8 HTML strings | Hooks, LiveComponents and focus inside a slot work. Spike C ran both, and with HTML strings they do not |
| **SSR in a plug** | Rendering in the component; an `on_mount` flag; the private `$phx_transport_pid` key | It cannot run on a connected render, it batches the page, and its input is what the browser hydrates from. Cost: it parses each HTML response that has an island, 0.64 ms at 100 KB with 20 islands (`[RUN: spike D]`) |
| **Type-directed encoding, no protocol** | `Gizzard.Encoder` with `@derive`; `JSON.Encoder` | One place to let a field out, and it also gives the TypeScript type. Cost: shared structs need a module attribute to avoid repeating the field list |
| **LiveView owns the `<form>`** | A `useLiveForm` port that pushes events itself | The ports run to 520-630 lines each (`LV-R §6`), with an overwrite race in live_svelte and no `_target` or `_unused_` in live_vue. Cost: list operations take a round trip, and `submit()` has no reply |
| **Events are attributes holding a name** | A default name; casting in an `attach_hook` | It reads like `phx-click`, and a missing one is a compile warning. Hooks do not cover LiveComponents (`EL §2.4`), so payloads arrive as normal string-keyed params and must be treated as untrusted input |
| **`updated()` drives updates, the custom element drives lifecycle** | `attributeChangedCallback`, as in the experiment | `observedAttributes` is a fixed list, and prop names vary. One `updated()` call also applies several props together, before `await pushEvent()` continues. Stream holders also need a `MutationObserver`, because LiveView sends no `updated()` for an emptied container |
| **Raise on type mismatch everywhere** | Check only in dev and test | The tested path is the production path, and it needs no option |

### Private or fragile dependencies

| Dependency | Guard |
|---|---|
| Portals re-parent a node only if the target does not contain it. This is behaviour, not documentation | Spike C's script stays in CI against LiveView's `main` branch |
| `_lv_portal_wrap_` id prefix, used to find teleported nodes | One constant, same CI job |
| `data-phx-ref-lock`, which marks a locked element. The stream observer waits for it | One constant, spike B's script in the same CI job |
| Shape of `_$HY`, only to detect a missing script | Spike D's script |

Gizzard reads neither `LiveStream` fields, nor `__changed__`, nor the transport pid, nor `data-phx-*` upload attributes.

### Verified by the research and the spikes

- Hydrating before `connect()` through a custom element keeps the server's nodes in 13 scenarios (`HYD` `[RUN]`, Chromium only).
- A macro that emits `attr` gets every call-site check (E1 `[RUN]`), and typed event functions get type warnings (E2 `[RUN]`).
- Deltas in attributes are lost under a locked ancestor (`LV-S §5.3` `[RUN]`, in jsdom; spike A saw the same loss in Chromium).
- Keyed `reconcile` matches patches in DOM work; shared-scheduler halts and holds are real, and the boundaries plus `flush()` prevent them; optimistic rollback works (`CL §9` `[RUN]`). Spike D found one hold that `flush()` does not prevent: a write to a store before its island hydrates.
- Ash records carry private attributes, and a page's `rerun` holds the actor (E6 `[RUN]`).
- Per-prop attributes survive locks, rejoins, crashes, computed props and spreads. Each interpolated attribute is a separate dynamic part (`[RUN: spike A]`).
- The stream mirror, with its observer, equals a native stream after every step outside a lock and after each acknowledgement. A join clears stream containers inside the view's own element and inserts the new items (`[RUN: spike B]`).
- One hidden element per stream row is cheap enough at 1,000 rows: 3.9 ms per insert against 1.6 ms for a native stream (`[RUN: spike B]`).
- Slot nodes live inside an ignored, hydrated island. `teleport` leaves a node alone if the target contains it, and adopts an existing node with the same id (`[RUN: spike C]`).
- HTML filled by a plug hydrates as the experiment's did, with `data-root`, dynamic chunks and an awaited `ready` (`[RUN: spike D]`).
- The macros of section 2.2 work beside ordinary components, and the 1.20 checker gives useful warnings on multi-clause `push_*` functions (`[RUN: spike E]`).

### Read in source, not run

- LiveView finds file inputs outside their form and includes external controls in recovery.
- `AshPhoenix.Form` and Ecto changesets implement nested `to_form/4`.
- A keyed `:for` diffs per row (`lv:diff.ex process_keyed`), which the later row transport relies on.

### Assumed: `NEEDS SPIKE`

| Assumption | Settled in |
|---|---|
| The runtime of 7.1 and 7.2 works as a whole. Each spike ran a part of it | Phase 1 |
| Firefox and Safari behave as Chromium did: hydration, the mirror, slots, and focus on a reorder without `moveBefore` | Phase 1, then each phase's browser suite |
| Ash results hold on 3.42.1, and `Ash.Info.Manifest` covers the needed types | Phase 2 |
| An optimistic row under a locked ancestor comes back until the unlock | Phase 3 |
| Rows, slot content and nested slot islands work as input to the plug | Phase 5 |
| Retrying a failed chunk import once with a changed URL works inside the runtime | Phase 5 |
| `renderToStream` works with concurrent requests, slow sources and data that never settles | Phase 5 |
| The Vite adapter, and a Node pool with restart backoff | Phase 5 |
| External form controls, Enter to submit, recovery and Ash list params work from an island | Phase 6 |
