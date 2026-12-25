defmodule Gizzard.SSR.Node do
  @moduledoc """
  The production adapter of `Gizzard.SSR`: a pool of Node processes that run the server bundle which `vite build`
  writes with the `gizzard/vite` plugin. It needs `node` 24 or later on `PATH`.

      config :gizzard, :ssr, {Gizzard.SSR.Node, bundle: {:my_app, "priv/ssr/server.mjs"}}

  Gizzard's application starts the pool.

  Options:

    * `bundle:` (required) - the server bundle: a path, or `{app, path}` for a path inside an application's
      directory, which also holds in a release.
    * `pool_size:` - the number of Node processes. Each renders one page at a time. The default is the number of
      schedulers, at most 4.
    * `timeout:` - the milliseconds that one page may take, the wait for a free process included. Default 1000. A
      process that is over it is killed, because a synchronous render cannot be interrupted.
    * `name:` - the name of the pool, for a second one. Default `Gizzard.SSR.Node`.

  A process that dies is started again. One that dies before it has rendered anything is started again after a
  pause that doubles up to 30 seconds. A bundle that does not start is logged once.
  """

  use GenServer

  @behaviour Gizzard.SSR.Adapter

  alias Gizzard.SSR.Adapter

  require Logger

  @timeout 1_000
  # A Node process that is not ready by then is killed and counted as one that did not start.
  @boot_timeout 10_000
  @first_pause 100
  @longest_pause 30_000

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

    # The pool keeps the time itself. The call's own timeout only guards against a pool that is stuck.
    case GenServer.call(name, {:render, request, timeout}, timeout + 1_000) do
      {:ok, frame} -> Adapter.decode(frame)
      {:error, reason} -> {:error, reason}
    end
  catch
    :exit, {:timeout, _} -> {:error, :timeout}
    :exit, {:noproc, _} -> {:error, "the pool is not running"}
  end

  @impl GenServer
  def init(opts) do
    bundle =
      case opts[:bundle] do
        {app, path} when is_atom(app) and is_binary(path) -> {app, path}
        path when is_binary(path) -> path
        _ -> raise ArgumentError, no_bundle()
      end

    # So that `terminate/2` runs, and no Node process outlives the pool.
    Process.flag(:trap_exit, true)

    state = %{
      bundle: bundle,
      # One per Node process. `status` is `:booting`, `:idle` or `{:busy, request}`.
      workers: %{},
      # The requests that are waiting or running: who asked, what, and the timer of its budget.
      requests: %{},
      queue: :queue.new(),
      failures: 0,
      logged: false
    }

    size = Keyword.get(opts, :pool_size, min(System.schedulers_online(), 4))
    {:ok, Enum.reduce(1..size, state, fn _, state -> boot(state) end)}
  end

  @impl GenServer
  def handle_call({:render, _, _}, _from, %{workers: workers} = state) when workers == %{},
    do: {:reply, {:error, "no Node process is running"}, state}

  def handle_call({:render, request, timeout}, from, state) do
    ref = make_ref()
    timer = Process.send_after(self(), {:expired, ref}, timeout)
    state = put_in(state.requests[ref], %{from: from, request: request, timer: timer})

    {:noreply, dispatch(%{state | queue: :queue.in(ref, state.queue)})}
  end

  @impl GenServer
  def handle_info({port, {:data, frame}}, state) when is_map_key(state.workers, port) do
    case state.workers[port].status do
      :booting -> {:noreply, booted(state, port, JSON.decode(frame))}
      {:busy, ref} -> {:noreply, answered(state, port, ref, frame)}
      :idle -> {:noreply, stop(state, port)}
    end
  end

  def handle_info({port, {:exit_status, status}}, state) when is_map_key(state.workers, port) do
    reason = "the Node process exited with status #{status}"

    state =
      case state.workers[port].status do
        :booting -> log_once(state, reason)
        {:busy, ref} -> reply(state, ref, {:error, reason})
        :idle -> state
      end

    {:noreply, stop(state, port)}
  end

  def handle_info({:expired, ref}, state) do
    running = Enum.find(state.workers, fn {_, worker} -> worker.status == {:busy, ref} end)
    state = reply(state, ref, {:error, :timeout})

    case running do
      {port, _} -> {:noreply, stop(state, port)}
      nil -> {:noreply, %{state | queue: :queue.delete(ref, state.queue)}}
    end
  end

  def handle_info({:boot_expired, port}, state) do
    case state.workers[port] do
      %{status: :booting} ->
        state = log_once(state, "it was not ready after #{@boot_timeout} ms")
        {:noreply, stop(state, port)}

      _ ->
        {:noreply, state}
    end
  end

  def handle_info(:boot, state), do: {:noreply, boot(state)}

  # What a closed port still had to say, and the exit signals of ports.
  def handle_info(_message, state), do: {:noreply, state}

  @impl GenServer
  def terminate(_reason, state), do: Enum.each(state.workers, &kill/1)

  defp boot(state) do
    case open(state.bundle) do
      {:ok, port, os_pid} ->
        Process.send_after(self(), {:boot_expired, port}, @boot_timeout)
        put_in(state.workers[port], %{os_pid: os_pid, status: :booting, served: false})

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

        {:os_pid, os_pid} = Port.info(port, :os_pid)
        {:ok, port, os_pid}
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

  # The process exits by itself after this.
  defp booted(state, port, answer) do
    reason =
      case answer do
        {:ok, %{"boot_error" => error}} -> error
        _ -> "it answered with something else than that it is ready"
      end

    state = log_once(state, reason)
    put_in(state.workers[port].status, :idle) |> stop(port)
  end

  defp answered(state, port, ref, frame) do
    state = reply(state, ref, {:ok, frame})
    worker = %{state.workers[port] | status: :idle, served: true}
    dispatch(%{put_in(state.workers[port], worker) | failures: 0})
  end

  defp dispatch(state) do
    with {port, _} <- Enum.find(state.workers, fn {_, worker} -> worker.status == :idle end),
         {{:value, ref}, queue} <- :queue.out(state.queue) do
      Port.command(port, state.requests[ref].request)
      dispatch(put_in(%{state | queue: queue}.workers[port].status, {:busy, ref}))
    else
      _ -> state
    end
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

  # Ends one process and starts another, at once if the old one had rendered something.
  defp stop(state, port) do
    {worker, workers} = Map.pop(state.workers, port)
    kill({port, worker})
    state = %{state | workers: workers}

    # At once, and not by a message to itself: a request that is already waiting would find no process.
    state = if worker.served, do: boot(state), else: boot_later(state)

    # With no process left, what waits would wait in vain.
    if workers == %{} and not worker.served, do: give_up(state), else: state
  end

  defp give_up(state) do
    state =
      state.requests
      |> Map.keys()
      |> Enum.reduce(state, &reply(&2, &1, {:error, "no Node process is running"}))

    %{state | queue: :queue.new()}
  end

  defp boot_later(state) do
    pause = min(@first_pause * Integer.pow(2, min(state.failures, 16)), @longest_pause)
    Process.send_after(self(), :boot, pause)
    %{state | failures: state.failures + 1}
  end

  # A render in a loop does not read that its stdin closed, so the process is killed.
  defp kill({port, %{os_pid: os_pid}}) do
    if Port.info(port) do
      System.cmd("kill", ["-9", Integer.to_string(os_pid)], stderr_to_stdout: true)
      Port.close(port)
    end
  rescue
    # It was gone already.
    ArgumentError -> :ok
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
