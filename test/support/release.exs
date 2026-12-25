# A VM that runs Gizzard as a release does: its application is permanent, so the VM ends when the application does,
# and `PATH` holds `node` and nothing else, as in a slim container. `Gizzard.SSR.ReleaseTest` starts it.
#
#     elixir -pa ... release.exs SCENARIO BUNDLE DIRECTORY_WITH_NODE
[scenario, bundle, path] = System.argv()

# Whatever happens, this VM ends.
spawn(fn ->
  Process.sleep(40_000)
  System.halt(9)
end)

defmodule Release do
  def render(name, timeout) do
    batch = [%{id: "a", name: name, attributes: %{}, rows: %{}}]
    Gizzard.SSR.Node.render(batch, timeout: timeout)
  end

  # Renders once the pool can, and says whether it could within 10 seconds.
  def works?(tries \\ 200) do
    case render("say", 1_000) do
      {:ok, _} -> true
      _ when tries > 0 -> Process.sleep(50) && works?(tries - 1)
      _ -> false
    end
  end

  def pool(tries \\ 200) do
    case Process.whereis(Gizzard.SSR.Node) do
      nil when tries > 0 -> Process.sleep(50) && pool(tries - 1)
      pid -> pid
    end
  end
end

System.put_env("PATH", path)
Application.put_env(:phoenix, :json_library, JSON)

opts = if scenario == "no_bundle", do: [], else: [bundle: bundle, pool_size: 2]
Application.put_env(:gizzard, :ssr, {Gizzard.SSR.Node, opts})
{:ok, _} = Application.ensure_all_started(:gizzard, :permanent)

case scenario do
  "over_budget" ->
    true = Release.works?()

    for _ <- 1..6 do
      {:error, _} = Release.render("loop", 300)
      true = Release.works?()
    end

  "pool_crashes" ->
    true = Release.works?()

    # More often than a supervisor with its default intensity forgives.
    for _ <- 1..5 do
      pool = Release.pool()
      ref = Process.monitor(pool)
      Process.exit(pool, :kill)
      receive do: ({:DOWN, ^ref, _, _, _} -> :ok)
    end

    true = Release.works?()

  "vm_dies" ->
    true = Release.works?()
    spawn(fn -> Release.render("loop", 30_000) end)
    Process.sleep(300)
    IO.puts("up")
    # As a crash does: nothing is stopped first.
    :erlang.halt(0, flush: false)

  _broken_from_the_start ->
    Process.sleep(2_500)
    {:error, _} = Release.render("say", 300)
end

true = List.keymember?(Application.started_applications(), :gizzard, 0)
IO.puts("up")
System.stop(0)
Process.sleep(:infinity)
