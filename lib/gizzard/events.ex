defmodule Gizzard.Events do
  @moduledoc false
  # What the generated `push_<island>` and `reply_<island>` do: encode the payload against the declared shape
  # and only then hand it to Phoenix. They take any argument and refuse a wrong one with a
  # `Gizzard.EncodeError`, because another exception could print the payload, or the socket and its assigns.
  #
  # They are stricter than a prop: a key that the shape does not name, or a struct where a shape is declared,
  # raises rather than being left out without a word. A stream row is checked the same way.

  alias Gizzard.EncodeError
  alias Gizzard.Island
  alias Gizzard.Wire
  alias Phoenix.LiveView.Socket

  @spec push(Socket.t(), Island.t(), String.t(), atom, map) :: Socket.t()
  def push(socket, %Island{} = island, id, name, payload) do
    call = "push_#{island.name}(socket, #{written(id, "id")}, #{written(name, "name")}, payload)"
    socket!(socket, call)
    if not dom_id?(id), do: refuse!(call, :id, "the DOM id of the island, a string", id)
    push = declared!(name, island.pushes, "a declared push", island, call)
    encoded = encode!(payload, push.payload, island, {call, "push #{inspect(name)},", push.line})

    Phoenix.LiveView.push_event(socket, "gz:" <> id, %{
      name: Atom.to_string(name),
      payload: encoded
    })
  end

  @spec reply(Socket.t(), Island.t(), atom, map) :: {:reply, map, Socket.t()}
  def reply(socket, %Island{} = island, name, payload) do
    call = "reply_#{island.name}(socket, #{written(name, "name")}, payload)"
    socket!(socket, call)
    events = Enum.filter(island.events, & &1.reply)
    event = declared!(name, events, "a declared event with a reply", island, call)
    declaration = "event #{inspect(name)}, #{inspect(event.payload)}, reply:"
    {:reply, encode!(payload, event.reply, island, {call, declaration, event.line}), socket}
  end

  # An argument as a message writes it. What is neither a name nor an id may be anything, so it is not printed.
  defp written(name, _variable) when is_atom(name), do: inspect(name)
  defp written(value, "id"), do: if(dom_id?(value), do: inspect(value), else: "id")
  defp written(_value, variable), do: variable

  defp dom_id?(id), do: is_binary(id) and String.valid?(id)

  defp socket!(%Socket{}, _call), do: :ok

  defp socket!(other, call),
    do: refuse!(call, :socket, "a %Phoenix.LiveView.Socket{} struct", other)

  defp declared!(name, declarations, what, island, call) do
    with nil <- Enum.find(declarations, &(&1.name == name)) do
      names =
        declarations |> Enum.map(& &1.name) |> Enum.sort() |> Enum.map_join(", ", &inspect/1)

      hint = "The island is declared at #{Island.declared_at(island, island.line)}."
      refuse!(call, :name, "#{what}, one of #{names}", name, hint)
    end
  end

  defp refuse!(call, argument, expected, value, hint \\ nil) do
    raise EncodeError,
      call: call,
      at: [argument],
      expected: expected,
      got: Wire.describe(value),
      hint: hint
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
  @spec strict!(term, Gizzard.Type.t(), Wire.path()) :: term
  def strict!(%module{}, shape, at) when is_non_struct_map(shape) do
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

  def strict!(value, shape, at) when is_non_struct_map(shape) and is_map(value) do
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

  def strict!(nil, {:nullable, _type}, _at), do: :ok
  def strict!(value, {:nullable, type}, at), do: strict!(value, type, at)

  def strict!(value, {:list, type}, at) when is_list(value) and is_integer(length(value)) do
    value |> Enum.with_index() |> Enum.each(fn {item, i} -> strict!(item, type, at ++ [i]) end)
  end

  # A key that is not a name is left for `Gizzard.Wire` to refuse: in the path, it would be printed.
  def strict!(value, {:map, type}, at) when is_non_struct_map(value) do
    for {key, item} <- value, is_atom(key) or is_binary(key) or is_integer(key) do
      strict!(item, type, at ++ [key])
    end
  end

  def strict!(_value, _type, _at), do: :ok

  # A key is a name. A key of another kind is data, and is not printed.
  defp describe_key(key) when is_atom(key), do: inspect(key)
  defp describe_key(key) when is_binary(key), do: "#{inspect(key)}, a string"
  defp describe_key(_key), do: "that is neither an atom nor a string"
end
