defmodule Gizzard.Doctor.ServerRendering do
  @moduledoc false
  # The plug, the adapter and one island rendered through it, with sample values for its props. With server
  # rendering off, one line says so.

  alias Gizzard.Doctor.Check
  alias Gizzard.Doctor.Project
  alias Gizzard.Island

  # One island that renders proves the way there. A component may fail on sample values that no real page sends.
  @tries 3
  # How often to ask again while the pool starts its Node processes.
  @waits 100

  @spec checks(atom(), [Island.t()]) :: [Check.t()]
  def checks(app, islands) do
    routers = routers(app)

    plugged =
      Enum.find(routers, fn {_, source} -> source =~ ~r/^\s*plug[\s(]+Gizzard\.SSR\b/m end)

    adapter = adapter()

    cond do
      plugged == nil and adapter == nil ->
        [
          Check.ok(
            "GZ817",
            "server rendering is off: no plug Gizzard.SSR and no config :gizzard, :ssr"
          )
        ]

      plugged == nil ->
        [
          Check.fail(
            "GZ817",
            "config :gizzard, :ssr names an adapter, and no router has plug Gizzard.SSR",
            "Add plug Gizzard.SSR to the :browser pipeline of your router."
          )
        ]

      true ->
        {path, source} = plugged

        [
          Check.ok("GZ817", "the router has plug Gizzard.SSR", read: path),
          lazy_html()
        ] ++ csp(path, source) ++ [render(adapter, islands)]
    end
  end

  # The application's routers, each with the source that it was compiled from.
  defp routers(app) do
    for router <- Project.modules(app, :__routes__),
        path = Path.relative_to_cwd(to_string(router.module_info(:compile)[:source])),
        File.regular?(path),
        do: {path, File.read!(path)}
  end

  defp adapter do
    case Application.get_env(:gizzard, :ssr) do
      nil -> nil
      {module, options} -> {module, options}
      module -> {module, []}
    end
  end

  defp lazy_html do
    restricted? =
      Enum.any?(Mix.Project.config()[:deps], fn
        {:lazy_html, _, options} -> options[:only] != nil
        {:lazy_html, options} when is_list(options) -> options[:only] != nil
        _ -> false
      end)

    declared? = Enum.any?(Mix.Project.config()[:deps], &(elem(&1, 0) == :lazy_html))

    Check.that(
      declared? and not restricted?,
      "GZ818",
      {"lazy_html is a dependency in every environment",
       "lazy_html is not a dependency in every environment, so a release cannot render on the server",
       ~s|Write {:lazy_html, "~> 0.1"} in deps, without only:, and run mix deps.get.|},
      file: "mix.exs",
      line: Check.line(File.read!("mix.exs"), ~r/:lazy_html/),
      read: "mix.exs"
    )
  end

  defp csp(path, source) do
    case Regex.run(~r/^\s*plug[\s(]+Gizzard\.SSR\s*,\s*nonce:\s*:(\w+)/m, source) do
      [_, key] ->
        layouts = Path.wildcard("lib/**/root.html.heex")

        [
          Check.that(
            Enum.any?(layouts, &(File.read!(&1) =~ ~s|property="csp-nonce"|)),
            "GZ819",
            {"the root layout has the csp-nonce meta tag",
             "plug Gizzard.SSR has a nonce, and no root layout has the csp-nonce meta tag that Vite reads",
             ~s|Add <meta property="csp-nonce" nonce={@conn.assigns[:#{key}]} /> to root.html.heex.|},
            file: List.first(layouts) || path,
            read: List.first(layouts) || path
          )
        ]

      nil ->
        []
    end
  end

  defp render(nil, _islands) do
    Check.skip(
      "GZ820",
      "no server rendering adapter is configured in the #{Mix.env()} environment",
      "Run MIX_ENV=prod mix gizzard.doctor to check the one of production."
    )
  end

  defp render({adapter, options}, islands) do
    with :ok <- bundle(options[:bundle]),
         {:ok, _} <- Application.ensure_all_started(:gizzard),
         [_ | _] = candidates <- candidates(islands) do
      try_each(adapter, options, candidates, nil)
    else
      [] ->
        Check.skip(
          "GZ820",
          "server rendering was not run: the doctor has no sample values for the props of any island",
          "Open a page with an island and look for GZ6 codes in the log."
        )

      {:error, %Check{} = check} ->
        check

      {:error, reason} ->
        Check.fail(
          "GZ820",
          "Gizzard did not start: #{inspect(reason)}",
          "Fix config :gizzard, :ssr."
        )
    end
  end

  defp bundle({app, path}) do
    file = Application.app_dir(app, path)

    if File.regular?(file) do
      :ok
    else
      {:error,
       Check.fail(
         "GZ820",
         "the server bundle #{path} is not built",
         "Run vite build, such as with mix assets.deploy, before mix release.",
         file: path
       )}
    end
  end

  defp bundle(_), do: :ok

  defp try_each(_adapter, _options, [], failure), do: failure

  defp try_each(adapter, options, [island | rest], failure) do
    case ask(adapter, [input(island)], Keyword.put(options, :nonce, nil), @waits) do
      {:ok, %{islands: %{"gizzard-doctor" => {:ok, _}}}} ->
        Check.ok(
          "GZ820",
          "<.#{island.name}> renders on the server through #{inspect(adapter)}, with sample values"
        )

      {:ok, %{islands: %{"gizzard-doctor" => {:error, error}}}} ->
        try_each(adapter, options, rest, failure || failed(adapter, island, error))

      {:error, reason} ->
        unavailable(adapter, reason)

      other ->
        failed(adapter, island, "it answered #{inspect(other, limit: 3)}")
    end
  end

  defp ask(adapter, batch, options, waits) do
    case adapter.render(batch, options) do
      {:error, "no Node process is running"} when waits > 0 ->
        Process.sleep(50)
        ask(adapter, batch, options, waits - 1)

      answer ->
        answer
    end
  end

  defp failed(adapter, island, error) do
    [first | _] = String.split(to_string(error), "\n")

    Check.fail(
      "GZ820",
      "<.#{island.name}> does not render on the server through #{inspect(adapter)}: #{first}",
      "Do not read the browser while the component renders, or give it solid #{inspect(island.name)}, ssr: false.",
      file: island.component
    )
  end

  # The development server is not the application's, so without it nothing is wrong, and nothing is proved.
  defp unavailable(_adapter, "no Vite development server answers" <> rest) do
    Check.skip(
      "GZ820",
      "server rendering was not run: no Vite development server answers#{hd(String.split(rest, ". Start"))}",
      "Start mix phx.server, and run mix gizzard.doctor again."
    )
  end

  defp unavailable(adapter, reason) do
    [first | _] = String.split(to_string(reason), "\n")

    Check.fail(
      "GZ820",
      "#{inspect(adapter)} does not render: #{first}",
      "Look for GZ605 or GZ611 in the log of the application, and fix what it says."
    )
  end

  # The islands with the fewest props first.
  defp candidates(islands) do
    islands
    |> Enum.filter(fn island ->
      island.ssr and Enum.all?(island.props, &(attribute(&1) != :error))
    end)
    |> Enum.sort_by(&length(&1.props))
    |> Enum.take(@tries)
  end

  # What a page would send to the server render: the host's attributes and the rows of its streams.
  defp input(island) do
    attributes =
      Map.new(island.events, &{"data-e-#{&1.name}", "gizzard-doctor"})
      |> Map.merge(Map.new(island.props, &attribute/1))
      |> Map.put("data-schema", Island.schema(island))

    rows =
      for %{type: {:stream, _}} = prop <- island.props,
          into: %{},
          do: {Atom.to_string(prop.name), []}

    %{id: "gizzard-doctor", name: Atom.to_string(island.name), attributes: attributes, rows: rows}
  end

  defp attribute(%{type: {:stream, _}, name: name}),
    do: {"data-r-#{name}", "gz:gizzard-doctor:#{name}"}

  defp attribute(%{type: Phoenix.LiveView.JS, name: name}), do: {"data-j-#{name}", "[]"}

  defp attribute(%{type: type, name: name}) do
    case sample(type) do
      {:ok, value} -> {"data-p-#{name}", JSON.encode!(value)}
      :error -> :error
    end
  end

  @samples %{
    :string => "sample",
    :atom => "sample",
    :boolean => false,
    :integer => 1,
    :float => 1.5,
    :map => %{},
    :list => [],
    :any => nil,
    Date => "2000-01-01",
    Time => "12:00:00",
    DateTime => "2000-01-01T00:00:00Z",
    NaiveDateTime => "2000-01-01T00:00:00",
    Decimal => "1",
    URI => "https://example.com"
  }

  # Forms, uploads and types of the application's own have no value that this could make up.
  defp sample(type) when is_map_key(@samples, type), do: {:ok, @samples[type]}
  defp sample({:values, _, [value | _]}), do: {:ok, value}
  defp sample({:list, _}), do: {:ok, []}
  defp sample({:map, _}), do: {:ok, %{}}
  defp sample({:nullable, _}), do: {:ok, nil}
  defp sample({:optional, type}), do: sample(type)
  defp sample({:async, _}), do: {:ok, %{ok: false, loading: true, failed: false, result: nil}}

  defp sample({:page, _}),
    do: {:ok, %{results: [], hasMore: false, count: 0, limit: 10, offset: 0}}

  defp sample(shape) when is_map(shape), do: sample_fields(Map.to_list(shape))

  defp sample({module, selection}) when is_atom(module) and is_list(selection) do
    selection
    |> Enum.flat_map(fn
      name when is_atom(name) -> [{name, :string}]
      {name, _} -> [{name, :map}]
    end)
    |> sample_fields()
  end

  defp sample(_), do: :error

  defp sample_fields(fields) do
    Enum.reduce_while(fields, {:ok, %{}}, fn {name, type}, {:ok, object} ->
      case sample(type) do
        {:ok, value} -> {:cont, {:ok, Map.put(object, name, value)}}
        :error -> {:halt, :error}
      end
    end)
  end
end
