defmodule Gizzard.Island.Push do
  @moduledoc """
  One push of a `Gizzard.Island`, from the server to one island.

  `payload` is a shape. `line` is where the push is declared.
  """

  @enforce_keys [:name, :payload]
  defstruct [:name, :payload, :line]

  @type t :: %__MODULE__{
          name: atom,
          payload: %{optional(atom) => Gizzard.Type.t()},
          line: pos_integer | nil
        }
end
