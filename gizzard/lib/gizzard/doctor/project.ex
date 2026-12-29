defmodule Gizzard.Doctor.Project do
  @moduledoc false
  # The Mix project, its configuration and its compiled declarations.

  alias Gizzard.Doctor.Assets
  alias Gizzard.Doctor.Check
  alias Gizzard.Info
  alias Gizzard.Setup.Build
  alias Gizzard.Setup.Layout
  alias Gizzard.Setup.Static
  alias Gizzard.TypeScript.Stale

  @spec checks(atom()) :: [Check.t()]
  def checks(app) do
    islands = Info.compiled()

    [compilers(Mix.Project.config()[:compilers] || Mix.compilers())] ++
      reloader(endpoints(app)) ++
      watchers(endpoints(app)) ++
      [generated(islands)] ++
      components(islands) ++
      [
        hashing(
          List.wrap(Mix.Project.config()[:aliases][:"assets.deploy"]),
          Assets.vite_config()
        )
      ]
  end

  @doc "The check of `compilers:`. The place of `:gizzard` in it does not matter: it waits for `:elixir`."
  @spec compilers([atom()]) :: Check.t()
  def compilers(compilers) do
    fix = "Write compilers: [:phoenix_live_view] ++ Mix.compilers() ++ [:gizzard] in mix.exs."
    file = [file: "mix.exs", line: Check.line(File.read!("mix.exs"), ~r/compilers:/)]
    colocated = if :phoenix_live_view not in compilers, do: colocated()

    cond do
      :gizzard not in compilers ->
        Check.fail("GZ812", "compilers does not list :gizzard", fix, file)

      colocated ->
        Check.fail(
          "GZ812",
          "compilers lost :phoenix_live_view, which the colocated code in #{colocated} needs",
          fix,
          file
        )

      :phoenix_live_view in compilers ->
        Check.ok("GZ812", "compilers: :gizzard is listed, and :phoenix_live_view is kept")

      true ->
        Check.ok("GZ812", "compilers: :gizzard is listed")
    end
  end

  # A file that uses what LiveView's compiler collects.
  defp colocated do
    "assets/{js,css}/*.{js,ts,css}"
    |> Path.wildcard()
    |> Enum.concat(Path.wildcard("lib/**/*.{ex,heex}"))
    |> Enum.find(&(File.read!(&1) =~ ~r/phoenix-colocated|Colocated(?:Hook|JS|CSS)\b/))
  end

  # Those of development, which reload code, with their configuration.
  defp endpoints(app) do
    for endpoint <- modules(app, :__sockets__),
        config = Application.get_env(app, endpoint, []),
        config[:code_reloader],
        do: {endpoint, config}
  end

  @doc "The endpoints that start the old asset build beside a layout that asks for Vite's."
  @spec watchers([{module(), keyword()}]) :: [Check.t()]
  def watchers(endpoints) do
    layouts = "lib/**/root.html.heex" |> Path.wildcard() |> Enum.map_join(&File.read!/1)

    for {endpoint, config} <- endpoints,
        old = Build.old_watchers(Keyword.keys(config[:watchers] || []), layouts, endpoint) do
      fix =
        "Write watchers: [vite: {PhoenixVite.Npm, :run, [:vite, ~w(dev)]}] for it in config/dev.exs. " <>
          Static.halfway()

      if old == :certain,
        do:
          Check.fail(
            "GZ827",
            "#{inspect(endpoint)} starts esbuild or Tailwind and not Vite, whose files the root layout loads",
            fix,
            file: "config/dev.exs"
          ),
        else:
          Check.skip(
            "GZ827",
            "#{inspect(endpoint)} starts esbuild or Tailwind, and whether its root layout needs Vite is not known",
            "If its pages load what Vite builds: #{fix}"
          )
    end
  end

  defp reloader(endpoints) do
    Enum.map(endpoints, fn {endpoint, config} ->
      Check.that(
        :gizzard in Keyword.get(config, :reloadable_compilers, []),
        "GZ813",
        {"#{inspect(endpoint)} reloads with :gizzard",
         "#{inspect(endpoint)} does not reload with :gizzard, so gizzard.gen.ts stays stale while the server runs",
         "Set reloadable_compilers: [:phoenix_live_view, :gettext, :elixir, :app, :gizzard] for it in " <>
           "config/dev.exs."},
        file: "config/dev.exs"
      )
    end)
  end

  @doc "The modules of `app` that export `function`."
  @spec modules(atom(), atom()) :: [module()]
  def modules(app, function) do
    _ = Application.load(app)

    Enum.filter(Application.spec(app, :modules) || [], fn module ->
      Code.ensure_loaded?(module) and function_exported?(module, function, 0)
    end)
  end

  defp generated(islands) do
    case Stale.files(islands) do
      [] ->
        Check.ok("GZ201", "gizzard.gen.ts matches the declarations")

      [%{path: path} = stale | _] ->
        Check.fail(
          "GZ201",
          stale |> Stale.message() |> String.replace_prefix("gizzard GZ201: ", ""),
          "Run mix gizzard.types and commit the file.",
          file: path
        )
    end
  end

  defp components([]), do: [Check.ok("GZ101", "no island is declared yet")]

  defp components(islands) do
    case Enum.reject(islands, &File.regular?(&1.component)) do
      [] ->
        [Check.ok("GZ101", "each of the #{length(islands)} islands has its component")]

      missing ->
        Enum.map(missing, fn island ->
          Check.fail(
            "GZ101",
            "<.#{island.name}> has no component at #{island.component}",
            "Create the file, or name another one with solid #{inspect(island.name)}, from:.",
            file: island.file,
            line: island.line
          )
        end)
    end
  end

  @doc """
  Whether the pages load what Vite builds. Vite names its files by their content, and the layout reads those names
  from Vite's manifest, or the configuration gives fixed names. `deploy` is the `assets.deploy` alias.
  """
  @spec hashing([term()], String.t() | nil) :: Check.t()
  def hashing(deploy, vite_config) do
    problems =
      for path <- Path.wildcard("lib/**/root.html.heex"),
          do: {path, Layout.problem(File.read!(path), vite_config)}

    # An application's own names may be made for `mix phx.digest`. Those of Vite's manifest are not.
    if Enum.any?(deploy, &(inspect(&1) =~ "phx.digest")) and List.keymember?(problems, nil, 1) do
      Check.fail(
        "GZ814",
        "assets.deploy runs mix phx.digest, which renames what Vite built, so the app loads twice",
        "Remove phx.digest from the assets.deploy alias in mix.exs.",
        file: "mix.exs",
        line: Check.line(File.read!("mix.exs"), ~r/phx\.digest/),
        read: "mix.exs"
      )
    else
      layout(problems)
    end
  end

  defp layout(problems) do
    broken = Enum.find(problems, &match?({_, {:broken, _}}, &1))

    case broken || Enum.find(problems, List.first(problems), &(elem(&1, 1) != nil)) do
      {path, {:broken, reason}} ->
        Check.fail(
          "GZ814",
          "#{path} #{reason}",
          "Use <PhoenixVite.Components.assets> in the layout, which reads Vite's manifest.",
          file: path,
          line: Check.line(File.read!(path), ~r|/assets/[^"']*app\.js|),
          read: path
        )

      {path, nil} ->
        Check.ok(
          "GZ814",
          "the root layout reads the names of the built files from Vite's manifest, and assets.deploy runs no " <>
            "mix phx.digest",
          read: path
        )

      {path, {:unclear, reason}} ->
        unread("#{path} #{reason}", path)

      nil ->
        unread("there is no root.html.heex under lib/", nil)
    end
  end

  defp unread(reason, path) do
    Check.skip(
      "GZ814",
      "how the pages load what Vite builds was not checked: #{reason}",
      "Open a page of a production build, and look for one script of type \"module\" that loads.",
      read: path
    )
  end
end
