defmodule Demo.Tickets.Order do
  @moduledoc "Who gets the tickets."
  use Ecto.Schema

  import Ecto.Changeset

  @primary_key false
  embedded_schema do
    field(:name, :string)
    field(:email, :string)
  end

  @doc "Checks the params of the checkout form."
  def changeset(params) do
    %__MODULE__{}
    |> cast(params, [:name, :email])
    |> validate_required([:name, :email])
    |> validate_length(:name, max: 80)
    |> validate_format(:email, ~r/^[^\s@]+@[^\s@]+$/, message: "needs an @ and no spaces")
  end
end
