defmodule Gizzard.TestApp.FormBoundariesLive do
  @moduledoc false
  # A `phx-change` form around what its lock does not hold back: the slot of an island, which LiveView teleports,
  # and a nested LiveView. Each holds a `Feed` with a stream of its own. The panel `#held` is held back.
  #
  # The op `clear` empties both streams, and changes nothing else in them.
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  alias Gizzard.TestApp.FormBoundariesNestedLive
  alias Gizzard.TestApp.Ops

  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(topic: if(connected?(socket), do: Ops.subscribe(nil)), renders: 0, qty: 1)
     |> stream(:lines, rows())}
  end

  def rows, do: for(id <- 1..3, do: %{id: "#{id}", text: "Line #{id}"})

  def handle_event("change", _params, socket), do: {:noreply, socket}

  def handle_event("quick", %{"qty" => qty}, socket),
    do: socket |> assign(qty: qty) |> reply_panel(:set_qty, %{qty: qty})

  def handle_event("slow", params, socket) do
    Process.sleep(500)
    handle_event("quick", params, socket)
  end

  def handle_info({:ops, [%{"op" => "clear"}]}, socket),
    do: {:noreply, socket |> stream(:lines, [], reset: true) |> update(:renders, &(&1 + 1))}

  def render(assigns) do
    ~H"""
    <div id="truth" data-topic={@topic} data-renders={@renders}></div>
    <form id="form" phx-change="change">
      <input id="typed" name="typed" />
      <.panel id="held" qty={@qty} on_set_qty="quick" />
      <.card id="card" title="card">
        <:footer>
          <.panel id="in-slot" qty={@qty} on_set_qty="slow" />
          <.feed id="slot-feed" lines={@streams.lines} />
        </:footer>
      </.card>
      {if @topic,
        do:
          live_render(@socket, FormBoundariesNestedLive,
            id: "nested-live",
            session: %{"topic" => @topic}
          )}
    </form>
    """
  end
end

defmodule Gizzard.TestApp.FormBoundariesNestedLive do
  @moduledoc false
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  alias Gizzard.TestApp.FormBoundariesLive
  alias Gizzard.TestApp.Ops

  def mount(_params, %{"topic" => topic}, socket) do
    if connected?(socket), do: Ops.subscribe(topic)
    {:ok, stream(socket, :nested, FormBoundariesLive.rows())}
  end

  def handle_info({:ops, [%{"op" => "clear"}]}, socket),
    do: {:noreply, stream(socket, :nested, [], reset: true)}

  def render(assigns) do
    ~H"""
    <.feed id="nested-feed" lines={@streams.nested} />
    """
  end
end
