# Ecto schemas for the encoder's and the forms' tests. There is no repo: the tests build the structs themselves.

defmodule Gizzard.TestApp.Checkout do
  @moduledoc false
  # The Ecto side of the forms suite. `internal` and `password_hash` must never reach a browser.
  use Ecto.Schema
  import Ecto.Changeset

  alias Gizzard.TestApp.Checkout.Address
  alias Gizzard.TestApp.Checkout.Line

  schema "checkouts" do
    field :email, :string
    field :note, :string
    field :count, :integer
    field :due, :date
    field :express, :boolean, default: false
    field :size, :string
    field :country, :string
    field :tags, {:array, :string}, default: []
    field :password, :string, virtual: true, redact: true
    field :password_hash, :string, redact: true
    field :internal, :string
    has_one :address, Address, on_replace: :update
    has_many :lines, Line, on_replace: :delete
  end

  def changeset(checkout, params) do
    checkout
    |> cast(params, [:email, :note, :count, :due, :express, :size, :country, :tags, :password])
    |> validate_required([:email])
    |> validate_format(:email, ~r/@/, message: "must have an @")
    |> validate_number(:count, greater_than: 0)
    |> cast_assoc(:address, with: &Address.changeset/2)
    |> cast_assoc(:lines,
      # Ecto keeps a new order of an association only when the rows record their position.
      with: &Line.changeset/3,
      sort_param: :lines_sort,
      drop_param: :lines_drop
    )
  end
end

defmodule Gizzard.TestApp.Checkout.Address do
  @moduledoc false
  use Ecto.Schema
  import Ecto.Changeset

  schema "addresses" do
    field :city, :string
    field :internal, :string
    field :checkout_id, :integer
  end

  def changeset(address, params),
    do: address |> cast(params, [:city]) |> validate_required([:city])
end

defmodule Gizzard.TestApp.Checkout.Line do
  @moduledoc false
  use Ecto.Schema
  import Ecto.Changeset

  schema "lines" do
    field :name, :string
    field :qty, :integer
    field :pin, :string, virtual: true, redact: true
    field :position, :integer
    field :internal, :string
    field :checkout_id, :integer

    # A list inside a row of a list.
    embeds_many :parts, Part, on_replace: :delete do
      field :label, :string
    end
  end

  def changeset(line, params, position) do
    line
    |> cast(params, [:name, :qty, :pin])
    |> change(position: position)
    |> validate_required([:name])
    |> validate_number(:qty, greater_than: 0)
    |> cast_embed(:parts,
      with: &(&1 |> cast(&2, [:label]) |> validate_required([:label])),
      sort_param: :parts_sort,
      drop_param: :parts_drop
    )
  end
end

defmodule Gizzard.TestApp.Profile do
  @moduledoc false
  use Ecto.Schema

  @primary_key false
  embedded_schema do
    field :bio, :string
    field :private_note, :string
  end
end

defmodule Gizzard.TestApp.Org do
  @moduledoc false
  use Ecto.Schema

  schema "orgs" do
    field :name, :string
    field :billing_key, :string, redact: true
    has_many :members, Gizzard.TestApp.Account
  end
end

defmodule Gizzard.TestApp.Session do
  @moduledoc false
  use Ecto.Schema

  schema "sessions" do
    field :agent, :string
    field :token, :string, redact: true
    belongs_to :account, Gizzard.TestApp.Account
  end
end

defmodule Gizzard.TestApp.Account do
  @moduledoc false
  use Ecto.Schema

  schema "accounts" do
    field :name, :string
    field :password_hash, :string, redact: true
    field :balance, :decimal
    field :born_on, :date
    field :seen_at, :utc_datetime
    field :role, Ecto.Enum, values: [:admin, :member]
    field :scores, {:array, :integer}
    field :settings, :map
    field :online, :boolean, virtual: true
    belongs_to :org, Gizzard.TestApp.Org
    has_many :sessions, Gizzard.TestApp.Session
    has_many :colleagues, through: [:org, :members]
    embeds_one(:profile, Gizzard.TestApp.Profile)
  end
end
