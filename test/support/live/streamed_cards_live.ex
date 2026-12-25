defmodule Gizzard.TestApp.StreamedCardsLive do
  @moduledoc false
  # Islands as the rows of a native stream that keeps its last three. A `Card` has a slot, which is rendered beside
  # its host, so each row needs one element around it.
  #
  #   ?bare=1   the cards are direct children of the stream container, which Gizzard warns about
  #   ?form=1   one island with a form is a direct child of a stream container, which Gizzard warns about too
  #
  # The op `insert` adds a row at the end.
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  alias Gizzard.TestApp.Ops

  def mount(params, _session, socket) do
    {:ok,
     socket
     |> assign(topic: if(connected?(socket), do: Ops.subscribe(nil)), renders: 0)
     |> assign(bare: params["bare"] == "1", form: params["form"] == "1")
     |> allow_upload(:photos, accept: :any)
     |> stream(:cards, for(id <- 1..3, do: %{id: id}))
     |> stream(:contacts, [%{id: 1}])}
  end

  def handle_info({:ops, ops}, socket) do
    socket =
      for %{"op" => "insert", "id" => id} <- ops, reduce: socket do
        socket -> stream_insert(socket, :cards, %{id: id}, limit: -3)
      end

    {:noreply, update(socket, :renders, &(&1 + 1))}
  end

  def render(assigns) do
    ~H"""
    <div id="truth" data-topic={@topic} data-renders={@renders}></div>
    <div :if={@bare} id="cards" phx-update="stream">
      <.card :for={{dom_id, card} <- @streams.cards} id={dom_id} title={"card #{card.id}"}>
        <:footer>footer {card.id}</:footer>
      </.card>
    </div>
    <div :if={@form} id="contacts" phx-update="stream">
      <.contact
        :for={{dom_id, _contact} <- @streams.contacts}
        id={dom_id}
        form={to_form(%{"email" => "a@b.c"}, as: "f")}
        photos={@uploads.photos}
        phx-change="validate"
        phx-submit="save"
      />
    </div>
    <div :if={!@bare} id="cards" phx-update="stream">
      <div :for={{dom_id, card} <- @streams.cards} id={dom_id}>
        <.card id={"card-#{card.id}"} title={"card #{card.id}"}>
          <:footer>footer {card.id}</:footer>
        </.card>
      </div>
    </div>
    """
  end
end
