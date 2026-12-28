defmodule UiKit.Booking do
  @moduledoc "A booking, and what can be booked."
  use Ecto.Schema

  import Ecto.Changeset

  @plans [
    %{value: "basic", label: "Basic"},
    %{value: "flex", label: "Flexible"},
    %{value: "first", label: "First class"}
  ]

  @cities for city <- ~w(Amsterdam Bergen Berlin Bern Bordeaux Copenhagen Dublin Lisbon Oslo),
              do: %{value: String.downcase(city), label: city}

  embedded_schema do
    field(:email, :string)
    field(:plan, :string)
    field(:city, :string)
  end

  def plans, do: @plans
  def cities, do: @cities

  @doc "The cities whose name holds `query`."
  def search_cities(query) do
    query = String.downcase(query)
    Enum.filter(@cities, &String.contains?(&1.value, query))
  end

  def changeset(booking, params) do
    booking
    |> cast(params, [:email, :plan, :city])
    |> validate_required([:email, :plan, :city])
    |> validate_inclusion(:plan, Enum.map(@plans, & &1.value))
    |> validate_inclusion(:city, Enum.map(@cities, & &1.value))
    |> validate_exclusion(:plan, ["first"], message: "is sold out")
  end
end
