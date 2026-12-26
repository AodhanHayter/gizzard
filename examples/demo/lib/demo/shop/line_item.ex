defmodule Demo.Shop.LineItem do
  @moduledoc "One line of the cart. The island's types come from this schema."
  use Ecto.Schema

  # region: schema
  @primary_key {:id, :string, autogenerate: false}
  embedded_schema do
    field(:name, :string)
    field(:qty, :integer)
    field(:price, :decimal)
    # Not in the island's list of fields, so it never leaves the server.
    field(:cost, :decimal)
  end

  # endregion
end
