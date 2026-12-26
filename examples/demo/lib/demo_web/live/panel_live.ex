defmodule DemoWeb.PanelLive do
  @moduledoc "HEEx inside an island: LiveView keeps patching it."
  use DemoWeb, :live_view

  def mount(_params, _session, socket), do: {:ok, assign(socket, count: 0)}

  def handle_event("add", _params, socket), do: {:noreply, update(socket, :count, &(&1 + 1))}

  def render(assigns) do
    ~H"""
    <.nav_bar current="panel" />
    <main class="p-4">
      <%!-- region: call --%>
      <.panel title="Orders">
        <p>{@count} orders</p>
        <:footer>
          <button type="button" class="btn" phx-click="add">Add one</button>
        </:footer>
      </.panel>
      <%!-- endregion --%>
    </main>
    """
  end
end
