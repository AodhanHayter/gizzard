defmodule Gizzard.TestApp.BasicLive do
  @moduledoc false
  use Phoenix.LiveView

  def mount(_params, _session, socket), do: {:ok, assign(socket, count: 0)}

  def handle_event("inc", _params, socket), do: {:noreply, update(socket, :count, &(&1 + 1))}

  def render(assigns) do
    ~H"""
    <p id="count">{@count}</p>
    <button id="inc" phx-click="inc">inc</button>
    """
  end
end
