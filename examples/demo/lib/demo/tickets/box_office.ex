defmodule Demo.Tickets.BoxOffice do
  @moduledoc """
  Who has which seat. One process decides, so two buyers can never both get a seat.

  Everything is in memory. A buyer has a random id that the page carries, so a hold survives a lost connection for
  `@grace`, and ends after `@hold_for`.
  """
  use GenServer

  alias Demo.Tickets.Venue

  @hold_for :timer.minutes(5)
  @grace :timer.seconds(15)
  @max_seats 6
  @topic "tickets"

  @typedoc "`true` when the seat is sold, `false` while somebody holds it."
  @type taken :: %{id: String.t(), sold: boolean()}

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  def max_seats, do: @max_seats

  @doc "Sends `{:seats, taken, freed_ids}` for each change, and `{:hold_ended, buyer}`, to the caller."
  def subscribe, do: Phoenix.PubSub.subscribe(Demo.PubSub, @topic)

  @spec taken() :: [taken()]
  def taken, do: GenServer.call(__MODULE__, :taken)

  @doc "The hold of a buyer. While `pid` lives, the buyer is there."
  def arrive(buyer, pid), do: GenServer.call(__MODULE__, {:arrive, buyer, pid})

  @doc "Holds all of these seats, or none and says which are taken."
  def hold(buyer, ids), do: GenServer.call(__MODULE__, {:hold, buyer, ids})

  @doc "Holds the best `count` free seats that lie side by side."
  def hold_best(buyer, count), do: GenServer.call(__MODULE__, {:hold_best, buyer, count})

  def release(buyer, ids), do: GenServer.call(__MODULE__, {:release, buyer, ids})

  @doc "What the buyer holds now."
  def held(buyer), do: GenServer.call(__MODULE__, {:held, buyer})

  @doc "Some earlier buyers return their tickets: the seats are free again."
  def return_tickets(count), do: GenServer.call(__MODULE__, {:return_tickets, count})

  @doc "Sells what the buyer holds."
  def buy(buyer), do: GenServer.call(__MODULE__, {:buy, buyer})

  @impl true
  def init(opts) do
    # seat => {buyer, :held | :sold}, and buyer => %{timer, ends_at} while a hold runs.
    {:ok,
     %{seats: Map.new(opts[:sold] || [], &{&1, {:earlier, :sold}}), holds: %{}, present: %{}}}
  end

  @impl true
  def handle_call(:taken, _from, state),
    do: {:reply, Enum.map(state.seats, fn {id, {_, how}} -> row(id, how) end), state}

  def handle_call({:arrive, buyer, pid}, _from, state) do
    state = put_in(state.present[Process.monitor(pid)], buyer)
    {:reply, hold_of(state, buyer), state}
  end

  def handle_call({:hold, buyer, ids}, _from, state) do
    mine = held_by(state, buyer)
    ids = Enum.uniq(ids) -- mine
    taken = Enum.filter(ids, &is_map_key(state.seats, &1))

    cond do
      Enum.any?(ids, &is_nil(Venue.seat(&1))) or length(mine) + length(ids) > @max_seats ->
        {:reply, {:error, :refused}, state}

      taken != [] ->
        {:reply, {:taken, taken}, state}

      true ->
        state = take(state, buyer, ids)
        {:reply, {:ok, hold_of(state, buyer)}, state}
    end
  end

  def handle_call({:hold_best, buyer, count}, _from, state) do
    # What the buyer has now counts as free: the new seats replace it.
    others = Map.drop(state.seats, held_by(state, buyer))
    free? = fn seat -> not is_map_key(others, seat.id) end

    case Enum.find(Venue.groups(count), &Enum.all?(&1, free?)) do
      nil ->
        {:reply, {:ok, hold_of(state, buyer)}, state}

      group ->
        state = state |> free(held_by(state, buyer)) |> take(buyer, Enum.map(group, & &1.id))
        {:reply, {:ok, hold_of(state, buyer)}, state}
    end
  end

  def handle_call({:release, buyer, ids}, _from, state) do
    mine = held_by(state, buyer)
    state = free(state, Enum.filter(ids, &(&1 in mine)))
    state = if held_by(state, buyer) == [], do: end_hold(state, buyer), else: state
    {:reply, hold_of(state, buyer), state}
  end

  def handle_call({:held, buyer}, _from, state), do: {:reply, hold_of(state, buyer), state}

  def handle_call({:return_tickets, count}, _from, state) do
    sold = for {id, {_, :sold}} <- state.seats, do: id
    {:reply, :ok, free(state, Enum.take_random(sold, count))}
  end

  def handle_call({:buy, buyer}, _from, state) do
    ids = held_by(state, buyer)
    seats = Enum.reduce(ids, state.seats, &Map.put(&2, &1, {buyer, :sold}))
    broadcast({:seats, Enum.map(ids, &row(&1, :sold)), []})
    {:reply, ids, end_hold(%{state | seats: seats}, buyer)}
  end

  @impl true
  def handle_info({:DOWN, ref, :process, _pid, _reason}, state) do
    {buyer, state} = pop_in(state.present[ref])
    Process.send_after(self(), {:gone, buyer}, @grace)
    {:noreply, state}
  end

  def handle_info({:gone, buyer}, state) do
    if buyer in Map.values(state.present),
      do: {:noreply, state},
      else: {:noreply, drop(state, buyer)}
  end

  # The timer of an earlier hold can already be in the mailbox when a new one starts.
  def handle_info({:expired, buyer, ends_at}, state) do
    case state.holds[buyer] do
      %{ends_at: ^ends_at} ->
        broadcast({:hold_ended, buyer})
        {:noreply, drop(state, buyer)}

      _ ->
        {:noreply, state}
    end
  end

  defp drop(state, buyer), do: state |> free(held_by(state, buyer)) |> end_hold(buyer)

  defp take(state, buyer, ids) do
    broadcast({:seats, Enum.map(ids, &row(&1, :held)), []})

    %{state | seats: Enum.reduce(ids, state.seats, &Map.put(&2, &1, {buyer, :held}))}
    |> start_hold(buyer)
  end

  defp free(state, []), do: state

  defp free(state, ids) do
    broadcast({:seats, [], ids})
    %{state | seats: Map.drop(state.seats, ids)}
  end

  defp start_hold(%{holds: holds} = state, buyer) when is_map_key(holds, buyer), do: state

  defp start_hold(state, buyer) do
    ends_at = now() + @hold_for
    timer = Process.send_after(self(), {:expired, buyer, ends_at}, @hold_for)
    put_in(state.holds[buyer], %{timer: timer, ends_at: ends_at})
  end

  defp end_hold(state, buyer) do
    {hold, state} = pop_in(state.holds[buyer])
    if hold, do: Process.cancel_timer(hold.timer)
    state
  end

  defp hold_of(state, buyer) do
    seconds = with %{ends_at: ends_at} <- state.holds[buyer], do: div(ends_at - now(), 1000)
    %{seats: held_by(state, buyer), seconds_left: seconds}
  end

  defp held_by(state, buyer),
    do: Enum.sort(for {id, {^buyer, :held}} <- state.seats, do: id)

  defp row(id, how), do: %{id: id, sold: how == :sold}
  defp now, do: System.monotonic_time(:millisecond)
  defp broadcast(message), do: Phoenix.PubSub.broadcast!(Demo.PubSub, @topic, message)
end
