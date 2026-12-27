defmodule Gizzard.Setup.Build do
  @moduledoc false
  # Whether the asset build of an application is the one that `mix phx.new` writes. `phoenix_vite.install` takes that
  # one out: the configuration of esbuild and Tailwind, their watchers and what the `assets.*` aliases run. Anything
  # else in those places is the application's own and would be lost, so then the installer stops.

  alias Gizzard.Setup.ViteConfig

  # Every argument that a `mix phx.new` of Phoenix 1.7 or 1.8 has written.
  @arguments %{
    esbuild:
      ~w(js/app.js --bundle --target=es2017 --target=es2020 --target=es2022 --outdir=../priv/static/assets
         --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    tailwind:
      ~w(--input=css/app.css --input=assets/css/app.css --output=../priv/static/assets/app.css
         --output=../priv/static/assets/css/app.css --output=priv/static/assets/css/app.css),
    watchers: ~w(--sourcemap=inline --watch --watch=always)
  }

  @steps ~r/\A(?:(?:tailwind|esbuild)(?:\.install(?: --if-missing)?| \w+(?: --minify)?)|compile|phx\.digest)\z/

  @doc "Where the root layout of an application with this web module is."
  @spec layout(module()) :: Path.t()
  def layout(web), do: "lib/#{Macro.underscore(web)}/components/layouts/root.html.heex"

  @doc """
  `nil` for the generated build, and else what was found instead, as the reason of a sentence. `read` gives the
  content of a file, or `nil`.
  """
  @spec own((Path.t() -> String.t() | nil), module()) :: String.t() | nil
  def own(read, web) do
    files(read, web) || tailwind_3(read) || project(read) || configuration(read)
  end

  defp files(read, web) do
    found =
      Enum.find(
        ViteConfig.paths(".") ++
          ~w(package.json assets/package.json assets/build.js assets/build.mjs assets/webpack.config.js),
        &read.(Path.relative_to(&1, "."))
      )

    cond do
      found ->
        place = if Path.dirname(found) == ".", do: " in the project's root", else: ""
        "there is #{Path.relative_to(found, ".")}#{place}"

      read.("assets/js/app.js") == nil ->
        "the entry file is assets/js/app.ts"

      read.("assets/css/app.css") == nil ->
        "there is no assets/css/app.css, so the stylesheets are in priv/static/, which Vite's build empties"

      read.(layout(web)) == nil ->
        "there is no #{layout(web)}"

      true ->
        nil
    end
  end

  defp tailwind_3(read) do
    cond do
      read.("assets/tailwind.config.js") ->
        "assets/tailwind.config.js is for Tailwind 3, and Vite would get Tailwind 4"

      read.("assets/css/app.css") =~ ~r{@tailwind\s|["']tailwindcss/base["']} ->
        "assets/css/app.css is for Tailwind 3, and Vite would get Tailwind 4"

      true ->
        nil
    end
  end

  defp project(read) do
    ast = parse(read.("mix.exs"))

    steps =
      for {key, value} <- pairs(ast),
          key in [:"assets.setup", :"assets.build", :"assets.deploy"],
          step <- List.wrap(value),
          do: {key, step}

    own = Enum.find(steps, fn {_, step} -> not (is_binary(step) and step =~ @steps) end)

    cond do
      Enum.any?(pairs(ast), &match?({:bun, _}, &1)) or
          contains?(ast, &match?({:{}, _, [:bun | _]}, &1)) ->
        "the `bun` package is a dependency"

      own ->
        {key, step} = own
        "the alias #{inspect(key)} in mix.exs runs #{Macro.to_string(step)}"

      true ->
        nil
    end
  end

  defp configuration(read) do
    config = parse(read.("config/config.exs"))
    dev = parse(read.("config/dev.exs"))

    tool(config, :esbuild) || tool(config, :tailwind) ||
      Enum.find_value([dev, parse(read.("config/prod.exs"))], fn other ->
        if configs(other, :esbuild) ++ configs(other, :tailwind) != [],
          do: "esbuild or Tailwind is configured outside config/config.exs"
      end) || watchers(dev)
  end

  @doc "Whether the text of `config/dev.exs` sets `static_url`, which `phoenix_vite` replaces."
  @spec static_url?(String.t() | nil) :: boolean()
  def static_url?(dev), do: Enum.any?(pairs(parse(dev)), &match?({:static_url, _}, &1))

  # One `config :esbuild, version: ..., my_app: [args: ..., cd: ..., env: ...]`.
  defp tool(config, tool) do
    case configs(config, tool) do
      [[options]] when is_list(options) ->
        case Enum.reject(options, &(elem(&1, 0) in [:version, :version_check])) do
          [{profile, settings}] when is_list(settings) -> profile(tool, profile, settings)
          _ -> "config/config.exs has not one profile for #{tool}"
        end

      [] ->
        "config/config.exs does not configure #{tool}"

      _ ->
        "config/config.exs configures #{tool} in more than one place"
    end
  end

  defp profile(tool, profile, settings) do
    unknown = Enum.find(settings, &(elem(&1, 0) not in [:args, :cd, :env]))
    other = List.first(words(settings[:args]) -- @arguments[tool])
    variables = for {:%{}, _, pairs} <- [settings[:env]], {name, _} <- pairs, do: name

    cond do
      unknown ->
        "the #{tool} profile #{inspect(profile)} has #{inspect(elem(unknown, 0))}"

      other ->
        "the #{tool} profile #{inspect(profile)} has the argument #{other}"

      variables not in [[], ["NODE_PATH"]] ->
        "the #{tool} profile #{inspect(profile)} sets other variables than NODE_PATH"

      true ->
        nil
    end
  end

  defp watchers(dev) do
    watchers =
      for {:watchers, list} when is_list(list) <- pairs(dev), watcher <- list, do: watcher

    Enum.find_value(watchers, fn
      {tool, {:{}, _, [_module, _function, [_profile, arguments]]}}
      when tool in [:esbuild, :tailwind] ->
        case words(arguments) -- @arguments.watchers do
          [] -> nil
          [other | _] -> "the #{tool} watcher in config/dev.exs has the argument #{other}"
        end

      {name, _} ->
        "config/dev.exs has the watcher #{inspect(name)}"

      _ ->
        "config/dev.exs has a watcher that is not esbuild's or Tailwind's"
    end)
  end

  @doc """
  Whether the endpoint has watchers of esbuild or Tailwind, and none for the Vite that the layout asks for:
  `:certain`, or `:unclear` where another of its watchers may be Vite, where only Tailwind is left, or where the layout
  does not name the endpoint in full.
  """
  @spec old_watchers([atom()], String.t() | nil, module()) :: :certain | :unclear | nil
  def old_watchers(names, layout, endpoint) do
    endpoint = inspect(endpoint)
    calls = Regex.scan(~r/has_vite_watcher\?\(\s*([\w.@]+)/, to_string(layout))
    asked = Enum.map(calls, &List.last/1)
    others = names -- [:esbuild, :tailwind]

    cond do
      :vite in names or others == names -> nil
      endpoint in asked and others == [] and :esbuild in names -> :certain
      endpoint in asked or Enum.any?(asked, &short?(&1, endpoint)) -> :unclear
      true -> nil
    end
  end

  # An alias of the endpoint, or an assign.
  defp short?("@" <> _, _endpoint), do: true
  defp short?(name, endpoint), do: String.ends_with?(endpoint, "." <> name)

  @doc "The names of the watchers in the text of `config/dev.exs`."
  @spec watcher_names(String.t() | nil) :: [atom()]
  def watcher_names(dev) do
    for {:watchers, list} when is_list(list) <- pairs(parse(dev)), {name, _} <- list, do: name
  end

  # Each `config :tool, ...` of a file, as the arguments after the first.
  defp configs(ast, tool) do
    {_, found} =
      Macro.prewalk(ast, [], fn
        {:config, _, [^tool | arguments]} = node, found -> {node, [arguments | found]}
        node, found -> {node, found}
      end)

    Enum.reverse(found)
  end

  # Every `key: value` of a file.
  defp pairs(ast) do
    {_, found} =
      Macro.prewalk(ast, [], fn
        {key, _} = pair, found when is_atom(key) -> {pair, [pair | found]}
        node, found -> {node, found}
      end)

    Enum.reverse(found)
  end

  defp contains?(ast, fun), do: ast |> Macro.prewalker() |> Enum.any?(fun)

  # The words of `~w(...)` or of a list of strings. Anything else is one word that no generator writes.
  defp words({:sigil_w, _, [{:<<>>, _, [text]}, _]}) when is_binary(text), do: String.split(text)

  defp words(list) when is_list(list),
    do: Enum.map(list, &if(is_binary(&1), do: &1, else: Macro.to_string(&1)))

  defp words(other), do: [Macro.to_string(other)]

  defp parse(nil), do: nil

  defp parse(content) do
    case Code.string_to_quoted(content) do
      {:ok, ast} -> ast
      {:error, _} -> nil
    end
  end
end
