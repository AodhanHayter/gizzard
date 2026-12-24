defmodule Gizzard.TestApp.SSRPlug do
  @moduledoc false
  # TEST SUPPORT ONLY. This is not `Gizzard.SSR`, the production plug of a later phase. It has no pool, time
  # budget, telemetry, adapter or failure policy, and it trusts that the test pages hold no `<solid-island` text
  # outside real elements. It is ported from the server-rendering spike, so that the browser suite can run the
  # hydration path of the runtime.
  #
  # `?csp=1` adds a Content-Security-Policy that blocks inline scripts, and so the hydration script.

  @behaviour Plug

  import Plug.Conn

  alias Gizzard.TestApp.SSRRenderer

  @root "<div data-root></div>"

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts) do
    conn = fetch_query_params(conn)

    conn =
      if conn.query_params["csp"],
        do: put_resp_header(conn, "content-security-policy", "script-src 'self'"),
        else: conn

    register_before_send(conn, &fill/1)
  end

  defp fill(conn) do
    body = IO.iodata_to_binary(conn.resp_body)

    hosts =
      body |> LazyHTML.from_document() |> LazyHTML.query("solid-island") |> LazyHTML.attributes()

    %{"script" => script, "islands" => islands} =
      SSRRenderer.render(
        for attributes <- hosts, attributes = Map.new(attributes) do
          %{id: attributes["id"], name: attributes["data-name"], attributes: attributes}
        end
      )

    [head | chunks] = String.split(body, "<solid-island")
    true = length(chunks) == length(hosts)

    # The hydration script goes inside the first filled host, before its root.
    {filled, _script} =
      Enum.map_reduce(Enum.zip(chunks, hosts), script, fn {chunk, attributes}, script ->
        case islands[Map.new(attributes)["id"]] do
          %{"ok" => true, "html" => html} ->
            [before, rest] = :binary.split(chunk, @root)

            {["<solid-island ssr", before, script, "<div data-root>", html, "</div>", rest], ""}

          %{"ok" => false} ->
            {["<solid-island", chunk], script}
        end
      end)

    %{conn | resp_body: [head, filled]} |> delete_resp_header("content-length")
  end
end

defmodule Gizzard.TestApp.SSRRenderer do
  @moduledoc false
  # TEST SUPPORT ONLY. One Node process that runs the test application's server bundle. A request and its reply
  # are one line of JSON each.

  use GenServer

  @runner Path.expand("ssr_runner.ts", __DIR__)
  @bundle Path.expand("../../tmp/test_app/server/server.mjs", __DIR__)

  def start_link(_opts), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  def render(batch), do: GenServer.call(__MODULE__, {:render, batch})

  @impl true
  # The process starts on first use, because `mix test` runs without a built bundle.
  def init(nil), do: {:ok, nil}

  @impl true
  def handle_call({:render, batch}, _from, port) do
    port = port || open()
    Port.command(port, [JSON.encode!(batch), "\n"])

    receive do
      {^port, {:data, {:eol, reply}}} -> {:reply, JSON.decode!(reply), port}
    after
      4_000 -> raise "the server bundle did not answer"
    end
  end

  defp open do
    Port.open({:spawn_executable, System.find_executable("node")}, [
      :binary,
      line: 1_000_000,
      args: [@runner, @bundle]
    ])
  end
end
