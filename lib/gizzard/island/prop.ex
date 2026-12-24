defmodule Gizzard.Island.Prop do
  @moduledoc """
  One prop of a `Gizzard.Island`.

  `type` is the declared type, wrapped in `{:nullable, type}` when the attribute may be left out. `key` names
  the field that identifies a row, for a list of objects. `line` is where the prop is declared.
  """

  @enforce_keys [:name, :type]
  defstruct [:name, :type, :line, :doc, key: :id]

  @type t :: %__MODULE__{
          name: atom,
          type: Gizzard.Type.t(),
          key: atom,
          line: pos_integer | nil,
          doc: String.t() | nil
        }
end
