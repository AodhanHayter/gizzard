defmodule Gizzard.TestApp.NestedLive do
  @moduledoc false
  # Islands inside the slot of an island, one of them fed by a stream. The ids of the inner ones start with the
  # outer one's.
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  def mount(_params, _session, socket) do
    count = if connected?(socket), do: 2, else: 1

    {:ok,
     socket
     |> assign(count: count)
     |> stream(:lines, for(n <- 1..2, do: %{id: "#{n}", text: "Line #{n}"}))}
  end

  def handle_event("inc", _params, socket) do
    {:noreply,
     socket
     |> update(:count, &(&1 + 1))
     |> stream_insert(:lines, %{id: "3", text: "Line 3"})}
  end

  def render(assigns) do
    ~H"""
    <button id="inc" phx-click="inc">inc</button>
    <.card id="outer" title="outer">
      <.counter id="outer-counter" label="nested" count={@count} />
      <.feed id="outer-feed" lines={@streams.lines} v={@count} />
    </.card>
    """
  end
end

defmodule Gizzard.TestApp.DeferredLive do
  @moduledoc false
  # Islands whose HTML waits for something: data of their own, under `<Loading>`, or a `lazy` part. The ids of the
  # first two are such that Solid's keys for one could read like the other's.
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  def mount(_params, _session, socket) do
    count = if connected?(socket), do: 2, else: 1
    {:ok, assign(socket, count: count, note: "lazy note")}
  end

  def render(assigns) do
    ~H"""
    <.fetched id="item-1" label="one" nested />
    <.fetched id="item-10" label="ten" />
    <.lazy_note id="lazy" note={@note}><em id="slotted">in the slot</em></.lazy_note>
    <.counter id="after" label="after" count={@count} />
    """
  end
end
