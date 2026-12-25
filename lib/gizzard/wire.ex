defmodule Gizzard.Wire do
  @moduledoc """
  The encoder from Elixir values to the JSON that islands read.

  It is driven by the declared `t:Gizzard.Type.t/0`, never by the value, so there is one place where a field
  can be let out: the declaration. It never loads data: a relationship or calculation that is not loaded
  raises, and says what to load.
  """

  alias Gizzard.EncodeError
  alias Gizzard.Fields

  # Optional dependencies, reached only when a value of theirs is in hand.
  @compile {:no_warn_undefined, [Ash.CiString, Decimal]}

  # Number.MAX_SAFE_INTEGER. JavaScript rounds larger integers without a warning.
  @max_safe_integer 9_007_199_254_740_991

  # The types that are not a module to look into.
  @builtin [:string, :boolean, :integer, :float, :atom, :map, :list, :any, :upload] ++
             [Date, Time, DateTime, NaiveDateTime, Decimal, URI]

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

  # What these say about themselves holds whatever type they meet. `original_value` is never read.
  defp plain(%{__struct__: Ash.ForbiddenField}, _type, _at), do: nil

  defp plain(%{__struct__: Ash.NotLoaded, field: field}, _type, at),
    do: fail!(at, missing: {:load, field})

  defp plain(%{__struct__: Ecto.Association.NotLoaded, __field__: field}, _type, at),
    do: fail!(at, missing: {:preload, field})

  defp plain(nil, {:nullable, _type}, _at), do: nil
  defp plain(value, {:nullable, type}, at), do: plain(value, type, at)
  defp plain(value, {:optional, type}, at), do: plain(value, {:nullable, type}, at)
  defp plain(value, :string, at) when is_binary(value), do: string!(value, at)

  defp plain(%{__struct__: Ash.CiString} = value, :string, at),
    do: string!(Ash.CiString.value(value), at)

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

  defp plain(%{__struct__: Decimal} = value, Decimal, _at), do: Decimal.to_string(value, :normal)

  defp plain(value, {:values, type, values}, at) do
    if value in values,
      do: plain(value, type, at),
      else: fail!(at, expected: "one of #{inspect(values)}", got: describe(value))
  end

  defp plain(value, {:list, type}, at) when is_list(value),
    do: Enum.with_index(value, &plain(&1, type, [&2 | at]))

  defp plain(value, {:map, type}, at) when is_non_struct_map(value) do
    Map.new(value, fn {key, item} ->
      name = key!(key, at)
      {name, plain(item, type, [name | at])}
    end)
  end

  # A page holds the query and the actor in `rerun`, so it is rebuilt from the fields named here.
  defp plain(%{__struct__: Ash.Page.Offset} = page, {:page, type}, at),
    do: page(page, type, at, %{"limit" => page.limit, "offset" => page.offset})

  defp plain(%{__struct__: Ash.Page.Keyset} = page, {:page, type}, at),
    do:
      page(page, type, at, %{
        "limit" => page.limit,
        "before" => page.before,
        "after" => page.after
      })

  # The reason for a failure stays on the server: it can hold raw exit terms.
  defp plain(%{__struct__: Phoenix.LiveView.AsyncResult} = async, {:async, type}, at) do
    %{
      "ok" => async.ok?,
      "loading" => !!async.loading,
      "failed" => !!async.failed,
      "result" => if(async.ok?, do: plain(async.result, type, [:result | at]))
    }
  end

  defp plain(%{__struct__: Ash.Union, type: tag, value: value}, {:union, members}, at)
       when is_map_key(members, tag) do
    %{
      "type" => Atom.to_string(tag),
      "value" => plain(value, Map.fetch!(members, tag), [:value | at])
    }
  end

  defp plain(value, shape, at) when is_non_struct_map(shape) and is_map(value),
    do: shape(value, shape, at)

  defp plain(%{__struct__: module} = value, {module, selection}, at) when is_list(selection) do
    case Fields.select(module, selection) do
      {:ok, fields} -> record(value, fields, at)
      {:error, reason} -> fail!(at, reason: reason)
    end
  end

  defp plain(value, {module, selection}, at) when is_atom(module) and is_list(selection),
    do: fail!(at, expected: "a %#{inspect(module)}{} struct", got: describe(value))

  defp plain(value, :map, at) when is_non_struct_map(value), do: json(value, :map, at)
  defp plain(value, :list, at) when is_list(value), do: json(value, :list, at)
  defp plain(value, :any, at), do: json(value, :any, at)

  defp plain(value, module, at)
       when is_atom(module) and module not in @builtin and not is_nil(value),
       do: module(value, module, at)

  defp plain(value, type, at), do: fail!(at, expected: type, got: describe(value))

  defp module(value, module, at) do
    case Fields.kind(module) do
      # What a custom type returns is walked again, so that it cannot carry a struct out.
      :custom ->
        value |> module.encode() |> json(module, at)

      :resource ->
        resource(value, module, at)

      :struct ->
        fail!(at,
          reason:
            "The type #{inspect(module)} does not say which fields may be sent to the browser. " <>
              "Name them:\n\n    {#{inspect(module)}, [:id, :name]}"
        )

      _ ->
        fail!(at, expected: module, got: describe(value))
    end
  end

  defp resource(%{__struct__: module} = value, module, at),
    do: record(value, Fields.public(module), at)

  defp resource(value, module, at),
    do: fail!(at, expected: "a %#{inspect(module)}{} struct", got: describe(value))

  defp record(value, fields, at) do
    Map.new(fields, fn {name, type} -> {Atom.to_string(name), field(value, name, type, at)} end)
  end

  # A field read off a struct. What is not loaded inside it is loaded through it, which the message says.
  defp field(record, name, type, at) do
    plain(Map.fetch!(record, name), type, [name | at])
  rescue
    error in EncodeError -> reraise EncodeError.under(error, name), __STACKTRACE__
  end

  defp shape(value, shape, at) do
    public!(value, shape, at)

    Map.new(shape, fn {name, type} ->
      item =
        case value do
          %{^name => _} when is_struct(value) -> field(value, name, type, at)
          %{^name => item} -> plain(item, type, [name | at])
          _ when is_tuple(type) and elem(type, 0) == :optional -> nil
          _ -> fail!([name | at], expected: type, got: "no #{inspect(name)} key")
        end

      {Atom.to_string(name), item}
    end)
  end

  # A shape may name only the public fields of an Ash resource, as a field list may.
  defp public!(%{__struct__: module}, shape, at) do
    case Enum.reject(Map.keys(shape), &Fields.public?(module, &1)) do
      [] ->
        :ok

      [name | _] ->
        fail!([name | at],
          reason:
            "#{inspect(name)} is not a public field of #{inspect(module)}. Leave it out of the shape, or " <>
              "mark the field `public? true`."
        )
    end
  end

  defp public!(_value, _shape, _at), do: :ok

  defp page(page, type, at, cursors) do
    Map.merge(cursors, %{
      "results" => plain(page.results, {:list, type}, [:results | at]),
      "hasMore" => page.more?,
      "count" => page.count
    })
  end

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

  defp json(%{__struct__: Ash.ForbiddenField}, _within, _at), do: nil

  defp json(%{__struct__: Ash.NotLoaded, field: field}, _within, at),
    do: fail!(at, missing: {:load, field})

  defp json(%{__struct__: Ecto.Association.NotLoaded, __field__: field}, _within, at),
    do: fail!(at, missing: {:preload, field})

  defp json(%{__struct__: Ash.CiString} = value, _within, at),
    do: string!(Ash.CiString.value(value), at)

  defp json(%{__struct__: Ash.Union, type: tag, value: value}, within, at),
    do: %{"type" => Atom.to_string(tag), "value" => json(value, within, [:value | at])}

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

  # Never the contents of a struct, or of anything that can hold one, and never a string: it may be a token.
  defp describe(%module{}), do: "a %#{inspect(module)}{} struct"
  defp describe(value) when is_map(value), do: "a map"
  defp describe(value) when is_list(value), do: "a list"
  defp describe(value) when is_tuple(value), do: "a tuple"
  defp describe(value) when is_function(value), do: "a function"
  defp describe(value) when is_pid(value), do: "a pid"
  defp describe(value) when is_port(value), do: "a port"
  defp describe(value) when is_reference(value), do: "a reference"

  defp describe(value) when is_binary(value) do
    kind = if String.valid?(value), do: "string", else: "binary"
    "a #{kind} of #{count(byte_size(value), "byte")}"
  end

  defp describe(value) when is_bitstring(value),
    do: "a bitstring of #{count(bit_size(value), "bit")}"

  # A number, a boolean, an atom or nil.
  defp describe(value), do: inspect(value)

  defp count(1, unit), do: "1 #{unit}"
  defp count(count, unit), do: "#{count} #{unit}s"
end
