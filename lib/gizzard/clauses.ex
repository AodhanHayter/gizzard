defmodule Gizzard.Clauses do
  @moduledoc false
  # The `push_<island>` and `reply_<island>` clauses of one island. Two things must hold:
  #
  #   * No call may fail in a clause's head. The crash would print its arguments: the payload, and the socket
  #     with its assigns. So a public clause takes any value, and `Gizzard.Events` refuses the wrong ones.
  #   * The Elixir type checker warns at a call with a wrong payload or an unknown name. It infers what a clause
  #     takes from the calls in its body, so each clause has one, to a private function whose head says what the
  #     island declares. It is inside a `for` over an empty list, which the checker reads and which never runs.
  #
  # test/gizzard/events_test.exs holds the warnings and test/gizzard/events_secrets_test.exs the failures. A
  # `case`, an `or` or a `rescue` around that call loses the warnings, and so does one clause for all names.

  alias Gizzard.Island

  @spec define(Island.t()) :: [Macro.t()]
  def define(%Island{} = island) do
    replies = Enum.filter(island.events, & &1.reply)

    function(island, :push, island.pushes) ++ function(island, :reply, replies)
  end

  defp function(_island, _kind, []), do: []

  defp function(island, :push, pushes) do
    id = Macro.var(:id, __MODULE__)
    doc = "Sends a declared push to the one island with the DOM id `id`."

    clauses(island, :push, Enum.map(pushes, &{&1.name, &1.payload}), doc, [id], [
      quote(do: is_binary(unquote(id)))
    ])
  end

  defp function(island, :reply, events) do
    doc = "Replies to a declared event, as a `handle_event/3` returns it."
    clauses(island, :reply, Enum.map(events, &{&1.name, &1.reply}), doc, [], [])
  end

  # `declared` holds the name and the shape of each push or reply. `args` are the arguments between the socket
  # and the name, and `guards` say what they are.
  defp clauses(island, kind, [{first, _shape} | _] = declared, doc, args, guards) do
    names = {:%{}, [], for({name, _shape} <- declared, do: {name, []})}
    name = Macro.var(:name, __MODULE__)

    # The checker does not know which names this guard lets through. With `not in` it would, and it would then
    # take the clause as a sign that every other name is allowed. The types of a declared name keep it out of
    # the warnings.
    unknown = quote(do: not is_map_key(unquote(names), unquote(name)))

    [quote(do: @doc(unquote(doc))), public(island, kind, first, name, args, unknown)] ++
      for({name, _shape} <- declared, do: public(island, kind, name, name, args, true)) ++
      for {name, shape} <- declared, do: typed(island, kind, name, shape, args, guards)
  end

  # `Kernel`'s `def`: LiveView's is for components.
  defp public(island, kind, typed_as, name, args, guard) do
    socket = Macro.var(:socket, __MODULE__)
    payload = Macro.var(:payload, __MODULE__)
    name_variable = Macro.var(:name, __MODULE__)

    pattern =
      if name == name_variable, do: name, else: quote(do: unquote(name) = unquote(name_variable))

    quote do
      Kernel.def unquote(:"#{kind}_#{island.name}")(
                   unquote_splicing([socket] ++ args),
                   unquote(pattern),
                   unquote(payload)
                 )
                 when unquote(guard) do
        for _ <- [] do
          unquote(typed_name(island, kind, typed_as))(
            unquote_splicing(args),
            unquote(name_variable),
            unquote(payload)
          )
        end

        unquote(Gizzard.Events).unquote(kind)(
          unquote(socket),
          __gizzard__(unquote(island.name)),
          unquote_splicing(args),
          unquote(name_variable),
          unquote(payload)
        )
      end
    end
  end

  defp typed(island, kind, name, shape, args, guards) do
    {pattern, _count, shape_guards} = match(shape, 0)
    guard = Enum.reduce(guards ++ shape_guards, true, &quote(do: unquote(&2) and unquote(&1)))

    quote do
      Kernel.defp(
        unquote(typed_name(island, kind, name))(
          unquote_splicing(args),
          unquote(name),
          unquote(pattern)
        )
        when unquote(guard),
        do: :ok
      )
    end
  end

  # The space keeps it from being a name that a developer writes.
  defp typed_name(island, kind, name), do: :"#{kind}_#{island.name} #{name}"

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

  # What a warning says that a type takes, as far as a guard can say it. nil: it cannot. `Gizzard.Wire` also
  # takes an `Ash.CiString` for a string and an `Ash.ForbiddenField` for anything. They are left out, because
  # every warning would name them.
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
