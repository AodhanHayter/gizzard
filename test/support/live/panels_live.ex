defmodule Gizzard.TestApp.PanelsLive do
  @moduledoc false
  # Two panels on the page, `a` and `b`, and a third inside a LiveComponent, `inner`, whose events go to the
  # component. Each panel's event has its own name, so that the page knows which one sent it.
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  alias Gizzard.TestApp.PanelComponent
  alias Phoenix.LiveView.JS

  def mount(_params, _session, socket),
    do: {:ok, assign(socket, a: 1, b: 1, got: "")}

  def handle_event("set_" <> panel, %{"qty" => qty}, socket) when panel in ~w(a b) do
    socket
    |> assign([{String.to_existing_atom(panel), qty}])
    |> reply_panel(:set_qty, %{qty: qty})
  end

  # Only an event that missed its `phx-target` comes here.
  def handle_event("set_inner", _params, socket),
    do: {:noreply, assign(socket, got: "set_inner")}

  def handle_event("push", %{"to" => id}, socket),
    do: {:noreply, push_panel(socket, id, :highlight, %{note: "for #{id}"})}

  def handle_event("crash", _params, _socket), do: raise("crash on purpose")

  def render(assigns) do
    ~H"""
    <p id="pid">{inspect(self())}</p>
    <p id="got">{@got}</p>
    <p id="flag">flag</p>
    <button id="push-a" phx-click="push" phx-value-to="a">push a</button>
    <button id="push-b" phx-click="push" phx-value-to="b">push b</button>
    <button id="crash" phx-click="crash">crash</button>
    <.panel id="a" qty={@a} on_set_qty="set_a" toggle={JS.add_class("flagged", to: "#flag")} />
    <.panel id="b" qty={@b} on_set_qty="set_b" />
    <.live_component module={PanelComponent} id="component" />
    """
  end
end

defmodule Gizzard.TestApp.PanelComponent do
  @moduledoc false
  use Phoenix.LiveComponent

  import Gizzard.TestApp.Islands

  def mount(socket), do: {:ok, assign(socket, qty: 1)}

  def handle_event("set_inner", %{"qty" => qty}, socket) do
    socket |> assign(qty: qty) |> reply_panel(:set_qty, %{qty: qty})
  end

  def render(assigns) do
    ~H"""
    <div>
      <.panel id="inner" qty={@qty} on_set_qty="set_inner" phx-target={@myself} />
    </div>
    """
  end
end
