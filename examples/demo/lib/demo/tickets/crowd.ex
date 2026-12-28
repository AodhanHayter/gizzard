defmodule Demo.Tickets.Crowd do
  @moduledoc """
  Simulated buyers, so that the hall is alive when you are alone in it. They use the box office as everybody does:
  each takes a few seats, thinks for a while, and buys them or gives them back.
  """
  use GenServer

  alias Demo.Tickets.{BoxOffice, Venue}

  @every 700
  # Of the hall. Above this, earlier buyers return their tickets.
  @full 0.45

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts)

  @doc "The seats that are sold before anybody comes: groups, more of them near the stage. The same each time."
  def sold_before do
    :rand.seed(:exsss, {7, 7, 7})
    groups = Venue.groups(3)
    count = length(groups)

    groups
    |> Enum.with_index()
    |> Enum.filter(fn {_, rank} -> :rand.uniform() < 0.22 - 0.14 * rank / count end)
    |> Enum.flat_map(fn {group, _} -> Enum.map(group, & &1.id) end)
    |> Enum.uniq()
  end

  @impl true
  def init(_opts) do
    Process.send_after(self(), :arrive, @every)
    {:ok, []}
  end

  @impl true
  def handle_info(:arrive, state) do
    Process.send_after(self(), :arrive, @every)

    if length(BoxOffice.taken()) < @full * length(Venue.seats()),
      do: choose(),
      else: BoxOffice.return_tickets(12)

    {:noreply, state}
  end

  def handle_info({:decide, buyer, group}, state) do
    # Most give them back, so the hall does not sell out while you look at it.
    if Enum.random(1..4) == 1, do: BoxOffice.buy(buyer), else: BoxOffice.release(buyer, group)
    {:noreply, state}
  end

  defp choose do
    buyer = make_ref()
    # Not the very best seats: those would go first, and the front would fill up in a line.
    group = Venue.groups(Enum.random(1..4)) |> Enum.random() |> Enum.map(& &1.id)

    with {:ok, _} <- BoxOffice.hold(buyer, group),
         do: Process.send_after(self(), {:decide, buyer, group}, Enum.random(4_000..15_000))
  end
end
