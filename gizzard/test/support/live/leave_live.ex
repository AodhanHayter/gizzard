defmodule Gizzard.TestApp.LeaveLive do
  @moduledoc false
  # What can happen to a LiveView while an event of its island has no reply yet: a link is followed, its parent
  # crashes, or the island is removed. The island `#a` is in this LiveView. `#inner` and the todos are each in a
  # nested one, and `#portal` is in a `<.portal>`.
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  alias Gizzard.TestApp.SlowPanelLive
  alias Gizzard.TestApp.TodosLive

  def mount(params, _session, socket),
    do: {:ok, assign(socket, qty: 1, shown: true, form: params["form"])}

  def handle_params(params, _uri, socket), do: {:noreply, assign(socket, tab: params["tab"])}

  def handle_event("slow", %{"qty" => qty}, socket) do
    Process.sleep(400)
    socket |> assign(qty: qty) |> reply_panel(:set_qty, %{qty: qty})
  end

  # The reply to this one comes with the diff that removes the island that sent it.
  def handle_event("drop", %{"qty" => qty}, socket),
    do: socket |> assign(shown: false) |> reply_panel(:set_qty, %{qty: qty})

  def handle_event("remove-a", _params, socket), do: {:noreply, assign(socket, shown: false)}

  def handle_event("crash", _params, _socket), do: raise("crash on purpose")

  def render(assigns) do
    ~H"""
    <p id="pid">{inspect(self())}</p>
    <p id="tab">{@tab}</p>
    <.link id="navigate" navigate="/nav/other">other page</.link>
    <.link id="patch" patch="/leave?tab=two">tab two</.link>
    <button id="crash" phx-click="crash">crash</button>
    <button id="remove-a" phx-click="remove-a">remove a</button>
    <.panel :if={@shown} id="a" qty={@qty} on_set_qty="slow" />
    <.portal :if={@shown} id="teleport" target="body">
      <.panel id="portal" qty={@qty} on_set_qty="drop" />
    </.portal>
    {live_render(@socket, SlowPanelLive, id: "nested-panel")}
    {live_render(@socket, TodosLive, id: "nested-todos", session: %{"form" => @form})}
    """
  end
end

defmodule Gizzard.TestApp.SlowPanelLive do
  @moduledoc false
  # One panel, whose event takes a while. It is nested in a page, and sticky in a layout.
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  def mount(_params, _session, socket), do: {:ok, assign(socket, qty: 1)}

  def handle_event("slow", %{"qty" => qty}, socket) do
    Process.sleep(400)

    socket
    |> assign(qty: qty)
    |> push_panel("inner", :highlight, %{note: "set #{qty}"})
    |> reply_panel(:set_qty, %{qty: qty})
  end

  def render(assigns) do
    ~H"""
    <p id="inner-pid">{inspect(self())}</p>
    <.panel id="inner" qty={@qty} on_set_qty="slow" />
    """
  end
end
