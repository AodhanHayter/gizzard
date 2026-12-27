defmodule Gizzard.Setup.Project do
  @moduledoc false
  # The installer's changes to Elixir files: the project, the configuration, the router, and the one island that
  # shows the installation works. Compiled with or without Igniter, as `Gizzard.Setup.Installer` is.

  alias Igniter.Code.Common
  alias Igniter.Code.Function, as: Call
  alias Igniter.Libs.Phoenix
  alias Igniter.Project.Config
  alias Igniter.Project.Deps
  alias Igniter.Project.Formatter
  alias Igniter.Project.MixProject
  alias Igniter.Project.Module, as: ProjectModule

  @compile {:no_warn_undefined,
            [
              Igniter,
              Igniter.Code.Common,
              Igniter.Code.Function,
              Igniter.Libs.Phoenix,
              Igniter.Project.Config,
              Igniter.Project.Deps,
              Igniter.Project.Formatter,
              Igniter.Project.MixProject,
              Igniter.Project.Module,
              Rewrite.Source,
              Sourceror,
              Sourceror.Zipper
            ]}

  # Phoenix's default, and Gizzard's compiler after it.
  @reloadable "[:phoenix_live_view, :gettext, :elixir, :app, :gizzard]"

  @doc "How to undo what `mix igniter.install` did before it ran the installer, which then refused."
  @spec undo(String.t()) :: String.t()
  def undo(where \\ "") do
    "`mix igniter.install` may have added gizzard and phoenix_vite to mix.exs and mix.lock before. To undo that, " <>
      "remove the two from `deps` in mix.exs and run `mix deps.unlock --unused`#{where}. Or restore both files from version " <>
      "control, if you had committed them."
  end

  @spec setup(term(), map()) :: term()
  def setup(igniter, context) do
    igniter
    |> compilers()
    |> reloadable_compilers(context)
    |> test_assets(context)
    |> translate_error(context)
    |> Formatter.import_dep(:gizzard)
    |> server_rendering(context)
    |> example(context)
  end

  defp compilers(igniter) do
    MixProject.update(igniter, :project, [:compilers], fn
      nil ->
        {:ok, {:code, code("[:phoenix_live_view] ++ Mix.compilers() ++ [:gizzard]")}}

      zipper ->
        {:ok, with_gizzard(zipper)}
    end)
  end

  # Appended to the expression as it is written, whatever it is.
  defp with_gizzard(zipper) do
    node = Sourceror.Zipper.node(zipper)

    if names_gizzard?(node),
      do: zipper,
      else: Common.replace_code(zipper, code(Sourceror.to_string(node) <> " ++ [:gizzard]"))
  end

  defp names_gizzard?(node) do
    {_, found?} =
      Macro.prewalk(node, false, fn
        :gizzard, _ -> {:gizzard, true}
        node, found? -> {node, found?}
      end)

    found?
  end

  defp code(source), do: Sourceror.parse_string!(source)

  # Without it a changed declaration does not rewrite gizzard.gen.ts while the server runs.
  defp reloadable_compilers(igniter, context) do
    Config.configure(
      igniter,
      "dev.exs",
      context.app,
      [context.endpoint, :reloadable_compilers],
      {:code, code(@reloadable)},
      updater: &{:ok, with_gizzard(&1)}
    )
  end

  # `phoenix_vite`'s layout reads Vite's manifest, which a test run has not built, so every page of a test would
  # fail. With a `:vite` watcher it links the development server's files instead, which no test asks for. The
  # watcher does not run, since the server does not.
  defp test_assets(igniter, %{vite_added: true, endpoint: endpoint} = context) do
    Config.configure_new(
      igniter,
      "test.exs",
      context.app,
      [endpoint, :watchers],
      {:code, code("[vite: {PhoenixVite.Npm, :run, [:vite, ~w(dev)]}]")}
    )
  end

  defp test_assets(igniter, _), do: igniter

  defp translate_error(igniter, context) do
    components = Module.concat(context.web, CoreComponents)
    {exists?, igniter} = ProjectModule.module_exists(igniter, components)

    if exists? do
      Config.configure_new(
        igniter,
        "config.exs",
        :gizzard,
        [:translate_error],
        {:code, code("{#{inspect(components)}, :translate_error}")}
      )
    else
      Igniter.add_notice(
        igniter,
        "There is no #{inspect(components)}, so the errors of a form are shown untranslated. To translate them, set " <>
          "config :gizzard, translate_error: {YourModule, :your_function}."
      )
    end
  end

  defp server_rendering(igniter, %{ssr: false}), do: igniter

  defp server_rendering(igniter, context) do
    igniter
    |> development_adapter(context)
    |> Config.configure_new(
      "prod.exs",
      :gizzard,
      [:ssr],
      {:code,
       code(~s|{Gizzard.SSR.Node, bundle: {#{inspect(context.app)}, "priv/ssr/server.mjs"}}|)}
    )
    |> lazy_html()
    |> plug(context)
  end

  defp development_adapter(igniter, %{port: :unknown}) do
    if Config.configures_key?(igniter, "dev.exs", :gizzard, [:ssr]),
      do: igniter,
      else:
        Igniter.add_warning(
          igniter,
          "gizzard GZ702: `mix gizzard.install` added no server rendering to config/dev.exs, because it could not " <>
            "read the port of your Vite server. Add it with that port:\n\n    config :gizzard, ssr: " <>
            "{Gizzard.SSR.Vite, url: \"http://localhost:<port>\"}"
        )
  end

  defp development_adapter(igniter, context) do
    Config.configure_new(
      igniter,
      "dev.exs",
      :gizzard,
      [:ssr],
      {:code, code(~s|{Gizzard.SSR.Vite, url: "http://localhost:#{context.port}"}|)}
    )
  end

  # The server renderer parses pages with it in every environment, and `mix phx.new` asks for it in tests only.
  defp lazy_html(igniter) do
    case Deps.get_dep(igniter, :lazy_html) do
      {:ok, nil} -> Deps.add_dep(igniter, {:lazy_html, "~> 0.1"}, yes?: true)
      {:ok, declaration} -> unrestricted(igniter, Code.string_to_quoted!(declaration))
      _ -> igniter
    end
  end

  # `{:lazy_html, requirement, options}` without `only:`.
  defp unrestricted(igniter, {:{}, _, [:lazy_html, requirement, options]}) do
    case Keyword.pop(options, :only) do
      {nil, _} -> igniter
      {_, []} -> Deps.add_dep(igniter, {:lazy_html, requirement}, yes?: true)
      {_, options} -> Deps.add_dep(igniter, {:lazy_html, requirement, options}, yes?: true)
    end
  end

  defp unrestricted(igniter, {:lazy_html, options}) when is_list(options) do
    if options[:only],
      do:
        Igniter.add_warning(
          igniter,
          "gizzard GZ704: `mix gizzard.install` did not change `lazy_html` in mix.exs, which a release needs for " <>
            "server rendering. Remove its `only:`."
        ),
      else: igniter
  end

  defp unrestricted(igniter, _), do: igniter

  defp plug(igniter, context) do
    {igniter, source} = module_source(igniter, context.router)

    cond do
      source =~ ~r/^\s*plug[\s(]+Gizzard\.SSR\b/m ->
        igniter

      context.browser ->
        Phoenix.append_to_pipeline(igniter, :browser, "plug Gizzard.SSR", router: context.router)

      true ->
        Igniter.add_warning(
          igniter,
          "gizzard GZ704: `mix gizzard.install` found no :browser pipeline in #{inspect(context.router)}, so no " <>
            "page is rendered on the server yet. Add to the pipeline of your pages:\n\n    plug Gizzard.SSR"
        )
    end
  end

  defp module_source(igniter, module) do
    {igniter, source, _zipper} = ProjectModule.find_module!(igniter, module)
    {igniter, Rewrite.Source.get(source, :content)}
  end

  # Once, when the application has no islands module. An application that removed the example keeps it removed.
  defp example(igniter, context) do
    islands = Module.concat(context.web, Islands)
    {exists?, igniter} = ProjectModule.module_exists(igniter, islands)

    if exists? do
      {igniter, source} = module_source(igniter, islands)

      if source =~ ~r/^\s*use Gizzard\b/m,
        do: igniter |> import_islands(context, islands) |> routed(context),
        else: taken(igniter, islands)
    else
      igniter
      |> create_islands(islands)
      |> create_component()
      |> create_page(context)
      |> import_islands(context, islands)
      |> Igniter.add_task("gizzard.types")
    end
  end

  # An earlier run may have stopped before it wrote the route, or the application's author took it out.
  defp routed(igniter, context) do
    page = Module.concat(context.web, HelloLive)
    {exists?, igniter} = ProjectModule.module_exists(igniter, page)
    {igniter, router} = module_source(igniter, context.router)

    if exists? and not (router =~ ~r/\bHelloLive\b/),
      do:
        Igniter.add_notice(
          igniter,
          "#{inspect(page)}, the page with the example island, has no route. Unless you removed it on purpose, add " <>
            "to a scope of your pages in the router:\n\n    live \"/gizzard\", #{inspect(page)}"
        ),
      else: igniter
  end

  defp taken(igniter, islands) do
    Igniter.add_warning(
      igniter,
      "gizzard GZ704: #{inspect(islands)} exists and does not `use Gizzard`, so `mix gizzard.install` added no " <>
        "example island. Declare your islands in a module that does, and import it where you write HEEx."
    )
  end

  # Igniter would say no more than that the file exists.
  defp create(igniter, path, module, create) do
    if Igniter.exists?(igniter, path),
      do:
        Igniter.add_issue(
          igniter,
          "gizzard GZ704: `mix gizzard.install` stopped and changed no file, because #{path} exists without the " <>
            "module #{inspect(module)}, which it would write there. Give the file another name, or write the module " <>
            "in it, and run the installer again. #{undo()}"
        ),
      else: create.(igniter)
  end

  defp create_islands(igniter, islands) do
    path = ProjectModule.proper_location(igniter, islands)
    create(igniter, path, islands, &create_islands(&1, islands, path))
  end

  defp create_islands(igniter, islands, path) do
    ProjectModule.create_module(
      igniter,
      islands,
      """
      @moduledoc \"\"\"
      The islands of this application: SolidJS components in `assets/solid/`. Declare one here, or run
      `mix gizzard.gen.island`.
      \"\"\"
      use Gizzard

      @doc "A greeting with a button. Renders assets/solid/Hello.tsx."
      attr :name, :string, required: true
      solid :hello
      """,
      path: path
    )
  end

  # Not `on_exists: :skip`, which replaces the content of a file that Igniter has not read yet.
  defp create_component(igniter) do
    path = "assets/solid/Hello.tsx"
    if Igniter.exists?(igniter, path), do: igniter, else: create_component(igniter, path)
  end

  defp create_component(igniter, path) do
    Igniter.create_new_file(
      igniter,
      path,
      """
      import { createSignal } from "solid-js";

      import type { HelloProps } from "./gizzard.gen";

      export default function Hello(props: HelloProps) {
        const [clicks, setClicks] = createSignal(0);
        return (
          <section>
            <p>Hello, {props.name}!</p>
            <button type="button" onClick={() => setClicks((value) => value + 1)}>
              Clicked {clicks()} times
            </button>
          </section>
        );
      }
      """
    )
  end

  defp create_page(igniter, context) do
    page = Module.concat(context.web, HelloLive)
    {exists?, igniter} = ProjectModule.module_exists(igniter, page)

    if exists? do
      Igniter.add_warning(
        igniter,
        "gizzard GZ704: #{inspect(page)} exists, so `mix gizzard.install` added no page for the example island. " <>
          "Put `<.hello name=\"you\" />` in a page of yours to see it."
      )
    else
      path = "lib/#{Macro.underscore(context.web)}/live/hello_live.ex"
      create(igniter, path, page, &create_page(&1, context, page, path))
    end
  end

  defp create_page(igniter, context, page, path) do
    igniter
    |> keep_at(path)
    |> Igniter.create_new_file(path, """
    defmodule #{inspect(page)} do
      @moduledoc "A page with the example island of `mix gizzard.install`. Delete it when you have your own."
      use #{inspect(context.web)}, :live_view

      def mount(_params, _session, socket), do: {:ok, assign(socket, name: "Gizzard")}

      def render(assigns) do
        ~H\"\"\"
        <.hello name={@name} />
        \"\"\"
      end
    end
    """)
    |> route(context)
  end

  defp route(igniter, %{browser: true} = context) do
    Phoenix.append_to_scope(igniter, "/", ~s|live "/gizzard", HelloLive|,
      router: context.router,
      arg2: context.web,
      with_pipelines: [:browser]
    )
  end

  # A scope without a pipeline would have no session and no layout, and one that names a missing pipeline does not
  # compile.
  defp route(igniter, context) do
    Igniter.add_warning(
      igniter,
      "gizzard GZ704: `mix gizzard.install` found no :browser pipeline in #{inspect(context.router)}, so the page " <>
        "with the example island has no route. Add to a scope of your pages:\n\n    live \"/gizzard\", " <>
        inspect(Module.concat(context.web, HelloLive))
    )
  end

  # Igniter would move a new LiveView out of `live/`, where `mix phx.new`'s live reload looks, unless the
  # application has Igniter's Phoenix extension. This holds for this run only.
  defp keep_at(igniter, path) do
    config = igniter.assigns[:igniter_exs] || []
    unmoved = Keyword.get(config, :dont_move_files, [~r"lib/mix"])

    Igniter.assign(igniter, :igniter_exs, Keyword.put(config, :dont_move_files, [path | unmoved]))
  end

  defp import_islands(igniter, context, islands) do
    {igniter, source} = module_source(igniter, context.web)
    line = "import #{inspect(islands)}"

    if source =~ ~r/^\s*import #{Regex.escape(inspect(islands))}\b/m do
      igniter
    else
      ProjectModule.find_and_update_module!(igniter, context.web, &add_to_helpers(&1, line))
    end
  end

  # Inside `quote` of `html_helpers/0`, which `mix phx.new` writes and every view uses.
  defp add_to_helpers(zipper, line) do
    with {:ok, zipper} <- Call.move_to_defp(zipper, :html_helpers, 0),
         {:ok, zipper} <- Call.move_to_function_call(zipper, :quote, 1),
         {:ok, zipper} <- Common.move_to_do_block(zipper) do
      {:ok, Common.add_code(zipper, line)}
    else
      :error ->
        {:warning,
         "gizzard GZ704: `mix gizzard.install` found no html_helpers/0 in your web module. Add where you write " <>
           "HEEx:\n\n    #{line}"}
    end
  end
end
