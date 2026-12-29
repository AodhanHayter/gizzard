defmodule Gizzard.SSRTest.Renderer do
  @moduledoc false
  # An adapter that answers with the `reply:` function of its options, and tells the test what it was asked. The
  # plug calls it in the request's process, which here is the test's.
  @behaviour Gizzard.SSR.Adapter

  @impl true
  def child_spec(_opts), do: %{id: __MODULE__, start: {__MODULE__, :start_link, []}}

  @impl true
  def render(batch, opts) do
    send(self(), {:rendered, batch, opts})
    opts[:reply].(batch)
  end

  def answer(batch, islands \\ %{}) do
    filled = Map.new(batch, &{&1.id, {:ok, "<p>#{&1.name} #{&1.id}</p>"}})

    {:ok,
     %{
       script: "<script>hydration</script>",
       preload: ["/assets/a.js"],
       islands: Map.merge(filled, islands)
     }}
  end
end

defmodule Gizzard.SSRTest do
  # The application environment and the logger are shared.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog
  import Gizzard.TestApp.Islands
  import Phoenix.Component, only: [sigil_H: 2]
  import Phoenix.LiveViewTest, only: [render_component: 2]
  import Plug.Conn

  alias Gizzard.SSRTest.Renderer

  @links ~s(<link rel="modulepreload" href="/assets/a.js">)
  @script "<script>hydration</script>"

  setup do
    previous = Application.get_env(:gizzard, :ssr)
    on_exit(fn -> Application.put_env(:gizzard, :ssr, previous) end)

    for fault <- [{:down, Renderer}, :config, :nonce],
        do: :persistent_term.erase({Gizzard.SSR, fault})

    configure(&Renderer.answer/1)
  end

  defp configure(reply), do: Application.put_env(:gizzard, :ssr, {Renderer, reply: reply})

  # A response as it leaves the application.
  defp respond(body, prepare, plug_opts \\ []) do
    Plug.Test.conn(:get, "/")
    |> Gizzard.SSR.call(Gizzard.SSR.init(plug_opts))
    |> put_resp_content_type("text/html")
    |> prepare.()
    |> send_resp(200, body)
  end

  defp body(html, prepare \\ & &1, plug_opts \\ []),
    do: respond(html, prepare, plug_opts).resp_body

  defp host(id, attributes \\ "") do
    ~s(<solid-island id="#{id}" data-name="counter" data-p-count="1"#{attributes}><div data-root></div></solid-island>)
  end

  defp filled(id, extra) do
    ~s(<solid-island ssr id="#{id}" data-name="counter" data-p-count="1">#{extra}<div data-root><p>counter #{id}</p></div></solid-island>)
  end

  describe "a filled page" do
    test "keeps every byte around what is spliced in, the doctype included" do
      page = """
      <!DOCTYPE html>
      <HTML lang=en><head><meta charset='utf-8'><title>a &amp; b &lt; c</title></head>
      <body data-x="<p>">
      #{host("one")}
        <p>between &nbsp; é</p >
      <solid-island
        data-name="counter"   id='two' data-p-count="1" ><div data-root></div></solid-island>
      </body></HTML>
      """

      expected = """
      <!DOCTYPE html>
      <HTML lang=en><head><meta charset='utf-8'><title>a &amp; b &lt; c</title></head>
      <body data-x="<p>">
      #{filled("one", @links <> @script)}
        <p>between &nbsp; é</p >
      <solid-island ssr
        data-name="counter"   id='two' data-p-count="1" ><div data-root><p>counter two</p></div></solid-island>
      </body></HTML>
      """

      assert body(page) == expected
    end

    test "is asked of the adapter once, with each island's attributes and rows" do
      page = """
      <div id="gz:feed:lines" data-rows="lines" phx-update="stream" hidden><i id="lines-1" data-row="{&quot;id&quot;:&quot;1&quot;}"></i><i id="lines-2" data-row="{}"></i></div>
      <solid-island id="feed" class="wide" phx-hook="Gizzard" data-name="feed" data-schema="AB" data-p-v="0" data-e-go="go" data-r-lines="gz:feed:lines"><div data-root></div></solid-island>
      #{host("one")}
      """

      body(page)

      assert_received {:rendered, [feed, one], opts}
      refute_received {:rendered, _, _}

      assert feed == %{
               id: "feed",
               name: "feed",
               attributes: %{
                 "data-schema" => "AB",
                 "data-p-v" => "0",
                 "data-e-go" => "go",
                 "data-r-lines" => "gz:feed:lines"
               },
               rows: %{
                 "lines" => [
                   %{id: "lines-1", row: ~s({"id":"1"})},
                   %{id: "lines-2", row: "{}"}
                 ]
               }
             }

      assert %{id: "one", rows: %{}} = one
      assert opts[:nonce] == nil
    end

    test "has no content-length of the old body" do
      conn = respond(host("one"), &put_resp_header(&1, "content-length", "3"))

      assert get_resp_header(conn, "content-length") == []
      assert conn.resp_body =~ "counter one"
    end

    test "has a weak etag, because the page without server rendering has the same one" do
      etag = fn page, tag ->
        page |> respond(&put_resp_header(&1, "etag", tag)) |> get_resp_header("etag")
      end

      assert etag.(host("one"), ~s("v1")) == [~s(W/"v1")]
      assert etag.(host("one"), ~s(W/"v1")) == [~s(W/"v1")]
      # Every byte is the application's own here.
      assert etag.("<p>no islands</p>", ~s("v1")) == [~s("v1")]
    end

    test "carries the nonce on the preload links, and gives it to the adapter" do
      html =
        body(host("one"), &assign(&1, :csp_nonce, ~s(a"b)), nonce: :csp_nonce)

      assert html =~ ~s(<link rel="modulepreload" href="/assets/a.js" nonce="a&quot;b">)
      assert_received {:rendered, _, opts}
      assert opts[:nonce] == ~s(a"b)
    end

    test "gets the content of its slots, and the islands in them, from their templates" do
      page = render_component(&slotted/1, %{})

      configure(fn batch ->
        Renderer.answer(batch, %{
          "card" =>
            {:ok, ~s(<section><gz-slot _hk=card~1 data-slot="footer"></gz-slot></section>)}
        })
      end)

      html = body(page)

      assert_received {:rendered, [card, inner], _}
      assert {card.id, inner.id} == {"card", "inner"}

      [_, template] = Regex.run(~r/<template id="gz:card:footer"[^>]*>(.*?)<\/template>/s, html)
      [_, slot] = Regex.run(~r/data-slot="footer">(.*?)<\/gz-slot>/s, html)

      # The template is the page's own. The copy is the same, with the island in it filled.
      assert template =~ ~s(<div data-root></div>)
      assert slot =~ "<p>foot</p>"
      assert slot =~ "<div data-root><p>counter inner</p></div>"

      assert slot
             |> String.replace("<p>counter inner</p>", "")
             |> String.replace("<solid-island ssr", "<solid-island") == template

      assert [_] = Regex.scan(~r/<script>hydration/, html)
    end

    test "does not fill an island in the slot of an island that stays in the browser" do
      page = render_component(&slotted/1, %{})
      configure(&Renderer.answer(&1, %{"card" => {:error, "boom"}}))

      {html, _log} = with_log(fn -> body(page) end)

      assert html == page
    end

    test "fills the first of two hosts with one id" do
      html = body(host("one") <> host("one"))

      assert html == filled("one", @links <> @script) <> host("one")
      assert_received {:rendered, [_], _}
    end
  end

  defp slotted(assigns) do
    ~H"""
    <.card id="card" title="t">
      <:footer>
        <p>foot</p>
        <.counter id="inner" label="in" count={2} />
      </:footer>
    </.card>
    """
  end

  describe "the plug does nothing" do
    test "when no adapter is configured" do
      Application.put_env(:gizzard, :ssr, nil)

      assert body(host("one")) == host("one")
    end

    test "for a response that is not HTML, or is compressed" do
      assert body(host("one"), &put_resp_content_type(&1, "application/json")) == host("one")
      assert body(host("one"), &put_resp_header(&1, "content-encoding", "gzip")) == host("one")
      assert body(host("one")) =~ "counter one"
    end

    test "for a chunked response or a sent file, which have no body" do
      prepared =
        Plug.Test.conn(:get, "/")
        |> Gizzard.SSR.call(nil)
        |> put_resp_content_type("text/html")

      log =
        capture_log(fn ->
          assert send_chunked(prepared, 200).state == :chunked
          assert send_file(prepared, 200, __ENV__.file).state == :file
        end)

      assert log == ""
      refute_received {:rendered, _, _}
    end

    test "for a page without an island that asks for it" do
      for page <- [
            "<p>no islands</p>",
            "<solid-islands id=a data-name=a><div data-root></div></solid-islands>",
            render_component(&counter/1, label: "a", count: 1, ssr: false),
            # No island of Gizzard's: no id, a name that is none, or no empty root.
            ~s(<solid-island data-name="a"><div data-root></div></solid-island>),
            ~s(<solid-island id="a" data-name="A B"><div data-root></div></solid-island>),
            ~s(<solid-island id="a" data-name="a"><div data-root>x</div></solid-island>),
            ~s(<solid-island id="a" data-name="a"></solid-island>),
            # No space before `class`, so where the value ends has to be read as a browser does.
            ~s(<solid-island id="a" data-name="a" data-p-x="z ><div data-root></div>"class="q"><div data-root></div></solid-island>)
          ] do
        assert body(page) == page
        refute_received {:rendered, _, _}
      end
    end

    for {place, page} <- [
          comment: "<!-- {host} -->",
          script: "<script>const x = '{host}';</script>",
          template: "<template>{host}</template>",
          "portal template":
            ~s(<template id="p" data-phx-portal="#x"><div>{host}</div></template>),
          noscript: "<body><noscript>{host}</noscript></body>",
          "noscript in the head": "<head><NOSCRIPT >{host}</NOSCRIPT></head>",
          "noscript that leaves an element open":
            "<body><noscript><template><p>{host}</noscript></body>",
          "attribute value": "<div title='{host}'></div>",
          textarea: "<textarea>{host}</textarea>",
          style: "<style>{host}</style>"
        ] do
      test "for what looks like an island in a #{place}" do
        page = String.replace(unquote(page), "{host}", host("one"))

        assert body(page) == page
        refute_received {:rendered, _, _}
      end

      test "there, while it fills the island after the #{place}" do
        page = String.replace(unquote(page), "{host}", host("one"))

        assert body(page <> host("two")) == page <> filled("two", @links <> @script)
      end
    end

    test "but HTML that the application prints raw is an island like any other" do
      assert body("<div>#{host("raw")}</div>") =~ "counter raw"
    end
  end

  describe "a failure" do
    test "of one island leaves it to the browser and fills the others" do
      configure(&Renderer.answer(&1, %{"two" => {:error, "Error: boom\n    at Two.tsx:3:1"}}))

      {html, log} = with_log(fn -> body(host("one") <> host("two")) end)

      assert html == filled("one", @links <> @script) <> host("two")

      assert log =~
               "gizzard GZ601: <.counter id=\"two\"> was not rendered on the server, so the browser renders it. " <>
                 "The server build answered:\n\nError: boom\n    at Two.tsx:3:1\n\nFix that error. A component " <>
                 "must not read window or document while it renders: read them in an effect or an event handler. " <>
                 "If the component threw it, the text above is the component's own, with whatever it put there."
    end

    test "that the adapter leaves out is a failure of that island" do
      configure(fn batch ->
        {:ok, answer} = Renderer.answer(batch)
        {:ok, update_in(answer.islands, &Map.delete(&1, "two"))}
      end)

      {html, log} = with_log(fn -> body(host("one") <> host("two")) end)

      assert html == filled("one", @links <> @script) <> host("two")
      assert log =~ "the renderer gave no answer for it"
    end

    test "of every island sends the page as it was, without a script" do
      configure(&Renderer.answer(&1, %{"one" => {:error, "boom"}}))

      {html, _log} = with_log(fn -> body(host("one")) end)

      assert html == host("one")
    end

    test "over the time budget sends the page as it was" do
      configure(fn _ -> {:error, :timeout} end)

      {html, log} = with_log(fn -> body(host("one") <> host("two")) end)

      assert html == host("one") <> host("two")

      assert log =~
               "gizzard GZ602: rendering the islands counter, counter took longer than the adapter's time " <>
                 "budget, so the page was sent as it was and the browser renders them. Expected an answer within " <>
                 "timeout:, which is 1000 ms unless you set it. Find what is slow in these components, or give " <>
                 "them more time: config :gizzard, :ssr, {Gizzard.SSR.Node, timeout: 2000, bundle: ...}. If they " <>
                 "are fast, the page waited for a free Node process: raise pool_size:."
    end

    test "of an adapter that is down is logged once a minute" do
      configure(fn _ -> {:error, "no process"} end)

      {html, log} = with_log(fn -> body(host("one")) end)

      assert html == host("one")

      assert log =~
               "gizzard GZ603: the server renderer Gizzard.SSRTest.Renderer is not available (no process), so " <>
                 "pages are sent without server rendering and the browser renders their islands. Expected it to " <>
                 "answer. Make it run, or raise its pool_size: if it is busy, or turn server rendering off with " <>
                 "config :gizzard, :ssr, nil. This is logged at most once a minute."

      assert capture_log(fn -> assert body(host("one")) == host("one") end) == ""
    end

    test "of an adapter that raises or exits never reaches the request, and prints no argument" do
      for {reply, what} <- [
            {fn [%{attributes: %{"data-p-count" => nil}}] -> :no end,
             "it raised FunctionClauseError"},
            {fn _ -> exit({:secret, "SECRET"}) end, "it left with a exit"},
            {fn _ -> throw("SECRET") end, "it left with a throw"}
          ] do
        :persistent_term.erase({Gizzard.SSR, {:down, Renderer}})
        configure(reply)

        {html, log} = with_log(fn -> body(host("one", ~s( data-p-s="SECRET"))) end)

        assert html == host("one", ~s( data-p-s="SECRET"))
        assert log =~ "gizzard GZ603"
        assert log =~ what
        refute log =~ "SECRET"
      end
    end

    test "of an adapter that answers wrongly sends the page as it was" do
      answer = fn changes ->
        fn batch ->
          {:ok, result} = Renderer.answer(batch)
          {:ok, Map.merge(result, changes)}
        end
      end

      for {reply, problem} <- [
            {fn _ -> :ok end, "a result of another shape"},
            {fn _ -> {:ok, %{}} end, "a result of another shape"},
            {answer.(%{script: "<p>"}), "a result of another shape"},
            {answer.(%{preload: [1]}), "a preload entry that is not a string"},
            {answer.(%{islands: %{"other" => {:ok, "x"}}}),
             "an island that it was not asked for"},
            {answer.(%{islands: %{"one" => {:ok, <<255>>}}}),
             "an island that is neither {:ok, html} nor {:error, message}"},
            {answer.(%{islands: %{"one" => "<p>"}}),
             "an island that is neither {:ok, html} nor {:error, message}"}
          ] do
        configure(reply)

        {html, log} = with_log(fn -> body(host("one")) end)

        assert html == host("one")

        assert log =~
                 "gizzard GZ604: Gizzard.SSRTest.Renderer.render/2 answered with #{problem}, so the page was " <>
                   "sent as it was. Expected {:ok, %{script: script, preload: [url], islands: %{id => " <>
                   "{:ok, html} | {:error, message}}}} with no id that was not asked for. See " <>
                   "Gizzard.SSR.Adapter."
      end
    end

    test "inside the plug never reaches the request" do
      # An improper list passes the check of its type, and then cannot be walked.
      configure(fn batch ->
        {:ok, answer} = Renderer.answer(batch)
        {:ok, %{answer | preload: ["/a.js" | "/b.js"]}}
      end)

      {html, log} = with_log(fn -> body(host("one")) end)

      assert html == host("one")
      assert log =~ "gizzard GZ609: Gizzard.SSR failed with FunctionClauseError at "

      assert log =~
               ", so the page was sent as it was. This is a fault of Gizzard or of the adapter: please report " <>
                 "it with these lines."
    end

    test "of the configuration is logged once, and sends the page as it was" do
      Application.put_env(:gizzard, :ssr, "Gizzard.SSR.Node")

      {html, log} = with_log(fn -> body(host("one")) end)

      assert html == host("one")

      assert log =~
               "gizzard GZ607: config :gizzard, :ssr is not a module or {module, options}, so no page is " <>
                 "rendered on the server. Write config :gizzard, :ssr, {Gizzard.SSR.Node, bundle: " <>
                 "{:my_app, \"priv/ssr/server.mjs\"}}"
    end

    test "to find the nonce sends the page as it was" do
      {html, log} = with_log(fn -> body(host("one"), & &1, nonce: :csp_nonce) end)

      assert html == host("one")
      refute_received {:rendered, _, _}

      assert log =~
               "gizzard GZ610: plug Gizzard.SSR, nonce: :csp_nonce found no nonce in conn.assigns.csp_nonce, " <>
                 "so pages are sent without server rendering. Expected a string there. Assign it in a plug that " <>
                 "runs before the response is sent: assign(conn, :csp_nonce, nonce)"
    end

    test "of an id that cannot be a render id leaves that island to the browser" do
      allowed = Enum.concat([?a..?z, ?A..?Z, ?0..?9, ~c"-_:."])

      # Every other character of ASCII and Latin-1, control characters included, and some beyond them.
      for character <- Enum.concat(0..255, [0x2028, 0x202E, 0xFEFF, 0x1F600]) -- allowed do
        # As a reference, which can write any character in an attribute.
        id = "a&##{character};b"
        page = host(id) <> host("two")

        {html, log} = with_log(fn -> body(page) end)

        assert html == host(id) <> filled("two", @links <> @script)
        assert_received {:rendered, [%{id: "two"}], _}

        assert log =~
                 "gizzard GZ606: an island <.counter> was not rendered on the server, so the browser renders " <>
                   "it. Its DOM id holds a character that a hydration key cannot. Give it an id of the letters " <>
                   "a to z and A to Z, digits, -, _, : and ., such as <.counter id=\"counter-1\">."
      end
    end

    test "does not concern an id of the characters that a render id can hold" do
      id = List.to_string(Enum.concat([?a..?z, ?A..?Z, ?0..?9, ~c"-_:."]))

      assert body(host(id)) == filled(id, @links <> @script)
      assert body(host("9")) == filled("9", @links <> @script)
    end

    test "is reported in the telemetry span" do
      listen()
      configure(&Renderer.answer(&1, %{"two" => {:error, "bad SECRET"}}))

      with_log(fn -> body(host("one") <> host("two")) end)

      assert_received {:start, %{islands: ["counter", "counter"], count: 2, adapter: Renderer}}
      assert_received {:stop, stop}
      assert %{errors: [%{island: "counter", code: "GZ601"} = error], error: nil} = stop
      assert Map.keys(error) == [:code, :island]

      for {reply, code} <- [
            {fn _ -> {:error, :timeout} end, "GZ602"},
            {fn _ -> {:error, "SECRET"} end, "GZ603"},
            {fn _ -> raise "SECRET" end, "GZ603"},
            {fn _ -> {:ok, "SECRET"} end, "GZ604"}
          ] do
        configure(reply)
        with_log(fn -> body(host("one")) end)

        assert_received {:stop, %{errors: [], error: ^code} = stop}
        refute inspect(stop) =~ "SECRET"
      end
    end

    test "inside the plug is reported there too, without the page" do
      listen()

      configure(fn batch ->
        {:ok, answer} = Renderer.answer(batch)
        {:ok, %{answer | preload: ["/a.js" | "SECRET"]}}
      end)

      {html, log} = with_log(fn -> body(host("one")) end)

      assert html == host("one")
      assert [_] = Regex.scan(~r/GZ609/, log)
      refute log =~ "SECRET"
      refute_received {:exception, _}
      assert_received {:stop, %{errors: [], error: "GZ609"} = stop}
      refute inspect(stop) =~ "SECRET"
    end
  end

  # Sends the telemetry of the plug to the test.
  defp listen do
    test = self()

    :telemetry.attach_many(
      __MODULE__,
      for(event <- [:start, :stop, :exception], do: [:gizzard, :ssr, event]),
      fn event, _, metadata, _ -> send(test, {List.last(event), metadata}) end,
      nil
    )

    on_exit(fn -> :telemetry.detach(__MODULE__) end)
  end

  # `lazy_html` is optional, as in LiveView, because `mix phx.new` asks for it in tests only. A VM without it stands
  # for that application's development and production.
  test "GZ612: the plug says that it needs lazy_html" do
    paths =
      Mix.Project.build_path()
      |> Path.join("lib/*/ebin")
      |> Path.wildcard()
      |> Enum.reject(&(&1 =~ "/lazy_html/"))
      |> Enum.flat_map(&["-pa", &1])

    {output, status} =
      System.cmd("elixir", paths ++ ["-e", "Gizzard.SSR.init([])"], stderr_to_stdout: true)

    assert status != 0

    assert output =~
             "gizzard GZ612: plug Gizzard.SSR needs the lazy_html package, which this environment does not have. " <>
               "Expected {:lazy_html, \"~> 0.1\"} in deps, without only:. `mix phx.new` writes it with only: " <>
               ":test. Remove that, and run mix deps.get"
  end

  test "GZ607: the plug takes nonce: and nothing else" do
    assert Gizzard.SSR.init(nonce: :csp_nonce) == :csp_nonce
    assert Gizzard.SSR.init([]) == nil

    assert_raise ArgumentError,
                 "gizzard GZ607: plug Gizzard.SSR got options that it does not take. Expected no option or " <>
                   "nonce:, the name of a conn assign. Write plug Gizzard.SSR, nonce: :csp_nonce",
                 fn -> Gizzard.SSR.init(Enum.to_list(%{nonce: "csp_nonce"})) end
  end
end
