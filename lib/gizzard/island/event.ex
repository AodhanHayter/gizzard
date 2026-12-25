defmodule Gizzard.Island.Event do
  @moduledoc """
  One event of a `Gizzard.Island`, from the browser to the server.

  `payload` and `reply` are shapes; `reply` is `nil` for an event that is not replied to. `required` says whether
  a call site must pass `on_<name>`. `line` is where the event is declared.
  """

  @enforce_keys [:name, :payload]
  defstruct [:name, :payload, :reply, :line, required: true]

  @type t :: %__MODULE__{
          name: atom,
          payload: %{optional(atom) => Gizzard.Type.t()},
          reply: %{optional(atom) => Gizzard.Type.t()} | nil,
          line: pos_integer | nil,
          required: boolean
        }
end
