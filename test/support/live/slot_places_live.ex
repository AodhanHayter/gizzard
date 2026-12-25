defmodule Gizzard.TestApp.SlotPlacesLive do
  @moduledoc false
  # Slots where LiveView could lose them: in a dialog that a Solid `<Portal>` puts at the end of `<body>`, in an
  # island that first appears inside a locked form, and on a page that is being left.
  #
  #   ?slow=1     the connected mount takes a while, so that the page that led here is on screen for as long
  #   ?nested=1   the same islands also in a nested LiveView
  #   ?ids=1      islands whose ids read like a slot of `card` and the stream of `feed`
  #
  # An op sets assigns, as on `/slots`, or crashes the LiveView. `reveal` shows everything that is late, in one
  # render that also changes the island after the form and pushes to another.
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  alias Gizzard.TestApp.Ops
  alias Gizzard.TestApp.SlotPlacesNestedLive

  @settable ~w(text title count late)a

  def mount(params, _session, socket) do
    if connected?(socket) and params["slow"], do: Process.sleep(800)

    {:ok,
     socket
     |> assign(
       topic: if(connected?(socket), do: Ops.subscribe(nil)),
       page: params["slow"] || "first",
       nested: params["nested"] == "1",
       ids: params["ids"] == "1",
       renders: 0,
       text: "text 0",
       title: "title 0",
       count: 0,
       qty: 1,
       clicked: 0,
       late: false
     )
     |> stream(:lines, [%{id: "1", text: "Line 1"}])}
  end

  # The first change takes long enough for a second to be on its way when the reply comes.
  def handle_event("change", _params, socket) do
    Process.sleep(500)
    {:noreply, reveal(socket)}
  end

  def handle_event("clicked", _params, socket),
    do: {:noreply, update(socket, :clicked, &(&1 + 1))}

  def handle_event("slow", %{"qty" => qty}, socket) do
    Process.sleep(500)
    socket |> assign(qty: qty) |> reveal() |> reply_panel(:set_qty, %{qty: qty})
  end

  def handle_info({:ops, ops}, socket) do
    {:noreply, ops |> Enum.reduce(socket, &apply_op/2) |> update(:renders, &(&1 + 1))}
  end

  defp apply_op(%{"op" => "crash"}, _socket), do: raise("crash on purpose")
  defp apply_op(%{"op" => "reveal"}, socket), do: reveal(socket)

  defp apply_op(%{"op" => "set", "set" => values}, socket) do
    set = Map.new(values, fn {name, value} -> {String.to_existing_atom(name), value} end)
    assign(socket, Map.take(set, @settable))
  end

  defp reveal(socket) do
    socket |> assign(late: true, count: 1) |> push_panel("panel", :highlight, %{note: "revealed"})
  end

  def render(assigns) do
    ~H"""
    <div
      id="truth"
      data-process={inspect(self())}
      data-topic={@topic}
      data-renders={@renders}
      data-clicked={@clicked}
    >
    </div>
    <h1 id="page">{@page}</h1>
    <.link id="next" navigate="/slot-places?slow=second">next</.link>
    <.panel id="panel" qty={@qty} on_set_qty="slow" />
    <form id="form" phx-change="change">
      <input id="typed" name="typed" />
      <.card :if={@late} id="late" title="late">
        <:footer>
          <p id="late-text">{@text}</p>
          <button id="late-click" type="button" phx-click="clicked">clicked {@clicked}</button>
          <div id="late-hook" phx-hook="Count"></div>
        </:footer>
      </.card>
    </form>
    <.counter id="bystander" label="bystander" count={@count} />
    <div :if={@late} id="late-bystander" phx-hook="Count"></div>
    <.places prefix="" text={@text} title={@title} count={@count} clicked={@clicked} />
    <.card :if={@ids} id="card-footer" title="namesake">
      <:footer>
        <p id="namesake-text">namesake {@text}</p>
      </:footer>
    </.card>
    <.counter :if={@ids} id="feed-lines" label="namesake" count={@count} />
    <.feed :if={@ids} lines={@streams.lines} />
    {if @nested, do: live_render(@socket, SlotPlacesNestedLive, id: "nested-live")}
    """
  end

  @doc "A card and a dialog, whose slots hold the same content. Their DOM ids start with `prefix`."
  def places(assigns) do
    ~H"""
    <.card id={"#{@prefix}card"} title={@title}>
      <:footer>
        <.content id={"#{@prefix}card"} text={@text} count={@count} clicked={@clicked} />
      </:footer>
    </.card>
    <.dialog id={"#{@prefix}dialog"}>
      <.content id={"#{@prefix}dialog"} text={@text} count={@count} clicked={@clicked} />
    </.dialog>
    """
  end

  defp content(assigns) do
    ~H"""
    <p id={"#{@id}-text"}>{@text}</p>
    <button id={"#{@id}-click"} type="button" phx-click="clicked">clicked {@clicked}</button>
    <input id={"#{@id}-input"} name={@id} />
    <.counter id={"#{@id}-counter"} label={@id} count={@count} />
    <.panel id={"#{@id}-panel"} qty={@count} on_set_qty="slow" />
    """
  end
end

defmodule Gizzard.TestApp.SlotPlacesNestedLive do
  @moduledoc false
  use Phoenix.LiveView

  alias Gizzard.TestApp.SlotPlacesLive

  def mount(_params, _session, socket), do: {:ok, assign(socket, clicked: 0)}

  def handle_event("clicked", _params, socket),
    do: {:noreply, update(socket, :clicked, &(&1 + 1))}

  def render(assigns) do
    ~H"""
    <p id="inner-pid">{inspect(self())}</p>
    <SlotPlacesLive.places prefix="inner-" text="inner" title="inner" count={0} clicked={@clicked} />
    """
  end
end
