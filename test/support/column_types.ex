# Column types beyond the common ones, for test/gizzard/column_types_test.exs.

defmodule Gizzard.TestApp.ColumnTypes.Cents do
  @moduledoc false
  use Ecto.Type
  @behaviour Gizzard.Type

  @impl Ecto.Type
  def type, do: :integer
  @impl Ecto.Type
  def cast(value), do: {:ok, value}
  @impl Ecto.Type
  def load(value), do: {:ok, value}
  @impl Ecto.Type
  def dump(value), do: {:ok, value}

  @impl Gizzard.Type
  def encode(cents), do: cents / 100
  @impl Gizzard.Type
  def typescript, do: "number"
end

defmodule Gizzard.TestApp.ColumnTypes.Order do
  @moduledoc false
  use Ecto.Schema

  alias Gizzard.TestApp.ColumnTypes.Cents

  embedded_schema do
    field :kinds, {:array, Ecto.Enum}, values: [:gift, :rush]
    field :prices, {:map, :decimal}
    field :total, Cents
    field :code, Ecto.UUID
  end
end

defmodule Gizzard.TestApp.ColumnTypes.Slug do
  @moduledoc false
  use Ash.Type.NewType, subtype_of: :string
end

defmodule Gizzard.TestApp.ColumnTypes.Point do
  @moduledoc false
  use Ash.Type.NewType,
    subtype_of: :map,
    constraints: [fields: [x: [type: :integer, allow_nil?: false]]]
end

defmodule Gizzard.TestApp.ColumnTypes.Line do
  @moduledoc false
  use Ash.Resource, domain: nil, data_layer: Ash.DataLayer.Ets

  attributes do
    uuid_primary_key :id, default: &Ecto.UUID.generate/0
    attribute :title, :string, public?: true
    attribute :price, :decimal, public?: true
    attribute :basket_id, :uuid, public?: true
  end
end

defmodule Gizzard.TestApp.ColumnTypes.Basket do
  @moduledoc false
  use Ash.Resource, domain: nil, data_layer: Ash.DataLayer.Ets

  alias Gizzard.TestApp.ColumnTypes.Line
  alias Gizzard.TestApp.ColumnTypes.Point
  alias Gizzard.TestApp.ColumnTypes.Slug

  attributes do
    uuid_primary_key :id, default: &Ecto.UUID.generate/0
    attribute :slug, Slug, public?: true, allow_nil?: false
    attribute :origin, Point, public?: true, allow_nil?: false
    attribute :kind, :atom, public?: true, allow_nil?: false, constraints: [one_of: [:a, :b]]
    attribute :tags, {:array, :ci_string}, public?: true, allow_nil?: false

    attribute :gift, :struct,
      public?: true,
      constraints: [instance_of: Gizzard.TestApp.Address]
  end

  relationships do
    has_many :lines, Line, public?: true
  end

  aggregates do
    sum :total, :lines, :price, public?: true
    first :first_title, :lines, :title, public?: true
    list :titles, :lines, :title, public?: true
    exists :any_line, :lines, public?: true
  end
end
