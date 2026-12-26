defmodule Gizzard.Type do
  @moduledoc """
  The types a prop can be declared with, and the behaviour for a custom scalar.

  A value crosses to the browser only as its declared type says. A struct crosses only where a type names its
  fields: a shape such as `%{id: :integer}` or a `{Module, [:id]}` sends those fields and no others. An Ash
  resource may be used bare, and then sends its public attributes.

  A module that implements this behaviour is a type of its own, for example a money type:

      defmodule MyApp.MoneyType do
        @behaviour Gizzard.Type

        @impl true
        def encode(%MyApp.Money{} = money), do: MyApp.Money.to_string(money)

        @impl true
        def typescript, do: "string"
      end

      attr :price, MyApp.MoneyType, required: true

  What `encode/1` returns must be plain values. A struct in it raises, as it would anywhere else. If `encode/1`
  itself raises, `Gizzard.EncodeError` names the exception and its line, and leaves its message out, because that
  can print the value.
  """

  @doc "Turns a value of this type into plain terms: maps, lists, strings, numbers, booleans and nil."
  @callback encode(value :: term) :: term

  @doc "The TypeScript type of what `encode/1` returns."
  @callback typescript() :: String.t()

  @type scalar :: :string | :boolean | :integer | :float | :atom

  @type struct_scalar :: Date | Time | DateTime | NaiveDateTime | Decimal | URI

  @typedoc "The fields of a struct that a type names, with those of its relationships."
  @type selection :: [atom | {atom, selection}]

  @typedoc """
  A declared type.

    * `:map`, `:list` and `:any` take plain JSON values. A struct inside one of them raises.
    * `{Module, [:field, relation: [:field]]}` takes a struct of `Module` and sends those fields. Their types
      come from the Ecto schema or the Ash resource.
    * `Module` is an Ash resource, sent as its public attributes, or a `Gizzard.Type`.
    * `{:form, shape}` takes a `%Phoenix.HTML.Form{}`. Its shape names the fields that controls hold, the nested
      forms (`%{field: type}`) and the lists of them (`{:list, %{field: type}}`). A field typed
      `{:write_only, type}` is submitted and never sent back to the browser.
    * `{:values, type, values}`, `{:union, members}` and `{:optional, type}` are what `values:`, an Ecto or
      Ash enum, an Ash union and a nullable field of an Ash typed map (which may be absent) become. They are
      not written in a declaration.
  """
  @type t ::
          scalar
          | struct_scalar
          | :map
          | :list
          | :any
          | :upload
          | {:list, t}
          | {:map, t}
          | {:nullable, t}
          | {:page, t}
          | {:async, t}
          | {:stream, t}
          | {:form, %{optional(atom) => t}}
          | {:write_only, t}
          | %{optional(atom) => t}
          | {module, selection}
          | module
          | {:values, scalar, [term]}
          | {:union, %{optional(atom) => t}}
          | {:optional, t}
end
