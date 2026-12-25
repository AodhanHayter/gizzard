defmodule Gizzard.Island.Slot do
  @moduledoc """
  One slot of a `Gizzard.Island`: HEEx that the call site gives, which LiveView renders inside the island.

  The default slot is `:inner_block`, which the component receives as `props.children`. A named slot arrives as
  `props.<name>`. `required` says whether a call site must give it. `line` is where the slot is declared.
  """

  @enforce_keys [:name]
  defstruct [:name, :line, :doc, required: false]

  @type t :: %__MODULE__{
          name: atom,
          line: pos_integer | nil,
          doc: String.t() | nil,
          required: boolean
        }

  @doc "The name of the prop that the component receives for this slot."
  @spec prop(t) :: atom
  def prop(%__MODULE__{name: :inner_block}), do: :children
  def prop(%__MODULE__{name: name}), do: name
end
