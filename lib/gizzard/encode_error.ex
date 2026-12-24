defmodule Gizzard.EncodeError do
  @moduledoc """
  Raised when a value does not match its declared type.

  The message names the path to the value, the type, and what was received. It never prints the contents of a
  struct.
  """

  # `island`, `id` and `declared_at` are filled in by `Gizzard.Island`, which knows them.
  defexception [:at, :expected, :got, :struct, :within, :island, :id, :declared_at]

  @type t :: %__MODULE__{
          at: Gizzard.Wire.path(),
          expected: Gizzard.Type.t() | String.t() | nil,
          got: String.t() | nil,
          struct: module | nil,
          within: :map | :list | :any | nil,
          island: atom | nil,
          id: String.t() | nil,
          declared_at: String.t() | nil
        }

  @impl true
  def message(%__MODULE__{at: [prop | _]} = error) do
    "#{subject(error)}cannot send prop `#{prop}`.\n\n#{body(error)}"
  end

  defp subject(%{island: nil}), do: ""
  defp subject(%{island: island, id: id}), do: ~s(<.#{island} id="#{id}"> )

  # A struct in a value that names no fields: say how to name them.
  defp body(%{struct: module, within: within, at: [prop | rest]} = error) when module != nil do
    """
      at:  #{path(error.at)}
      got: a %#{inspect(module)}{} struct inside a value typed #{inspect(within)}

    Structs cross to the browser only when the declaration names their fields:

        attr #{inspect(prop)}, #{suggestion(rest)}
    """
  end

  defp body(%{within: nil} = error) do
    "  at:       #{path(error.at)}\n  expected: #{expected(error.expected)}\n  got:      #{error.got}\n" <>
      declared(error)
  end

  defp body(error) do
    "  at:  #{path(error.at)}\n  got: #{error.got} inside a value typed #{inspect(error.within)}\n" <>
      declared(error)
  end

  defp declared(%{declared_at: nil}), do: ""
  defp declared(%{declared_at: at}), do: "\nThe type is declared at #{at}.\n"

  defp expected(text) when is_binary(text), do: text
  defp expected(type), do: inspect(type)

  defp path([prop | rest]), do: Enum.reduce(rest, to_string(prop), &(&2 <> segment(&1)))

  defp segment(index) when is_integer(index), do: "[#{index}]"

  defp segment(name) do
    if field?(name), do: ".#{name}", else: "[#{inspect(to_string(name))}]"
  end

  # The type that would let the struct through, built from the path that leads to it.
  # A map key that cannot be a field name is data, so it is not turned into an atom.
  defp suggestion([]), do: "%{id: :integer, name: :string}"
  defp suggestion([index | rest]) when is_integer(index), do: "{:list, #{suggestion(rest)}}"

  defp suggestion([name | rest]) do
    if field?(name), do: "%{#{name}: #{suggestion(rest)}}", else: "{:map, #{suggestion(rest)}}"
  end

  defp field?(name), do: to_string(name) =~ ~r/\A[a-z_]\w*\z/
end
