defmodule Gizzard.SSR.Keeper do
  @moduledoc false
  # Keeps the adapter's process running. A supervisor gives up after a few crashes, and in a release that ends the
  # application, and with it the VM. So the process is a temporary child of `Gizzard.SSR.Supervisor`, which never
  # restarts it, and this process starts it again, after a pause that grows, for as long as it takes.

  use GenServer

  alias Gizzard.SSR.Supervisor, as: Holder

  require Logger

  @first_pause 100
  @longest_pause 30_000

  @doc "The children of Gizzard's supervisor that run `adapter` with `opts`."
  @spec children(module, keyword) :: [Supervisor.child_spec() | {module, term}]
  def children(adapter, opts),
    do: [{DynamicSupervisor, name: Holder, strategy: :one_for_one}, {__MODULE__, {adapter, opts}}]

  @spec start_link({module, keyword}) :: GenServer.on_start()
  def start_link(adapter), do: GenServer.start_link(__MODULE__, adapter)

  @doc "The milliseconds to wait after this many failures in a row."
  @spec pause(non_neg_integer) :: pos_integer
  def pause(failures),
    do: min(@first_pause * Integer.pow(2, min(failures, 16)), @longest_pause)

  @impl GenServer
  def init({adapter, opts}) do
    {:ok, start(%{adapter: adapter, opts: opts, failures: 0, started_at: nil, logged: false})}
  end

  @impl GenServer
  def handle_info(:start, state), do: {:noreply, start(state)}

  # The process has logged its own end.
  def handle_info({:DOWN, _, :process, _, _}, state) do
    lasted = System.monotonic_time(:millisecond) - state.started_at
    {:noreply, start_later(if lasted > @longest_pause, do: %{state | failures: 0}, else: state)}
  end

  defp start(state) do
    case start_child(state) do
      {:ok, pid} ->
        Process.monitor(pid)
        %{state | started_at: System.monotonic_time(:millisecond), logged: false}

      :ignore ->
        state

      {:error, reason} ->
        if not state.logged, do: Logger.error(did_not_start(state.adapter, reason))
        start_later(%{state | logged: true})
    end
  end

  defp start_child(%{adapter: adapter, opts: opts}) do
    spec = Supervisor.child_spec(adapter.child_spec(opts), restart: :temporary)

    case DynamicSupervisor.start_child(Holder, spec) do
      {:ok, pid, _} -> {:ok, pid}
      # This process is the one that was restarted.
      {:error, {:already_started, pid}} -> {:ok, pid}
      answer -> answer
    end
  rescue
    error -> {:error, error}
  end

  defp start_later(state) do
    Process.send_after(self(), :start, pause(state.failures))
    %{state | failures: state.failures + 1}
  end

  defp did_not_start(adapter, reason) do
    "gizzard GZ611: the server renderer #{inspect(adapter)} did not start, so pages are sent without server " <>
      "rendering:\n\n#{explain(reason)}\n\nFix its options in config :gizzard, :ssr. Gizzard tries again after a " <>
      "growing pause, and logs this once."
  end

  defp explain({%{__exception__: true} = error, _stacktrace}), do: Exception.message(error)
  defp explain(%{__exception__: true} = error), do: Exception.message(error)
  defp explain(reason), do: Exception.format_exit(reason)
end
