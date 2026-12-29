defmodule Gizzard.TestApp.PanelsLive do
  @moduledoc false
  # Two panels on the page, `a` and `b`, and a third inside a LiveComponent, `inner`, whose events go to the
  # component. Each panel's event has its own name, so that the page knows which one sent it. With `?greet=1` the
  # connected mount pushes to `a` at once, before its component may have loaded.
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  alias Gizzard.TestApp.PanelComponent
  alias Phoenix.LiveView.JS

  def mount(params, _session, socket) do
    socket = assign(socket, a: 1, b: 1, a_event: "set_a", b_event: "set_b", got: "", shown: true)

    if params["greet"] && connected?(socket),
      do: {:ok, push_panel(socket, "a", :highlight, %{note: "mounted"})},
      else: {:ok, socket}
  end

  def handle_event("set_" <> panel, %{"qty" => qty}, socket) when panel in ~w(a b) do
    socket
    |> assign([{String.to_existing_atom(panel), qty}])
    |> reply_panel(:set_qty, %{qty: qty})
  end

  # The reply to this one comes with the diff that removes the island that sent it.
  def handle_event("drop_b", %{"qty" => qty}, socket) do
    socket |> assign(shown: false) |> reply_panel(:set_qty, %{qty: qty})
  end

  # Only an event that missed its `phx-target` comes here.
  def handle_event("set_inner", _params, socket),
    do: {:noreply, assign(socket, got: "set_inner")}

  def handle_event("noted", %{"text" => text}, socket),
    do: {:noreply, assign(socket, got: text)}

  def handle_event("ping", _params, socket), do: {:reply, %{who: "live"}, socket}

  def handle_event("push", %{"to" => id}, socket),
    do: {:noreply, push_panel(socket, id, :highlight, %{note: "for #{id}"})}

  # Gives `a`'s event the name of `b`'s.
  def handle_event("rewire", _params, socket), do: {:noreply, assign(socket, a_event: "set_b")}

  def handle_event("rewire-b", _params, socket),
    do: {:noreply, assign(socket, b_event: "drop_b")}

  def handle_event("crash", _params, _socket), do: raise("crash on purpose")

  def render(assigns) do
    ~H"""
    <p id="pid">{inspect(self())}</p>
    <p id="got">{@got}</p>
    <p id="flag">flag</p>
    <button id="push-a" phx-click="push" phx-value-to="a">push a</button>
    <button id="push-b" phx-click="push" phx-value-to="b">push b</button>
    <button id="rewire" phx-click="rewire">rewire</button>
    <button id="rewire-b" phx-click="rewire-b">b removes itself</button>
    <button id="crash" phx-click="crash">crash</button>
    <.panel
      id="a"
      qty={@a}
      on_set_qty={@a_event}
      toggle={JS.add_class("flagged", to: "#flag")}
    />
    <.panel :if={@shown} id="b" qty={@b} on_set_qty={@b_event} on_note="noted" />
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

  def handle_event("ping", _params, socket), do: {:reply, %{who: "component"}, socket}

  def render(assigns) do
    ~H"""
    <div id="component-root">
      <.panel id="inner" qty={@qty} on_set_qty="set_inner" phx-target={@myself} />
    </div>
    """
  end
end
