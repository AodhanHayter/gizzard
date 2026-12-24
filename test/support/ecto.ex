# Ecto schemas for the encoder's tests. There is no repo: the tests build the structs themselves.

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
