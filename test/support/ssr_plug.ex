defmodule Gizzard.TestApp.SSRPlug do
  @moduledoc false
  # TEST SUPPORT ONLY. This is not `Gizzard.SSR`, the production plug of a later phase. It has no pool, time
  # budget, telemetry, adapter or failure policy, and it trusts that the test pages hold no `<solid-island` text
  # outside real elements, and no template inside a template. It is ported from the server-rendering spike, so
  # that the browser suite can run the hydration path of the runtime.
  #
  # It renders the islands, with the rows of their streams, and fills the `<gz-slot>` elements of the result with
  # the content of the slots' templates, in which it fills the islands the same way. The templates of a slot must
  # not nest.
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

    # What is in a template is not found by a query of the document, so each is parsed on its own.
    inner =
      for [_, content] <- Regex.scan(~r/<template [^>]*>(.*?)<\/template>/s, body),
          input <- inputs(LazyHTML.from_fragment(content)),
          do: input

    %{"script" => script, "islands" => islands} =
      SSRRenderer.render(inputs(document) ++ inner)

    # The hydration script goes inside the first filled host, before its root.
    %{conn | resp_body: fill_hosts(body, body, islands, script)}
    |> delete_resp_header("content-length")
  end

  defp inputs(document) do
    for attributes <- document |> LazyHTML.query("solid-island") |> LazyHTML.attributes() do
      attributes = Map.new(attributes)

      %{
        id: attributes["id"],
        name: attributes["data-name"],
        attributes: attributes,
        rows: rows(document, attributes)
      }
    end
  end

  defp fill_hosts(html, body, islands, script) do
    # Templates are taken out while the hosts are filled: what is in one is not on the page yet.
    templates = @template |> Regex.scan(html) |> Enum.map(&hd/1)

    [head | chunks] =
      @template |> Regex.split(html) |> Enum.join("<template/>") |> String.split("<solid-island")

    {filled, _script} =
      Enum.map_reduce(chunks, script, fn chunk, script ->
        [_, id] = Regex.run(~r/\A[^>]*?\sid="([^"]*)"/s, chunk)

        case islands[id] do
          %{"ok" => true, "html" => rendered} ->
            [before, rest] = :binary.split(chunk, @root)
            names = Regex.scan(~r/data-s-(\w+)/, before, capture: :all_but_first)
            rendered = fill_slots(rendered, body, islands, id, List.flatten(names))

            {["<solid-island ssr", before, script, "<div data-root>", rendered, "</div>", rest],
             ""}

          %{"ok" => false} ->
            {["<solid-island", chunk], script}
        end
      end)

    [first | parts] = [head, filled] |> IO.iodata_to_binary() |> String.split("<template/>")
    IO.iodata_to_binary([first, Enum.zip_with(templates, parts, &[&1, &2])])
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
  defp fill_slots(html, body, islands, host, names) do
    Enum.reduce(names, html, fn name, html ->
      id = Gizzard.Island.part_id(host, name)
      template = ~r/<template id="#{Regex.escape(id)}"[^>]*>(.*?)<\/template>/s
      [_, content] = Regex.run(template, body)
      content = fill_hosts(content, body, islands, "")

      String.replace(html, ~r/<gz-slot [^>]*data-slot="#{name}"[^>]*>/, &(&1 <> content))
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
