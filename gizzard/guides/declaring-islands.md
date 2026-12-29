# Declaring islands

The declaration in Elixir is the source of truth. It is also the list of what may leave your server: a value
crosses to the browser only as its declared type says.

<!-- code: ../examples/demo/lib/demo_web/islands.ex#cart -->
```elixir
@doc "The shopping cart. Renders assets/solid/Cart.tsx."
attr :items, {:list, {LineItem, [:id, :name, :qty, :price]}}, required: true
attr :currency, :string, values: ~w(USD CAD), default: "USD"
event :remove, %{id: :string}
event :set_qty, %{id: :string, qty: :integer}, reply: %{qty: :integer}
push :highlight, %{id: :string}
solid :cart
```
<!-- /code -->

`use Gizzard` widens `attr` to the types of a browser, and adds `event`, `push` and `solid`. `attr` and `slot`
otherwise work as in any function component, with `required`, `default`, `values` and `doc`. Put `@doc` above the
first `attr` and it becomes the documentation of the TypeScript props.

## Types

| Declared | Accepts | TypeScript |
|---|---|---|
| `:string` `:boolean` `:integer` `:float` `:atom` | that scalar | `string`, `boolean`, `number`, `number`, `string` |
| any of these with `values:` | one of them | a union of literals |
| `Date`, `Time`, `DateTime`, `NaiveDateTime`, `Decimal`, `URI` | that struct | `string` |
| `%{field: type}` | a map or struct. Only these fields are sent | an object |
| `{Module, [:a, rel: [:b]]}` | a struct of an Ecto schema or an Ash resource. Only these fields are sent | an object |
| an Ash resource | its public attributes | an object |
| `{:list, t}`, `{:map, t}`, `{:nullable, t}` | | `ReadonlyArray<T>`, `Record<string, T>`, `T \| null` |
| `{:stream, t}` | `@streams.name` | `ReadonlyArray<StreamRow<T>>` |
| `{:async, t}` | an `AsyncResult` | `Async<T>` |
| `{:page, t}` | an Ash page | `Page<T>` |
| `{:form, shape}` | a `Phoenix.HTML.Form` | `LiveForm<T>` |
| `:upload` | `@uploads.name` | `Upload` |
| `Phoenix.LiveView.JS` | a `%JS{}` command | `() => void` |
| `:map`, `:list`, `:any` | plain JSON values. A struct inside one raises | `Record<string, unknown>`, `unknown[]`, `unknown` |
| a module with the `Gizzard.Type` behaviour | what it encodes | what it says |

An attribute that is neither `required` nor has a `default` is `T | null`. A column of an Ecto schema is also
`T | null`, unless it is the primary key, because Ecto does not record `NOT NULL`.

## Structs send only the fields you name

This schema has a `cost` that the cart does not list, so it never reaches the browser:

<!-- code: ../examples/demo/lib/demo/shop/line_item.ex#schema -->
```elixir
@primary_key {:id, :string, autogenerate: false}
embedded_schema do
  field(:name, :string)
  field(:qty, :integer)
  field(:price, :decimal)
  # Not in the island's list of fields, so it never leaves the server.
  field(:cost, :decimal)
end
```
<!-- /code -->

A struct given where a shape or `:map` is declared raises `Gizzard.EncodeError`, which names the prop and the path
to the value, and never prints the value.

## Rules that keep updates small

- Pass props by name. A spread, `{@props}`, turns LiveView's change tracking off, and every prop is sent again.
- Compute an expensive list in an assign, not in the template. A computed prop is sent again when its source
  changes, even if its result does not.
- Prop, event and slot names are lowercase, because the browser lowercases attribute names.

## Generated files

`mix compile` writes `assets/solid/gizzard.gen.ts` in development, from every declaration. Commit it. Elsewhere it
only warns when the file is stale, which fails `mix compile --warnings-as-errors`.

<!-- code: ../examples/demo/commands.sh#types -->
```sh
mix gizzard.types
mix gizzard.types --check
```
<!-- /code -->

To start an island, let the generator write the declaration and the component:

<!-- code: ../examples/demo/commands.sh#generate -->
```sh
mix gizzard.gen.island price_tag label:string cents:integer note:nullable:string
```
<!-- /code -->

`mix gizzard.list --json` and `Gizzard.Info.islands/1` list every island with its props, events and component
file.
