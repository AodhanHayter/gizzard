defmodule Gizzard.DoctorShapesTest do
  # The checks of `mix gizzard.doctor` on files of different shapes: `ok` for what a check read, `fail` only where
  # that is enough to be sure, and `skip` with the reason where it is not. `test/install/doctor_test.exs` runs the
  # whole command on a generated application. The numbers in the names are the findings of the phase 7 review.
  #
  # Not async: the checks read from the working directory, which the whole VM shares.
  use ExUnit.Case, async: false

  alias Gizzard.Doctor
  alias Gizzard.Doctor.Assets
  alias Gizzard.Doctor.Dockerfile
  alias Gizzard.Doctor.Project
  alias Gizzard.Doctor.ServerRendering
  alias Gizzard.Shapes

  @app_js """
  import {Socket} from "phoenix"
  import {LiveSocket} from "phoenix_live_view"
  import {hooks as islands, ready} from "../solid/gizzard.gen"
  import {hooks as colocatedHooks} from "phoenix-colocated/my_app"

  const liveSocket = new LiveSocket("/live", Socket, {
    hooks: {...islands, ...colocatedHooks},
  })

  await ready
  liveSocket.connect()
  """

  @vite """
  import { defineConfig } from "vite";
  import solid from "@solidjs/vite-plugin";
  import gizzard from "gizzard/vite";

  export default defineConfig({
    plugins: [gizzard(solid)],
  });
  """

  @tsconfig ~s|{"compilerOptions": {"jsxImportSource": "@solidjs/web"}}|

  @app %{
    "assets/js/app.js" => @app_js,
    "assets/vite.config.mjs" => @vite,
    "assets/tsconfig.json" => @tsconfig,
    "assets/solid/Hello.tsx" => ~s|import type { HelloProps } from "./gizzard.gen";\n|,
    "assets/solid/gizzard.gen.ts" => "export const { hooks, ready } = {};\n"
  }

  defp assets(files \\ %{}) do
    @app
    |> Map.merge(files)
    |> Map.reject(&match?({_, nil}, &1))
    |> Shapes.in_app(&Assets.checks/0)
  end

  defp status(checks, code) do
    assert [check] = Enum.filter(checks, &(&1.code == code))
    # Whoever reads a line can do something about it.
    if check.status != :ok, do: assert(check.fix != nil)
    check.status
  end

  defp with_js(from, to) do
    content = String.replace(@app_js, from, to)
    assert content != @app_js
    assets(%{"assets/js/app.js" => content})
  end

  test "the usual files pass" do
    assert Enum.all?(assets(), &(&1.status == :ok))
  end

  describe "GZ809 to GZ811, on an entry file that works (9)" do
    for {what, from, to} <- [
          {"hooks in a variable",
           "const liveSocket = new LiveSocket(\"/live\", Socket, {\n  hooks: {...islands, ...colocatedHooks},",
           "const Hooks = {...islands, ...colocatedHooks}\nconst liveSocket = new LiveSocket(\"/live\", Socket, {\n  hooks: Hooks,"},
          {"hooks in shorthand",
           "const liveSocket = new LiveSocket(\"/live\", Socket, {\n  hooks: {...islands, ...colocatedHooks},",
           "const hooks = {\n  ...colocatedHooks,\n  ...islands,\n}\nconst liveSocket = new LiveSocket(\"/live\", Socket, {\n  hooks,"},
          {"Object.assign in the options", "{...islands, ...colocatedHooks}",
           "Object.assign({}, colocatedHooks, islands)"},
          {"Object.assign on a variable",
           "const liveSocket = new LiveSocket(\"/live\", Socket, {\n  hooks: {...islands, ...colocatedHooks},",
           "const Hooks = {}\nObject.assign(Hooks, islands)\nconst liveSocket = new LiveSocket(\"/live\", Socket, {\n  hooks: Hooks,"},
          {"an alias for the directory", "../solid/gizzard.gen", "@/solid/gizzard.gen"},
          {"the extension .js", "../solid/gizzard.gen", "../solid/gizzard.gen.js"},
          {"the extension .ts", "../solid/gizzard.gen", "../solid/gizzard.gen.ts"},
          {"the whole module under one name",
           "{hooks as islands, ready} from \"../solid/gizzard.gen\"",
           "* as gen from \"../solid/gizzard.gen\"\nconst {hooks: islands, ready} = gen"},
          {"a connect in ready.then", "await ready\nliveSocket.connect()",
           "ready.then(() => liveSocket.connect())"},
          {"a wait in the listener that connects", "await ready\nliveSocket.connect()",
           "document.addEventListener(\"DOMContentLoaded\", async () => {\n  await ready\n  liveSocket.connect()\n})"},
          {"a wait for more than the islands", "await ready\n",
           "await Promise.all([ready, setup()])\n"},
          {"a regular expression with quotes and slashes", "await ready\n",
           "const path = location.pathname.replace(/[\"'`]\\/\\//g, \"\")\nawait ready\n"}
        ] do
      test "does not fail with #{what}" do
        checks = with_js(unquote(from), unquote(to))

        for code <- ~w(GZ809 GZ810 GZ811) do
          refute status(checks, code) == :fail, inspect(checks, pretty: true)
        end
      end
    end

    test "passes the shapes that the review found failing" do
      for {from, to} <- [
            {"{...islands, ...colocatedHooks}", "Object.assign({}, islands)"},
            {"../solid/gizzard.gen", "~/solid/gizzard.gen.js"}
          ] do
        assert Enum.all?(with_js(from, to), &(&1.status == :ok))
      end
    end

    test "skips one that does its work in another file, and names that file" do
      checks =
        assets(%{
          "assets/js/app.js" => ~s|import "./live"\n|,
          "assets/js/live.js" => @app_js
        })

      for code <- ~w(GZ809 GZ810 GZ811), do: assert(status(checks, code) == :skip)
      assert Enum.find(checks, &(&1.code == "GZ809")).message =~ "assets/js/live.js imports"

      # The entry file can have any name.
      checks = assets(%{"assets/js/app.js" => nil, "assets/js/main.ts" => @app_js})
      assert status(checks, "GZ809") == :skip
    end
  end

  describe "GZ809 to GZ811, on an entry file that does not work" do
    test "fails without the import, which no other file has" do
      checks = with_js(~s|import {hooks as islands, ready} from "../solid/gizzard.gen"\n|, "")
      assert status(checks, "GZ809") == :fail
    end

    test "fails where the hooks are imported and not used" do
      assert status(with_js("...islands, ", ""), "GZ810") == :fail

      assert status(
               with_js("  hooks: {...islands, ...colocatedHooks},", "  ...options,"),
               "GZ810"
             ) == :fail
    end

    test "fails where it connects first" do
      for to <- [
            "liveSocket.connect()",
            "liveSocket.connect()\nawait ready",
            "// await ready\nliveSocket.connect()"
          ] do
        assert status(with_js("await ready\nliveSocket.connect()", to), "GZ811") == :fail
      end
    end

    # The first version took any `ready.then` and any earlier `await ready` as proof.
    test "does not pass a wait that the connect is not behind" do
      for to <- [
            "ready.then(() => console.log(1))\nliveSocket.connect()",
            "async function start() {\n  await ready\n}\nliveSocket.connect()"
          ] do
        refute status(with_js("await ready\nliveSocket.connect()", to), "GZ811") == :ok
      end
    end

    test "fails without any entry file" do
      assert status(assets(%{"assets/js/app.js" => nil}), "GZ809") == :fail
    end
  end

  describe "GZ807, the Vite configuration (minor)" do
    for {what, from, to, expected} <- [
          {"gizzard() without its argument", "gizzard(solid)", "gizzard()", :fail},
          {"no call", "gizzard(solid)", "", :fail},
          {"the plugin among those of PostCSS", "plugins: [gizzard(solid)],",
           "plugins, css: { postcss: { plugins: [gizzard(solid)] } },", :skip},
          {"plugins from a variable",
           "export default defineConfig({\n  plugins: [gizzard(solid)],",
           "const plugins = [gizzard(solid)];\nexport default defineConfig({\n  plugins,", :skip},
          {"a second configuration that was not read", "  plugins: [gizzard(solid)],",
           "  ...(await import(\"./vite.base.mjs\")).default,", :skip},
          {"a function", "defineConfig({\n  plugins: [gizzard(solid)],\n}",
           "defineConfig(() => {\n  return {\n    plugins: [gizzard(solid)],\n  };\n}", :ok},
          {"other names", ~r/solid|gizzard(?!\/)/, "\\0Plugin", :ok}
        ] do
      test "with #{what} is #{expected}" do
        content =
          case unquote(what) do
            "other names" ->
              @vite
              |> String.replace("import solid", "import solidPlugin")
              |> String.replace("import gizzard", "import islands")
              |> String.replace("gizzard(solid)", "islands(solidPlugin)")

            _ ->
              String.replace(@vite, unquote(Macro.escape(from)), unquote(to))
          end

        assert content != @vite

        checks = assets(%{"assets/vite.config.mjs" => content})
        assert status(checks, "GZ807") == unquote(expected), inspect(checks, pretty: true)
      end
    end

    test "is read in the project's root too, and missing in both it fails" do
      root = assets(%{"assets/vite.config.mjs" => nil, "vite.config.ts" => @vite})
      assert status(root, "GZ807") == :ok
      assert status(assets(%{"assets/vite.config.mjs" => nil}), "GZ807") == :fail
    end
  end

  describe "GZ808, the TypeScript configuration" do
    for {what, files, expected} <- [
          {"another library's JSX",
           %{"assets/tsconfig.json" => ~s|{"compilerOptions": {"jsx": "react-jsx"}}|}, :fail},
          {"a file that it extends",
           %{"assets/tsconfig.json" => ~s|{"extends": "../tsconfig.json"}|}, :skip},
          {"comments inside",
           %{"assets/tsconfig.json" => ~s|{"compilerOptions": {/* mine */ "strict": true}}|},
           :skip},
          {"no file", %{"assets/tsconfig.json" => nil}, :skip},
          # What the installer says to do beside another library's JSX.
          {"one for the components alone",
           %{
             "assets/tsconfig.json" => ~s|{"compilerOptions": {"jsx": "react-jsx"}}|,
             "assets/solid/tsconfig.json" => @tsconfig
           }, :ok}
        ] do
      test "with #{what} is #{expected}" do
        assert status(assets(unquote(Macro.escape(files))), "GZ808") == unquote(expected)
      end
    end
  end

  defp docker(content, renders? \\ false),
    do: Map.new(Dockerfile.checks(content, renders?), &{&1.code, &1.status})

  describe "a Dockerfile (9)" do
    test "that never runs mix is not the application's" do
      assert docker("FROM postgres:18\nENV POSTGRES_PASSWORD=postgres\n") == %{}
    end

    test "with a stage of its own for the assets" do
      content = """
      FROM node:24-slim AS assets
      WORKDIR /app/assets
      COPY assets/ ./
      RUN npm ci && npm run build

      FROM elixir:1.20 AS builder
      COPY lib lib
      RUN mix compile
      COPY --from=assets /app/priv/static priv/static
      RUN mix release
      """

      # Nothing says that `mix compile` needs what the other stage has.
      assert docker(content) == %{"GZ821" => :skip, "GZ822" => :ok}
    end

    test "whose stages stand on a base with Node" do
      content = """
      FROM elixir:1.20 AS base
      RUN apt-get update && apt-get install -y nodejs npm

      FROM base AS builder
      COPY . .
      RUN mix assets.setup && mix compile && mix assets.deploy && mix release

      FROM base
      COPY --from=builder /app/_build/prod/rel/my_app ./
      """

      assert docker(content, true) == %{"GZ821" => :ok, "GZ822" => :ok}
    end

    test "whose Node image has another name, or is an argument" do
      content = """
      ARG JS_IMAGE="docker.io/node:24-slim"
      FROM ${JS_IMAGE} AS js
      FROM hexpm/elixir:1.20.5 AS builder
      COPY --from=js /usr/local /usr/local
      copy mix.exs assets ./
      RUN mix assets.setup
      RUN mix release
      """

      assert %{"GZ821" => :ok, "GZ822" => :skip} = docker(content)
    end

    test "on an image that is not known, or with a script that installs, is not judged" do
      for {from, install} <- [
            {"registry.example.com/elixir-build:3", ""},
            {"elixir:1.20", "RUN curl -fsSL https://example.com/setup | bash\n"},
            {"elixir:1.20", "RUN ./install.sh\n"}
          ] do
        content = "FROM #{from}\n#{install}COPY . .\nRUN mix assets.setup\nRUN mix release\n"
        assert docker(content) == %{"GZ821" => :ok, "GZ822" => :skip}
      end
    end

    test "as Phoenix generates it fails for both, and the fix is one that applies" do
      content =
        "FROM elixir:1.20 AS builder\nRUN mix assets.setup\nCOPY assets assets\nRUN mix release\n"

      assert [order, node] = Dockerfile.checks(content, false)
      assert {order.status, order.line, node.status} == {:fail, 2, :fail}
      assert order.fix =~ "Move `COPY assets assets` above"

      without = String.replace(content, "COPY assets assets\n", "")
      assert hd(Dockerfile.checks(without, false)).fix =~ "Add `COPY assets assets` above"
    end

    test "whose last stage has no Node fails only where that stage renders" do
      content =
        "FROM elixir AS builder\nCOPY --from=node:24 /usr/local/bin/node /usr/local/bin/node\nCOPY . .\n" <>
          "RUN mix assets.setup\nRUN mix release\nFROM debian:trixie\nCOPY --from=builder /app ./\n"

      assert docker(content, false)["GZ822"] == :ok
      assert docker(content, true)["GZ822"] == :fail
    end
  end

  describe "GZ812, the compilers (minor)" do
    defp compilers(list, files \\ %{}) do
      Shapes.in_app(Map.merge(%{"mix.exs" => "compilers: x"}, files), fn ->
        Project.compilers(list).status
      end)
    end

    test "passes :gizzard on either side of :elixir, and fails without it" do
      assert compilers([:phoenix_live_view, :elixir, :app, :gizzard]) == :ok
      assert compilers([:phoenix_live_view, :gizzard, :elixir, :app]) == :ok
      assert compilers([:phoenix_live_view, :elixir, :app]) == :fail
    end

    test "fails without :phoenix_live_view only where something needs it" do
      assert compilers([:elixir, :app, :gizzard]) == :ok
      assert compilers([:elixir, :app, :gizzard], %{"assets/js/app.js" => @app_js}) == :fail
    end
  end

  # As `phoenix_vite` writes it.
  @empties String.replace(
             @vite,
             "defineConfig({",
             ~s|defineConfig({\n  build: { manifest: true, outDir: "../priv/static", emptyOutDir: true },|
           )

  describe "GZ826, the files that a build with Vite deletes" do
    defp doomed(files, vite \\ @empties) do
      files
      |> Map.new(fn path -> {path, "{}"} end)
      |> Map.put("assets/vite.config.mjs", vite)
      |> assets()
      |> Enum.filter(&(&1.code == "GZ826"))
    end

    test "fails for those that are not in assets/public/, and says where to move them" do
      assert [%{status: :fail} = check] =
               doomed(~w(priv/static/.well-known/a.json priv/static/robots.txt
                         priv/static/assets/my-awesome-mountain.jpg assets/public/robots.txt))

      assert check.message =~
               "priv/static/.well-known/a.json, priv/static/assets/my-awesome-mountain.jpg"

      refute check.message =~ "robots"
      assert check.fix =~ "Move each to the same path under assets/public/"
      assert check.fix =~ "uploads"
    end

    # `test/gizzard/installer_shapes_test.exs` has the names of more files, by the state of the application.
    test "after a build skips what Vite's manifest lacks, which a plugin may write" do
      manifest =
        ~s|{"js/app.js": {"file": "assets/entry.js", "css": ["assets/entry.css"], "assets": ["assets/a.svg"]}}|

      built = ~w(assets/entry.js assets/entry.js.map assets/entry.css assets/a.svg robots.txt
                 .vite/license.md)

      files =
        Map.new(built, &{"priv/static/#{&1}", ""})
        |> Map.merge(%{
          "priv/static/.vite/manifest.json" => manifest,
          "assets/public/robots.txt" => "",
          "assets/vite.config.mjs" => @empties
        })

      assert status(assets(files), "GZ826") == :ok

      for path <- ~w(sw.js manifest.webmanifest assets/entry.js.gz uploads/cat.png) do
        checks = assets(Map.put(files, "priv/static/#{path}", ""))
        assert status(checks, "GZ826") == :skip
        check = Enum.find(checks, &(&1.code == "GZ826"))
        assert check.message =~ "priv/static/#{path}"
        assert check.fix =~ "If a plugin of Vite writes them, leave them"
      end
    end

    test "skips the files of a build whose configuration asks for no manifest" do
      vite = String.replace(@empties, "manifest: true, ", "")
      assert [%{status: :skip}] = doomed(~w(priv/static/assets/main.js), vite)
    end

    test "names a file that was changed after it was copied from assets/public/" do
      files = %{
        "assets/vite.config.mjs" => @empties,
        "assets/public/robots.txt" => "old",
        "priv/static/robots.txt" => "new"
      }

      check = fn older, more ->
        @app
        |> Map.merge(files)
        |> Map.merge(more)
        |> Shapes.in_app(fn ->
          File.touch!(older, System.os_time(:second) - 60)
          Enum.find(Assets.checks(), &(&1.code == "GZ826"))
        end)
      end

      built = %{"priv/static/.vite/manifest.json" => "{}"}
      assert %{status: :skip, message: message} = check.("assets/public/robots.txt", built)
      assert message =~ "priv/static/robots.txt"
      # Changed where it belongs, since the last build. Without one, it is no copy.
      assert check.("priv/static/robots.txt", built).status == :ok
      assert check.("priv/static/robots.txt", %{}).status == :fail
    end

    test "says nothing where the configuration does not say that a build empties the directory" do
      for {from, to} <- [
            {"emptyOutDir: true", "emptyOutDir: false"},
            {"emptyOutDir: true", "// emptyOutDir: true\n"},
            {"../priv/static", "../priv/static/vite"},
            {"build:", "publicDir: \"static\", build:"}
          ] do
        assert doomed(["priv/static/robots.txt"], String.replace(@empties, from, to)) == []
      end
    end
  end

  describe "GZ827, an endpoint that starts esbuild beside a layout that asks for Vite" do
    defp watchers(names, asks) do
      layout = "<PhoenixVite.Components.assets dev_server={PhoenixVite.Components.#{asks}} />"

      Shapes.in_app(%{"lib/my_app_web/root.html.heex" => layout}, fn ->
        [{MyAppWeb.Endpoint, watchers: Enum.map(names, &{&1, {Esbuild, :run, []}})}]
        |> Project.watchers()
        |> Enum.map(& &1.status)
      end)
    end

    test "fails if the layout asks for a watcher of this endpoint" do
      assert watchers([:esbuild], "has_vite_watcher?(MyAppWeb.Endpoint)") == [:fail]
      assert watchers([:tailwind, :esbuild], "has_vite_watcher?( MyAppWeb.Endpoint )") == [:fail]
      assert watchers([:vite, :tailwind], "has_vite_watcher?(MyAppWeb.Endpoint)") == []
      # Built files, without a server of Vite.
      assert watchers([], "has_vite_watcher?(MyAppWeb.Endpoint)") == []
      assert watchers([:esbuild], "other()") == []
    end

    test "does not where the layout asks for another endpoint's, or that is not known" do
      assert watchers([:esbuild], "has_vite_watcher?(AdminWeb.Endpoint)") == []
      assert watchers([:esbuild], "has_vite_watcher?(Endpoint)") == [:skip]
      assert watchers([:esbuild], "has_vite_watcher?(@endpoint)") == [:skip]
      # Its scripts may be of Vite, and its stylesheets of Tailwind's own program.
      assert watchers([:tailwind], "has_vite_watcher?(MyAppWeb.Endpoint)") == [:skip]
      # It may be Vite, under a name of its own.
      assert watchers([:tailwind, :node], "has_vite_watcher?(MyAppWeb.Endpoint)") == [:skip]
    end

    test "is among the checks of the project" do
      before = Application.get_env(:gizzard, Gizzard.TestApp.Endpoint)

      on_exit(fn ->
        if before,
          do: Application.put_env(:gizzard, Gizzard.TestApp.Endpoint, before),
          else: Application.delete_env(:gizzard, Gizzard.TestApp.Endpoint)
      end)

      Application.put_env(:gizzard, Gizzard.TestApp.Endpoint,
        code_reloader: true,
        watchers: [esbuild: {Esbuild, :run, []}]
      )

      files = %{
        "mix.exs" => "",
        "lib/root.html.heex" => "{has_vite_watcher?(Gizzard.TestApp.Endpoint)}"
      }

      checks = Shapes.in_app(files, fn -> Project.checks(:gizzard) end)
      assert status(checks, "GZ827") == :fail
    end
  end

  @own_names "export default { build: { rollupOptions: { output: { entryFileNames: \"assets/js/app.js\" } } } };"

  describe "GZ814, how the pages load what Vite builds (2)" do
    defp hashing(layout, vite, deploy \\ []) do
      files = %{
        "mix.exs" => "phx.digest",
        "lib/my_app_web/components/layouts/root.html.heex" => layout
      }

      Shapes.in_app(files, fn -> Project.hashing(deploy, vite).status end)
    end

    test "passes only the layout that reads Vite's manifest" do
      phoenix_vite = "<PhoenixVite.Components.assets names={[]} />"
      assert hashing(phoenix_vite, @vite) == :ok
      assert hashing(phoenix_vite, @vite, ["assets.build", "phx.digest"]) == :fail
      assert hashing("<%!-- #{phoenix_vite} --%>", @vite) == :skip
      assert hashing("<.vite_assets />", @vite) == :skip
    end

    test "fails a layout with the names of Phoenix 1.7 or 1.8, unless Vite writes them" do
      for path <- ["/assets/app.js", "/assets/js/app.js"] do
        layout = ~s|<script defer type="text/javascript" src={~p"#{path}"}>\n</script>|
        assert hashing(layout, @vite) == :fail
        assert hashing(layout, @own_names) == :skip
        # What `mix phx.digest` does to an application's own names was not looked at.
        assert hashing(layout, @own_names, ["phx.digest"]) == :skip
      end
    end
  end

  describe "server rendering" do
    @router "lib/my_app_web/router.ex"
    @plug "defmodule R do\n  pipeline :browser do\n    plug Gizzard.SSR\n  end\nend\n"

    setup do
      before = Application.get_env(:gizzard, :ssr)
      Application.delete_env(:gizzard, :ssr)
      on_exit(fn -> if before, do: Application.put_env(:gizzard, :ssr, before) end)
    end

    defp server(files, environment, configured? \\ true) do
      Shapes.in_app(Map.put(files, "mix.exs", ""), fn ->
        ServerRendering.checks(:my_app, [], environment, configured?)
      end)
    end

    test "in production without an adapter fails GZ817 (8)" do
      assert [%{code: "GZ817", status: :fail} = check] = server(%{@router => @plug}, :prod)
      assert check.message =~ "no adapter is configured in production"
      assert check.fix =~ "config/prod.exs"
      refute check.fix =~ "MIX_ENV=prod"
    end

    test "in development without an adapter is not checked, and says how to" do
      checks = server(%{@router => @plug}, :dev)
      assert status(checks, "GZ817") == :ok
      assert Enum.find(checks, &(&1.code == "GZ820")).fix =~ "MIX_ENV=prod"
    end

    test "whose configuration did not load is not judged" do
      assert [%{code: "GZ817", status: :skip}] = server(%{@router => @plug}, :prod, false)
    end

    test "is off without the plug and an adapter, and only then" do
      assert [%{status: :ok, message: "server rendering is off" <> _}] = server(%{}, :prod)

      # Not written as this reads it.
      aliased = "defmodule R do\n  alias Gizzard.SSR\n  plug SSR\nend\n"
      assert [%{code: "GZ817", status: :skip}] = server(%{@router => aliased}, :prod)
    end

    test "with an adapter and no plug fails" do
      Application.put_env(:gizzard, :ssr, {Gizzard.SSR.Vite, []})
      assert [%{code: "GZ817", status: :fail, fix: "Add plug" <> _}] = server(%{}, :dev)
    end
  end

  describe "GZ825, the configuration at run time (7)" do
    test "is skipped for a missing variable, and shows one line of the error" do
      error = %RuntimeError{
        message: "environment variable DATABASE_URL is missing.\nFor example: x"
      }

      assert [%{code: "GZ825", status: :skip} = check] = Doctor.runtime(error)
      assert check.message =~ "DATABASE_URL is missing"
      refute check.message =~ "For example"
      refute check.fix =~ "mix compile"
    end

    test "fails where the file is wrong on every machine" do
      assert [%{status: :fail, file: "config/runtime.exs"}] =
               Doctor.runtime(%CompileError{description: "undefined variable"})

      assert Doctor.runtime(nil) == []
    end
  end
end
