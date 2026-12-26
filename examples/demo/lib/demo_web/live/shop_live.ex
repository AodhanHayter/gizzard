defmodule DemoWeb.ShopLive do
  @moduledoc "A cart: props, events, a typed reply and a push."
  use DemoWeb, :live_view

  alias Demo.Shop

  def mount(_params, _session, socket), do: {:ok, assign(socket, items: Shop.items())}

  # `<Link patch="/shop?sort=price">` in the island arrives here.
  def handle_params(params, _uri, socket),
    do: {:noreply, assign(socket, items: sorted(socket.assigns.items, params["sort"]))}

  # region: events
  def handle_event("remove_item", %{"id" => id}, socket) when is_binary(id) do
    {:noreply, update(socket, :items, fn items -> Enum.reject(items, &(&1.id == id)) end)}
  end

  # region: guard
  # The payload is untrusted: match and guard what you take.
  def handle_event("set_qty", %{"id" => id, "qty" => qty}, socket)
      when is_binary(id) and is_integer(qty) and qty > 0 do
    socket
    |> update(:items, &set_qty(&1, id, qty))
    |> reply_cart(:set_qty, %{qty: qty})
  end

  # endregion

  def handle_event("restock", _params, socket) do
    case socket.assigns.items do
      [first | _] -> {:noreply, push_cart(socket, "cart", :highlight, %{id: first.id})}
      [] -> {:noreply, socket}
    end
  end

  # endregion

  defp set_qty(items, id, qty),
    do: Enum.map(items, fn item -> if item.id == id, do: %{item | qty: qty}, else: item end)

  defp sorted(items, "price"), do: Enum.sort_by(items, & &1.price, Decimal)
  defp sorted(items, "name"), do: Enum.sort_by(items, & &1.name)
  defp sorted(items, _), do: items

  def render(assigns) do
    ~H"""
    <.nav_bar current="shop" />
    <main class="p-4">
      <%!-- region: call --%>
      <.cart items={@items} on_remove="remove_item" on_set_qty="set_qty" />
      <%!-- endregion --%>
      <button type="button" class="btn" phx-click="restock">Restock</button>
    </main>
    """
  end
end
