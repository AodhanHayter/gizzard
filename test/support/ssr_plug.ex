defmodule Gizzard.TestApp.SSRPlug do
  @moduledoc false
  # TEST SUPPORT ONLY. This is not `Gizzard.SSR`, the production plug of a later phase. It has no pool, time
  # budget, telemetry, adapter or failure policy, and it trusts that the test pages hold no `<solid-island` text
  # outside real elements, and no template inside a template. It is ported from the server-rendering spike, so
  # that the browser suite can run the hydration path of the runtime.
  #
  # It renders the islands that are not in a template, with the rows of their streams, and fills the `<gz-slot>`
  # elements of the result with the content of the slots' templates. An island inside a slot stays for the
  # browser to render.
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

  @template ~r/<template [^>]*>.*?<\/template>/s

  defp fill(conn) do
    body = IO.iodata_to_binary(conn.resp_body)
    document = LazyHTML.from_document(body)

    hosts =
      document
      |> LazyHTML.query("solid-island")
      |> LazyHTML.attributes()
      |> Enum.map(&Map.new/1)

    %{"script" => script, "islands" => islands} =
      SSRRenderer.render(
        for attributes <- hosts do
          %{
            id: attributes["id"],
            name: attributes["data-name"],
            attributes: attributes,
            rows: rows(document, attributes)
          }
        end
      )

    # Templates are taken out while the hosts are filled: what is in one is not on the page yet.
    templates = @template |> Regex.scan(body) |> Enum.map(&hd/1)

    [head | chunks] =
      @template |> Regex.split(body) |> Enum.join("<template/>") |> String.split("<solid-island")

    true = length(chunks) == length(hosts)

    # The hydration script goes inside the first filled host, before its root.
    {filled, _script} =
      Enum.map_reduce(Enum.zip(chunks, hosts), script, fn {chunk, attributes}, script ->
        case islands[attributes["id"]] do
          %{"ok" => true, "html" => html} ->
            [before, rest] = :binary.split(chunk, @root)
            html = fill_slots(html, body, attributes)

            {["<solid-island ssr", before, script, "<div data-root>", html, "</div>", rest], ""}

          %{"ok" => false} ->
            {["<solid-island", chunk], script}
        end
      end)

    [first | parts] = [head, filled] |> IO.iodata_to_binary() |> String.split("<template/>")
    restored = [first, Enum.zip_with(templates, parts, &[&1, &2])]

    %{conn | resp_body: restored} |> delete_resp_header("content-length")
  end

  defp rows(document, attributes) do
    for {"data-r-" <> name, holder} <- attributes, into: %{} do
      rows =
        document
        |> LazyHTML.query("[id=#{inspect(holder)}] > [data-row]")
        |> LazyHTML.attributes()
        |> Enum.map(&Map.new/1)

      {name, Enum.map(rows, &%{id: &1["id"], row: &1["data-row"]})}
    end
  end

  # A slot's template holds the node that LiveView teleports into the host at the join.
  defp fill_slots(html, body, attributes) do
    Enum.reduce(attributes, html, fn
      {"data-s-" <> name, _}, html ->
        id = Gizzard.Island.part_id(attributes["id"], name)
        template = ~r/<template id="#{Regex.escape(id)}"[^>]*>(.*?)<\/template>/s
        [_, content] = Regex.run(template, body)

        String.replace(html, ~r/<gz-slot [^>]*data-slot="#{name}"[^>]*>/, &(&1 <> content))

      _attribute, html ->
        html
    end)
  end
end

defmodule Gizzard.TestApp.SSRRenderer do
  @moduledoc false
  # TEST SUPPORT ONLY. One Node process that runs the test application's server bundle. A request and its reply
  # are one line of JSON each.

  use GenServer

  @runner Path.expand("ssr_runner.ts", __DIR__)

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
      line: 16_000_000,
      args: [@runner, Gizzard.TestApp.bundle("server/server.mjs")]
    ])
  end
end
