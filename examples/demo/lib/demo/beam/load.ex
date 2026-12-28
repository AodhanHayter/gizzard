defmodule Demo.Beam.Load do
  @moduledoc """
  Work to look at. Each kind ends by itself after a few seconds, and only one runs at a time, whoever asks.
  """
  use GenServer

  @topic "beam"
  @runs_for 5_000

  def start_link(_opts), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  @doc "The kind that runs now, or `nil`. A change is sent to those of `Demo.Beam.subscribe/0` as `{:running, kind}`."
  def running, do: GenServer.call(__MODULE__, :running)

  @doc "Starts one of the kinds: processes, work or memory."
  def start(kind) when kind in ~w(processes work memory),
    do: GenServer.call(__MODULE__, {:start, kind})

  def start(_), do: :refused

  @impl true
  def init(_), do: {:ok, nil}

  @impl true
  def handle_call(:running, _from, running), do: {:reply, running, running}

  def handle_call({:start, kind}, _from, nil) do
    run(kind)
    Process.send_after(self(), :over, @runs_for)
    announce(kind)
    {:reply, :ok, kind}
  end

  def handle_call({:start, _}, _from, running), do: {:reply, :refused, running}

  @impl true
  def handle_info(:over, _running) do
    announce(nil)
    {:noreply, nil}
  end

  # 10,000 processes that each wake up now and then.
  defp run("processes") do
    ends = ends()
    spawn(fn -> for _ <- 1..10_000, do: spawn(__MODULE__, :tick, [ends]) end)
  end

  # Two for each scheduler, below everybody else, so that the pages still get their turn.
  defp run("work") do
    ends = ends()

    for number <- 1..(2 * System.schedulers_online()) do
      spawn(fn -> work(number, ends) end)
    end
  end

  # 100 MB in steps, so that it can be seen to grow.
  defp run("memory") do
    ends = ends()
    spawn(fn -> hold(ends) end)
  end

  defp hold(ends) do
    Process.set_label("Holds 100 MB")

    held =
      for _ <- 1..25 do
        Process.sleep(60)
        :binary.copy(<<1>>, 4_000_000)
      end

    Process.sleep(max(ends - now(), 0))
    length(held)
  end

  defp work(number, ends) do
    Process.flag(:priority, :low)
    Process.set_label("Busy worker #{number}")
    spin(ends)
  end

  @doc false
  def tick(ends) do
    if now() < ends do
      Process.sleep(Enum.random(20..400))
      tick(ends)
    end
  end

  defp spin(ends) do
    if now() < ends, do: spin(ends)
  end

  # A little before the next one may start.
  defp ends, do: now() + @runs_for - 500
  defp now, do: System.monotonic_time(:millisecond)
  defp announce(kind), do: Phoenix.PubSub.broadcast!(Demo.PubSub, @topic, {:running, kind})
end
