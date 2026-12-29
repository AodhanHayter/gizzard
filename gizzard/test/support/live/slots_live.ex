defmodule Gizzard.TestApp.SlotsLive do
  @moduledoc false
  # Two `Card` islands with slots that LiveView keeps patching. The first card's footer holds one of each thing a
  # slot can hold. Beside them, an island inside a `<.portal>` of the page's own.
  #
  #   ?lock=1   the cards are inside a `phx-change` form
  #
  # An op sets assigns, `%{"op" => "set", "set" => %{"text" => "new"}}`, or crashes the LiveView.
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  alias Gizzard.TestApp.Ops
  alias Gizzard.TestApp.SlotCounter
  alias Phoenix.LiveView.JS

  @settable ~w(text body head title count hook label footer)a

  def mount(params, _session, socket) do
    {:ok,
     assign(socket,
       topic: if(connected?(socket), do: Ops.subscribe(nil)),
       locked: params["lock"] == "1",
       renders: 0,
       title: "title 0",
       text: "footer 0",
       body: "body 0",
       head: "head 0",
       label: "label 0",
       count: 0,
       hook: 0,
       footer: true,
       clicked: 0,
       qty: 1,
       got: ""
     )}
  end

  # The page's buttons send `ops` as an event, and a test sends them from outside.
  def handle_event("ops", %{"ops" => ops}, socket), do: {:noreply, apply_ops(socket, ops)}

  def handle_event("clicked", _params, socket),
    do: {:noreply, update(socket, :clicked, &(&1 + 1))}

  def handle_event("change", _params, socket), do: {:noreply, socket}

  def handle_event("typed", %{"q" => q}, socket),
    do: {:noreply, assign(socket, got: "typed #{q}")}

  def handle_event("sent", %{"q" => q}, socket), do: {:noreply, assign(socket, got: "sent #{q}")}

  def handle_event("set_qty", %{"qty" => qty}, socket) do
    socket |> assign(qty: qty) |> reply_panel(:set_qty, %{qty: qty})
  end

  def handle_event("push", %{"to" => id}, socket),
    do: {:noreply, push_panel(socket, id, :highlight, %{note: "for #{id}"})}

  def handle_info({:ops, ops}, socket), do: {:noreply, apply_ops(socket, ops)}

  defp apply_ops(socket, ops) do
    socket = Enum.reduce(ops, socket, &apply_op/2)
    update(socket, :renders, &(&1 + 1))
  end

  defp apply_op(%{"op" => "crash"}, _socket), do: raise("crash on purpose")

  defp apply_op(%{"op" => "set", "set" => values}, socket) do
    set = Map.new(values, fn {name, value} -> {String.to_existing_atom(name), value} end)
    assign(socket, Map.take(set, @settable))
  end

  def render(assigns) do
    ~H"""
    <div
      id="truth"
      data-process={inspect(self())}
      data-topic={@topic}
      data-renders={@renders}
      data-clicked={@clicked}
      data-got={@got}
    >
    </div>
    <div id="ops">
      <button :for={{id, set} <- buttons()} id={id} type="button" phx-click={set_assigns(set)}>
        {id}
      </button>
    </div>
    <button id="push-slotted" type="button" phx-click="push" phx-value-to="slotted">push slotted</button>
    <button id="push-ported" type="button" phx-click="push" phx-value-to="ported">push ported</button>
    <form :if={@locked} id="form" phx-change="change">
      <input id="typed" name="typed" />
      <.cards {assigns} />
    </form>
    <.cards :if={!@locked} {assigns} />
    <div id="portal-target"></div>
    <.portal id="away" target="#portal-target">
      <.panel id="ported" qty={@qty} on_set_qty="set_qty" />
    </.portal>
    """
  end

  defp buttons do
    [
      {"set-text", %{text: "changed", body: "body 1", hook: 1}},
      {"take-footer", %{footer: false}},
      {"give-footer", %{footer: true}}
    ]
  end

  defp set_assigns(set), do: JS.push("ops", value: %{ops: [%{op: "set", set: set}]})

  defp cards(assigns) do
    ~H"""
    <.card id="card" title={@title}>
      <em id="body">{@body}</em>
      <:header>
        <p id="head">{@head}</p>
      </:header>
      <:footer :if={@footer}>
        <p id="text">{@text}</p>
        <button id="click" type="button" phx-click="clicked">clicked {@clicked}</button>
        <div id="hooked" phx-hook="Count" data-n={@hook}>hook {@hook}</div>
        <input id="input" name="slot_input" />
        <.counter id="nested" label="nested" count={@count} />
        <.panel id="slotted" qty={@qty} on_set_qty="set_qty" />
        <.live_component module={SlotCounter} id="component" label={@label} />
      </:footer>
    </.card>
    <.card id="other" title="other">
      <:header>
        <span id="other-head">{@head}</span>
      </:header>
      <:footer>
        <form :if={!@locked} id="slot-form" phx-change="typed" phx-submit="sent">
          <input id="slot-q" name="q" />
          <button id="slot-send">send</button>
        </form>
        <span id="other-text">{@text}</span>
      </:footer>
    </.card>
    """
  end
end

defmodule Gizzard.TestApp.SlotCounter do
  @moduledoc false
  use Phoenix.LiveComponent

  def mount(socket), do: {:ok, assign(socket, clicks: 0)}

  def handle_event("component_click", _params, socket),
    do: {:noreply, update(socket, :clicks, &(&1 + 1))}

  def render(assigns) do
    ~H"""
    <div id="component">
      <b id="label">{@label}</b>
      <button id="component-click" type="button" phx-click="component_click" phx-target={@myself}>
        component {@clicks}
      </button>
    </div>
    """
  end
end
