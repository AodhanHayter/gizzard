defmodule Demo.Board do
  @moduledoc """
  The board of a small team that prepares a concert tour. In memory, and one for everybody.

  A card has a column and a `rank`: a number between those of its neighbours. So a move changes the moved cards and no
  others, and two people who move different cards never undo each other's work.
  """
  use GenServer

  @topic "board"
  @columns [
    %{id: "ideas", name: "Ideas"},
    %{id: "next", name: "Next"},
    %{id: "doing", name: "Doing"},
    %{id: "check", name: "To check"},
    %{id: "done", name: "Done"}
  ]
  @people [
    %{id: "mira", name: "Mira"},
    %{id: "jonas", name: "Jonas"},
    %{id: "ade", name: "Ade"},
    %{id: "lin", name: "Lin"}
  ]
  @labels ~w(Sound Travel Press Stage Money)
  @max_cards 120
  @max_comments 40
  # What visitors add does not stay for ever, or the board would be full one day.
  @added_for :timer.minutes(30)

  @first %{
    "ideas" => [
      {"Ask the brass band from Ghent to join one night", "Stage", nil},
      {"Record the soundcheck for the website", "Press", "lin"},
      {"Sell the old lighting desk", "Money", nil},
      {"Vinyl of the Lisbon concert", "Press", "ade"},
      {"A slower second set", "Stage", "mira"},
      {"Second-hand in-ear monitors", "Sound", nil}
    ],
    "next" => [
      {"Book the ferry to Harwich", "Travel", "jonas"},
      {"Insurance for the double bass", "Money", "ade"},
      {"Send the stage plan to all seven halls", "Stage", "mira"},
      {"Two spare tubes for the bass amplifier", "Sound", "lin"},
      {"Interview with the local radio in Leeds", "Press", nil}
    ],
    "doing" => [
      {"Repair the hum on channel 12", "Sound", "lin"},
      {"Rent a van with a tail lift", "Travel", "jonas"},
      {"New photos, without the beards", "Press", "ade"},
      {"Rehearse the ending of The Long Quiet", "Stage", "mira"}
    ],
    "check" => [
      {"Set list for the short concerts", "Stage", "mira"},
      {"Hotel in Bristol: is there parking for a van?", "Travel", "jonas"},
      {"Budget for the first week", "Money", nil}
    ],
    "done" => [
      {"Contracts with Utrecht and Antwerp", "Money", "ade"},
      {"Order gaffer tape, black, 20 rolls", "Stage", "lin"},
      {"Poster, final colours", "Press", "ade"},
      {"Visas for Jonas and Ade", "Travel", "jonas"}
    ]
  }

  def start_link(_opts), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  def columns, do: @columns
  def people, do: @people
  def labels, do: @labels

  @doc "Sends `{:cards, cards}` for each change, `{:removed, id}`, and `{:cursor, from, cursor}`, to the caller."
  def subscribe, do: Phoenix.PubSub.subscribe(Demo.PubSub, @topic)

  @doc "Shows a cursor to everybody else. The board does not keep it."
  def point(cursor),
    do: Phoenix.PubSub.broadcast_from!(Demo.PubSub, self(), @topic, {:cursor, self(), cursor})

  def cards, do: GenServer.call(__MODULE__, :cards)
  def card(id), do: Enum.find(cards(), &(&1.id == id))

  @doc """
  Puts cards at `%{id, column, rank}`: all of them, or `:refused` if one of the places makes no sense.

  Returns the changed cards, as `add/1` does, so that a LiveView can show them in the same message as its reply.
  """
  def place(places), do: GenServer.call(__MODULE__, {:place, places})

  @doc "Adds a card. The browser makes the id, so that it can show the card before the server knows it."
  def add(card), do: GenServer.call(__MODULE__, {:add, card})

  @doc "Changes the title, the label, the owner or the text of a card."
  def edit(id, changes), do: GenServer.call(__MODULE__, {:edit, id, changes})

  def comment(id, who, text), do: GenServer.call(__MODULE__, {:comment, id, who, text})

  @impl true
  def init(_) do
    cards =
      for {column, titles} <- @first, {{title, label, owner}, rank} <- Enum.with_index(titles) do
        id = "c#{:erlang.phash2(title)}"
        new(id, title, label, owner, column, rank)
      end

    {:ok, Map.new(cards, &{&1.id, &1})}
  end

  @impl true
  def handle_call(:cards, _from, cards), do: {:reply, Map.values(cards), cards}

  def handle_call({:place, places}, _from, cards) do
    if Enum.all?(places, &(is_map_key(cards, &1.id) and place?(&1))) do
      change(cards, Enum.map(places, &%{cards[&1.id] | column: &1.column, rank: &1.rank / 1}))
    else
      {:reply, :refused, cards}
    end
  end

  def handle_call({:add, card}, _from, cards) do
    title = String.trim(card.title)

    if map_size(cards) < @max_cards and not is_map_key(cards, card.id) and place?(card) and
         card.id =~ ~r/\Ac[a-z0-9-]{1,40}\z/ and String.length(title) in 1..120 do
      Process.send_after(self(), {:remove, card.id}, @added_for)
      change(cards, [new(card.id, title, "Stage", nil, card.column, card.rank)])
    else
      {:reply, :refused, cards}
    end
  end

  def handle_call({:edit, id, changes}, _from, cards) when is_map_key(cards, id),
    do: change(cards, [Map.merge(cards[id], Map.take(changes, [:title, :label, :owner, :text]))])

  def handle_call({:comment, id, who, text}, _from, cards) when is_map_key(cards, id) do
    comment = %{id: System.unique_integer([:positive]), who: who, text: text}
    comments = Enum.take([comment | cards[id].comments], @max_comments)
    change(cards, [%{cards[id] | comments: comments}])
  end

  def handle_call(_, _from, cards), do: {:reply, :refused, cards}

  @impl true
  def handle_info({:remove, id}, cards) do
    Phoenix.PubSub.broadcast!(Demo.PubSub, @topic, {:removed, id})
    {:noreply, Map.delete(cards, id)}
  end

  defp change(cards, changed) do
    Phoenix.PubSub.broadcast!(Demo.PubSub, @topic, {:cards, changed})
    {:reply, {:ok, changed}, Enum.reduce(changed, cards, &Map.put(&2, &1.id, &1))}
  end

  defp place?(%{column: column, rank: rank}),
    do: Enum.any?(@columns, &(&1.id == column)) and is_number(rank) and abs(rank) < 1.0e9

  defp new(id, title, label, owner, column, rank) do
    %{
      id: id,
      title: title,
      label: label,
      owner: owner,
      column: column,
      rank: rank / 1,
      text: "",
      comments: []
    }
  end
end
