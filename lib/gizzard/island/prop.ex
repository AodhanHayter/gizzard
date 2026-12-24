defmodule Gizzard.Island.Prop do
  @moduledoc """
  One prop of a `Gizzard.Island`.

  `key` names the field that identifies a row, for a list of objects. `line` is where the prop is declared.
  """

  @enforce_keys [:name, :type]
  defstruct [:name, :type, :line, key: :id]

  @type t :: %__MODULE__{
          name: atom,
          type: Gizzard.Type.t(),
          key: atom,
          line: pos_integer | nil
        }
end
