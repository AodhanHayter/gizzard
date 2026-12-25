defmodule Gizzard.Clauses do
  @moduledoc false
  # The `push_<island>` and `reply_<island>` clauses of one island. Their patterns and guards are real code, so
  # that the Elixir type checker warns at a call with a wrong payload or an unknown name. A catch-all clause
  # would silence it, so there is none.

  alias Gizzard.Island

  @spec define(Island.t()) :: [Macro.t()]
  def define(%Island{} = island) do
    replies = Enum.filter(island.events, & &1.reply)

    function(island, :push, island.pushes) ++ function(island, :reply, replies)
  end

  defp function(_island, _kind, []), do: []

  defp function(island, :push, pushes) do
    id = Macro.var(:id, __MODULE__)

    clauses =
      Enum.map(pushes, fn push ->
        clause(island, :push, push.name, push.payload, [id], [quote(do: is_binary(unquote(id)))])
      end)

    [documentation("Sends a declared push to the one island with the DOM id `id`.") | clauses]
  end

  defp function(island, :reply, events) do
    clauses = Enum.map(events, &clause(island, :reply, &1.name, &1.reply, [], []))

    [documentation("Replies to a declared event, as a `handle_event/3` returns it.") | clauses]
  end

  defp documentation(text), do: quote(do: @doc(unquote(text)))

  # `Kernel`'s `def`: LiveView's is for components.
  defp clause(island, kind, name, shape, args, guards) do
    socket = Macro.var(:socket, __MODULE__)
    payload = Macro.var(:payload, __MODULE__)
    {pattern, _count, shape_guards} = match(shape, 0)
    head = [socket] ++ args ++ [name, quote(do: unquote(pattern) = unquote(payload))]
    call = {:"#{kind}_#{island.name}", [], head}

    head =
      case guards ++ shape_guards do
        [] -> call
        all -> {:when, [], [call, Enum.reduce(all, &quote(do: unquote(&2) and unquote(&1)))]}
      end

    body =
      quote do
        unquote(Gizzard.Events).unquote(kind)(
          unquote_splicing([socket, quote(do: __gizzard__(unquote(island.name)))] ++ args),
          unquote(name),
          unquote(payload)
        )
      end

    quote do
      Kernel.def(unquote(head), do: unquote(body))
    end
  end

  # The pattern of a shape, and the guards on what it binds. `count` numbers the variables.
  defp match(shape, count) do
    {fields, {count, guards}} =
      shape
      |> Enum.sort()
      |> Enum.map_reduce({count, []}, fn {key, type}, {count, guards} ->
        {pattern, count, more} = field(type, count)
        {{key, pattern}, {count, guards ++ more}}
      end)

    {{:%{}, [], fields}, count, guards}
  end

  defp field(shape, count) when is_non_struct_map(shape), do: match(shape, count)

  defp field(type, count) do
    variable = Macro.var(:"field#{count}", __MODULE__)

    case guard(type, variable) do
      nil -> {Macro.var(:_, __MODULE__), count, []}
      guard -> {variable, count + 1, [guard]}
    end
  end

  # What `Gizzard.Wire` accepts for a type, as far as a guard can say it. nil: it cannot.
  defp guard(:string, value), do: quote(do: is_binary(unquote(value)))
  defp guard(:integer, value), do: quote(do: is_integer(unquote(value)))
  defp guard(:float, value), do: quote(do: is_float(unquote(value)))
  defp guard(:boolean, value), do: quote(do: is_boolean(unquote(value)))
  defp guard(:atom, value), do: quote(do: is_atom(unquote(value)))
  defp guard(:list, value), do: quote(do: is_list(unquote(value)))
  defp guard(:map, value), do: quote(do: is_non_struct_map(unquote(value)))
  defp guard(:any, _value), do: nil

  defp guard(module, value) when module in [Date, Time, DateTime, NaiveDateTime, Decimal, URI],
    do: quote(do: is_struct(unquote(value), unquote(module)))

  defp guard({:values, _type, values}, value),
    do: quote(do: unquote(value) in unquote(Macro.escape(values)))

  defp guard({:list, _}, value), do: quote(do: is_list(unquote(value)))
  defp guard({:map, _}, value), do: quote(do: is_non_struct_map(unquote(value)))
  defp guard({:page, _}, value), do: quote(do: is_struct(unquote(value)))

  defp guard({:async, _}, value),
    do: quote(do: is_struct(unquote(value), Phoenix.LiveView.AsyncResult))

  defp guard(shape, value) when is_non_struct_map(shape), do: quote(do: is_map(unquote(value)))

  defp guard({wrapper, type}, value) when wrapper in [:nullable, :optional] do
    with guard when guard != nil <- guard(type, value),
         do: quote(do: is_nil(unquote(value)) or unquote(guard))
  end

  defp guard({module, _selection}, value),
    do: quote(do: is_struct(unquote(value), unquote(module)))

  # A module: an Ash resource's struct, or a custom type, which takes what it says.
  defp guard(module, value) do
    if Gizzard.Fields.kind(module) == :resource,
      do: quote(do: is_struct(unquote(value), unquote(module)))
  end
end
