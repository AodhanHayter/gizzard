defmodule Gizzard.EncodeError do
  @moduledoc """
  Raised when a value cannot be sent as its declared type. Its code is `GZ301`.

  The message names the path to the value, the type, and what was received. It never prints the contents of a
  struct or of a string, which may be secret.
  """

  # `island`, `id` and `declared_at` are filled in by `Gizzard.Island`, which knows them. For the payload of a
  # push or a reply, `Gizzard.Events` fills in `call`, the call as it was written, and `declaration`, the start
  # of the line that declares the payload. `row` says that the value is a row of a stream.
  defexception [
    :at,
    :expected,
    :got,
    :record,
    :hint,
    :struct,
    :within,
    :missing,
    :load,
    :reason,
    :island,
    :id,
    :declared_at,
    :call,
    :declaration,
    row: false
  ]

  @type t :: %__MODULE__{
          at: Gizzard.Wire.path(),
          expected: Gizzard.Type.t() | String.t() | nil,
          got: String.t() | nil,
          record: {module, non_neg_integer} | nil,
          hint: String.t() | nil,
          struct: module | nil,
          within: :map | :list | :any | module | nil,
          missing: {:load | :preload, atom} | nil,
          load: list | nil,
          reason: String.t() | nil,
          island: atom | nil,
          id: String.t() | nil,
          declared_at: String.t() | nil,
          call: String.t() | nil,
          declaration: String.t() | nil,
          row: boolean
        }

  # What to load, as the query that reads the outermost record writes it: `[lines: [:subtotal]]`.
  @doc false
  def under(%__MODULE__{missing: nil} = error, _field), do: error
  def under(%__MODULE__{load: nil} = error, field), do: %{error | load: [field]}
  def under(%__MODULE__{load: inner} = error, field), do: %{error | load: [{field, inner}]}

  # The outermost struct on the way to the value whose module gave the types, and how many segments of `at` lead
  # to it: nothing below it can be declared where it is.
  @doc false
  def record(%__MODULE__{} = error, module, depth), do: %{error | record: {module, depth}}

  @impl true
  def message(%__MODULE__{call: nil, at: [prop | _]} = error) do
    "gizzard GZ301: #{subject(error)}cannot send prop `#{prop}`.\n\n#{body(error)}"
  end

  def message(%__MODULE__{call: call} = error),
    do: "gizzard GZ301: #{call} cannot send its payload.\n\n#{body(error)}"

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
    declaration = error.declaration || "attr #{inspect(prop)},"

    """
      at:  #{path(error.at)}
      got: a %#{inspect(module)}{} struct inside a value typed #{inspect(within)}

    Structs cross to the browser only when the declaration names their fields:

        #{declaration} #{streamed(error, suggestion(rest, "{#{inspect(module)}, [:id, :name]}"))}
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

  defp hint(%{got: "nil", expected: type, record: {module, depth}} = error)
       when not is_binary(type) do
    shape = error.at |> Enum.drop(depth) |> suggestion("{:nullable, #{inspect(written(type))}}")

    "\nIf it may be nil, declare a shape in place of #{inspect(module)}, with a type for each field: #{shape}\n"
  end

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

  defp streamed(%{row: true}, type), do: "{:stream, #{type}}"
  defp streamed(_error, type), do: type

  # The type that would let the value through: `type`, inside what the path that leads to it goes through.
  # A map key that cannot be a field name is data, so it is not turned into an atom.
  defp suggestion([], type), do: type

  defp suggestion([index | rest], type) when is_integer(index),
    do: "{:list, #{suggestion(rest, type)}}"

  defp suggestion([name | rest], type) do
    if field?(name),
      do: "%{#{name}: #{suggestion(rest, type)}}",
      else: "{:map, #{suggestion(rest, type)}}"
  end

  # A schema's type as a declaration can write it.
  defp written({kind, _}) when kind in [:union, :optional], do: :any
  defp written({:values, _type, _values}), do: :any

  defp written({wrapper, type}) when wrapper in [:list, :map, :nullable],
    do: {wrapper, written(type)}

  defp written(shape) when is_non_struct_map(shape),
    do: Map.new(shape, fn {name, type} -> {name, written(type)} end)

  defp written(type), do: type

  defp field?(name), do: to_string(name) =~ ~r/\A[a-z_]\w*\z/
end
