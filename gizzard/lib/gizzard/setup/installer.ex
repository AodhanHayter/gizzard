defmodule Gizzard.Setup.Installer do
  @moduledoc false
  # What `mix gizzard.install` does, in the order of docs/design/phase-7-notes.md. Elixir files change through
  # Igniter's syntax tree, the others through `Gizzard.Setup`. Each part finds out whether it is already done.
  #
  # It changes a file completely, or leaves it and prints what to add. What it cannot tell, it says.
  #
  # Compiled whether or not Igniter is there, and it is called only where it is. The `igniter_new` archive adds
  # Igniter for one command and takes it away again, and a module that was compiled only with it would be left behind.

  alias Gizzard.Doctor.Dockerfile
  alias Gizzard.Setup.Build
  alias Gizzard.Setup.Entry
  alias Gizzard.Setup.JsonFiles
  alias Gizzard.Setup.Layout
  alias Gizzard.Setup.Lines
  alias Gizzard.Setup.Project
  alias Gizzard.Setup.Static
  alias Gizzard.Setup.Step
  alias Gizzard.Setup.ViteConfig
  alias Gizzard.Setup.Writable
  alias Igniter.Libs.Phoenix
  alias Igniter.Project.Application, as: ProjectApplication
  alias Igniter.Project.Deps
  alias Igniter.Project.Module, as: ProjectModule

  @compile {:no_warn_undefined,
            [
              Igniter,
              Igniter.Libs.Phoenix,
              Igniter.Project.Application,
              Igniter.Project.Deps,
              Igniter.Project.Module,
              PhoenixVite.Igniter,
              Rewrite,
              Rewrite.Source
            ]}

  @entries ["assets/js/app.js", "assets/js/app.ts"]
  @package "assets/package.json"
  @runtime "config/runtime.exs"
  # Package managers other than npm, by the files that they leave.
  @locks ~w(yarn.lock pnpm-lock.yaml bun.lock bun.lockb)
  @topbar "assets/vendor/topbar.js"
  # The file as `mix phx.new` 1.6.0, 1.6.16, 1.7 and 1.8 wrote it.
  @topbars ~w(cbc993ef9f81e9a40dd706a14ae08e193d3a40bd24fece98708ccc9c73c918b5
              c186bf9ba9768708b78e4ddd4be2f4c7fdeab4b16a5c72b8d307287229f5cd7d
              69f4eb365f729bb4e2abd8bf7e349070befa7b6e205c68e284af1fd6bee47d50
              5683ab34a4fa482d9bc1227a539c445fd5dc934530a05b68f03d00cd97cae2a0)

  @spec run(term(), keyword()) :: term()
  def run(igniter, options) do
    if Mix.Project.umbrella?() or (in_umbrella?() and not shared_config?()),
      do: umbrella(igniter),
      else: application(igniter, options)
  end

  # Its configuration is that of the umbrella.
  defp in_umbrella? do
    case File.read("../../mix.exs") do
      {:ok, content} -> content =~ ~r/\bapps_path:/
      _ -> false
    end
  end

  # As `mix phx.new --umbrella` writes it, and where Igniter changes the configuration.
  defp shared_config?, do: File.read!("mix.exs") =~ ~s|config_path: "../../config/config.exs"|

  defp umbrella(igniter) do
    Igniter.add_issue(
      igniter,
      "gizzard GZ704: `mix gizzard.install` stopped and changed no file, because this is the root of an umbrella, " <>
        "or an application of one without its configuration. Expected the directory of the web application, with " <>
        "`config_path: \"../../config/config.exs\"` in its mix.exs. #{Project.undo(" in the umbrella's root")}"
    )
  end

  defp application(igniter, options) do
    {igniter, router} = Phoenix.select_router(igniter)
    web = Phoenix.web_module(igniter)
    {web?, igniter} = ProjectModule.module_exists(igniter, web)

    {igniter, endpoint} =
      if router, do: Phoenix.select_endpoint(igniter, router), else: {igniter, nil}

    entry = Enum.find(@entries, &Igniter.exists?(igniter, &1))

    cond do
      router == nil ->
        lacks(
          igniter,
          "no Phoenix router",
          "a Phoenix application with LiveView, such as `mix phx.new` generates. Run it in the web application"
        )

      endpoint == nil ->
        lacks(
          igniter,
          "no endpoint with `plug #{inspect(router)}`",
          "the endpoint that serves your pages"
        )

      not live_socket?(igniter, endpoint) ->
        lacks(
          igniter,
          "no `socket \"/live\", Phoenix.LiveView.Socket` in #{inspect(endpoint)}",
          "an application with LiveView, which islands live in"
        )

      not web? ->
        lacks(
          igniter,
          "no module #{inspect(web)}",
          "the web module that `mix phx.new` generates, whose html_helpers/0 every view uses"
        )

      entry == nil ->
        lacks(
          igniter,
          "no assets/js/app.js",
          "the entry file that connects the LiveSocket. Create it, or generate the application with assets"
        )

      true ->
        install(igniter, entry, %{
          app: ProjectApplication.app_name(igniter),
          web: web,
          router: router,
          endpoint: endpoint,
          ssr: options[:ssr] == true
        })
    end
  end

  # Of LiveView, or of a module of the application's own.
  defp live_socket?(igniter, endpoint) do
    source = source(igniter, endpoint)
    source =~ ~r/^\s*socket[\s(]+"[^"]*",(?!\s*Phoenix\.LiveReloader\b)/m
  end

  defp source(igniter, module) do
    {_igniter, source, _zipper} = ProjectModule.find_module!(igniter, module)
    Rewrite.Source.get(source, :content)
  end

  defp lacks(igniter, what, expected) do
    Igniter.add_issue(
      igniter,
      "gizzard GZ704: `mix gizzard.install` found #{what}, so it stopped and changed no file. Expected " <>
        "#{expected}. #{Project.undo()}"
    )
  end

  defp install(igniter, entry, context) do
    case vite(igniter, context) do
      {:stop, igniter} ->
        igniter

      {found, igniter} ->
        {igniter, browser?} = Phoenix.has_pipeline(igniter, context.router, :browser)

        context =
          Map.merge(context, %{
            vite_added: found == :added,
            port: port(igniter),
            browser: browser?
          })

        igniter
        |> Project.setup(context)
        |> assets(entry, context)
        |> unfinished(context)
        |> notices(context)
        |> writable()
    end
  end

  defp writable(%{assigns: %{test_mode?: true}} = igniter), do: igniter

  defp writable(igniter) do
    case Writable.obstacles(igniter) do
      [] ->
        igniter

      paths ->
        Igniter.add_issue(
          igniter,
          "gizzard GZ705: `mix gizzard.install` stopped and changed no file, because it cannot write to:\n\n" <>
            Enum.map_join(paths, "\n", &"    #{&1}") <>
            "\n\nIt has to change these files, or files in these directories. Make them writable, remove a link that " <>
            "leads nowhere, and run the installer again. #{Project.undo()}"
        )
    end
  end

  # `phoenix_vite.install` replaces the asset build, and cannot run twice. So it runs only for the build that
  # `mix phx.new` writes. A Vite configuration in `assets/` stays, whoever wrote it.
  defp vite(igniter, context) do
    config = config(igniter)
    refused = if config, do: refuse_vite(igniter), else: refuse_generated(igniter, context)
    groups = lost(igniter, config)

    cond do
      refused -> {:stop, refused}
      groups != [] -> {:stop, own_files(igniter, groups)}
      config -> {:present, igniter}
      true -> add_vite(igniter, context)
    end
  end

  defp refuse_vite(igniter) do
    if read(igniter, "package.json") != nil and read(igniter, @package) == nil,
      do: own_build(igniter, "there is package.json in the project's root, and none in assets/")
  end

  defp refuse_generated(igniter, context) do
    own = Build.own(&read(igniter, &1), context.web)

    cond do
      own ->
        own_build(igniter, own)

      Build.static_url?(read(igniter, "config/dev.exs")) ->
        Igniter.add_issue(
          igniter,
          "gizzard GZ703: `mix gizzard.install` stopped and changed no file, because config/dev.exs sets " <>
            "static_url, which has to be the address of Vite's server. Remove that line and run the installer " <>
            "again. #{Project.undo()}"
        )

      true ->
        nil
    end
  end

  # What is on the disk is not the application of a test.
  defp lost(%{assigns: %{test_mode?: true}}, _config), do: []

  defp lost(igniter, config) do
    # Once Gizzard has written its types, priv/ssr/ holds what it built.
    gizzard? = Igniter.exists?(igniter, "assets/solid/gizzard.gen.ts")
    if(config, do: [], else: Static.left_behind()) ++ if(gizzard?, do: [], else: Static.server())
  end

  defp own_files(igniter, groups) do
    Igniter.add_issue(
      igniter,
      "gizzard GZ703: `mix gizzard.install` stopped and changed no file, because it cannot move all your files out " <>
        "of the way of Vite, whose build empties priv/static/ and fills it from assets/public/.\n\n" <>
        Enum.map_join(groups, fn {advice, files} -> "#{advice}\n\n#{listed(files)}\n\n" end) <>
        "Or delete what you do not need. Then run the installer again. #{Project.undo()}"
    )
  end

  defp listed(files) do
    {named, more} = Enum.split(files, 20)
    more = if more == [], do: [], else: ["and #{length(more)} more"]
    Enum.map_join(named ++ more, "\n", &"    #{&1}")
  end

  @no_phoenix_vite "gizzard GZ703: `mix gizzard.install` stopped and changed no file, because the `phoenix_vite` " <>
                     "package is not installed. Add {:phoenix_vite, \"~> 0.6\"} to deps, run `mix deps.get`, and " <>
                     "run it again."

  defp add_vite(igniter, context) do
    # `phoenix_vite` refuses an application without a .gitignore.
    composed =
      Igniter.compose_task(
        igniter |> include_or_create(".gitignore", "") |> lend_runtime(),
        "phoenix_vite.install",
        [],
        &Igniter.add_issue(&1, @no_phoenix_vite)
      )

    case composed.issues -- igniter.issues do
      [] ->
        composed =
          if in_umbrella?(),
            do: composed |> return_runtime(context) |> umbrella_paths(),
            else: composed

        {:added, keep_topbar(composed, read(igniter, @topbar), read(igniter, "assets/js/app.js"))}

      [@no_phoenix_vite] ->
        {:stop, composed}

      issues ->
        {:stop, vite_fails(igniter, Enum.map_join(issues, " ", &message/1))}
    end
  rescue
    # It raises where it does not find what `mix phx.new` writes.
    error -> {:stop, vite_fails(igniter, message(error))}
  end

  # `phoenix_vite` changes `config/runtime.exs` by this name, and Igniter by that of the umbrella's file. So it gets a
  # copy, which is never written, and its change is made again on what the file has become.
  defp lend_runtime(igniter) do
    if in_umbrella?() and File.regular?("../../" <> @runtime),
      do: include_or_create(igniter, @runtime, read(igniter, @runtime)),
      else: igniter
  end

  defp return_runtime(igniter, context) do
    igniter =
      igniter
      |> replace(@runtime, read(igniter, @runtime))
      |> PhoenixVite.Igniter.use_only_vite_reloading_for_assets(context.app, context.endpoint)

    changed = content(igniter, @runtime)

    replace(
      %{igniter | rewrite: Rewrite.delete(igniter.rewrite, @runtime)},
      "../../" <> @runtime,
      changed
    )
  end

  # `phoenix_vite` writes the paths of an application that is not in an umbrella.
  defp umbrella_paths(igniter) do
    assets = Path.relative_to(Path.expand("assets"), Path.expand("../../config"), force: true)
    deps = Path.relative_to(Mix.Project.deps_path(), Path.expand("assets"), force: true)

    for {path, written, right} <- [
          {"../../config/config.exs", ~s|"../assets"|, ~s|"#{assets}"|},
          {@package, ~s|"file:../deps/|, ~s|"file:#{deps}/|}
        ],
        reduce: igniter do
      igniter -> replace(igniter, path, String.replace(read(igniter, path), written, right))
    end
  end

  # `phoenix_vite` deletes the file, and Igniter raises after it has written the others if it is not there.
  defp keep_topbar(igniter, topbar, app_js) do
    kept = %{igniter | rms: List.delete(igniter.rms, @topbar)}

    cond do
      topbar == nil ->
        kept

      Base.encode16(:crypto.hash(:sha256, topbar), case: :lower) in @topbars ->
        igniter

      app_js =~ "../vendor/topbar" ->
        Igniter.add_warning(
          kept,
          "gizzard GZ702: `mix gizzard.install` kept #{@topbar}, which is not as Phoenix wrote it, and " <>
            "assets/js/app.js now loads the npm package `topbar` in its place. If you need your changes, write the " <>
            "file as a JavaScript module, which Vite asks for, and import it in app.js. If not, delete it."
        )

      true ->
        kept
    end
  end

  defp message(issue) when is_exception(issue), do: Exception.message(issue)
  defp message(issue), do: issue

  defp vite_fails(igniter, message) do
    message = message |> String.split() |> Enum.join(" ")
    own_build(igniter, "`mix phoenix_vite.install` fails with `#{message}`")
  end

  defp own_build(igniter, found) do
    Igniter.add_issue(
      igniter,
      "gizzard GZ703: `mix gizzard.install` stopped and changed no file, because #{found}. Expected a Vite " <>
        "configuration and its package.json in assets/, which it keeps and adds to, or the esbuild and Tailwind 4 " <>
        "setup that `mix phx.new` writes, which it replaces by Vite. This is neither, and something of yours " <>
        "would be lost. Move the build to Vite in assets/, for which `mix phoenix_vite.install` can be a start, " <>
        "check it, and run the installer again. Or add Gizzard by hand: the getting started guide has every " <>
        "step. #{Project.undo()}"
    )
  end

  defp config(igniter),
    do: Enum.find(ViteConfig.paths("assets"), &Igniter.exists?(igniter, &1))

  # Igniter changes the configuration of an umbrella by its own path.
  defp read(igniter, "config/" <> _ = path),
    do: if(in_umbrella?(), do: contents(igniter, "../../" <> path), else: contents(igniter, path))

  defp read(igniter, path), do: contents(igniter, path)

  defp contents(igniter, path) do
    if Igniter.exists?(igniter, path),
      do: igniter |> Igniter.include_existing_file(path) |> content(path)
  end

  # The command that starts Vite can give it too.
  defp port(igniter) do
    commands =
      Enum.map_join([@package, "config/dev.exs", "config/config.exs"], &(read(igniter, &1) || ""))

    if commands =~ ~r/--port\b/,
      do: :unknown,
      else: ViteConfig.port(read(igniter, config(igniter)))
  end

  defp assets(igniter, entry, context) do
    igniter
    |> edit(entry, &Entry.steps/1)
    |> edit(config(igniter), &ViteConfig.steps(&1, origin: context.ssr && context.port))
    |> stylesheet()
    |> gitignore()
    |> package_json(context)
    |> tsconfig()
    |> root_layout(context)
  end

  # All the lines or none: a file that lacks the text for one of them stays as it is.
  defp edit(igniter, path, steps) do
    igniter = Igniter.include_existing_file(igniter, path)
    content = content(igniter, path)

    case Step.apply(steps.(content), content) do
      {:ok, ^content} -> igniter
      {:ok, changed} -> replace(igniter, path, changed)
      {:manual, missing} -> Igniter.add_warning(igniter, by_hand(path, missing))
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
    reason =
      if Enum.all?(missing, & &1.unclear),
        do: "Gizzard could not tell whether it has these lines",
        else: "it does not have the text that these lines go beside"

    "gizzard GZ702: `mix gizzard.install` added nothing to #{path}, because #{reason}. Add them yourself:\n\n" <>
      Step.instructions(missing) <> "\n`mix gizzard.doctor` looks for them."
  end

  defp stylesheet(igniter) do
    if Igniter.exists?(igniter, "assets/css/app.css"),
      do: edit(igniter, "assets/css/app.css", &Lines.stylesheet/1),
      else: igniter
  end

  defp gitignore(igniter) do
    igniter
    |> include_or_create(".gitignore", "")
    |> edit(".gitignore", &Lines.gitignore/1)
  end

  defp package_json(igniter, context) do
    before = read(igniter, @package)
    igniter = merge(igniter, @package, &JsonFiles.package(&1, gizzard_from_assets()), "{}")
    now = content(igniter, @package)

    if context.vite_added,
      # `phoenix_vite` asks for an older Vite, and runs `mix assets.setup`, which installs the packages.
      do: igniter,
      else: igniter |> raised(before || "{}", now) |> install_packages(before != now)
  end

  defp raised(igniter, before, now) do
    case JsonFiles.raised(before, now) do
      [] ->
        igniter

      raised ->
        Igniter.add_notice(
          igniter,
          "`mix gizzard.install` raised #{Enum.join(raised, " and ")} in #{@package}, a new major version. Gizzard " <>
            "needs it. Check that your other plugins work with it."
        )
    end
  end

  # Also after an earlier run whose `npm install` failed.
  defp install_packages(igniter, changed?) do
    lock = Enum.find(@locks, &Igniter.exists?(igniter, "assets/#{&1}"))
    bun? = Deps.has_dep?(igniter, :bun)

    cond do
      not changed? and Igniter.exists?(igniter, "assets/node_modules/gizzard/package.json") ->
        igniter

      not asks_for_gizzard?(content(igniter, @package)) ->
        igniter

      lock || bun? ->
        Igniter.add_warning(
          igniter,
          "gizzard GZ702: `mix gizzard.install` did not install the packages of #{@package}, because " <>
            "#{if lock, do: "assets/#{lock}", else: "the `bun` package"} is of another package manager than npm. " <>
            "Install them with yours before you start the server."
        )

      true ->
        Igniter.add_task(igniter, "cmd", ["npm", "--prefix", "assets", "install"])
    end
  end

  # It does not where the file was left alone.
  defp asks_for_gizzard?(content) do
    case JsonFiles.decode(content) do
      {:ok, package} -> JsonFiles.spec(package, "gizzard") != nil
      :error -> false
    end
  end

  defp tsconfig(igniter) do
    merge(igniter, "assets/tsconfig.json", &JsonFiles.tsconfig/1, ~s|{"include": ["js/**/*"]}|)
  end

  defp merge(igniter, path, merge, empty) do
    igniter = include_or_create(igniter, path, empty <> "\n")
    content = content(igniter, path)

    case merge.(content) do
      {:ok, ^content} ->
        igniter

      {:ok, changed} ->
        replace(igniter, path, changed)

      {:manual, reason, lines} ->
        Igniter.add_warning(
          igniter,
          "gizzard GZ702: `mix gizzard.install` added nothing to #{path}, because #{reason}. It needs:\n\n" <>
            Enum.map_join(lines, "\n", &"    #{&1}")
        )
    end
  end

  # Not `Igniter.include_or_create_file/3`: it creates every file as an Elixir one, and fails on what others hold.
  defp include_or_create(igniter, path, content) do
    if Igniter.exists?(igniter, path),
      do: Igniter.include_existing_file(igniter, path),
      else: Igniter.create_new_file(igniter, path, content)
  end

  # As `package.json` names a `file:` dependency: `../deps/gizzard` for a Hex package.
  defp gizzard_from_assets do
    case Mix.Project.deps_paths()[:gizzard] do
      nil -> "../deps/gizzard"
      path -> Path.relative_to(path, Path.expand("assets"), force: true)
    end
  end

  # `phoenix_vite.install` replaces the tags only where they are as Phoenix 1.8's `mix phx.new` wrote them. Phoenix
  # 1.7 wrote others.
  defp root_layout(igniter, context) do
    path = Build.layout(context.web)
    layout = read(igniter, path)
    problem = layout && Layout.problem(layout, read(igniter, config(igniter)))

    case problem do
      nil when layout != nil ->
        igniter

      {kind, reason} when kind == :broken or context.vite_added ->
        Igniter.add_warning(igniter, old_tags(path, reason, context))

      _ ->
        reason = if problem, do: "#{path} #{elem(problem, 1)}", else: "there is no #{path}"

        Igniter.add_notice(
          igniter,
          "Your Vite setup was kept. Check that your root layout loads the entry file that Vite builds, with " <>
            "type=\"module\": #{reason}."
        )
    end
  end

  defp old_tags(path, reason, context) do
    "gizzard GZ702: `mix gizzard.install` did not change the script and stylesheet tags of #{path}, which #{reason}. " <>
      "Without this the pages have no JavaScript. Replace those tags with:\n\n" <>
      """
          <PhoenixVite.Components.assets
            names={["js/app.js", "css/app.css"]}
            manifest={{#{inspect(context.app)}, "priv/static/.vite/manifest.json"}}
            dev_server={PhoenixVite.Components.has_vite_watcher?(#{inspect(context.endpoint)})}
            to_url={fn p -> static_url(@conn, p) end}
          />
      """
  end

  # The Vite configuration can be of an earlier run that stopped halfway, before `phoenix_vite` had moved the files.
  defp unfinished(igniter, %{vite_added: true}), do: igniter

  defp unfinished(igniter, context) do
    layout = read(igniter, Build.layout(context.web))
    names = Build.watcher_names(read(igniter, "config/dev.exs"))
    old = Build.old_watchers(names, layout, context.endpoint)

    igniter
    |> doomed(read(igniter, config(igniter)))
    |> then(fn igniter ->
      if old == :certain,
        do:
          Igniter.add_warning(
            igniter,
            "gizzard GZ702: `mix gizzard.install` did not change the watchers of esbuild and Tailwind in " <>
              "config/dev.exs, beside which nothing starts Vite. Write in their place:\n\n    " <>
              "vite: {PhoenixVite.Npm, :run, [:vite, ~w(dev)]}\n\n#{Static.halfway()}"
          ),
        else: igniter
    end)
  end

  defp doomed(%{assigns: %{test_mode?: true}} = igniter, _vite), do: igniter

  defp doomed(igniter, vite) do
    case Static.doomed(vite) do
      {:certain, [_ | _] = files} ->
        Igniter.add_warning(
          igniter,
          "gizzard GZ702: `mix gizzard.install` did not move these files, which the next build with Vite deletes, " <>
            "since it empties priv/static/:\n\n#{listed(files)}\n\n#{Static.rescue_them(:certain)}"
        )

      {:unclear, [_ | _] = files} ->
        Igniter.add_notice(
          igniter,
          "The next build with Vite empties priv/static/, and whether it writes these files again is not " <>
            "known:\n\n#{listed(files)}\n\n#{Static.rescue_them(:unclear)}"
        )

      _ ->
        igniter
    end
  end

  defp notices(igniter, context) do
    # An earlier run may have added it, and a run without the option does not take it away.
    plugs = source(igniter, context.router) <> source(igniter, context.endpoint)
    context = %{context | ssr: context.ssr or plugs =~ ~r/^\s*plug[\s(]+Gizzard\.SSR\b/m}

    igniter
    |> result(context)
    |> replaced(context)
    |> dockerfile(context)
  end

  defp result(igniter, context) do
    ssr =
      if context.ssr,
        do: "A release needs Node 24 or later at run time, to render islands on the server.",
        else:
          "Islands render in the browser. For server rendering run `mix igniter.install gizzard --ssr`."

    page =
      if source(igniter, context.router) =~ ~r/live[\s(]+"\/gizzard"/,
        do: " and open /gizzard to see an island"

    text =
      case {length(igniter.warnings), igniter.tasks} do
        {0, []} ->
          "Gizzard is installed. Start the server#{page}. #{ssr}"

        # Which of the two comes first, and whether a task that fails ends the command, depends on Igniter.
        {0, _tasks} ->
          "Gizzard is installed if each task of this command, such as `npm install`, ends without an error. Then " <>
            "start the server#{page}. #{ssr}"

        {left, _tasks} ->
          "Gizzard is not installed completely. #{steps(left)} left for you, in the #{warnings(left)} above. Do " <>
            "#{if left == 1, do: "it", else: "them"}, then start the server#{page}. #{ssr}"
      end

    Igniter.add_notice(igniter, text <> "\n`mix gizzard.doctor` checks the setup.")
  end

  defp steps(1), do: "One step is"
  defp steps(left), do: "#{left} steps are"
  defp warnings(1), do: "warning"
  defp warnings(_), do: "warnings"

  defp replaced(igniter, %{vite_added: true}) do
    Igniter.add_notice(
      igniter,
      "Vite, set up by `phoenix_vite`, has replaced the esbuild and Tailwind packages with their configuration, " <>
        "watchers and aliases. The files of priv/static/ move to assets/public/, from where Vite copies them. Each " <>
        "build empties priv/static/ first, so keep nothing else there, such as uploads."
    )
  end

  defp replaced(igniter, context) do
    files =
      [@package, config(igniter), Build.layout(context.web)] ++
        ~w(config/config.exs config/dev.exs config/runtime.exs)

    # A warning can name its component for the layout.
    uses? =
      [source(igniter, context.endpoint) | Enum.map(files, &read(igniter, &1))]
      |> Enum.concat(igniter.warnings)
      |> Enum.any?(&(to_string(&1) =~ ~r/phoenix_vite|PhoenixVite/))

    if uses? or not Deps.has_dep?(igniter, :phoenix_vite),
      do: igniter,
      else:
        Igniter.add_notice(
          igniter,
          "mix.exs has `phoenix_vite`, which `mix igniter.install gizzard` adds and your own Vite setup does not " <>
            "use. You can remove it."
        )
  end

  defp dockerfile(igniter, context) do
    failed =
      igniter
      |> read("Dockerfile")
      |> Kernel.||("")
      |> Dockerfile.checks(context.ssr)
      |> Enum.filter(&(&1.status == :fail))

    if failed == [],
      do: igniter,
      else:
        Igniter.add_notice(
          igniter,
          "gizzard GZ702: your Dockerfile was not changed, and it cannot build this application yet.\n\n" <>
            Enum.map_join(failed, "\n", &"  - #{&1.message}. #{&1.fix}") <>
            "\n\nThe deployment guide has a Dockerfile that does."
        )
  end
end
