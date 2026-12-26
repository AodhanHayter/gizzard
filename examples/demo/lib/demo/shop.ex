defmodule Demo.Shop do
  @moduledoc "The goods of the example, in the source: it has no database."

  alias Demo.Shop.LineItem

  @doc "The lines of a new cart."
  @spec items() :: [LineItem.t() | struct()]
  def items do
    [
      line("tea", "Tea", 2, "3.90", "1.10"),
      line("cup", "Cup", 1, "7.50", "2.00"),
      line("pot", "Pot", 1, "24.00", "9.00")
    ]
  end

  defp line(id, name, qty, price, cost) do
    %LineItem{id: id, name: name, qty: qty, price: Decimal.new(price), cost: Decimal.new(cost)}
  end
end
