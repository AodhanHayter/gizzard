defmodule Demo.Board.Team do
  @moduledoc """
  Simulated colleagues. Each moves the mouse to a card, takes it to another column and lets go, or leaves a comment.

  They say what they point at, and never where that is on the screen: every browser knows that for its own window.
  """
  use GenServer

  alias Demo.Board

  @remarks [
    "I can do this on Thursday.",
    "Called them, no answer yet.",
    "Looks good to me.",
    "Can we decide this on Monday?",
    "The invoice is in the folder."
  ]

  def start_link(_opts), do: GenServer.start_link(__MODULE__, nil)

  @impl true
  def init(_) do
    Board.subscribe()

    for {person, index} <- Enum.with_index(Board.people()),
        do: Process.send_after(self(), {:look, person}, 1500 + index * 2300)

    # What the visitors hold, so that nobody pulls a card out of somebody's hand.
    {:ok, %{}}
  end

  @impl true
  def handle_info({:look, person}, held) do
    in_hands = held |> Map.values() |> Enum.concat()

    case Enum.reject(Board.cards(), &(&1.id in in_hands)) do
      [] -> rest(person)
      free -> look(person, free)
    end

    {:noreply, held}
  end

  def handle_info({:comment, person, id}, held) do
    Board.comment(id, person.name, Enum.random(@remarks))
    rest(person)
    {:noreply, held}
  end

  def handle_info({:take, person, id}, held) do
    # It can be gone by now.
    if card = Board.card(id), do: take(person, card), else: rest(person)
    {:noreply, held}
  end

  def handle_info({:carry, person, id, column}, held) do
    there = Board.cards() |> Enum.filter(&(&1.column == column)) |> Enum.sort_by(& &1.rank)
    index = Enum.random(0..length(there))
    after_it = Enum.at(there, index)
    before_it = index > 0 && Enum.at(there, index - 1)

    rank =
      case {before_it, after_it} do
        {%{rank: before}, %{rank: later}} -> (before + later) / 2
        {%{rank: before}, nil} -> before + 1
        {_, %{rank: later}} -> later - 1
        {_, nil} -> 0
      end

    point(person, after_it || before_it || nil, [id], 1100, column)
    Process.send_after(self(), {:drop, person, %{id: id, column: column, rank: rank}}, 1350)
    {:noreply, held}
  end

  def handle_info({:drop, person, place}, held) do
    Board.place([place])
    point(person, %{id: place.id, column: place.column}, [], 200)
    rest(person)
    {:noreply, held}
  end

  def handle_info({:cursor, from, %{holding: holding}}, held) do
    if not is_map_key(held, from), do: Process.monitor(from)
    {:noreply, Map.put(held, from, holding)}
  end

  def handle_info({:DOWN, _ref, :process, from, _reason}, held),
    do: {:noreply, Map.delete(held, from)}

  def handle_info({:cards, _}, held), do: {:noreply, held}
  def handle_info({:removed, _}, held), do: {:noreply, held}

  defp look(person, free) do
    # A card of a full column, so that the columns stay about as full as they are.
    sizes = sizes()
    card = Enum.max_by(free, &(sizes[&1.column] * :rand.uniform()))
    point(person, card, [], 900)

    next =
      if :rand.uniform(5) == 1, do: {:comment, person, card.id}, else: {:take, person, card.id}

    Process.send_after(self(), next, 1300)
  end

  defp take(person, card) do
    sizes = sizes()

    column =
      Board.columns()
      |> Enum.map(& &1.id)
      |> Enum.reject(&(&1 == card.column))
      |> Enum.min_by(&(Map.get(sizes, &1, 0) * (0.4 + :rand.uniform())))

    point(person, card, [card.id], 150)
    Process.send_after(self(), {:carry, person, card.id, column}, 500)
  end

  defp sizes, do: Enum.frequencies_by(Board.cards(), & &1.column)

  defp rest(person), do: Process.send_after(self(), {:look, person}, Enum.random(2_000..9_000))

  defp point(person, card, holding, ms, column \\ nil) do
    Board.point(%{
      who: person.id,
      name: person.name,
      color: Enum.find_index(Board.people(), &(&1.id == person.id)),
      card: card && card.id,
      column: column || card.column,
      x: 0.35 + :rand.uniform() * 0.3,
      y: 0.4,
      holding: holding,
      ms: ms
    })
  end
end
