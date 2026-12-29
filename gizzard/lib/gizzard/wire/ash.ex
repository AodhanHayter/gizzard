if Code.ensure_loaded?(Ash) do
  defmodule Gizzard.Wire.Ash do
    @moduledoc false
    # What an Ash resource's public fields are, and the Gizzard type of each. Compiled only with Ash.

    alias Ash.Query.Aggregate
    alias Ash.Type.NewType

    @scalars %{
      Ash.Type.String => :string,
      Ash.Type.CiString => :string,
      Ash.Type.UUID => :string,
      Ash.Type.UUIDv7 => :string,
      Ash.Type.Integer => :integer,
      Ash.Type.Float => :float,
      Ash.Type.Boolean => :boolean,
      Ash.Type.Decimal => Decimal,
      Ash.Type.Date => Date,
      Ash.Type.Time => Time,
      Ash.Type.TimeUsec => Time,
      Ash.Type.DateTime => DateTime,
      Ash.Type.UtcDatetime => DateTime,
      Ash.Type.UtcDatetimeUsec => DateTime,
      Ash.Type.NaiveDatetime => NaiveDateTime
    }

    @spec resource?(module) :: boolean
    def resource?(module), do: Ash.Resource.Info.resource?(module)

    @doc "Public attributes: what a resource used bare sends."
    @spec public(module) :: Gizzard.Fields.fields()
    def public(resource) do
      for attribute <- Ash.Resource.Info.public_attributes(resource),
          do: {attribute.name, attribute(resource, attribute)}
    end

    @doc "The names of every public field."
    @spec names(module) :: [atom]
    def names(resource) do
      Enum.map(
        Ash.Resource.Info.public_attributes(resource) ++
          Ash.Resource.Info.public_calculations(resource) ++
          Ash.Resource.Info.public_aggregates(resource) ++
          Ash.Resource.Info.public_relationships(resource),
        & &1.name
      )
    end

    @doc "The type of a public field, or `:error` if the resource has no public field of that name."
    @spec field(module, atom) :: {:ok, Gizzard.Type.t()} | :error
    def field(resource, name) do
      cond do
        attribute = Ash.Resource.Info.public_attribute(resource, name) ->
          {:ok, attribute(resource, attribute)}

        calculation = Ash.Resource.Info.public_calculation(resource, name) ->
          type = type(calculation.type, calculation.constraints)
          {:ok, nullable(type, calculation.allow_nil? or protected?(resource))}

        aggregate = Ash.Resource.Info.public_aggregate(resource, name) ->
          type = aggregate_type(resource, aggregate)

          # These three have a value when there are no rows. The others are nil unless given a default.
          empty? = aggregate.kind not in [:count, :exists, :list] and aggregate.default == nil
          {:ok, nullable(type, empty? or protected?(resource))}

        relationship = Ash.Resource.Info.public_relationship(resource, name) ->
          {:ok, related(relationship)}

        true ->
          :error
      end
    end

    @spec in_calculations?(module, atom) :: boolean
    def in_calculations?(resource, name),
      do: match?(%{field?: false}, Ash.Resource.Info.public_calculation(resource, name))

    defp aggregate_type(_resource, %{kind: :custom, type: type}), do: type(type, [])

    # `Ash.Resource.Info.aggregate_type/2` leaves out the constraints of the field that is read.
    defp aggregate_type(resource, aggregate) do
      {:ok, type, constraints} = Aggregate.aggregate_type(resource, aggregate)

      if aggregate.kind == :list,
        do: type(type, [nil_items?: aggregate.include_nil?] ++ constraints),
        else: type(type, constraints)
    end

    # A related record can be filtered out by a policy, so a single one can always be missing.
    defp related(%{cardinality: :one, destination: destination}), do: {:nullable, destination}

    # With `allow_forbidden_field?`, a read that is refused leaves `%Ash.ForbiddenField{}` for the whole list.
    defp related(%{cardinality: :many, destination: destination} = relationship),
      do: nullable({:list, destination}, relationship.allow_forbidden_field?)

    defp attribute(resource, attribute) do
      type = type(attribute.type, attribute.constraints)

      nullable(
        type,
        not attribute.primary_key? and (attribute.allow_nil? or protected?(resource))
      )
    end

    # With field policies, any field but a primary key can arrive as `%Ash.ForbiddenField{}`, sent as null.
    defp protected?(resource), do: Ash.Policy.Info.field_policies(resource) != []

    defp nullable(type, true), do: {:nullable, type}
    defp nullable(type, false), do: type

    defp type({:array, type}, constraints) do
      item = type(type, Keyword.get(constraints, :items, []))
      {:list, nullable(item, Keyword.get(constraints, :nil_items?, false))}
    end

    defp type(type, constraints) do
      type = Ash.Type.get_type(type)

      cond do
        Gizzard.Fields.kind(type) in [:custom, :resource] ->
          type

        NewType.new_type?(type) ->
          type(
            NewType.subtype_of(type),
            NewType.constraints(type, constraints)
          )

        Spark.implements_behaviour?(type, Ash.Type.Enum) ->
          {:values, :atom, type.values()}

        true ->
          builtin(type, constraints)
      end
    end

    defp builtin(Ash.Type.Atom, constraints) do
      case constraints[:one_of] do
        nil -> :atom
        values -> {:values, :atom, values}
      end
    end

    defp builtin(Ash.Type.Union, constraints) do
      {:union,
       Map.new(constraints[:types], fn {name, member} ->
         {name, type(member[:type], Keyword.get(member, :constraints, []))}
       end)}
    end

    defp builtin(Ash.Type.Map, constraints), do: fields(constraints[:fields]) || :map

    defp builtin(Ash.Type.Struct, constraints) do
      instance = constraints[:instance_of]

      if instance && resource?(instance),
        do: instance,
        else: fields(constraints[:fields]) || :any
    end

    defp builtin(type, _constraints), do: Map.get(@scalars, type, :any)

    defp fields(nil), do: nil

    # Ash leaves an unset key out of a typed map, so a nullable field may be absent as well as nil.
    defp fields(fields) do
      Map.new(fields, fn {name, field} ->
        type = type(field[:type], Keyword.get(field, :constraints, []))

        if Keyword.get(field, :allow_nil?, true),
          do: {name, {:optional, type}},
          else: {name, type}
      end)
    end
  end
end
