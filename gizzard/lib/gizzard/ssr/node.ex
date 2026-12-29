defmodule Gizzard.SSR.Node do
  @moduledoc """
  The production adapter of `Gizzard.SSR`: a pool of Node processes that run the server bundle which `vite build`
  writes with the `gizzard/vite` plugin. It needs `node` 24 or later on `PATH`, and no other program.

      config :gizzard, :ssr, {Gizzard.SSR.Node, bundle: {:my_app, "priv/ssr/server.mjs"}}

  Gizzard's application starts the pool.

  Options:

    * `bundle:` (required) - the server bundle: a path, or `{app, path}` for a path inside an application's
      directory, which also holds in a release.
    * `pool_size:` - the number of Node processes. Each renders one page at a time. The default is the number of
      schedulers, at most 4.
    * `timeout:` - the time budget of one page in milliseconds. Default 1000.
    * `name:` - the name of the pool, for a second one. Default `Gizzard.SSR.Node`.

  The rules of the pool:

    * **The budget is how long a page waits**, for a free process and for its render together. After it the page is
      sent as it was.
    * **A page waits at most half of the budget for a free process.** When every process is busy for that long, the
      page is sent without server rendering, so that what is rendered under load still has time to end.
    * **A process is killed when one render has run for the whole budget**, because a synchronous render cannot be
      interrupted. A render that started late may run on after its page was sent, and its process is kept.
    * **A process that ends is started again**, at once if it had rendered something or ended in a render. One that
      ends before that did not start properly: the pause doubles from 100 ms to 30 seconds with each in a row. A
      bundle that does not start is logged once.

  A process ends when its stdin closes, also in the middle of a loop. So none outlives the pool or the VM.
  """

  use GenServer

  @behaviour Gizzard.SSR.Adapter

  alias Gizzard.SSR.Adapter
  alias Gizzard.SSR.Keeper

  require Logger

  @timeout 1_000
  # A Node process that is not ready by then is killed and counted as one that did not start.
  @boot_timeout 10_000
  @no_process "no Node process is running"

  @impl Adapter
  def child_spec(opts) do
    %{id: Keyword.get(opts, :name, __MODULE__), start: {__MODULE__, :start_link, [opts]}}
  end

  @doc "Starts the pool. `child_spec/1` puts it under a supervisor."
  @spec start_link(keyword) :: GenServer.on_start()
  def start_link(opts),
    do: GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))

  @impl Adapter
  def render(batch, opts) do
    name = Keyword.get(opts, :name, __MODULE__)
    timeout = Keyword.get(opts, :timeout, @timeout)
    request = JSON.encode!(%{islands: batch, nonce: opts[:nonce]})

    # The request holds the page's data. As a function it can be in a message, a state or an error, and no log or
    # crash report prints it.
    # The pool keeps the time itself. The call's own timeout only guards against a pool that is stuck.
    case GenServer.call(name, {:render, fn -> request end, timeout}, timeout + 1_000) do
      {:ok, frame} -> Adapter.decode(frame)
      {:error, reason} -> {:error, reason}
    end
  catch
    :exit, {:timeout, _} -> {:error, :timeout}
    :exit, _ -> {:error, "the pool is not running"}
  end

  @impl GenServer
  def init(opts) do
    bundle =
      case opts[:bundle] do
        {app, path} when is_atom(app) and is_binary(path) -> {app, path}
        path when is_binary(path) -> path
        _ -> raise ArgumentError, no_bundle()
      end

    # A port that fails while it is written to sends an exit signal.
    Process.flag(:trap_exit, true)
    # Keeps the mailbox, where the answers of Node are, out of crash reports and crash dumps.
    Process.flag(:sensitive, true)

    state = %{
      bundle: bundle,
      # One per Node process, by its port, which ends the process when it closes, as it does when the pool ends.
      # `status` is `:booting`, `:idle` or `{:busy, ref, timer}`, with the timer that kills it.
      workers: %{},
      # The requests that have no answer yet: who asked, what, its budget, when that ends, and the timer that
      # answers it in time.
      requests: %{},
      # Those that have no process yet, the oldest first.
      queue: :queue.new(),
      # How many processes in a row ended before they had rendered anything.
      failures: 0,
      logged: false
    }

    size = Keyword.get(opts, :pool_size, min(System.schedulers_online(), 4))
    {:ok, Enum.reduce(1..size, state, fn _, state -> boot(state) end)}
  end

  @impl GenServer
  def handle_call({:render, _, _}, _from, %{workers: workers} = state) when workers == %{},
    do: {:reply, {:error, @no_process}, state}

  def handle_call({:render, request, budget}, from, state) do
    ref = make_ref()

    request = %{
      from: from,
      request: request,
      budget: budget,
      deadline: System.monotonic_time(:millisecond) + budget,
      timer: Process.send_after(self(), {:waited, ref}, div(budget, 2))
    }

    state = put_in(state.requests[ref], request)
    {:noreply, dispatch(%{state | queue: :queue.in(ref, state.queue)})}
  end

  @impl GenServer
  def handle_info({port, {:data, frame}}, state) when is_map_key(state.workers, port) do
    case state.workers[port].status do
      :booting -> {:noreply, booted(state, port, JSON.decode(frame))}
      {:busy, ref, timer} -> {:noreply, answered(state, port, ref, timer, frame)}
      # Nobody asked it anything.
      :idle -> {:noreply, ended(state, port)}
    end
  end

  def handle_info({port, {:exit_status, status}}, state) when is_map_key(state.workers, port),
    do: {:noreply, died(state, port, "the Node process exited with status #{status}")}

  # Instead of the status, when the port failed first.
  def handle_info({:EXIT, port, _reason}, state) when is_map_key(state.workers, port),
    do: {:noreply, died(state, port, "the Node process ended")}

  # It may have found a process while this message was on its way.
  def handle_info({:waited, ref}, state) do
    if :queue.member(ref, state.queue) do
      waited = div(state.requests[ref].budget, 2)
      state = reply(state, ref, {:error, "every Node process was busy for #{waited} ms"})
      {:noreply, %{state | queue: :queue.delete(ref, state.queue)}}
    else
      {:noreply, state}
    end
  end

  # The page is not kept waiting. The render goes on, until it is overdue itself.
  def handle_info({:expired, ref}, state), do: {:noreply, reply(state, ref, {:error, :timeout})}

  def handle_info({:overdue, port, ref}, state) do
    case state.workers[port] do
      %{status: {:busy, ^ref, _}} ->
        {:noreply, state |> reply(ref, {:error, :timeout}) |> ended(port)}

      _ ->
        {:noreply, state}
    end
  end

  def handle_info({:boot_expired, port}, state) do
    case state.workers[port] do
      %{status: :booting} ->
        state = log_once(state, "it was not ready after #{@boot_timeout} ms")
        {:noreply, ended(state, port)}

      _ ->
        {:noreply, state}
    end
  end

  def handle_info(:boot, state), do: {:noreply, boot(state)}

  # What a closed port still had to say, and the exit signals of ports.
  def handle_info(_message, state), do: {:noreply, state}

  @impl GenServer
  # A message can be an answer of Node, which is a page's HTML. The requests in the state are functions.
  def format_status(status),
    do: status |> Map.replace(:message, :removed_by_gizzard) |> Map.replace(:log, [])

  defp boot(state) do
    case open(state.bundle) do
      {:ok, port} ->
        Process.send_after(self(), {:boot_expired, port}, @boot_timeout)
        put_in(state.workers[port], %{status: :booting, served: false})

      {:error, reason} ->
        state |> log_once(reason) |> boot_later()
    end
  end

  defp open(bundle) do
    case System.find_executable("node") do
      nil ->
        {:error, "there is no node executable on PATH, and Node 24 or later is needed"}

      node ->
        port =
          Port.open({:spawn_executable, node}, [
            :binary,
            :exit_status,
            packet: 4,
            args: ["--enable-source-maps", runner(), path(bundle)],
            env: [{~c"NODE_ENV", ~c"production"}]
          ])

        {:ok, port}
    end
  rescue
    error -> {:error, Exception.message(error)}
  end

  defp runner, do: Application.app_dir(:gizzard, "priv/static/runner.js")

  defp path({app, path}), do: Application.app_dir(app, path)
  defp path(path), do: Path.expand(path)

  defp booted(state, port, {:ok, %{"ready" => true}}) do
    state = put_in(state.workers[port].status, :idle)
    dispatch(%{state | logged: false})
  end

  defp booted(state, port, answer) do
    reason =
      case answer do
        {:ok, %{"boot_error" => error}} -> error
        _ -> "it answered with something else than that it is ready"
      end

    state |> log_once(reason) |> ended(port)
  end

  defp answered(state, port, ref, timer, frame) do
    Process.cancel_timer(timer)
    state = reply(state, ref, {:ok, frame})
    dispatch(%{put_in(state.workers[port], %{status: :idle, served: true}) | failures: 0})
  end

  defp dispatch(state) do
    with {port, _} <- Enum.find(state.workers, fn {_, worker} -> worker.status == :idle end),
         {{:value, ref}, queue} <- :queue.out(state.queue) do
      # When the process has died and the news is still in the mailbox, the request stays in the queue.
      if write(port, state.requests[ref].request),
        do: %{state | queue: queue} |> started(port, ref) |> dispatch(),
        else: state |> ended(port) |> dispatch()
    else
      _ -> state
    end
  end

  defp write(port, request) do
    Port.command(port, request.())
  rescue
    # The port is closed.
    ArgumentError -> false
  end

  defp started(state, port, ref) do
    request = state.requests[ref]
    Process.cancel_timer(request.timer)
    timer = Process.send_after(self(), {:expired, ref}, request.deadline, abs: true)
    overdue = Process.send_after(self(), {:overdue, port, ref}, request.budget)

    state = put_in(state.requests[ref].timer, timer)
    put_in(state.workers[port].status, {:busy, ref, overdue})
  end

  defp reply(state, ref, answer) do
    case Map.pop(state.requests, ref) do
      {nil, _} ->
        state

      {request, requests} ->
        Process.cancel_timer(request.timer)
        GenServer.reply(request.from, answer)
        %{state | requests: requests}
    end
  end

  defp died(state, port, reason) do
    state =
      case state.workers[port].status do
        :booting -> log_once(state, reason)
        {:busy, ref, _} -> reply(state, ref, {:error, reason})
        :idle -> state
      end

    ended(state, port)
  end

  # Puts another process in the place of one, which this kills if it still runs.
  defp ended(state, port) do
    {worker, workers} = Map.pop!(state.workers, port)
    close(port)
    state = %{state | workers: workers}

    # At once, and not by a message to itself: a request that is already waiting would find no process.
    state =
      if worker.served or match?({:busy, _, _}, worker.status),
        do: boot(state),
        else: boot_later(state)

    # With no process left, what waits would wait in vain.
    if state.workers == %{}, do: give_up(state), else: state
  end

  defp give_up(state) do
    state =
      state.queue
      |> :queue.to_list()
      |> Enum.reduce(state, &reply(&2, &1, {:error, @no_process}))

    %{state | queue: :queue.new()}
  end

  defp boot_later(state) do
    Process.send_after(self(), :boot, Keeper.pause(state.failures))
    %{state | failures: state.failures + 1}
  end

  # This closes the stdin of the process, which then kills itself: see `assets/stdin.ts`. No signal is sent from
  # here, because the BEAM can send one only with an external program, and a slim image has none.
  defp close(port) do
    Port.close(port)
  rescue
    # It was gone already.
    ArgumentError -> true
  end

  defp log_once(%{logged: true} = state, _reason), do: state

  defp log_once(state, reason) do
    Logger.error(did_not_start(state.bundle, reason))
    %{state | logged: true}
  end

  defp did_not_start(bundle, reason) do
    "gizzard GZ605: the server bundle #{inspect(bundle)} did not start in Node, so pages are sent without server " <>
      "rendering. Node said:\n\n#{reason}\n\nBuild the assets, which writes the bundle, and give its place as " <>
      "bundle:. Gizzard tries again after a growing pause, and logs this once."
  end

  defp no_bundle do
    "gizzard GZ607: Gizzard.SSR.Node got no bundle:. Expected the server bundle that vite build writes, as a path " <>
      "or as {app, path}. Write config :gizzard, :ssr, {Gizzard.SSR.Node, bundle: {:my_app, " <>
      "\"priv/ssr/server.mjs\"}}"
  end
end
