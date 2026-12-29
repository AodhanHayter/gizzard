defmodule Gizzard.SSR.ServerBuildTest do
  # The library's server build and its runner, in real Node, with components that misbehave. `npm run build` writes
  # both, as `mix test.all` does first.
  use ExUnit.Case, async: true

  @bundle Path.expand("../support/ssr_components.mjs", __DIR__)

  setup do
    name = :"pool_#{System.unique_integer([:positive])}"
    start_supervised!({Gizzard.SSR.Node, name: name, pool_size: 1, bundle: @bundle})
    %{pool: name}
  end

  defp render(pool, islands, opts \\ []) do
    {:ok, %{islands: islands}} =
      Gizzard.SSR.Node.render(islands, [name: pool, timeout: 10_000] ++ opts)

    islands
  end

  defp island(name, attributes \\ %{}) do
    attributes = Map.merge(%{"data-schema" => "S", "data-e-load" => "load"}, attributes)
    %{id: name, name: name, attributes: attributes, rows: %{}}
  end

  describe "an event called while the server renders" do
    for name <- ["reads_event", "reads_push", "reads_push_to"] do
      test "rejects at once, and only its island fails: #{name}", %{pool: pool} do
        name = unquote(name)
        # Well under the budget, so a promise that never settles is an error here.
        islands = render(pool, [island(name), island("good")], timeout: 3_000)

        assert {:ok, "good " <> _} = islands["good"]
        assert {:error, error} = islands[name]

        assert error =~
                 "gizzard GZ409: the event \"load\" was sent while the server rendered the island. There is no " <>
                   "LiveView then, so nothing can answer. Send it from an effect or an event handler, and pass " <>
                   "what the first render needs as a prop."
      end
    end

    test "does not fail an island that ignores the reply", %{pool: pool} do
      assert %{"sends_event" => {:ok, "sent"}} = render(pool, [island("sends_event")])
    end
  end

  describe "a render that Solid gives up" do
    for name <- ["gives_function", "gives_instance", "gives_symbol", "gives_module"] do
      test "is a failed island, not an empty one: #{name}", %{pool: pool} do
        name = unquote(name)
        islands = render(pool, [island(name), island("good")])

        assert {:ok, "good " <> _} = islands["good"]
        assert {:error, error} = islands[name]

        assert error =~
                 "Solid gave up this render: data that the component read cannot be sent to the browser"

        assert error =~ "SerovalUnsupportedTypeError"
      end
    end

    test "is not an error that the component handles", %{pool: pool} do
      assert %{"handles_error" => {:ok, _}} = render(pool, [island("handles_error")])
    end
  end

  test "a component that throws on import is imported once", %{pool: pool} do
    assert %{"throws_on_import" => {:error, error}} = render(pool, [island("throws_on_import")])
    assert error =~ "import 1"
  end

  test "a prop that is not JSON is named, and its text is not printed", %{pool: pool} do
    for attribute <- ["data-p-email", "data-r-lines"] do
      broken = %{
        island("good", %{attribute => "SECRET@example.com"})
        | rows: %{"lines" => [%{id: "l", row: "SECRET"}]}
      }

      assert %{"good" => {:error, error}} = render(pool, [broken])

      assert error ==
               "gizzard GZ406: <.good id=\"good\"> was not rendered on the server: #{attribute} is not JSON"
    end
  end

  describe "what a component leaves behind" do
    for name <- ["forgets_fetch", "forgets_late", "throws_later"] do
      test "does not end the process or fail the next request: #{name}", %{pool: pool} do
        name = unquote(name)
        assert %{^name => {:ok, "forgot " <> pid}} = render(pool, [island(name)])

        # Still rendering when the fault of the first one arrives.
        assert %{"slow" => {:ok, slow}} = render(pool, [island("slow")])
        assert slow =~ pid
        assert %{"good" => {:ok, good}} = render(pool, [island("good")])
        assert good == "good " <> pid
      end
    end

    @tag :tmp_dir
    test "is reported with the island that it came from", %{tmp_dir: dir} do
      stderr = Path.join(dir, "stderr")
      runner = Application.app_dir(:gizzard, "priv/static/runner.js")

      port =
        Port.open({:spawn_executable, "/bin/sh"}, [
          :binary,
          packet: 4,
          args: ["-c", ~s(exec node "$1" "$2" 2>"$3"), "sh", runner, @bundle, stderr]
        ])

      assert_receive {^port, {:data, ~s({"ready":true})}}, 10_000

      batch = for name <- ["forgets_late", "throws_later", "good"], do: island(name)
      Port.command(port, JSON.encode!(%{islands: batch, nonce: nil}))
      assert_receive {^port, {:data, _}}, 10_000
      # Another request's render is running by then.
      Port.command(port, JSON.encode!(%{islands: [island("slow")], nonce: nil}))
      assert_receive {^port, {:data, _}}, 10_000
      Port.close(port)

      written = File.read!(stderr)

      for {name, error} <- [{"forgets_late", "late"}, {"throws_later", "from a timer"}] do
        assert written =~
                 "gizzard GZ405: <.#{name} id=\"#{name}\"> left work on the server that failed after nothing " <>
                   "waited for it. No page is affected. Catch the error, or start the work in an effect. The " <>
                   "error is your component's own:\nError: #{error}\n"
      end
    end
  end
end
