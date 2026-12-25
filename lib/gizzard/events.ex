defmodule Gizzard.Events do
  @moduledoc false
  # What the generated `push_<island>` and `reply_<island>` do: encode the payload against the declared shape
  # and only then hand it to Phoenix. They are stricter than a prop: a key that the shape does not name, or a
  # struct where a shape is declared, raises rather than being left out without a word.

  alias Gizzard.EncodeError
  alias Gizzard.Island
  alias Gizzard.Wire

  @spec push(Phoenix.LiveView.Socket.t(), Island.t(), String.t(), atom, map) ::
          Phoenix.LiveView.Socket.t()
  def push(socket, %Island{} = island, id, name, payload) do
    push = Enum.find(island.pushes, &(&1.name == name))
    call = "push_#{island.name}(socket, #{inspect(id)}, #{inspect(name)}, payload)"
    declaration = "push #{inspect(name)},"
    encoded = encode!(payload, push.payload, island, {call, declaration, push.line})

    Phoenix.LiveView.push_event(socket, "gz:" <> id, %{
      name: Atom.to_string(name),
      payload: encoded
    })
  end

  @spec reply(Phoenix.LiveView.Socket.t(), Island.t(), atom, map) ::
          {:reply, map, Phoenix.LiveView.Socket.t()}
  def reply(socket, %Island{} = island, name, payload) do
    event = Enum.find(island.events, &(&1.name == name))
    call = "reply_#{island.name}(socket, #{inspect(name)}, payload)"
    declaration = "event #{inspect(name)}, #{inspect(event.payload)}, reply:"
    {:reply, encode!(payload, event.reply, island, {call, declaration, event.line}), socket}
  end

  defp encode!(payload, shape, island, {call, declaration, line}) do
    strict!(payload, shape, [:payload])
    Wire.to_plain!(payload, shape, [:payload])
  rescue
    error in EncodeError ->
      declared_at = Island.declared_at(island, line)
      error = %{error | call: call, declaration: declaration, declared_at: declared_at}
      reraise error, __STACKTRACE__
  end

  # `at` is the path, innermost segment last. A value of the wrong kind is left for `Gizzard.Wire` to refuse.
  defp strict!(%module{}, shape, at) when is_non_struct_map(shape) do
    keys = shape |> Map.keys() |> Enum.sort()
    names = Enum.map_join(keys, ", ", &inspect/1)

    raise EncodeError,
      at: at,
      expected: "a map with the keys #{names}",
      got: "a %#{inspect(module)}{} struct",
      hint:
        "Pass the declared keys only, for example Map.take(value, #{inspect(keys)}), or declare " <>
          "{#{inspect(module)}, #{inspect(keys)}} in place of the shape."
  end

  defp strict!(value, shape, at) when is_non_struct_map(shape) and is_map(value) do
    case value |> Map.keys() |> Enum.reject(&is_map_key(shape, &1)) |> Enum.sort() do
      [] ->
        Enum.each(value, fn {key, item} -> strict!(item, Map.fetch!(shape, key), at ++ [key]) end)

      [key | _] ->
        keys = shape |> Map.keys() |> Enum.sort()

        raise EncodeError,
          at: at,
          expected: "only the keys #{Enum.map_join(keys, ", ", &inspect/1)}",
          got: "a map that also has the key #{describe_key(key)}",
          hint:
            "Add the key to the shape, or leave it out, for example with " <>
              "Map.take(value, #{inspect(keys)})."
    end
  end

  defp strict!(nil, {:nullable, _type}, _at), do: :ok
  defp strict!(value, {:nullable, type}, at), do: strict!(value, type, at)

  defp strict!(value, {:list, type}, at) when is_list(value) and is_integer(length(value)) do
    value |> Enum.with_index() |> Enum.each(fn {item, i} -> strict!(item, type, at ++ [i]) end)
  end

  defp strict!(value, {:map, type}, at) when is_non_struct_map(value),
    do: Enum.each(value, fn {key, item} -> strict!(item, type, at ++ [key]) end)

  defp strict!(_value, _type, _at), do: :ok

  # A key is a name. A key of another kind is data, and is not printed.
  defp describe_key(key) when is_atom(key), do: inspect(key)
  defp describe_key(key) when is_binary(key), do: "#{inspect(key)}, a string"
  defp describe_key(_key), do: "that is neither an atom nor a string"
end
