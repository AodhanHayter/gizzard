defmodule Gizzard.Setup.Installer do
  @moduledoc false
  # What `mix gizzard.install` does, in the order of docs/design/phase-7-notes.md. Elixir files change through
  # Igniter's syntax tree, the others through `Gizzard.Setup`. Each part finds out whether it is already done.
  #
  # Compiled whether or not Igniter is there, and it is called only where it is. The `igniter_new` archive adds
  # Igniter for one command and takes it away again, and a module that was compiled only with it would be left behind.

  alias Gizzard.Setup.Entry
  alias Gizzard.Setup.JsonFiles
  alias Gizzard.Setup.Lines
  alias Gizzard.Setup.Project
  alias Gizzard.Setup.Step
  alias Gizzard.Setup.ViteConfig
  alias Igniter.Libs.Phoenix
  alias Igniter.Project.Application, as: ProjectApplication

  @compile {:no_warn_undefined,
            [Igniter, Igniter.Libs.Phoenix, Igniter.Project.Application, Rewrite, Rewrite.Source]}

  @entries ["assets/js/app.js", "assets/js/app.ts"]
  @configs for extension <- ~w(mjs js ts mts cjs), do: "assets/vite.config.#{extension}"

  @spec run(term(), keyword()) :: term()
  def run(igniter, options) do
    {igniter, router} = Phoenix.select_router(igniter)

    cond do
      router == nil ->
        Igniter.add_issue(
          igniter,
          "gizzard GZ704: `mix gizzard.install` found no Phoenix router, so it changed nothing. Expected a Phoenix " <>
            "application with LiveView, such as `mix phx.new` generates. Run it in the web application."
        )

      entry = Enum.find(@entries, &Igniter.exists?(igniter, &1)) ->
        install(igniter, router, entry, options)

      true ->
        Igniter.add_issue(
          igniter,
          "gizzard GZ704: `mix gizzard.install` found no assets/js/app.js, so it changed nothing. Expected the " <>
            "entry file that connects the LiveSocket. Create it, or generate the application with assets."
        )
    end
  end

  defp install(igniter, router, entry, options) do
    case vite(igniter) do
      {found, igniter} when found in [:present, :added] ->
        {igniter, endpoint} = Phoenix.select_endpoint(igniter, router)

        context = %{
          app: ProjectApplication.app_name(igniter),
          web: Phoenix.web_module(igniter),
          router: router,
          endpoint: endpoint,
          ssr: options[:ssr] == true,
          vite_added: found == :added
        }

        igniter
        |> Project.setup(context)
        |> assets(entry, context)
        |> notices(context)

      {:stop, igniter} ->
        igniter
    end
  end

  # `phoenix_vite.install` replaces the asset build, and cannot run twice. So it runs only for the build that
  # `mix phx.new` writes.
  defp vite(igniter) do
    own_build =
      Enum.find(
        ~w(assets/package.json assets/build.js assets/build.mjs),
        &Igniter.exists?(igniter, &1)
      )

    cond do
      Enum.any?(@configs, &Igniter.exists?(igniter, &1)) ->
        {:present, igniter}

      own_build ->
        {:stop,
         Igniter.add_issue(
           igniter,
           "gizzard GZ703: `mix gizzard.install` changed nothing, because #{own_build} shows that this application " <>
             "builds its assets its own way, and Gizzard needs Vite. Expected an assets/vite.config file, or the " <>
             "assets that `mix phx.new` generates. Move your build to Vite, for example with `mix " <>
             "phoenix_vite.install`, check it, and run the installer again."
         )}

      true ->
        {:added,
         Igniter.compose_task(igniter, "phoenix_vite.install", [], fn igniter ->
           Igniter.add_issue(
             igniter,
             "gizzard GZ703: `mix gizzard.install` changed nothing, because the `phoenix_vite` package is not " <>
               "installed. Add {:phoenix_vite, \"~> 0.6\"} to deps, run `mix deps.get`, and run it again."
           )
         end)}
    end
  end

  defp assets(igniter, entry, context) do
    config = Enum.find(@configs, &Igniter.exists?(igniter, &1))

    igniter
    |> edit(entry, &Entry.steps/1)
    |> edit(config || hd(@configs), &ViteConfig.steps(&1, origin: context.ssr))
    |> stylesheet()
    |> gitignore()
    |> package_json()
    |> tsconfig()
    |> root_layout(context)
  end

  # All the lines or none: a file that lacks the text for one of them stays as it is.
  defp edit(igniter, path, steps) do
    if Igniter.exists?(igniter, path) do
      igniter = Igniter.include_existing_file(igniter, path)
      content = content(igniter, path)

      case Step.apply(steps.(content), content) do
        {:ok, ^content} -> igniter
        {:ok, changed} -> replace(igniter, path, changed)
        {:manual, missing} -> Igniter.add_warning(igniter, by_hand(path, missing))
      end
    else
      Igniter.add_warning(igniter, by_hand(path, steps.("")))
    end
  end

  defp content(igniter, path),
    do: igniter.rewrite |> Rewrite.source!(path) |> Rewrite.Source.get(:content)

  defp replace(igniter, path, content) do
    Igniter.update_file(igniter, path, fn source ->
      Rewrite.Source.update(source, :content, fn _ -> content end)
    end)
  end

  defp by_hand(path, missing) do
    steps =
      missing
      |> Enum.with_index(1)
      |> Enum.map_join("\n", fn {step, number} ->
        {first, rest} = String.split_at(step.where, 1)
        "  #{number}. #{String.upcase(first)}#{rest}:\n\n       #{step.line}\n"
      end)

    "gizzard GZ702: `mix gizzard.install` did not change #{path}, because it does not have the text that these " <>
      "lines go beside. Nothing in the file was changed. Add them yourself:\n\n#{steps}\n" <>
      "`mix gizzard.doctor` says whether they are in place."
  end

  defp stylesheet(igniter) do
    if Igniter.exists?(igniter, "assets/css/app.css"),
      do: edit(igniter, "assets/css/app.css", &Lines.stylesheet/1),
      else: igniter
  end

  defp gitignore(igniter) do
    igniter
    |> Igniter.include_or_create_file(".gitignore", "")
    |> edit(".gitignore", &Lines.gitignore/1)
  end

  defp package_json(igniter) do
    merge(
      igniter,
      "assets/package.json",
      &JsonFiles.package(&1, gizzard_from_assets()),
      "{}"
    )
  end

  defp tsconfig(igniter) do
    merge(igniter, "assets/tsconfig.json", &JsonFiles.tsconfig/1, ~s|{"include": ["js/**/*"]}|)
  end

  defp merge(igniter, path, merge, empty) do
    igniter = Igniter.include_or_create_file(igniter, path, empty <> "\n")
    content = content(igniter, path)

    case merge.(content) do
      {:ok, ^content} ->
        igniter

      {:ok, changed} ->
        replace(igniter, path, changed)

      {:manual, reason, lines} ->
        Igniter.add_warning(
          igniter,
          "gizzard GZ702: `mix gizzard.install` did not change #{path}, because #{reason}. Nothing in the file was " <>
            "changed. It needs:\n\n" <> Enum.map_join(lines, "\n", &"    #{&1}")
        )
    end
  end

  # As `package.json` names a `file:` dependency: `../deps/gizzard` for a Hex package.
  defp gizzard_from_assets do
    case Mix.Project.deps_paths()[:gizzard] do
      nil -> "../deps/gizzard"
      path -> Path.relative_to(path, Path.expand("assets"), force: true)
    end
  end

  # `phoenix_vite.install` replaces these tags only where they are as `mix phx.new` wrote them.
  defp root_layout(igniter, context) do
    path = "lib/#{Macro.underscore(context.web)}/components/layouts/root.html.heex"

    if Igniter.exists?(igniter, path) do
      igniter = Igniter.include_existing_file(igniter, path)

      if content(igniter, path) =~ ~s|~p"/assets/js/app.js"|,
        do: Igniter.add_warning(igniter, old_tags(path, context)),
        else: igniter
    else
      igniter
    end
  end

  defp old_tags(path, context) do
    "gizzard GZ702: `mix gizzard.install` did not change #{path}, which still loads ~p\"/assets/js/app.js\", a file " <>
      "that Vite does not write. Replace your script and stylesheet tags with:\n\n" <>
      """
          <PhoenixVite.Components.assets
            names={["js/app.js", "css/app.css"]}
            manifest={{#{inspect(context.app)}, "priv/static/.vite/manifest.json"}}
            dev_server={PhoenixVite.Components.has_vite_watcher?(#{inspect(context.endpoint)})}
            to_url={fn p -> static_url(@conn, p) end}
          />
      """
  end

  defp notices(igniter, context) do
    ssr =
      if context.ssr,
        do:
          "Islands are rendered on the server. A release then needs Node 24 or later at run time.",
        else:
          "Islands render in the browser. For server rendering run `mix igniter.install gizzard --ssr`."

    igniter =
      Igniter.add_notice(
        igniter,
        "Gizzard is installed. Start the server and open /gizzard to see an island. #{ssr}\n" <>
          "`mix gizzard.doctor` checks the setup."
      )

    if Igniter.exists?(igniter, "Dockerfile"),
      do: Igniter.add_notice(igniter, dockerfile(context)),
      else: igniter
  end

  defp dockerfile(context) do
    "gizzard GZ702: your Dockerfile was not changed. It needs Node to build the assets" <>
      if(context.ssr, do: " and to render on the server", else: "") <>
      ", and `COPY assets assets` before `mix assets.setup` and `mix compile`. See the deployment guide, and run " <>
      "`mix gizzard.doctor`."
  end
end
