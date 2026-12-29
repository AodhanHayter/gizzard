defmodule Gizzard.Wire do
  @moduledoc """
  The encoder from Elixir values to the JSON that islands read.

  It is driven by the declared `t:Gizzard.Type.t/0`, never by the value, so there is one place where a field
  can be let out: the declaration. It never loads data: a relationship or calculation that is not loaded
  raises, and says what to load.

  A value that cannot be sent raises `Gizzard.EncodeError`, whatever is wrong with it. Any other exception could
  print a whole record, in its message or as an argument in its stacktrace.
  """

  alias Gizzard.EncodeError
  alias Gizzard.Fields
  alias Phoenix.LiveView.JS

  # Number.MAX_SAFE_INTEGER. JavaScript rounds larger integers without a warning.
  @max_safe_integer 9_007_199_254_740_991

  # The types that are not a module to look into.
  @builtin [:string, :boolean, :integer, :float, :atom, :map, :list, :any, :upload] ++
             [Date, Time, DateTime, NaiveDateTime, Decimal, URI, Phoenix.LiveView.JS]

  # `is_list/1` is also true for an improper list, on which `Enum` fails and prints the tail. It has no length,
  # and a guard that fails is false.
  defguardp is_proper_list(value) when is_integer(length(value))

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

  defp plain(%{__struct__: Ash.NotLoaded, field: field}, _type, at) when is_atom(field),
    do: fail!(at, missing: {:load, field})

  defp plain(%{__struct__: Ecto.Association.NotLoaded, __field__: field}, _type, at)
       when is_atom(field),
       do: fail!(at, missing: {:preload, field})

  defp plain(nil, {:nullable, _type}, _at), do: nil
  defp plain(value, {:nullable, type}, at), do: plain(value, type, at)
  defp plain(value, {:optional, type}, at), do: plain(value, {:nullable, type}, at)
  defp plain(value, :string, at) when is_binary(value), do: string!(value, at)

  defp plain(%{__struct__: Ash.CiString} = value, :string, at),
    do: text!(value, {Ash.CiString, :value, []}, at)

  defp plain(%Phoenix.HTML.Form{} = form, {:form, shape}, at),
    do: Gizzard.Wire.Form.encode(form, shape, at)

  defp plain(value, {:form, _shape}, at) do
    fail!(at,
      expected: "a %Phoenix.HTML.Form{} struct",
      got: describe(value),
      hint: "Build it with to_form/2, as for <.form for={@form}>."
    )
  end

  # Only what the client shows: never a path, a file's contents or what an uploader keeps about one.
  defp plain(%{__struct__: Phoenix.LiveView.UploadConfig} = upload, :upload, at) do
    %{
      "ref" => upload.ref,
      "name" => to_string(upload.name),
      "accept" => if(upload.accept == :any, do: "", else: upload.accept),
      "max_entries" => upload.max_entries,
      "max_file_size" => upload.max_file_size,
      "errors" => Enum.map(Phoenix.Component.upload_errors(upload), &upload_error/1),
      "entries" =>
        Enum.with_index(upload.entries, fn entry, index ->
          %{
            "ref" => entry.ref,
            "client_name" => string!(entry.client_name, [:client_name, index, :entries] ++ at),
            "progress" => entry.progress,
            "errors" => Enum.map(Phoenix.Component.upload_errors(upload, entry), &upload_error/1)
          }
        end)
    }
  end

  defp plain(value, :upload, at) do
    fail!(at,
      expected: "an upload",
      got: describe(value),
      hint: "Allow it with allow_upload/3 and pass {@uploads.name}."
    )
  end

  defp plain(value, :boolean, _at) when is_boolean(value), do: value
  defp plain(value, :integer, at) when is_integer(value), do: integer!(value, at)
  defp plain(value, :float, _at) when is_float(value), do: value

  # The command's operations are walked like any untyped value, so that an argument cannot carry a struct out.
  defp plain(%JS{} = js, JS, at),
    do: json(JS.to_encodable(js), :any, at)

  defp plain(value, :atom, _at) when is_atom(value) and not is_nil(value),
    do: Atom.to_string(value)

  defp plain(%module{} = value, module, at) when module in [Date, Time, DateTime, NaiveDateTime],
    do: text!(value, {module, :to_iso8601, []}, at)

  defp plain(%URI{} = value, URI, at), do: text!(value, {URI, :to_string, []}, at)

  defp plain(%{__struct__: Decimal} = value, Decimal, at),
    do: text!(value, {Decimal, :to_string, [:normal]}, at)

  # The list says more than the type: an Ash enum may mix atoms and strings.
  defp plain(value, {:values, _type, values}, at) do
    if value in values,
      do: json(value, :any, at),
      else: fail!(at, expected: "one of #{inspect(values)}", got: describe(value))
  end

  defp plain(value, {:list, type}, at) when is_proper_list(value),
    do: Enum.with_index(value, &plain(&1, type, [&2 | at]))

  defp plain(value, {:map, type}, at) when is_non_struct_map(value) do
    Map.new(value, fn {key, item} ->
      name = key!(key, at)
      {name, plain(item, type, [name | at])}
    end)
  end

  # A page holds the query and the actor in `rerun`, so it is rebuilt from the fields named here.
  defp plain(%{__struct__: Ash.Page.Offset} = page, {:page, type}, at),
    do: page(page, type, at, limit: :integer, offset: :integer)

  defp plain(%{__struct__: Ash.Page.Keyset} = page, {:page, type}, at),
    do: page(page, type, at, limit: :integer, before: :string, after: :string)

  # The reason for a failure stays on the server: it can hold raw exit terms.
  defp plain(%{__struct__: Phoenix.LiveView.AsyncResult} = async, {:async, type}, at) do
    ok? = read(async, :ok?, :boolean, at)

    %{
      "ok" => ok?,
      "loading" => !!fetch!(async, :loading, :any, at),
      "failed" => !!fetch!(async, :failed, :any, at),
      "result" => if(ok?, do: read(async, :result, type, at))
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
  defp plain(value, :list, at) when is_proper_list(value), do: json(value, :list, at)
  defp plain(value, :any, at), do: json(value, :any, at)

  defp plain(value, module, at)
       when is_atom(module) and module not in @builtin and not is_nil(value),
       do: module(value, module, at)

  defp plain(value, type, at), do: fail!(at, expected: type, got: describe(value))

  defp module(value, module, at) do
    case Fields.kind(module) do
      # What a custom type returns is walked again, so that it cannot carry a struct out.
      :custom ->
        value |> call!({module, :encode, []}, at) |> json(module, at)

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
  rescue
    error in EncodeError ->
      reraise EncodeError.record(error, value.__struct__, length(at)), __STACKTRACE__
  end

  # A field read off a struct. What is not loaded inside it is loaded through it, which the message says.
  defp field(record, name, type, at) do
    read(record, name, type, at)
  rescue
    error in EncodeError -> reraise EncodeError.under(error, name), __STACKTRACE__
  end

  defp read(struct, name, type, at),
    do: struct |> fetch!(name, type, at) |> plain(type, [name | at])

  # Not `Map.fetch!`, whose error prints the whole struct.
  defp fetch!(%module{} = struct, name, type, at) do
    case struct do
      %{^name => value} ->
        value

      _ when is_tuple(type) and elem(type, 0) == :optional ->
        nil

      _ ->
        if Fields.in_calculations?(module, name),
          do: calculation!(struct, name, at),
          else:
            fail!([name | at],
              expected: type,
              got: "a %#{inspect(module)}{} struct without the key #{inspect(name)}",
              hint:
                "If the field is new, this struct is older than it. Build it or read it again."
            )
    end
  end

  defp calculation!(record, name, at) do
    case record do
      %{calculations: %{^name => value}} -> value
      _ -> fail!([name | at], missing: {:load, name})
    end
  end

  defp shape(value, shape, at) do
    public!(value, shape, at)

    Map.new(shape, fn {name, type} ->
      item =
        case value do
          _ when is_struct(value) -> field(value, name, type, at)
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
    cursors
    |> Map.new(fn {name, type} ->
      {Atom.to_string(name), read(page, name, {:nullable, type}, at)}
    end)
    |> Map.merge(%{
      "results" => read(page, :results, {:list, type}, at),
      "hasMore" => read(page, :more?, :boolean, at),
      "count" => read(page, :count, {:nullable, :integer}, at)
    })
  end

  # A value inside an untyped prop. A struct stops here: nothing says which of its fields may leave.
  defp json(value, _within, _at) when is_boolean(value) or is_nil(value) or is_float(value),
    do: value

  defp json(value, _within, _at) when is_atom(value), do: Atom.to_string(value)
  defp json(value, _within, at) when is_binary(value), do: string!(value, at)
  defp json(value, _within, at) when is_integer(value), do: integer!(value, at)

  defp json(value, within, at) when is_proper_list(value),
    do: Enum.with_index(value, &json(&1, within, [&2 | at]))

  defp json(value, within, at) when is_non_struct_map(value) do
    Map.new(value, fn {key, item} ->
      name = key!(key, at)
      {name, json(item, within, [name | at])}
    end)
  end

  defp json(%{__struct__: Ash.ForbiddenField}, _within, _at), do: nil

  defp json(%{__struct__: Ash.NotLoaded, field: field}, _within, at) when is_atom(field),
    do: fail!(at, missing: {:load, field})

  defp json(%{__struct__: Ecto.Association.NotLoaded, __field__: field}, _within, at)
       when is_atom(field),
       do: fail!(at, missing: {:preload, field})

  defp json(%{__struct__: Ash.CiString} = value, _within, at),
    do: text!(value, {Ash.CiString, :value, []}, at)

  defp json(%{__struct__: Ash.Union, type: tag, value: value}, within, at) when is_atom(tag),
    do: %{"type" => Atom.to_string(tag), "value" => json(value, within, [:value | at])}

  defp json(%module{}, within, at), do: fail!(at, struct: module, within: within)
  defp json(value, within, at), do: fail!(at, got: describe(value), within: within)

  defp key!(key, _at) when is_atom(key), do: Atom.to_string(key)
  defp key!(key, at) when is_binary(key), do: string!(key, at)
  defp key!(key, _at) when is_integer(key), do: Integer.to_string(key)

  defp key!(key, at),
    do: fail!(at, expected: "a string, atom or integer key", got: describe(key) <> " as a key")

  # The reason of a failed writer or of external metadata can hold anything, so only its kind is sent.
  defp upload_error(error) when is_atom(error), do: Atom.to_string(error)
  defp upload_error({kind, _reason}) when is_atom(kind), do: Atom.to_string(kind)
  defp upload_error(_error), do: "failed"

  # The string that a struct's own module makes of it.
  defp text!(value, function, at), do: value |> call!(function, at) |> plain(:string, at)

  # Runs code that is not Gizzard's on a value. What it raises may print the value, in its message or as an
  # argument in its stacktrace, so only the exception's name and the lines are kept.
  defp call!(value, {module, name, args}, at) do
    apply(module, name, [value | args])
  rescue
    exception ->
      error =
        error(at,
          expected: "a value that #{Exception.format_mfa(module, name, length(args) + 1)} takes",
          got: "#{describe(value)}, for which it raised #{inspect(exception.__struct__)}",
          hint:
            "What the exception said is left out, because it can print the value. The stacktrace has the line."
        )

      reraise error, Enum.map(__STACKTRACE__, &without_arguments/1)
  end

  defp without_arguments({module, name, args, location}) when is_list(args),
    do: {module, name, length(args), location}

  defp without_arguments({function, args, location}) when is_list(args),
    do: {function, length(args), location}

  defp without_arguments(entry), do: entry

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

  defp fail!(at, fields), do: raise(error(at, fields))

  defp error(at, fields), do: struct!(EncodeError, [at: Enum.reverse(at)] ++ fields)

  @doc false
  # What a message says was received. Never the contents of a struct, or of anything that can hold one, and never
  # a string: it may be a token.
  def describe(%module{}), do: "a %#{inspect(module)}{} struct"
  def describe(value) when is_map(value), do: "a map"
  def describe(value) when is_proper_list(value), do: "a list"
  def describe(value) when is_list(value), do: "an improper list"
  def describe(value) when is_tuple(value), do: "a tuple"
  def describe(value) when is_function(value), do: "a function"
  def describe(value) when is_pid(value), do: "a pid"
  def describe(value) when is_port(value), do: "a port"
  def describe(value) when is_reference(value), do: "a reference"

  def describe(value) when is_binary(value) do
    kind = if String.valid?(value), do: "string", else: "binary"
    "a #{kind} of #{count(byte_size(value), "byte")}"
  end

  def describe(value) when is_bitstring(value),
    do: "a bitstring of #{count(bit_size(value), "bit")}"

  # A number, a boolean, an atom or nil.
  def describe(value), do: inspect(value)

  defp count(1, unit), do: "1 #{unit}"
  defp count(count, unit), do: "#{count} #{unit}s"
end
