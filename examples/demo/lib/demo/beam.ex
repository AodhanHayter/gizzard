defmodule Demo.Beam do
  @moduledoc """
  Measures the running system 20 times a second, and its processes once a second.

  A sample is a list of integers, since many of them travel: the run queue, the number of processes, the memory in kB of
  processes, binaries, ETS and the rest, and then the load of each scheduler in percent. Its number `n` is the time in
  steps of 50 ms since 1970, so it says when it was measured, and a missing number is a gap.
  """
  use GenServer

  @every 50
  # A minute and a half.
  @keep 1800
  @topic "beam"
  @rows 10

  def start_link(_opts), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  @doc "Sends `{:sample, n, values}` and `{:top, n, rows}` to the caller."
  def subscribe, do: Phoenix.PubSub.subscribe(Demo.PubSub, @topic)

  @doc "The latest samples, oldest first, as `{number_of_the_last, [values | nil]}`."
  def history(count \\ @keep), do: GenServer.call(__MODULE__, {:history, count})

  @doc "The busiest and largest processes: the first #{@rows} by reductions, by memory and by messages."
  def top, do: GenServer.call(__MODULE__, :top)

  @doc """
  More about a process of `top/0`, or `nil`. The id comes from the browser, so it is only looked up among those, and
  nothing here shows what a process holds.
  """
  def describe(id), do: GenServer.call(__MODULE__, {:describe, id})

  def facts do
    %{
      schedulers: :erlang.system_info(:schedulers_online),
      otp: List.to_string(:erlang.system_info(:otp_release)),
      elixir: System.version()
    }
  end

  @impl true
  def init(_) do
    :erlang.system_flag(:scheduler_wall_time, true)
    send(self(), :sample)
    send(self(), :top)
    {:ok, %{n: 0, times: times(), samples: :queue.new(), top: [], known: %{}, seen: %{}, at: nil}}
  end

  @impl true
  def handle_call({:history, count}, _from, state) do
    samples = Enum.take(:queue.to_list(state.samples), -count)
    {:reply, {state.n, fill(samples)}, state}
  end

  def handle_call(:top, _from, state), do: {:reply, {state.n, state.top}, state}

  def handle_call({:describe, id}, _from, state) do
    with %{pid: pid, name: name} <- state.known[id],
         [_ | _] = info <-
           Process.info(pid, [
             :current_function,
             :initial_call,
             :dictionary,
             :status,
             :memory,
             :message_queue_len,
             :links,
             :garbage_collection
           ]) do
      {:reply,
       %{
         id: id,
         name: name,
         status: info[:status],
         started: mfa(info[:dictionary][:"$initial_call"] || info[:initial_call]),
         doing: mfa(info[:current_function]),
         memory: info[:memory],
         queue: info[:message_queue_len],
         links: length(info[:links]),
         collections: info[:garbage_collection][:minor_gcs]
       }, state}
    else
      _ -> {:reply, nil, state}
    end
  end

  @impl true
  def handle_info(:sample, state) do
    now = System.system_time(:millisecond)
    Process.send_after(self(), :sample, @every - rem(now, @every))

    case div(now, @every) do
      # The timer was a little early.
      n when n <= state.n ->
        {:noreply, state}

      n ->
        times = times()
        values = measure(state.times, times)
        broadcast({:sample, n, values})
        samples = :queue.in({n, values}, state.samples)
        samples = if :queue.len(samples) > @keep, do: :queue.drop(samples), else: samples
        {:noreply, %{state | n: n, times: times, samples: samples}}
    end
  end

  def handle_info(:top, state) do
    Process.send_after(self(), :top, 1000)
    at = System.monotonic_time(:millisecond)
    seconds = if state.at, do: max(at - state.at, 1) / 1000, else: 1

    seen =
      for pid <- Process.list(),
          [{_, reductions}, {_, memory}, {_, queue}] <- [
            Process.info(pid, [:reductions, :memory, :message_queue_len])
          ],
          into: %{},
          do: {pid, {reductions, memory, queue}}

    rows =
      for {pid, {reductions, memory, queue}} <- seen do
        {before, _, _} = Map.get(state.seen, pid, {if(state.at, do: 0, else: reductions), 0, 0})
        %{pid: pid, work: round((reductions - before) / seconds), memory: memory, queue: queue}
      end

    top =
      [:work, :memory, :queue]
      |> Enum.flat_map(fn key -> rows |> Enum.sort_by(& &1[key], :desc) |> Enum.take(@rows) end)
      |> Enum.uniq_by(& &1.pid)
      |> Enum.map(fn row -> Map.merge(row, %{id: id(row.pid), name: name(row.pid)}) end)

    # Those that somebody may still look at, from a little earlier too.
    known =
      top
      |> Map.new(&{&1.id, Map.take(&1, [:pid, :name])})
      |> then(&Map.merge(recent(state.known), &1))

    shown = Enum.map(top, &Map.delete(&1, :pid))
    broadcast({:top, state.n, shown})
    {:noreply, %{state | top: shown, known: known, seen: seen, at: at}}
  end

  defp recent(known) when map_size(known) > 500,
    do: Map.filter(known, fn {_, %{pid: pid}} -> Process.alive?(pid) end)

  defp recent(known), do: known

  defp measure(before, now) do
    memory = :erlang.memory()
    parts = [memory[:processes], memory[:binary], memory[:ets]]
    rest = memory[:total] - Enum.sum(parts)

    load =
      for {{id, active, total}, {id, active_before, total_before}} <- Enum.zip(now, before),
          do: round(100 * (active - active_before) / max(total - total_before, 1))

    [:erlang.statistics(:total_run_queue_lengths), :erlang.system_info(:process_count)] ++
      Enum.map(parts ++ [rest], &div(&1, 1024)) ++ load
  end

  defp times do
    online = :erlang.system_info(:schedulers_online)
    :scheduler_wall_time |> :erlang.statistics() |> Enum.sort() |> Enum.take(online)
  end

  # A list without its numbers needs a value for each.
  defp fill([]), do: []

  defp fill([{first, _} | _] = samples) do
    {last, _} = List.last(samples)
    by_number = Map.new(samples)
    Enum.map(first..last, &by_number[&1])
  end

  defp id(pid), do: pid |> :erlang.pid_to_list() |> List.to_string()

  defp name(pid) do
    info = Process.info(pid, [:registered_name, :dictionary, :initial_call]) || []

    case info[:registered_name] do
      name when is_atom(name) and name not in [nil, []] ->
        inspect(name)

      _ ->
        case info[:dictionary][:"$process_label"] do
          label when is_binary(label) -> label
          _ -> mfa(info[:dictionary][:"$initial_call"] || info[:initial_call])
        end
    end
  end

  defp mfa({module, function, arity}), do: Exception.format_mfa(module, function, arity)
  defp mfa(_), do: "gone"

  defp broadcast(message), do: Phoenix.PubSub.broadcast!(Demo.PubSub, @topic, message)
end
