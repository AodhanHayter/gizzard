defmodule Gizzard.Doctor.Project do
  @moduledoc false
  # The Mix project, its configuration and its compiled declarations.

  alias Gizzard.Doctor.Check
  alias Gizzard.Info
  alias Gizzard.TypeScript.Stale

  @spec checks(atom()) :: [Check.t()]
  def checks(app) do
    islands = Info.compiled()

    [compilers()] ++
      reloader(app) ++ [generated(islands)] ++ components(islands) ++ [hashing()]
  end

  @doc false
  @spec compilers() :: Check.t()
  def compilers do
    compilers = Mix.Project.config()[:compilers] || Mix.compilers()
    at = Enum.find_index(compilers, &(&1 == :gizzard))
    fix = "Write compilers: [:phoenix_live_view] ++ Mix.compilers() ++ [:gizzard] in mix.exs."
    file = [file: "mix.exs", line: Check.line(File.read!("mix.exs"), ~r/compilers:/)]

    cond do
      at == nil ->
        Check.fail("GZ812", "compilers does not list :gizzard", fix, file)

      at < Enum.find_index(compilers, &(&1 == :elixir)) ->
        Check.fail("GZ812", "compilers lists :gizzard before :elixir", fix, file)

      :phoenix_live_view not in compilers ->
        Check.fail(
          "GZ812",
          "compilers lost :phoenix_live_view, which colocated hooks need",
          fix,
          file
        )

      true ->
        Check.ok(
          "GZ812",
          "compilers: :gizzard runs after :elixir, and :phoenix_live_view is kept"
        )
    end
  end

  # Only an endpoint that reloads code needs it.
  defp reloader(app) do
    app
    |> modules(:__sockets__)
    |> Enum.map(&{&1, Application.get_env(app, &1, [])})
    |> Enum.filter(fn {_, config} -> config[:code_reloader] end)
    |> Enum.map(fn {endpoint, config} ->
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

  # Vite names its files by their content, and Phoenix reads them from Vite's manifest.
  defp hashing do
    deploy = List.wrap(Mix.Project.config()[:aliases][:"assets.deploy"])
    layouts = Path.wildcard("lib/**/root.html.heex")
    old = Enum.find(layouts, &(File.read!(&1) =~ ~s|~p"/assets/js/app.js"|))

    cond do
      Enum.any?(deploy, &(to_string(inspect(&1)) =~ "phx.digest")) ->
        Check.fail(
          "GZ814",
          "assets.deploy runs mix phx.digest, which renames what Vite built, so the app loads twice",
          "Remove phx.digest from the assets.deploy alias in mix.exs.",
          file: "mix.exs",
          line: Check.line(File.read!("mix.exs"), ~r/phx\.digest/),
          read: "mix.exs"
        )

      old ->
        Check.fail(
          "GZ814",
          "#{old} loads /assets/js/app.js, which Vite does not write",
          "Use <PhoenixVite.Components.assets> in the layout, which reads Vite's manifest.",
          file: old,
          line: Check.line(File.read!(old), ~r|/assets/js/app\.js|),
          read: old
        )

      true ->
        Check.ok("GZ814", "Vite alone names the built files, and mix phx.digest does not",
          read: "mix.exs"
        )
    end
  end
end
