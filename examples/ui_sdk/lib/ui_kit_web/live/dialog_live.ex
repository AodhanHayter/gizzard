defmodule UiKitWeb.DialogLive do
  @moduledoc "A form of LiveView's in a dialog of UI SDK's. `?open` opens it when the page loads."
  use UiKitWeb, :live_view

  def mount(params, _session, socket),
    do: {:ok, assign(socket, guests: [], error: nil, adding: is_map_key(params, "open"))}

  # region: events
  def handle_event("open", _params, socket), do: {:noreply, assign(socket, adding: true)}
  def handle_event("close", _params, socket), do: {:noreply, assign(socket, adding: false)}

  def handle_event("add", %{"name" => ""}, socket),
    do: {:noreply, assign(socket, error: "can't be blank")}

  def handle_event("add", %{"name" => name}, socket) do
    guests = socket.assigns.guests ++ [name]
    {:noreply, assign(socket, guests: guests, error: nil, adding: false)}
  end

  # endregion

  def render(assigns) do
    ~H"""
    <ul id="guests">
      <li :for={guest <- @guests}>{guest}</li>
    </ul>
    <%!-- region: call --%>
    <button type="button" phx-click="open" data-slot="button">Add a guest</button>

    <.ui_dialog open={@adding} title="Add a guest" on_close="close">
      <form id="guest" phx-submit="add" class="grid gap-4">
        <label for="guest-name">Name</label>
        <input id="guest-name" name="name" data-slot="input" autocomplete="off" />
        <p id="guest-error">{@error}</p>
        <button data-slot="button">Add</button>
      </form>
    </.ui_dialog>
    <%!-- endregion --%>
    """
  end
end
