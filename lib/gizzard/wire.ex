defmodule Gizzard.Wire do
  @moduledoc """
  The encoder from Elixir values to the JSON that islands read.

  It is driven by the declared `t:Gizzard.Type.t/0`, never by the value, so there is one place where a field
  can be let out: the declaration.
  """

  alias Gizzard.EncodeError

  # Number.MAX_SAFE_INTEGER. JavaScript rounds larger integers without a warning.
  @max_safe_integer 9_007_199_254_740_991

  @typedoc "Where a value sits: the prop name, then field names, map keys and list indexes."
  @type path :: [atom | String.t() | non_neg_integer]

  @doc "Encodes `value` as `type` to a JSON string. Raises `Gizzard.EncodeError` if it does not match."
  @spec encode!(term, Gizzard.Type.t(), path) :: String.t()
  def encode!(value, type, path), do: value |> to_plain!(type, path) |> JSON.encode!()

  @doc """
  Converts `value` as `type` to plain terms: maps with string keys, lists and scalars.

  Raises `Gizzard.EncodeError` if it does not match.
  """
  @spec to_plain!(term, Gizzard.Type.t(), path) :: term
  def to_plain!(value, type, path), do: plain(value, type, Enum.reverse(path))

  # `at` is the path, innermost segment first.
  defp plain(nil, {:nullable, _type}, _at), do: nil
  defp plain(value, {:nullable, type}, at), do: plain(value, type, at)
  defp plain(value, :string, at) when is_binary(value), do: string!(value, at)
  defp plain(value, :boolean, _at) when is_boolean(value), do: value
  defp plain(value, :integer, at) when is_integer(value), do: integer!(value, at)
  defp plain(value, :float, _at) when is_float(value), do: value

  defp plain(value, :atom, _at) when is_atom(value) and not is_nil(value),
    do: Atom.to_string(value)

  defp plain(%Date{} = value, Date, _at), do: Date.to_iso8601(value)
  defp plain(%Time{} = value, Time, _at), do: Time.to_iso8601(value)
  defp plain(%DateTime{} = value, DateTime, _at), do: DateTime.to_iso8601(value)
  defp plain(%NaiveDateTime{} = value, NaiveDateTime, _at), do: NaiveDateTime.to_iso8601(value)
  defp plain(%URI{} = value, URI, _at), do: URI.to_string(value)

  # Decimal is an optional dependency.
  @compile {:no_warn_undefined, Decimal}
  defp plain(%{__struct__: Decimal} = value, Decimal, _at), do: Decimal.to_string(value, :normal)

  defp plain(value, {:list, type}, at) when is_list(value),
    do: Enum.with_index(value, &plain(&1, type, [&2 | at]))

  defp plain(value, {:map, type}, at) when is_non_struct_map(value) do
    Map.new(value, fn {key, item} ->
      name = key!(key, at)
      {name, plain(item, type, [name | at])}
    end)
  end

  defp plain(value, shape, at) when is_non_struct_map(shape) and is_map(value) do
    Map.new(shape, fn {field, type} ->
      case value do
        %{^field => item} -> {Atom.to_string(field), plain(item, type, [field | at])}
        _ -> fail!([field | at], expected: type, got: "no #{inspect(field)} key")
      end
    end)
  end

  defp plain(value, :map, at) when is_non_struct_map(value), do: json(value, :map, at)
  defp plain(value, :list, at) when is_list(value), do: json(value, :list, at)
  defp plain(value, :any, at), do: json(value, :any, at)
  defp plain(value, type, at), do: fail!(at, expected: type, got: describe(value))

  # A value inside an untyped prop. A struct stops here: nothing says which of its fields may leave.
  defp json(value, _within, _at) when is_boolean(value) or is_nil(value) or is_float(value),
    do: value

  defp json(value, _within, _at) when is_atom(value), do: Atom.to_string(value)
  defp json(value, _within, at) when is_binary(value), do: string!(value, at)
  defp json(value, _within, at) when is_integer(value), do: integer!(value, at)

  defp json(value, within, at) when is_list(value),
    do: Enum.with_index(value, &json(&1, within, [&2 | at]))

  defp json(value, within, at) when is_non_struct_map(value) do
    Map.new(value, fn {key, item} ->
      name = key!(key, at)
      {name, json(item, within, [name | at])}
    end)
  end

  defp json(%module{}, within, at), do: fail!(at, struct: module, within: within)
  defp json(value, within, at), do: fail!(at, got: describe(value), within: within)

  defp key!(key, _at) when is_atom(key), do: Atom.to_string(key)
  defp key!(key, at) when is_binary(key), do: string!(key, at)
  defp key!(key, _at) when is_integer(key), do: Integer.to_string(key)

  defp key!(key, at),
    do: fail!(at, expected: "a string, atom or integer key", got: describe(key) <> " as a key")

  defp string!(value, at) do
    if String.valid?(value),
      do: value,
      else: fail!(at, expected: :string, got: "a binary that is not valid UTF-8")
  end

  defp integer!(value, _at) when value in -@max_safe_integer..@max_safe_integer, do: value

  defp integer!(_value, at) do
    fail!(at,
      expected: :integer,
      got:
        "an integer beyond ±#{@max_safe_integer}, which JavaScript would round. Declare it as :string."
    )
  end

  defp fail!(at, fields), do: raise(EncodeError, [at: Enum.reverse(at)] ++ fields)

  # Never the contents of a struct, or of anything that can hold one.
  defp describe(%module{}), do: "a %#{inspect(module)}{} struct"
  defp describe(value) when is_map(value), do: "a map"
  defp describe(value) when is_list(value), do: "a list"
  defp describe(value) when is_tuple(value), do: "a tuple"
  defp describe(value) when is_function(value), do: "a function"
  defp describe(value) when is_pid(value), do: "a pid"
  defp describe(value) when is_port(value), do: "a port"
  defp describe(value) when is_reference(value), do: "a reference"
  defp describe(value), do: inspect(value, limit: 8, printable_limit: 80)
end
