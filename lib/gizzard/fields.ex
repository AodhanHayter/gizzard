defmodule Gizzard.Fields do
  @moduledoc false
  # Which fields a struct type has, which of them may be named, and the type of each. The encoder, the
  # declaration macros and the TypeScript writer all ask here, so they cannot disagree.

  alias Gizzard.Wire.Ash, as: Resource

  # Both are optional dependencies.
  @compile {:no_warn_undefined, [Ecto.Enum, Gizzard.Wire.Ash]}

  @type selection :: [atom | {atom, selection}]
  @type fields :: [{atom, Gizzard.Type.t()}]

  @ecto_types %{
    Ecto.UUID => :string,
    id: :integer,
    integer: :integer,
    binary_id: :string,
    string: :string,
    binary: :string,
    float: :float,
    boolean: :boolean,
    map: :map,
    decimal: Decimal,
    date: Date,
    time: Time,
    time_usec: Time,
    naive_datetime: NaiveDateTime,
    naive_datetime_usec: NaiveDateTime,
    utc_datetime: DateTime,
    utc_datetime_usec: DateTime
  }

  @doc "What a module used as a type is."
  @spec kind(module) :: :custom | :resource | :struct | :other | :missing
  def kind(module) do
    # `ensure_compiled` waits for a module that is still compiling, and is `ensure_loaded` at runtime.
    case Code.ensure_compiled(module) do
      {:module, ^module} ->
        cond do
          custom?(module) -> :custom
          resource?(module) -> :resource
          function_exported?(module, :__struct__, 0) -> :struct
          true -> :other
        end

      {:error, _reason} ->
        :missing
    end
  end

  @doc "The fields that `selection` names, in its order, each with its type."
  @spec select(module, selection) :: {:ok, fields} | {:error, String.t()}
  def select(module, selection) do
    case kind(module) do
      kind when kind in [:resource, :struct] ->
        select(module, kind, selection, [])

      :missing ->
        {:error, "#{inspect(module)} is not an available module. Check its name and its alias."}

      _ ->
        {:error,
         "#{inspect(module)} is not a struct, so it has no fields to name. Declare the value as a shape, " <>
           "%{field: type}."}
    end
  end

  @doc "The public attributes of an Ash resource, which are what it sends when it is used bare."
  @spec public(module) :: fields
  def public(resource), do: Resource.public(resource)

  @doc "Whether the field of an Ash resource may leave the server. Every field of any other module may."
  @spec public?(module, atom) :: boolean
  def public?(module, field),
    do: not resource?(module) or Resource.field(module, field) != :error

  @doc """
  Whether the field is an Ash calculation with `field?: false`. It has no key in the struct: Ash documents that
  its value "will always be stored in the `calculations` map on the record".
  """
  @spec in_calculations?(module, atom) :: boolean
  def in_calculations?(module, field),
    do: resource?(module) and Resource.in_calculations?(module, field)

  defp select(_module, _kind, [], fields), do: {:ok, Enum.reverse(fields)}

  defp select(module, kind, [entry | rest], fields) do
    {name, nested} =
      case entry do
        {name, nested} -> {name, nested}
        name -> {name, nil}
      end

    with {:ok, type} <- field(kind, module, name),
         {:ok, type} <- narrow(type, nested, "#{inspect(module)}.#{name}") do
      select(module, kind, rest, [{name, type} | fields])
    end
  end

  # A nested list chooses among the fields of what the field holds.
  defp narrow(type, nil, _field), do: {:ok, type}

  defp narrow({wrapper, type}, nested, field) when wrapper in [:nullable, :optional, :list] do
    with {:ok, narrowed} <- narrow(type, nested, field), do: {:ok, {wrapper, narrowed}}
  end

  # A field of a plain struct: nothing says what it holds, so the named keys are all that is sent.
  defp narrow(:any, nested, _field), do: {:ok, {:nullable, shape(nested)}}

  defp narrow(%{} = shape, nested, field) do
    case Enum.reject(nested, &Map.has_key?(shape, name(&1))) do
      [] ->
        narrow_shape(shape, nested, field)

      [unknown | _] ->
        {:error,
         "#{field} has no field #{inspect(name(unknown))}. Name one of #{list(Map.keys(shape))}."}
    end
  end

  defp narrow(type, nested, field) do
    if is_atom(type) and kind(type) in [:resource, :struct],
      do: {:ok, {type, nested}},
      else:
        {:error,
         "#{field} is a #{inspect(type)}, which has no fields to name. Write it without the list."}
  end

  defp narrow_shape(shape, nested, field) do
    Enum.reduce_while(nested, {:ok, %{}}, fn entry, {:ok, narrowed} ->
      name = name(entry)
      sub = if is_tuple(entry), do: elem(entry, 1)

      case narrow(Map.fetch!(shape, name), sub, "#{field}.#{name}") do
        {:ok, type} -> {:cont, {:ok, Map.put(narrowed, name, type)}}
        error -> {:halt, error}
      end
    end)
  end

  defp shape(selection) do
    Map.new(selection, fn
      {name, nested} -> {name, {:nullable, shape(nested)}}
      name -> {name, :any}
    end)
  end

  defp name({name, _nested}), do: name
  defp name(name), do: name

  defp field(:resource, module, name) do
    case Resource.field(module, name) do
      {:ok, type} ->
        {:ok, type}

      :error ->
        {:error,
         "#{inspect(name)} is not a public field of #{inspect(module)}. Name one of " <>
           "#{list(Resource.names(module))}, or mark the field `public? true`."}
    end
  end

  defp field(:struct, module, name) do
    result =
      if function_exported?(module, :__schema__, 1),
        do: ecto_field(module, name),
        else: plain_field(module, name)

    with :error <- result do
      {:error,
       "#{inspect(module)} has no field #{inspect(name)}. Name one of #{list(struct_names(module))}."}
    end
  end

  # In the order they were declared, which a map's keys are not.
  defp struct_names(module) do
    for %{field: name} <- module.__info__(:struct) || [], name != :__meta__, do: name
  end

  defp plain_field(module, name),
    do: if(name in struct_names(module), do: {:ok, :any}, else: :error)

  defp ecto_field(module, name) do
    cond do
      association = module.__schema__(:association, name) ->
        {:ok, related(association.cardinality, destination(module, association))}

      embed = module.__schema__(:embed, name) ->
        {:ok, related(embed.cardinality, embed.related)}

      type = module.__schema__(:type, name) ->
        {:ok, column(module, name, type)}

      name in module.__schema__(:virtual_fields) ->
        {:ok, column(module, name, module.__schema__(:virtual_type, name))}

      true ->
        :error
    end
  end

  defp related(:one, module), do: {:nullable, module}
  defp related(:many, module), do: {:list, module}

  # A `has_many through:` names no related module of its own.
  defp destination(module, %{through: path}) do
    Enum.reduce(path, module, &destination(&2, &2.__schema__(:association, &1)))
  end

  defp destination(_module, %{related: related}), do: related

  # Ecto does not say which columns are NOT NULL, so only a primary key is taken to have a value.
  defp column(module, name, type) do
    type = ecto_type(module, name, type)

    if name in module.__schema__(:primary_key), do: type, else: {:nullable, type}
  end

  defp ecto_type(module, name, {:array, type}), do: {:list, ecto_type(module, name, type)}
  defp ecto_type(module, name, {:map, type}), do: {:map, ecto_type(module, name, type)}

  defp ecto_type(module, name, {:parameterized, {Ecto.Enum, _params}}),
    do: {:values, :atom, Ecto.Enum.values(module, name)}

  defp ecto_type(_module, _name, type) do
    cond do
      Map.has_key?(@ecto_types, type) -> @ecto_types[type]
      is_atom(type) and custom?(type) -> type
      true -> :any
    end
  end

  # `compiled?` waits for the parallel compiler, which `Code.ensure_loaded?` does not: a module compiled beside
  # its declaration, `Gizzard.Wire.Ash` included, would be taken for something else.
  defp custom?(module) do
    compiled?(module) and
      Gizzard.Type in Enum.concat(Keyword.get_values(module.module_info(:attributes), :behaviour))
  end

  defp resource?(module), do: compiled?(Resource) and Resource.resource?(module)

  defp compiled?(module), do: match?({:module, _}, Code.ensure_compiled(module))

  defp list(names), do: Enum.map_join(names, ", ", &inspect/1)
end
