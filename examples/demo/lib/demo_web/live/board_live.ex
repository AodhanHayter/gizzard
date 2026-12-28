defmodule DemoWeb.BoardLive do
  @moduledoc """
  A board that several people move cards on at once. Its two versions share the server side: the `board` island, and
  `?version=liveview` without JavaScript of its own.
  """
  use DemoWeb, :live_view

  alias Demo.Board

  @row [:id, :title, :label, :owner, :column, :rank]

  def mount(_params, %{"buyer" => visitor}, socket) do
    if connected?(socket), do: Board.subscribe()
    # Short, and not the secret id itself.
    number = :erlang.phash2(visitor, 900) + 100

    {:ok,
     socket
     |> assign(page_title: "Team board", visitor: "guest-#{number}", name: "Guest #{number}")
     |> assign(version: nil, search: "", saved: 0, color: 4 + rem(number, 4))
     |> stream_configure(:cards, dom_id: &"row-#{&1.id}")}
  end

  # The open card is in the URL, so it can be shared and the back button closes it.
  def handle_params(params, _uri, socket) do
    cards = Board.cards()
    version = if params["version"] == "liveview", do: "liveview", else: "gizzard"
    card = Enum.find(cards, &(&1.id == params["card"]))

    {:noreply,
     socket |> show_version(version, cards) |> assign(card: card, form: card && form_of(card))}
  end

  defp show_version(%{assigns: %{version: version}} = socket, version, _cards), do: socket

  defp show_version(socket, "gizzard", cards),
    do:
      socket
      |> assign(version: "gizzard", list: [])
      |> stream(:cards, Enum.map(cards, &row/1), reset: true)

  defp show_version(socket, "liveview", cards),
    do: socket |> assign(version: "liveview", list: cards) |> stream(:cards, [], reset: true)

  # The payloads come from the browser: these take what has the right form, and the board checks the rest.
  def handle_event("place", %{"places" => places, "refuse" => refuse}, socket)
      when is_list(places) and length(places) <= 120 do
    places =
      for %{"id" => id, "column" => column, "rank" => rank} <- places,
          do: %{id: id, column: column, rank: rank}

    # The switch "Refuse my next move" of the island.
    result = if refuse == true or places == [], do: :refused, else: Board.place(places)
    reply_board(show_result(socket, result), :place, %{ok: result != :refused})
  end

  def handle_event(
        "add",
        %{"id" => id, "title" => title, "column" => column, "rank" => rank},
        socket
      )
      when is_binary(id) and is_binary(title) and byte_size(title) <= 1000 do
    result = Board.add(%{id: id, title: title, column: column, rank: rank})
    reply_board(show_result(socket, result), :add, %{ok: result != :refused})
  end

  # What one says here goes to all the others, so nothing passes that a pointer on this board could not be at.
  def handle_event("point", %{"column" => column, "x" => x, "y" => y} = params, socket)
      when is_number(x) and is_number(y) do
    if Enum.any?(Board.columns(), &(&1.id == column)) do
      Board.point(%{
        who: socket.assigns.visitor,
        name: socket.assigns.name,
        color: socket.assigns.color,
        card: Enum.find([params["card"]], &id?/1),
        column: column,
        x: part(x),
        y: part(y),
        holding: params["holding"] |> List.wrap() |> Enum.take(20) |> Enum.filter(&id?/1),
        ms: 90
      })
    end

    {:noreply, socket}
  end

  # The plain version: a card goes to the end of the next column, or one place up or down.
  def handle_event("step", %{"card" => id, "to" => to}, socket) do
    with %{} = card <- Enum.find(socket.assigns.list, &(&1.id == id)),
         %{} = place <- step(card, to, socket.assigns.list),
         {:ok, _} = result <- Board.place([place]) do
      {:noreply, show_result(socket, result)}
    else
      _ -> {:noreply, socket}
    end
  end

  def handle_event("search", %{"search" => search}, socket) when is_binary(search),
    do: {:noreply, assign(socket, search: search)}

  def handle_event("edit", %{"card" => params}, %{assigns: %{card: %{id: id}}} = socket) do
    title = params["title"] |> to_string() |> String.trim() |> String.slice(0, 120)

    changes = %{
      text: params["text"] |> to_string() |> String.slice(0, 2000),
      label: if(params["label"] in Board.labels(), do: params["label"], else: "Stage"),
      owner: Enum.find_value(Board.people(), &(&1.id == params["owner"] && &1.id))
    }

    Board.edit(id, if(title == "", do: changes, else: Map.put(changes, :title, title)))
    {:noreply, socket}
  end

  def handle_event("comment", %{"text" => text}, %{assigns: %{card: %{id: id}}} = socket) do
    text = text |> to_string() |> String.trim() |> String.slice(0, 500)
    if text != "", do: Board.comment(id, socket.assigns.name, text)
    {:noreply, socket}
  end

  # A card that was closed meanwhile.
  def handle_event(event, _params, socket) when event in ~w(edit comment), do: {:noreply, socket}

  def handle_info({:cards, changed}, socket),
    do: {:noreply, changed |> Enum.reduce(socket, &show_card/2)}

  def handle_info({:removed, id}, socket) do
    socket =
      if socket.assigns.card && socket.assigns.card.id == id,
        do: assign(socket, card: nil),
        else: socket

    if socket.assigns.version == "gizzard",
      do: {:noreply, stream_delete_by_dom_id(socket, :cards, "row-#{id}")},
      else: {:noreply, update(socket, :list, &Enum.reject(&1, fn card -> card.id == id end))}
  end

  def handle_info({:cursor, _from, cursor}, %{assigns: %{version: "gizzard"}} = socket),
    do: {:noreply, push_board(socket, "board", :cursor, cursor)}

  def handle_info({:cursor, _, _}, socket), do: {:noreply, socket}

  defp show_card(card, socket) do
    socket =
      if socket.assigns.card && socket.assigns.card.id == card.id,
        do: assign(socket, card: card, form: form_of(card)),
        else: socket

    if socket.assigns.version == "gizzard",
      do: stream_insert(socket, :cards, row(card)),
      else: update(socket, :list, &[card | Enum.reject(&1, fn other -> other.id == card.id end)])
  end

  # The board tells everybody. Without this the reply would come first, and the island would show the old place of a
  # card for a moment.
  defp show_result(socket, :refused), do: socket

  defp show_result(socket, {:ok, changed}),
    do: changed |> Enum.reduce(socket, &show_card/2) |> update(:saved, &(&1 + 1))

  defp row(card), do: card |> Map.take(@row) |> Map.put(:comments, length(card.comments))

  defp form_of(card),
    do: to_form(Map.new(~w(title text label owner)a, &{"#{&1}", card[&1]}), as: "card")

  defp id?(id), do: is_binary(id) and byte_size(id) <= 41
  defp part(number), do: (number |> max(0) |> min(1)) / 1

  defp step(card, to, list) when to in ~w(left right) do
    columns = Enum.map(Board.columns(), & &1.id)
    index = Enum.find_index(columns, &(&1 == card.column)) + if(to == "left", do: -1, else: 1)

    if index in 0..(length(columns) - 1) do
      column = Enum.at(columns, index)

      last =
        list
        |> Enum.filter(&(&1.column == column))
        |> Enum.map(& &1.rank)
        |> Enum.max(fn -> 0 end)

      %{id: card.id, column: column, rank: last + 1}
    end
  end

  defp step(card, to, list) when to in ~w(up down) do
    direction = if to == "up", do: :desc, else: :asc

    beyond =
      list
      |> Enum.filter(&(&1.column == card.column and beyond?(&1.rank, card.rank, to)))
      |> Enum.map(& &1.rank)
      |> Enum.sort(direction)

    case beyond do
      [next, second | _] -> %{id: card.id, column: card.column, rank: (next + second) / 2}
      [next] -> %{id: card.id, column: card.column, rank: next + if(to == "up", do: -1, else: 1)}
      [] -> nil
    end
  end

  defp step(_card, _to, _list), do: nil

  defp beyond?(rank, mine, "up"), do: rank < mine
  defp beyond?(rank, mine, "down"), do: rank > mine

  def render(assigns) do
    ~H"""
    <main class="tour" data-lab-area>
      <.lab path="/board" version={@version}>
        <p :if={@version == "gizzard"}>
          This version is one Solid island. The cards are a LiveView stream, the cursors are pushes, and the panel of a
          card is a slot that LiveView renders. You can build all of it in plain LiveView with JavaScript hooks: Gizzard
          saves you from keeping the moved elements, the animation and LiveView's changes apart yourself.
        </p>
        <p :if={@version == "liveview"}>
          This version is plain LiveView, with no JavaScript of its own. Without a hook there is no dragging, so the cards
          have buttons. The search asks the server at each pause in typing.
        </p>
      </.lab>
      <.board
        :if={@version == "gizzard"}
        columns={Board.columns()}
        people={Board.people()}
        cards={@streams.cards}
        opened={@card && @card.id}
        saved={@saved}
        on_place="place"
        on_add="add"
        on_point="point"
      >
        <:details>
          <.details :if={@card} card={@card} form={@form} />
        </:details>
      </.board>
      <.plain_board
        :if={@version == "liveview"}
        list={@list}
        search={@search}
        saved={@saved}
        card={@card}
        form={@form}
      />
    </main>
    """
  end

  attr :card, :map, required: true
  attr :form, :any, required: true

  # Both versions show this. In the island it is a slot.
  defp details(assigns) do
    ~H"""
    <div class="details" id={"details-#{@card.id}"}>
      <.form for={@form} id={"edit-#{@card.id}"} phx-change="edit" phx-submit="edit">
        <.input field={@form[:title]} label="Title" maxlength="120" phx-debounce="300" />
        <div class="details-pair">
          <.input field={@form[:label]} type="select" label="Label" options={Board.labels()} />
          <.input
            field={@form[:owner]}
            type="select"
            label="Owner"
            prompt="Nobody"
            options={Enum.map(Board.people(), &{&1.name, &1.id})}
          />
        </div>
        <.input field={@form[:text]} type="textarea" label="Notes" rows="4" phx-debounce="300" />
      </.form>
      <h3>Comments</h3>
      <form
        id={"comment-#{@card.id}-#{length(@card.comments)}"}
        phx-submit="comment"
        class="details-say"
      >
        <input name="text" class="input" aria-label="Comment" autocomplete="off" maxlength="500" />
        <button class="btn">Send</button>
      </form>
      <p :if={@card.comments == []} class="details-hint">Nobody has said anything yet.</p>
      <ul>
        <li :for={comment <- @card.comments} :key={comment.id}>
          <b>{comment.who}</b> {comment.text}
        </li>
      </ul>
    </div>
    """
  end

  attr :list, :list, required: true
  attr :search, :string, required: true
  attr :saved, :integer, required: true
  attr :card, :any, required: true
  attr :form, :any, required: true

  defp plain_board(assigns) do
    search = String.downcase(assigns.search)

    columns =
      for column <- Board.columns() do
        cards =
          assigns.list
          |> Enum.filter(&(&1.column == column.id and String.downcase(&1.title) =~ search))
          |> Enum.sort_by(&{&1.rank, &1.id})

        {column, cards}
      end

    assigns = assign(assigns, columns: columns)

    ~H"""
    <div id="plain" class="tour-body" data-lab-shown={@saved} data-lab-saved={@saved}>
      <header class="tour-bar">
        <h1>The Long Quiet on tour</h1>
        <form phx-change="search" id="search">
          <input
            type="search"
            name="search"
            value={@search}
            class="input input-sm"
            placeholder="Search"
            aria-label="Search"
            phx-debounce="150"
          />
        </form>
      </header>
      <div class="columns">
        <section :for={{column, cards} <- @columns} class="column">
          <h2>{column.name} <span>{length(cards)}</span></h2>
          <ul>
            <li
              :for={card <- cards}
              :key={card.id}
              id={"plain-#{card.id}"}
              class={"card-item label-#{card.label}"}
            >
              <.link patch={~p"/board?version=liveview&card=#{card.id}"} class="card-title">{card.title}</.link>
              <div class="card-foot">
                <span class="card-label">{card.label}</span>
                <span :if={card.comments != []} class="card-comments">{length(card.comments)} comments</span>
                <span :if={card.owner} class={"face face-#{card.owner}"}>
                  {card.owner |> String.first() |> String.upcase()}
                </span>
              </div>
              <div class="plain-steps">
                <button
                  :for={{to, sign} <- [{"left", "←"}, {"up", "↑"}, {"down", "↓"}, {"right", "→"}]}
                  type="button"
                  phx-click="step"
                  phx-value-card={card.id}
                  phx-value-to={to}
                  aria-label={"Move #{to}: #{card.title}"}
                >
                  {sign}
                </button>
              </div>
            </li>
          </ul>
        </section>
      </div>
      <aside :if={@card} class="sheet" data-open>
        <.link patch={~p"/board?version=liveview"} class="sheet-close" aria-label="Close">×</.link>
        <.details card={@card} form={@form} />
      </aside>
    </div>
    """
  end
end
