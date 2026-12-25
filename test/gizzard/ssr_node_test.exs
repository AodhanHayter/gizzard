defmodule Gizzard.SSR.NodeTest do
  # Against real Node: the server bundle of the test application, and one that misbehaves on demand. The test
  # application's bundle is built by `npm run build && npm run build:test-app`, as `mix test.all` does first.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias Gizzard.TestApp

  @misbehaving Path.expand("../support/ssr_bundle.mjs", __DIR__)

  setup_all do
    bundle = TestApp.bundle("server/server.mjs")

    unless File.exists?(bundle) do
      flunk("#{bundle} does not exist. Run npm run build && npm run build:test-app first.")
    end

    %{bundle: bundle}
  end

  defp pool(opts) do
    name = :"pool_#{System.unique_integer([:positive])}"
    opts = Keyword.merge([name: name, pool_size: 1, bundle: @misbehaving], opts)
    start_supervised!({Gizzard.SSR.Node, opts}, id: name)
    Keyword.take(opts, [:name, :timeout])
  end

  defp render(pool, islands, opts \\ []),
    do: Gizzard.SSR.Node.render(islands, pool ++ opts)

  defp island(id, name, attributes \\ %{}),
    do: %{id: id, name: name, attributes: attributes, rows: %{}}

  # An island of the test application, with the attributes that its host would carry.
  defp real(id, name, props, rows \\ %{}) do
    declared = Enum.find(TestApp.Islands.__gizzard__(), &(Atom.to_string(&1.name) == name))
    schema = Gizzard.Island.schema(declared)

    attributes =
      Map.new(props, fn {prop, value} -> {"data-p-#{prop}", JSON.encode!(value)} end)

    %{id: id, name: name, attributes: Map.put(attributes, "data-schema", schema), rows: rows}
  end

  # The process that rendered the island `id`.
  defp os_pid({:ok, %{islands: islands}}, id) do
    {:ok, "<p>" <> rest} = Map.fetch!(islands, id)
    rest |> String.trim_trailing("</p>") |> String.to_integer()
  end

  defp alive?(os_pid),
    do: match?({_, 0}, System.cmd("kill", ["-0", to_string(os_pid)], stderr_to_stdout: true))

  # A killed process can take a moment to be reaped.
  defp gone?(os_pid, tries \\ 50) do
    cond do
      not alive?(os_pid) -> true
      tries == 0 -> false
      true -> Process.sleep(20) && gone?(os_pid, tries - 1)
    end
  end

  defp eventually(check, tries \\ 100) do
    case check.() do
      {:error, _} when tries > 0 ->
        Process.sleep(20)
        eventually(check, tries - 1)

      answer ->
        answer
    end
  end

  describe "with the application's server bundle" do
    test "renders islands, with the script, the nonce and the chunks to preload", %{
      bundle: bundle
    } do
      pool = pool(bundle: bundle, timeout: 5_000)

      rows = %{"lines" => [%{id: "lines-1", row: ~s({"id":"1","text":"From a row"})}]}

      assert {:ok, result} =
               render(
                 pool,
                 [
                   real("counter", "counter", %{label: "<b>", count: 7}),
                   real("feed", "feed", %{v: 0}, rows)
                   |> put_in([:attributes, "data-r-lines"], "gz:feed:lines")
                 ],
                 nonce: "n0"
               )

      assert {:ok, counter} = result.islands["counter"]
      assert counter =~ "&lt;b>"
      refute counter =~ "<b>"
      assert {:ok, feed} = result.islands["feed"]
      assert feed =~ "From a row"
      assert result.script =~ ~s(<script nonce="n0">window._$HY)
      assert Enum.any?(result.preload, &(&1 =~ ~r"\A/assets/Counter-[^/]+\.js\z"))
      assert Enum.any?(result.preload, &(&1 =~ ~r"\A/assets/Feed-[^/]+\.js\z"))
      refute "/assets/app.js" in result.preload
    end

    test "waits for async data, and gives its script the nonce", %{bundle: bundle} do
      pool = pool(bundle: bundle, timeout: 5_000)

      assert {:ok, result} =
               render(pool, [real("a", "fetched", %{label: "one", nested: false})], nonce: "n1")

      assert {:ok, html} = result.islands["a"]
      assert html =~ "data for one"
      assert html =~ ~s(<script nonce="n1">)
      refute html =~ "<script>"
    end

    test "names the source line of a component that throws, and renders the others", %{
      bundle: bundle
    } do
      pool = pool(bundle: bundle, timeout: 5_000)

      assert {:ok, result} =
               render(pool, [
                 real("boom", "boom_render", %{count: 0, fail_at: 0}),
                 real("good", "counter", %{label: "a", count: 1})
               ])

      assert {:error, error} = result.islands["boom"]
      assert error =~ "boom while rendering"
      assert error =~ ~r"test/support/assets/solid/BoomRender\.tsx:\d+:\d+"
      assert {:ok, _} = result.islands["good"]
    end

    test "refuses an island built from other declarations", %{bundle: bundle} do
      pool = pool(bundle: bundle, timeout: 5_000)
      island = put_in(real("c", "counter", %{}).attributes["data-schema"], "0")

      assert {:ok, %{islands: %{"c" => {:error, error}}}} = render(pool, [island])

      assert error =~
               ~r/\Agizzard GZ403: <\.counter id="c"> was not rendered on the server: the server bundle was built from other declarations \(server 0, bundle [0-9A-F]+\)\. Build the assets again\.\z/
    end

    test "keeps the data of concurrent renders apart", %{bundle: bundle} do
      for size <- [1, 4] do
        pool = pool(bundle: bundle, timeout: 10_000, pool_size: size)

        1..24
        |> Task.async_stream(
          fn n ->
            # Several islands of one batch read their data at once, in one process.
            batch = for i <- 1..3, do: real("i#{i}", "fetched", %{label: "r#{n}-#{i}"})
            {:ok, result} = render(pool, batch)
            {n, result.islands}
          end,
          max_concurrency: 24
        )
        |> Enum.each(fn {:ok, {n, islands}} ->
          for i <- 1..3 do
            {:ok, html} = islands["i#{i}"]

            assert Regex.scan(~r/data for [\w-]+/, html) |> Enum.uniq() == [
                     ["data for r#{n}-#{i}"]
                   ]
          end
        end)
      end
    end
  end

  describe "the pool" do
    test "kills a render over the time budget, and renders the next one in a new process" do
      pool = pool(timeout: 300)
      first = pool |> render([island("a", "say")]) |> os_pid("a")

      {time, answer} = :timer.tc(fn -> render(pool, [island("a", "loop")]) end, :millisecond)

      assert answer == {:error, :timeout}
      assert time in 290..900
      assert gone?(first)

      next = eventually(fn -> render(pool, [island("a", "say")]) end)
      assert os_pid(next, "a") != first
    end

    test "keeps a request that arrives while the only process is being replaced" do
      pool = pool(timeout: 5_000)
      first = pool |> render([island("a", "say")]) |> os_pid("a")
      server = Process.whereis(pool[:name])

      # Held, so that the pool finds the death of its process with the request already behind it.
      :sys.suspend(server)
      {_, 0} = System.cmd("kill", ["-9", to_string(first)])
      assert gone?(first)
      Process.sleep(50)
      waiting = Task.async(fn -> render(pool, [island("a", "say")]) end)
      Process.sleep(50)
      :sys.resume(server)

      assert {:ok, _} = Task.await(waiting)
    end

    test "starts a killed process again" do
      pool = pool([])
      first = pool |> render([island("a", "say")]) |> os_pid("a")

      {_, 0} = System.cmd("kill", ["-9", to_string(first)])
      assert gone?(first)

      next = eventually(fn -> render(pool, [island("a", "say")]) end)
      assert os_pid(next, "a") != first
    end

    test "answers the render whose process dies, and starts another" do
      pool = pool([])
      render(pool, [island("a", "say")])

      assert render(pool, [island("a", "crash")]) ==
               {:error, "the Node process exited with status 7"}

      assert {:ok, _} = eventually(fn -> render(pool, [island("a", "say")]) end)
    end

    test "queues a burst that is larger than the pool" do
      pool = pool(pool_size: 2, timeout: 10_000)

      pids =
        1..20
        |> Task.async_stream(
          fn n ->
            id = "i#{n}"
            pool |> render([island(id, "sleep", %{"data-p-ms" => "30"})]) |> os_pid(id)
          end,
          max_concurrency: 20
        )
        |> Enum.map(fn {:ok, pid} -> pid end)

      assert length(pids) == 20
      assert length(Enum.uniq(pids)) == 2
    end

    test "counts the wait for a free process against the time budget" do
      pool = pool(timeout: 1_000)
      render(pool, [island("a", "say")])
      batch = [island("a", "sleep", %{"data-p-ms" => "700"})]

      answers =
        [Task.async(fn -> render(pool, batch) end), Task.async(fn -> render(pool, batch) end)]
        |> Task.await_many()

      assert Enum.count(answers, &match?({:ok, _}, &1)) == 1
      assert Enum.count(answers, &(&1 == {:error, :timeout})) == 1
    end

    test "keeps what a component logs off the protocol" do
      pool = pool([])

      assert {:ok, _} = render(pool, [island("a", "log")])
      assert {:ok, _} = render(pool, [island("a", "log")])
    end

    @tag :tmp_dir
    test "reports a bundle that fails at boot once, and starts it again ever more slowly", %{
      tmp_dir: dir
    } do
      bundle = Path.join(dir, "broken.mjs")

      File.write!(bundle, """
      import { appendFileSync } from "node:fs";
      appendFileSync(`${import.meta.dirname}/boots`, "x");
      throw new Error("broken at boot");
      """)

      {{pool, answers}, log} =
        with_log(fn ->
          pool = pool(bundle: bundle)
          Process.sleep(1_500)
          {pool, [render(pool, [island("a", "say")]), render(pool, [island("a", "say")])]}
        end)

      assert Enum.all?(answers, &match?({:error, _}, &1))
      # After 0, 100, 300, 700 and 1500 ms, not as often as Node can start.
      assert byte_size(File.read!(Path.join(dir, "boots"))) in 2..5
      assert Process.alive?(Process.whereis(pool[:name]))

      assert [_] = Regex.scan(~r/GZ605/, log)

      assert log =~
               "gizzard GZ605: the server bundle #{inspect(bundle)} did not start in Node, so pages are sent " <>
                 "without server rendering. Node said:\n\nError: broken at boot\n"

      assert log =~
               "\n\nBuild the assets, which writes the bundle, and give its place as bundle:. Gizzard tries " <>
                 "again after a growing pause, and logs this once."
    end

    test "answers that it is not running when it is not" do
      assert Gizzard.SSR.Node.render([], name: :no_such_pool) ==
               {:error, "the pool is not running"}
    end

    test "GZ607: refuses to start without a bundle" do
      Process.flag(:trap_exit, true)

      {:error, {%ArgumentError{message: message}, _}} =
        with_log(fn -> Gizzard.SSR.Node.start_link(name: :unconfigured) end) |> elem(0)

      assert message ==
               "gizzard GZ607: Gizzard.SSR.Node got no bundle:. Expected the server bundle that vite build " <>
                 "writes, as a path or as {app, path}. Write config :gizzard, :ssr, {Gizzard.SSR.Node, " <>
                 "bundle: {:my_app, \"priv/ssr/server.mjs\"}}"
    end

    test "runs the server bundle where there is no node_modules, as in a release", %{
      bundle: bundle
    } do
      dir = Path.join(System.tmp_dir!(), "gizzard-release-#{System.unique_integer([:positive])}")
      File.mkdir_p!(dir)
      on_exit(fn -> File.rm_rf!(dir) end)
      alone = Path.join(dir, "server.mjs")
      File.cp!(bundle, alone)

      pool = pool(bundle: alone, timeout: 5_000)

      assert {:ok, %{islands: %{"c" => {:ok, html}}}} =
               render(pool, [real("c", "counter", %{label: "alone", count: 1})])

      assert html =~ "alone"
    end

    test "is started by Gizzard's application, from the configuration" do
      previous = Application.get_env(:gizzard, :ssr)

      on_exit(fn ->
        Application.put_env(:gizzard, :ssr, previous)

        capture_log(fn ->
          Application.stop(:gizzard)
          {:ok, _} = Application.ensure_all_started(:gizzard)
        end)
      end)

      capture_log(fn -> :ok = Application.stop(:gizzard) end)
      opts = [name: :configured, pool_size: 1, bundle: @misbehaving]
      Application.put_env(:gizzard, :ssr, {Gizzard.SSR.Node, opts})
      {:ok, _} = Application.ensure_all_started(:gizzard)

      assert {:ok, _} =
               eventually(fn ->
                 Gizzard.SSR.Node.render([island("a", "say")], name: :configured)
               end)
    end
  end
end
