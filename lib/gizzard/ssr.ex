defmodule Gizzard.SSR do
  @moduledoc """
  A plug that renders the islands of a finished HTML response on the server.

      # last in the router pipeline of your pages
      plug Gizzard.SSR

      # config/prod.exs
      config :gizzard, :ssr, {Gizzard.SSR.Node, bundle: {:my_app, "priv/ssr/server.mjs"}}

  It needs `lazy_html` in `deps` without `only: :test`, which `mix phx.new` writes.

  It registers a callback that runs before the response is sent. The callback finds the islands in the page,
  renders them in one call to the adapter, and writes each island's HTML into its host. Every other byte of the
  page stays as it was. A LiveView's updates go over its socket and never pass through it.

  With a Content-Security-Policy, name the conn assign that holds the nonce for the inline scripts:

      plug Gizzard.SSR, nonce: :csp_nonce

  Another plug of yours sets that assign. Without it, pages are sent without server rendering and `GZ610` is logged.

  A response is left as it is when no adapter is configured, when it is not HTML, when it is chunked, sent with
  `send_file` or already compressed, and when no island in it asks for server rendering. `ssr: false` on the
  island or the call leaves one island to the browser. So do a `<noscript>` or `<template>` around it, except the
  template of a slot of an island that is rendered.

  A render never makes a page fail. An island that throws is left to the browser and the others are filled. When
  the adapter is down or over its time budget, the page is sent as it was. Each failure is logged.

  The `[:gizzard, :ssr]` telemetry span has the metadata `adapter`, `islands` (their names) and `count`, and when it
  stops also `errors`, a list of `%{island: name, code: code}`, and `error`, the code of what failed the whole page or
  `nil`. The codes are those of the log, which `docs/codes.md` lists.

  Gizzard's own messages and the metadata never hold a prop or anything else of the page but the names and the DOM
  ids of islands. **The error of a component that throws is logged as the component wrote it**, so
  `throw new Error(props.email)` puts the address in the log.

  A page that was filled has a weak `etag`: it means the same as the page without server rendering, and has other
  bytes.

  **HTML that you did not write must not hold `<solid-island>`.** The plug renders every island that it finds, so
  strip the tag from HTML that a user supplies.
  """

  @behaviour Plug

  import Plug.Conn

  alias Gizzard.SSR.Page

  require Logger

  # How often a fault that every page meets is logged.
  @log_every_ms 60_000

  @typep names :: [String.t()]

  @impl Plug
  @spec init(keyword) :: atom | nil
  def init(opts) do
    unless Code.ensure_loaded?(LazyHTML) do
      raise ArgumentError,
            "gizzard GZ612: plug Gizzard.SSR needs the lazy_html package, which this environment does not have. " <>
              "Expected {:lazy_html, \"~> 0.1\"} in deps, without only:. `mix phx.new` writes it with only: " <>
              ":test. Remove that, and run mix deps.get"
    end

    case opts do
      [] ->
        nil

      [nonce: key] when is_atom(key) ->
        key

      _ ->
        raise ArgumentError,
              "gizzard GZ607: plug Gizzard.SSR got options that it does not take. Expected no option or nonce:, " <>
                "the name of a conn assign. Write plug Gizzard.SSR, nonce: :csp_nonce"
    end
  end

  @impl Plug
  @spec call(Plug.Conn.t(), atom | nil) :: Plug.Conn.t()
  def call(conn, nonce_key), do: register_before_send(conn, &fill(&1, nonce_key))

  # Whatever goes wrong here, the response that the application made is still sent.
  defp fill(conn, nonce_key) do
    with {adapter, opts} <- adapter(),
         true <- html?(conn),
         body = IO.iodata_to_binary(conn.resp_body),
         %Page{} = page <- Page.parse(body),
         {:ok, nonce} <- nonce(conn, nonce_key),
         {:ok, filled} <- render(page, adapter, opts, nonce) do
      # A content-length set earlier describes the old body.
      %{conn | resp_body: filled} |> delete_resp_header("content-length") |> weaken_etag()
    else
      _ -> conn
    end
  catch
    kind, error ->
      crashed(kind, error, __STACKTRACE__)
      conn
  end

  # The application gave the tag to other bytes, and gives it to them again when a render fails.
  defp weaken_etag(conn) do
    case get_resp_header(conn, "etag") do
      [~s(") <> _ = strong] -> put_resp_header(conn, "etag", "W/" <> strong)
      _ -> conn
    end
  end

  defp adapter do
    case Application.get_env(:gizzard, :ssr) do
      nil -> nil
      {module, opts} when is_atom(module) and is_list(opts) -> {module, opts}
      module when is_atom(module) -> {module, []}
      _ -> log_now_and_then(:config, &misconfigured/0)
    end
  end

  defp html?(conn) do
    conn.resp_body != nil and get_resp_header(conn, "content-encoding") == [] and
      match?(["text/html" <> _ | _], get_resp_header(conn, "content-type"))
  end

  defp nonce(_conn, nil), do: {:ok, nil}

  # Without its nonce the browser would refuse the scripts, and render every island again.
  defp nonce(conn, key) do
    case conn.assigns[key] do
      nonce when is_binary(nonce) and nonce != "" -> {:ok, nonce}
      _ -> log_now_and_then(:nonce, fn -> no_nonce(key) end)
    end
  end

  defp render(page, adapter, opts, nonce) do
    {hosts, unsafe} = Page.wanted(page)
    Enum.each(unsafe, &Logger.warning(unsafe_id(&1.name)))

    case hosts do
      [] ->
        :none

      hosts ->
        names = Enum.map(hosts, & &1.name)
        metadata = %{adapter: adapter, islands: names, count: length(names)}

        :telemetry.span([:gizzard, :ssr], metadata, fn ->
          {answer, errors, error} = render_hosts(page, hosts, adapter, opts, nonce)
          {answer, Map.merge(metadata, %{errors: errors, error: error})}
        end)
    end
  end

  # `{answer, island_errors, page_error}`. Nothing is raised, because the telemetry span would report it with the
  # arguments of the function that raised, which can be the page.
  defp render_hosts(page, hosts, adapter, opts, nonce) do
    batch = Enum.map(hosts, &Page.input(page, &1))
    opts = Keyword.put(opts, :nonce, nonce)

    case ask(adapter, batch, opts) do
      {:ok, result} ->
        case check(result, hosts) do
          :ok ->
            put_in_page(page, hosts, result, nonce)

          {:error, problem} ->
            Logger.error(invalid_answer(adapter, problem))
            {:none, [], "GZ604"}
        end

      {:error, :timeout} ->
        Logger.warning(over_budget(Enum.map(hosts, & &1.name)))
        {:none, [], "GZ602"}

      {:error, reason} ->
        log_now_and_then({:down, adapter}, fn -> unavailable(adapter, reason) end)
        {:none, [], "GZ603"}
    end
  catch
    kind, error ->
      crashed(kind, error, __STACKTRACE__)
      {:none, [], "GZ609"}
  end

  # An exception's message can hold its arguments, which are the page's, so only its name and place are kept.
  defp ask(adapter, batch, opts) do
    case adapter.render(batch, opts) do
      {:ok, result} -> {:ok, result}
      {:error, reason} -> {:error, reason}
      _ -> {:ok, :not_a_result}
    end
  rescue
    error -> {:error, "it raised #{inspect(error.__struct__)} at #{place(__STACKTRACE__)}"}
  catch
    kind, _ -> {:error, "it left with a #{kind} at #{place(__STACKTRACE__)}"}
  end

  # The adapter's answer goes into the page, so its shape and its ids are checked first.
  defp check(%{script: "<script" <> _, preload: preload, islands: islands}, hosts)
       when is_list(preload) and is_map(islands) do
    asked = MapSet.new(hosts, & &1.id)

    cond do
      not Enum.all?(preload, &text?/1) ->
        {:error, "a preload entry that is not a string"}

      not Enum.all?(Map.keys(islands), &MapSet.member?(asked, &1)) ->
        {:error, "an island that it was not asked for"}

      not Enum.all?(Map.values(islands), &island_result?/1) ->
        {:error, "an island that is neither {:ok, html} nor {:error, message}"}

      true ->
        :ok
    end
  end

  defp check(_result, _hosts), do: {:error, "a result of another shape"}

  defp island_result?({:ok, html}), do: text?(html)
  defp island_result?({:error, message}), do: text?(message)
  defp island_result?(_), do: false

  defp text?(value), do: is_binary(value) and String.valid?(value)

  defp put_in_page(page, hosts, result, nonce) do
    {rendered, errors} =
      Enum.reduce(hosts, {%{}, []}, fn host, {rendered, errors} ->
        case Map.get(result.islands, host.id, {:error, "the renderer gave no answer for it"}) do
          {:ok, html} ->
            {Map.put(rendered, host.at, html), errors}

          {:error, message} ->
            Logger.warning(failed(host.name, host.id, message))
            {rendered, [%{island: host.name, code: "GZ601"} | errors]}
        end
      end)

    answer =
      if rendered == %{},
        do: :none,
        else: {:ok, Page.fill(page, rendered, [preloads(result.preload, nonce), result.script])}

    {answer, Enum.reverse(errors), nil}
  end

  defp preloads(urls, nonce) do
    nonce = if nonce, do: [~s( nonce="), Plug.HTML.html_escape(nonce), ?"], else: []

    for url <- urls,
        do: [~s(<link rel="modulepreload" href="), Plug.HTML.html_escape(url), ?", nonce, ?>]
  end

  # Returns `:none`, so that a `with` or a `case` can end with it.
  defp log_now_and_then(fault, message) do
    key = {__MODULE__, fault}
    now = System.monotonic_time(:millisecond)

    case :persistent_term.get(key, nil) do
      last when is_integer(last) and now - last < @log_every_ms ->
        :none

      _ ->
        :persistent_term.put(key, now)
        Logger.error(message.())
        :none
    end
  end

  defp crashed(kind, error, stacktrace) do
    what =
      if kind == :error,
        do: inspect(Exception.normalize(:error, error, stacktrace).__struct__),
        else: to_string(kind)

    Logger.error(
      "gizzard GZ609: Gizzard.SSR failed with #{what} at #{place(stacktrace)}, so the page was sent as it was. " <>
        "This is a fault of Gizzard or of the adapter: please report it with these lines."
    )
  end

  defp place([{module, function, arguments, location} | _]) do
    arity = if is_list(arguments), do: length(arguments), else: arguments

    Exception.format_stacktrace_entry({module, function, arity, location})
  end

  defp place([]), do: "an unknown place"

  @spec failed(String.t(), String.t(), String.t()) :: String.t()
  defp failed(name, id, message) do
    "gizzard GZ601: <.#{name} id=#{inspect(id)}> was not rendered on the server, so the browser renders it. The " <>
      "server build answered:\n\n#{message}\n\nFix that error. A component must not read window or document " <>
      "while it renders: read them in an effect or an event handler. If the component threw it, the text above is " <>
      "the component's own, with whatever it put there."
  end

  @spec over_budget(names) :: String.t()
  defp over_budget(names) do
    "gizzard GZ602: rendering the islands #{Enum.join(names, ", ")} took longer than the adapter's time budget, " <>
      "so the page was sent as it was and the browser renders them. Expected an answer within timeout:, which is " <>
      "1000 ms unless you set it. Find what is slow in these components, or give them more time: " <>
      "config :gizzard, :ssr, {Gizzard.SSR.Node, timeout: 2000, bundle: ...}. If they are fast, the page waited " <>
      "for a free Node process: raise pool_size:."
  end

  defp unavailable(adapter, reason) do
    reason = if is_binary(reason) or is_atom(reason), do: to_string(reason), else: "an error"

    "gizzard GZ603: the server renderer #{inspect(adapter)} is not available (#{reason}), so pages are sent " <>
      "without server rendering and the browser renders their islands. Expected it to answer. Make it run, or " <>
      "raise its pool_size: if it is busy, or turn server rendering off with config :gizzard, :ssr, nil. This is " <>
      "logged at most once a minute."
  end

  defp invalid_answer(adapter, problem) do
    "gizzard GZ604: #{inspect(adapter)}.render/2 answered with #{problem}, so the page was sent as it was. " <>
      "Expected {:ok, %{script: script, preload: [url], islands: %{id => {:ok, html} | {:error, message}}}} " <>
      "with no id that was not asked for. See Gizzard.SSR.Adapter."
  end

  defp misconfigured do
    "gizzard GZ607: config :gizzard, :ssr is not a module or {module, options}, so no page is rendered on the " <>
      "server. Write config :gizzard, :ssr, {Gizzard.SSR.Node, bundle: {:my_app, \"priv/ssr/server.mjs\"}}"
  end

  defp no_nonce(key) do
    "gizzard GZ610: plug Gizzard.SSR, nonce: #{inspect(key)} found no nonce in conn.assigns.#{key}, so pages " <>
      "are sent without server rendering. Expected a string there. Assign it in a plug that runs before the " <>
      "response is sent: assign(conn, #{inspect(key)}, nonce)"
  end

  defp unsafe_id(name) do
    "gizzard GZ606: an island <.#{name}> was not rendered on the server, so the browser renders it. Its DOM id " <>
      "holds a character that a hydration key cannot. Give it an id of the letters a to z and A to Z, digits, -, " <>
      "_, : and ., such as <.#{name} id=\"#{name}-1\">."
  end
end
