defmodule Gizzard.EncodeError do
  @moduledoc """
  Raised when a value cannot be sent as its declared type. Its code is `GZ301`.

  The message names the path to the value, the type, and what was received. It never prints the contents of a
  struct or of a string, which may be secret.
  """

  # `island`, `id` and `declared_at` are filled in by `Gizzard.Island`, which knows them.
  defexception [
    :at,
    :expected,
    :got,
    :hint,
    :struct,
    :within,
    :missing,
    :load,
    :reason,
    :island,
    :id,
    :declared_at
  ]

  @type t :: %__MODULE__{
          at: Gizzard.Wire.path(),
          expected: Gizzard.Type.t() | String.t() | nil,
          got: String.t() | nil,
          hint: String.t() | nil,
          struct: module | nil,
          within: :map | :list | :any | module | nil,
          missing: {:load | :preload, atom} | nil,
          load: list | nil,
          reason: String.t() | nil,
          island: atom | nil,
          id: String.t() | nil,
          declared_at: String.t() | nil
        }

  # What to load, as the query that reads the outermost record writes it: `[lines: [:subtotal]]`.
  @doc false
  def under(%__MODULE__{missing: nil} = error, _field), do: error
  def under(%__MODULE__{load: nil} = error, field), do: %{error | load: [field]}
  def under(%__MODULE__{load: inner} = error, field), do: %{error | load: [{field, inner}]}

  @impl true
  def message(%__MODULE__{at: [prop | _]} = error) do
    "gizzard GZ301: #{subject(error)}cannot send prop `#{prop}`.\n\n#{body(error)}"
  end

  defp subject(%{island: nil}), do: ""
  defp subject(%{island: island, id: id}), do: ~s(<.#{island} id="#{id}"> )

  defp body(%{reason: reason} = error) when reason != nil do
    "  at:  #{path(error.at)}\n\n#{reason}\n" <> declared(error)
  end

  defp body(%{missing: {how, field}} = error) do
    {what, query} =
      case how do
        :load -> {"a field", "read"}
        :preload -> {"an association", "query"}
      end

    """
      at:  #{path(error.at)}
      got: #{what} that is not loaded

    `#{field}` is not loaded, and encoding never loads data. Add #{how}: #{inspect(error.load || [field])} to the #{query} that returns it.
    """ <> declared(error)
  end

  # A struct in a value that names no fields: say how to name them.
  defp body(%{struct: module, within: within, at: [prop | rest]} = error)
       when module != nil and within in [:map, :list, :any] do
    """
      at:  #{path(error.at)}
      got: a %#{inspect(module)}{} struct inside a value typed #{inspect(within)}

    Structs cross to the browser only when the declaration names their fields:

        attr #{inspect(prop)}, #{suggestion(rest, module)}
    """
  end

  defp body(%{struct: module, within: type} = error) when module != nil do
    """
      at:  #{path(error.at)}
      got: a %#{inspect(module)}{} struct in what #{inspect(type)}.encode/1 returned

    A custom type must return plain values: maps, lists, strings, numbers, booleans and nil.
    """ <> declared(error)
  end

  defp body(%{within: nil} = error) do
    "  at:       #{path(error.at)}\n  expected: #{expected(error.expected)}\n  got:      #{error.got}\n" <>
      hint(error) <> declared(error)
  end

  defp body(error) do
    "  at:  #{path(error.at)}\n  got: #{error.got} inside a value typed #{inspect(error.within)}\n\n" <>
      "It takes maps, lists, strings, numbers, booleans and nil.\n" <> declared(error)
  end

  defp hint(%{hint: hint}) when hint != nil, do: "\n#{hint}\n"

  defp hint(%{got: "nil", expected: type}) when not is_binary(type),
    do: "\nIf it may be nil, declare it as {:nullable, #{inspect(type)}}.\n"

  defp hint(_error), do: ""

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
  defp suggestion([], module), do: "{#{inspect(module)}, [:id, :name]}"

  defp suggestion([index | rest], module) when is_integer(index),
    do: "{:list, #{suggestion(rest, module)}}"

  defp suggestion([name | rest], module) do
    if field?(name),
      do: "%{#{name}: #{suggestion(rest, module)}}",
      else: "{:map, #{suggestion(rest, module)}}"
  end

  defp field?(name), do: to_string(name) =~ ~r/\A[a-z_]\w*\z/
end
