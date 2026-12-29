defmodule Gizzard.SSR.ViteTest do
  # Against a real Vite development server on the test application, which compiles what it renders.
  use ExUnit.Case, async: false

  alias Gizzard.SSR.Vite
  alias Gizzard.TestApp

  @port 4749
  @url "http://localhost:#{@port}"

  setup_all do
    node = System.find_executable("node")

    server =
      Port.open({:spawn_executable, node}, [
        :binary,
        :exit_status,
        :stderr_to_stdout,
        args: [
          Path.join(TestApp.Compile.npm("vite"), "bin/vite.js"),
          "--config",
          "test/support/assets/vite.dev.config.ts",
          "--port",
          "#{@port}",
          "--strictPort"
        ]
      ])

    {:os_pid, os_pid} = Port.info(server, :os_pid)
    on_exit(fn -> System.cmd("kill", [to_string(os_pid)], stderr_to_stdout: true) end)
    ready(server, "")

    # Vite listens on either address of localhost.
    {:ok, _} = :inets.start(:httpc, profile: :vite_test)
    :ok = :httpc.set_options([ipfamily: :inet6fb4], :vite_test)
  end

  # Vite prints its address once it listens.
  defp ready(server, output) do
    if output =~ "#{@port}" do
      :ok
    else
      receive do
        {^server, {:data, data}} -> ready(server, output <> data)
        {^server, {:exit_status, status}} -> flunk("vite exited with #{status}:\n#{output}")
      after
        30_000 -> flunk("vite did not start:\n#{output}")
      end
    end
  end

  defp island(name, props) do
    declared = Enum.find(TestApp.Islands.__gizzard__(), &(&1.name == name))
    attributes = Map.new(props, fn {prop, value} -> {"data-p-#{prop}", JSON.encode!(value)} end)

    %{
      id: Atom.to_string(name),
      name: Atom.to_string(name),
      attributes: Map.put(attributes, "data-schema", Gizzard.Island.schema(declared)),
      rows: %{}
    }
  end

  defp counter, do: island(:counter, label: "from vite", count: 3)

  defp post(path, headers \\ [], type \\ ~c"application/json", method \\ :post) do
    url = String.to_charlist(@url <> path)
    body = JSON.encode!(%{islands: [], nonce: nil})
    request = if method == :get, do: {url, headers}, else: {url, headers, type, body}

    {:ok, {{_, status, _}, _, answer}} =
      :httpc.request(method, request, [], [body_format: :binary], :vite_test)

    {status, answer}
  end

  test "renders the application's components, with the nonce and nothing to preload" do
    assert {:ok, result} =
             Vite.render([counter()], url: @url, nonce: "n2", timeout: 30_000)

    assert {:ok, html} = result.islands["counter"]
    assert html =~ "from vite"
    assert result.script =~ ~s(nonce="n2")
    assert result.preload == []
  end

  test "runs on after a component left a promise that nobody catches" do
    forgets = island(:server_only, count: 1, fail: "forget", ms: 0)

    for islands <- [[forgets], [counter()]] do
      assert {:ok, result} = Vite.render(islands, url: @url, timeout: 30_000)
      assert [{:ok, _}] = Map.values(result.islands)
      # A process that ends for it does so right after it answered.
      Process.sleep(200)
    end

    assert {200, _} = post("/__gizzard/render")
  end

  test "answers only a POST of JSON from this machine, not from a page" do
    assert {200, _} = post("/__gizzard/render")
    assert {405, _} = post("/__gizzard/render", [], nil, :get)

    # Vite refuses other hosts itself. A name under `.localhost` is one that it lets through.
    assert {403, _} = post("/__gizzard/render", [{~c"host", ~c"evil.example:#{@port}"}])

    assert {403, "only this machine is answered, at localhost"} =
             post("/__gizzard/render", [{~c"host", ~c"other.localhost:#{@port}"}])

    assert {403, "a page in a browser is not answered"} =
             post("/__gizzard/render", [{~c"origin", ~c"https://evil.example"}])

    assert {415, _} = post("/__gizzard/render", [], ~c"text/plain")
    # Nothing but the one address is Gizzard's.
    assert {404, _} = post("/__gizzard/other")
  end

  test "says what is wrong with a request that it cannot render" do
    assert {:error, reason} = Vite.render(:not_a_list, url: @url)
    assert reason =~ "answered 500: Error: the request is not a render request"
  end

  test "says where it asked when no server answers" do
    assert Vite.render([], url: "http://localhost:1") ==
             {:error,
              "no Vite development server answers at http://localhost:1. Start it, or give its address as url:"}
  end
end
