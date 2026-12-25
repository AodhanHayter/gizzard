defmodule Gizzard.Test.Payload do
  @moduledoc false
  # What a test gives `emit/3` as a payload, checked against the declared shape as the browser would send it:
  # JSON, so keys and atoms are strings, and dates and decimals are too.

  alias Gizzard.Fields
  alias Gizzard.Wire

  @strings [:string, :atom, Date, Time, DateTime, NaiveDateTime, Decimal, URI]

  @type problem :: %{at: Wire.path(), expected: String.t(), got: String.t()}

  @doc "The payload as the server would receive it, or the first part that does not match the shape."
  @spec check(term, Gizzard.Type.t()) :: {:ok, term} | {:error, problem}
  def check(payload, shape) do
    {:ok, value(payload, shape, [:payload])}
  catch
    {:mismatch, problem} -> {:error, problem}
  end

  # `at` is the path, innermost segment last.
  defp value(nil, {:nullable, _type}, _at), do: nil

  defp value(value, {wrapper, type}, at) when wrapper in [:nullable, :optional],
    do: value(value, type, at)

  defp value(value, type, at) when type in @strings do
    case value do
      _ when is_binary(value) -> value
      _ when is_atom(value) and not is_boolean(value) and value != nil -> Atom.to_string(value)
      _ -> mismatch(at, "a string", value)
    end
  end

  defp value(value, :integer, _at) when is_integer(value), do: value
  # A browser writes a whole float as an integer.
  defp value(value, :float, _at) when is_number(value), do: value
  defp value(value, :boolean, _at) when is_boolean(value), do: value

  defp value(value, {:values, _type, values}, at) do
    sent = json(value, at)

    if sent in Enum.map(values, &json(&1, at)),
      do: sent,
      else: mismatch(at, "one of #{inspect(values)}", value)
  end

  defp value(value, {:list, type}, at) when is_list(value),
    do: value |> Enum.with_index() |> Enum.map(fn {item, i} -> value(item, type, at ++ [i]) end)

  defp value(value, {:map, type}, at) when is_non_struct_map(value) do
    Map.new(value, fn {key, item} -> {to_string(key), value(item, type, at ++ [key])} end)
  end

  defp value(value, shape, at) when is_non_struct_map(shape) and is_non_struct_map(value),
    do: object(value, Enum.sort(shape), at)

  defp value(value, {module, selection}, at) when is_non_struct_map(value) do
    {:ok, fields} = Fields.select(module, selection)
    object(value, fields, at)
  end

  # An untyped value, a custom type, or one of the types that only a server makes.
  defp value(value, :any, at), do: json(value, at)
  defp value(value, :map, at) when is_non_struct_map(value), do: json(value, at)
  defp value(value, :list, at) when is_list(value), do: json(value, at)

  defp value(value, {wrapper, _type}, at) when wrapper in [:page, :async, :union],
    do: json(value, at)

  defp value(value, module, at) when is_atom(module) do
    case Fields.kind(module) do
      :custom -> json(value, at)
      :resource when is_non_struct_map(value) -> object(value, Fields.public(module), at)
      _ -> mismatch(at, inspect(module), value)
    end
  end

  defp value(value, type, at), do: mismatch(at, inspect(type), value)

  defp object(value, fields, at) do
    sent = Map.new(value, fn {key, item} -> {to_string(key), item} end)

    case Map.keys(sent) -- Enum.map(fields, fn {name, _type} -> Atom.to_string(name) end) do
      [] -> :ok
      [key | _] -> refuse(at, "only the declared keys", "the key #{inspect(key)} too")
    end

    for {name, type} <- fields, into: %{} do
      key = Atom.to_string(name)

      case sent do
        %{^key => item} -> {key, value(item, type, at ++ [name])}
        _ -> refuse(at ++ [name], inspect(type), "no #{inspect(name)} key")
      end
    end
  end

  defp json(value, _at) when is_binary(value) or is_number(value) or is_boolean(value),
    do: value

  defp json(nil, _at), do: nil
  defp json(value, _at) when is_atom(value), do: Atom.to_string(value)

  defp json(value, at) when is_list(value),
    do: value |> Enum.with_index() |> Enum.map(fn {item, i} -> json(item, at ++ [i]) end)

  defp json(value, at) when is_non_struct_map(value),
    do: Map.new(value, fn {key, item} -> {to_string(key), json(item, at ++ [key])} end)

  defp json(value, at), do: mismatch(at, "a JSON value", value)

  defp mismatch(at, expected, value), do: refuse(at, expected, Wire.describe(value))

  defp refuse(at, expected, got), do: throw({:mismatch, %{at: at, expected: expected, got: got}})
end
