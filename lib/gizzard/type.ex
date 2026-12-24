defmodule Gizzard.Type do
  @moduledoc """
  The types a prop can be declared with.

  A value crosses to the browser only as its declared type says. A struct crosses only where a type names its
  fields: a shape such as `%{id: :integer}` sends those fields and no others.
  """

  @type scalar :: :string | :boolean | :integer | :float | :atom

  @type struct_scalar :: Date | Time | DateTime | NaiveDateTime | Decimal | URI

  @typedoc "`:map`, `:list` and `:any` take plain JSON values. A struct inside one of them raises."
  @type t ::
          scalar
          | struct_scalar
          | :map
          | :list
          | :any
          | {:list, t}
          | {:map, t}
          | {:nullable, t}
          | %{optional(atom) => t}
end
