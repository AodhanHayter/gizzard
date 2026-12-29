defmodule Gizzard.InstallerShapesTest do
  # `mix gizzard.install` on applications of different shapes, in memory. For each: which files changed, that the
  # changed JavaScript parses and the changed Elixir compiles, and what was printed. The installer changes a file
  # completely, or leaves it and prints the lines. The numbers in the names are the findings of the phase 7 review.
  #
  # Not async: compiling an application defines `MyAppWeb` modules, and `mix phx.new` prints through the shell.
  use ExUnit.Case, async: false

  alias Gizzard.Doctor.Assets
  alias Gizzard.Shapes
  alias Mix.Tasks.Gizzard.Doctor
  alias Mix.Tasks.Gizzard.Install

  # What compiles with the packages that this repository has. `test/install/` compiles the default application.
  @plain ~w(--no-ecto --no-mailer --no-gettext --no-dashboard)

  @app_js "assets/js/app.js"
  @layout "lib/my_app_web/components/layouts/root.html.heex"
  @router "lib/my_app_web/router.ex"
  @package "assets/package.json"

  # What Gizzard adds to an application that has Vite.
  @added ~w(.formatter.exs .gitignore assets/css/app.css assets/js/app.js assets/package.json assets/solid/Hello.tsx
            assets/tsconfig.json config/config.exs config/dev.exs lib/my_app_web.ex lib/my_app_web/islands.ex
            lib/my_app_web/live/hello_live.ex lib/my_app_web/router.ex mix.exs)

  setup_all do
    %{new: Shapes.new(@plain)}
  end

  defp put(files, path, content), do: Map.put(files, path, content)

  # Everything that holds for every application that the installer changed.
  defp install!(files, arguments \\ []) do
    result = Shapes.install(files, arguments)
    assert result.issues == []
    Shapes.assert_parses(result.files, files)
    Shapes.assert_compiles(result.files)
    result
  end

  defp assert_changed(result, paths),
    do: assert(Enum.sort(result.changed) == Enum.sort(paths))

  # Nothing changed, one issue with that code, and it says what was found and how to undo what `mix igniter.install`
  # may have added before.
  defp assert_refused(files, code, found, arguments \\ []) do
    result = Shapes.install(files, arguments)
    assert result.changed == []
    assert [issue] = result.issues
    assert issue =~ "gizzard #{code}: `mix gizzard.install`"
    assert issue =~ "stopped and changed no file"
    assert issue =~ found
    assert issue =~ "may have added gizzard and phoenix_vite to mix.exs and mix.lock"
    assert issue =~ "remove the two from `deps` in mix.exs and run `mix deps.unlock --unused`"
    issue
  end

  defp printed(result), do: Enum.join(result.warnings ++ result.notices, "\n\n")

  describe "a new application" do
    test "is installed, and a second run changes nothing", %{new: new} do
      result = install!(new)

      assert_changed(
        result,
        @added ++
          ~w(assets/public/images/logo.svg assets/public/robots.txt assets/vendor/topbar.js assets/vite.config.mjs
             config/prod.exs config/runtime.exs config/test.exs lib/my_app_web/components/layouts.ex
             lib/my_app_web/components/layouts/root.html.heex lib/my_app_web/endpoint.ex priv/static/images/logo.svg
             priv/static/robots.txt)
      )

      assert result.warnings == []

      # The first is printed before the tasks run, or after one failed, by some versions of Igniter.
      assert printed(result) =~
               "Gizzard is installed if each task of this command, such as `npm install`, ends without an error. " <>
                 "Then start the server and open /gizzard"

      # What it took out is said.
      assert printed(result) =~ "has replaced the esbuild and Tailwind packages"
      assert {"assets.setup", []} in result.tasks
      assert {"gizzard.types", []} in result.tasks
      assert result.files[@layout] =~ "<PhoenixVite.Components.assets"

      installed = put(result.files, "assets/node_modules/gizzard/package.json", "{}")
      again = Shapes.install(installed)
      assert {again.changed, again.warnings, again.tasks} == {[], [], []}
      assert printed(again) =~ "Gizzard is installed. Start the server and open /gizzard"
    end

    # `phoenix_vite` deletes the file and loads the npm package in its place.
    test "without topbar.js does not have it deleted, which would end the install", %{new: new} do
      files =
        new
        |> Map.delete("assets/vendor/topbar.js")
        |> Shapes.replace(@app_js, ~r/^.*topbar.*\n/m, "")

      Shapes.in_app(named_gizzard(files), fn ->
        assert %{issues: [], warnings: [], rms: []} = igniter_install(Igniter.new())
      end)
    end

    test "with a topbar.js of its own keeps it, and is told that nothing loads it", %{new: new} do
      files = Map.update!(new, "assets/vendor/topbar.js", &(&1 <> "// mine\n"))
      result = install!(files)

      assert result.files["assets/vendor/topbar.js"] == files["assets/vendor/topbar.js"]
      assert [warning] = result.warnings
      assert warning =~ "kept assets/vendor/topbar.js, which is not as Phoenix wrote it"
      assert warning =~ "loads the npm package `topbar` in its place"

      assert printed(result) =~
               "One step is left for you, in the warning above. Do it, then start"
    end

    test "with --ssr gets the plug, the adapters and the origin", %{new: new} do
      result = install!(new, ["--ssr"])

      assert result.warnings == []
      assert result.files[@router] =~ "plug Gizzard.SSR"

      assert result.files["config/dev.exs"] =~
               ~s|{Gizzard.SSR.Vite, url: "http://localhost:5173"}|

      assert result.files["config/prod.exs"] =~ "Gizzard.SSR.Node"

      assert result.files["assets/vite.config.mjs"] =~
               ~s|server: {\n    origin: "http://localhost:5173",\n    port: 5173,|

      assert printed(result) =~ "A release needs Node 24 or later"
      # And a run without the option leaves it on, and says so.
      again = Shapes.install(result.files)
      assert again.files[@router] == result.files[@router]
      assert printed(again) =~ "A release needs Node 24 or later"
      refute printed(again) =~ "Islands render in the browser"
    end

    test "with every default of the generator is installed without a warning" do
      result = Shapes.install(Shapes.new(), ["--ssr"])
      assert {result.issues, result.warnings} == {[], []}
      assert result.files["mix.exs"] =~ ~r/\{:lazy_html, "[^"]+"\}/
    end
  end

  # An application whose author moved it to Vite, without `phoenix_vite`: other names, its own tags, a fixed name for
  # the entry.
  @own_vite """
  import tailwindcss from "@tailwindcss/vite";
  import {
    defineConfig,
    loadEnv,
  } from "vite";

  export default defineConfig(({ mode }) => {
    const env = loadEnv(mode, "..", "");

    return {
      base: env.ASSET_BASE || "/",
      publicDir: false,
      plugins: [tailwindcss()],
      server: { port: 5200, strictPort: true },
      build: {
        outDir: "../priv/static",
        emptyOutDir: false,
        rollupOptions: {
          input: { app: "js/app.js" },
          output: { entryFileNames: "assets/js/[name].js" },
        },
      },
    };
  });
  """

  @own_package """
  {
    "private": true,
    "dependencies": {
      "phoenix": "file:../deps/phoenix",
      "phoenix_html": "file:../deps/phoenix_html",
      "phoenix_live_view": "file:../deps/phoenix_live_view"
    },
    "devDependencies": {
      "@tailwindcss/vite": "^4.1.0",
      "vite": "^8.4.6"
    }
  }
  """

  defp own_vite(new) do
    new
    |> put("assets/vite.config.js", @own_vite)
    |> put(@package, @own_package)
    |> Shapes.replace(
      @layout,
      ~s|defer phx-track-static type="text/javascript"|,
      ~s|type="module"|
    )
    |> Shapes.replace(
      "config/dev.exs",
      ~r/    esbuild: .*\n    tailwind: .*\n/,
      ~s|    node: ["node_modules/.bin/vite", cd: Path.expand("../assets", __DIR__)]\n|
    )
  end

  describe "an application with a Vite setup of its own in assets/" do
    test "keeps it and gets Gizzard, whose imports go after an import of several lines (1)", %{
      new: new
    } do
      files = own_vite(new)
      result = install!(files)

      assert_changed(result, @added ++ ["assets/vite.config.js"])
      assert result.warnings == []

      assert result.files["assets/vite.config.js"] =~
               ~s|} from "vite";\nimport solid from "@solidjs/vite-plugin";\nimport gizzard from "gizzard/vite";\n\n|

      assert result.files["assets/vite.config.js"] =~ "plugins: [gizzard(solid), tailwindcss()],"
      assert result.files["config/dev.exs"] =~ "node: ["
      # It does not know how that layout and that configuration go together, and says so.
      assert printed(result) =~ "Your Vite setup was kept. Check that your root layout loads"
      assert printed(result) =~ "mix.exs has `phoenix_vite`"
    end

    # On the disk: `Igniter.Test` has read every file before, and Igniter treats those otherwise.
    test "and a Hello.tsx of its own keeps that too", %{new: new} do
      files = put(own_vite(new), "assets/solid/Hello.tsx", "// mine\n")

      Shapes.in_app(named_gizzard(files), fn ->
        %{issues: [], rewrite: rewrite} = igniter_install(Igniter.new())
        changed = for source <- rewrite, Rewrite.Source.updated?(source), do: source.path
        assert "assets/js/app.js" in changed
        refute "assets/solid/Hello.tsx" in changed
      end)
    end

    test "has the packages installed, and again after an install that failed (5)", %{new: new} do
      first = install!(own_vite(new))
      npm = {"cmd", ["npm", "--prefix", "assets", "install"]}

      # Before the types, so that a failed install stops there and nothing says that Gizzard is installed.
      assert npm in first.tasks

      again = Shapes.install(first.files)
      assert again.changed == []
      assert again.tasks == [npm]

      done = put(first.files, "assets/node_modules/gizzard/package.json", "{}")
      assert Shapes.install(done).tasks == []
    end

    test "with another package manager is told to install the packages (5)", %{new: new} do
      result = Shapes.install(put(own_vite(new), "assets/pnpm-lock.yaml", ""))

      refute Enum.any?(result.tasks, &match?({"cmd", _}, &1))
      assert [warning] = result.warnings
      assert warning =~ "did not install the packages"
      assert warning =~ "assets/pnpm-lock.yaml"
      assert printed(result) =~ "Gizzard is not installed completely"
    end

    test "is told that its Vite goes from 5 to 8 (5)", %{new: new} do
      files = Shapes.replace(own_vite(new), @package, "^8.4.6", "^5.4.0")
      result = install!(files)

      assert result.files[@package] =~ ~s|"vite": "^8.4.6"|
      assert printed(result) =~ ~s|raised vite from "^5.4.0" to "^8.4.6" in assets/package.json|
    end

    test "gets the port of its Vite server for server rendering (6)", %{new: new} do
      result = install!(own_vite(new), ["--ssr"])

      assert result.warnings == []

      assert result.files["assets/vite.config.js"] =~
               ~s|server: { origin: "http://localhost:5200", port: 5200, strictPort: true },|

      assert result.files["config/dev.exs"] =~
               ~s|{Gizzard.SSR.Vite, url: "http://localhost:5200"}|
    end

    for {what, from, to} <- [
          {"from the environment", "port: 5200", "port: Number(env.VITE_PORT)"},
          {"on a server with TLS", "port: 5200", "https: true, port: 5200"}
        ] do
      test "whose port is #{what} is told to write it (6)", %{new: new} do
        files =
          Shapes.replace(own_vite(new), "assets/vite.config.js", unquote(from), unquote(to))

        result = install!(files, ["--ssr"])

        assert result.files["assets/vite.config.js"] == files["assets/vite.config.js"]
        refute result.files["config/dev.exs"] =~ "Gizzard.SSR.Vite"
        assert [dev, vite] = Enum.sort(result.warnings)
        assert dev =~ "added no server rendering to config/dev.exs"
        assert vite =~ ~s|origin: "http://localhost:<port>",|
      end
    end

    test "whose layout loads a file that Vite does not write is told the tags (2)", %{new: new} do
      files =
        Shapes.replace(
          own_vite(new),
          "assets/vite.config.js",
          ~s|output: { entryFileNames: "assets/js/[name].js" },|,
          ""
        )

      result = install!(files)
      assert [warning] = result.warnings
      assert warning =~ "loads /assets/js/app.js, a file that Vite does not write"
      assert warning =~ "<PhoenixVite.Components.assets"
      # Which those tags need.
      refute printed(result) =~ "You can remove it"
    end

    # Each file that has no place for a line is left as it is, and the lines are printed.
    for {what, from, to, line} <- [
          {"an empty `gizzard()`", "plugins: [tailwindcss()]",
           "plugins: [gizzard(), tailwindcss()]",
           "In `plugins`, in place of `gizzard()`, which throws GZ701"},
          {"`plugins` in shorthand and another list of that name", "plugins: [tailwindcss()],",
           "plugins, css: { postcss: { plugins: [] } },", "In `plugins`, unless it is there"},
          {"plugins that a spread may replace", "strictPort: true },",
           "strictPort: true },\n    ...shared,", "In `plugins`, unless it is there"},
          {"the name `solid` for something else", "const env =",
           "const { solid } = {};\n  const env =", ~s|import solid from "@solidjs/vite-plugin";|}
        ] do
      test "with #{what} keeps its file, and the lines are printed (minor)", %{new: new} do
        files =
          Shapes.replace(own_vite(new), "assets/vite.config.js", unquote(from), unquote(to))

        result = install!(files)

        assert result.files["assets/vite.config.js"] == files["assets/vite.config.js"]
        assert [warning] = result.warnings
        assert warning =~ "added nothing to assets/vite.config.js"
        assert warning =~ unquote(line)
        assert printed(result) =~ "Gizzard is not installed completely"
      end
    end

    # `gizzard(solid)` applies that plugin, and twice is once too often.
    test "that has Solid's plugin is told to put Gizzard's in its place", %{new: new} do
      files =
        own_vite(new)
        |> Shapes.replace(
          "assets/vite.config.js",
          "import tailwindcss",
          ~s|import solidPlugin from "@solidjs/vite-plugin";\nimport tailwindcss|
        )
        |> Shapes.replace(
          "assets/vite.config.js",
          "[tailwindcss()]",
          "[solidPlugin(), tailwindcss()]"
        )

      result = install!(files)
      assert result.files["assets/vite.config.js"] == files["assets/vite.config.js"]
      assert [warning] = result.warnings
      assert warning =~ "In `plugins`, in place of `solidPlugin()`"
      assert warning =~ "gizzard(solidPlugin),"
    end

    test "and app.ts gets the lines there", %{new: new} do
      {entry, files} = Map.pop!(own_vite(new), @app_js)

      files =
        files
        |> put("assets/js/app.ts", entry)
        |> Shapes.replace("assets/vite.config.js", "js/app.js", "js/app.ts")

      result = install!(files)
      assert result.warnings == []
      assert result.files["assets/js/app.ts"] =~ "hooks: {...islands, ...colocatedHooks},"
    end

    test "but its package.json in the project's root is refused", %{new: new} do
      {package, files} = Map.pop!(own_vite(new), @package)

      assert_refused(
        put(files, "package.json", package),
        "GZ703",
        "there is package.json in the project's root, and none in assets/"
      )
    end
  end

  describe "an application that `phoenix_vite` moved to Vite before" do
    test "is installed", %{new: new} do
      files = Shapes.install(new, [], "phoenix_vite.install").files
      result = install!(files, ["--ssr"])

      assert_changed(result, @added ++ ~w(assets/vite.config.mjs config/prod.exs))
      assert result.warnings == []
      assert {"cmd", ["npm", "--prefix", "assets", "install"]} in result.tasks
      refute printed(result) =~ "You can remove it"
    end

    test "with Bun is installed, and told to install the packages", %{new: new} do
      files = Shapes.install(new, ["--bun"], "phoenix_vite.install").files
      assert [warning] = install!(files).warnings
      assert warning =~ "because the `bun` package is of another package manager"
    end
  end

  # What `mix phx.new` 1.7.21 writes in the places that the installer reads or changes and 1.8 writes differently.
  # `phx_new` 1.7 cannot be a dependency beside 1.8. Its Tailwind is 3, which the tests below decide on.
  defp phoenix_1_7(new) do
    new
    |> Map.delete("assets/tsconfig.json")
    |> Shapes.replace(@app_js, ~r/^import .* from "phoenix-colocated.*\n/m, "")
    |> Shapes.replace(@app_js, ",\n  hooks: {...colocatedHooks},\n", "\n")
    |> Shapes.replace(@app_js, ~r/^const (?=csrfToken|liveSocket)/m, "let ")
    |> Shapes.replace(
      "mix.exs",
      ~r/deps: deps\(\),\n.*compilers: .*\n.*listeners: .*\n/,
      "deps: deps()\n"
    )
    |> Shapes.replace("mix.exs", ~r/^ *\{:daisyui,.*?\},\n/ms, "")
    |> Shapes.replace("mix.exs", ~r/\{:lazy_html, .*\}/, ~s|{:floki, ">= 0.30.0", only: :test}|)
    |> Shapes.replace(@layout, "/assets/js/app.js", "/assets/app.js")
    |> Shapes.replace(@layout, "/assets/css/app.css", "/assets/app.css")
    |> Shapes.replace(
      "config/config.exs",
      ~r/~w\(js\/app\.js .*\)/,
      "~w(js/app.js --bundle --target=es2017 --outdir=../priv/static/assets --external:/fonts/* --external:/images/*)"
    )
  end

  describe "an application that Phoenix 1.7 generated" do
    test "with Tailwind 4 is told the tags of its layout, which it would lose its scripts without (2)",
         %{new: new} do
      files = phoenix_1_7(new)
      result = Shapes.install(files)

      assert result.files[@layout] == files[@layout]
      # It has none of these, and each is as in a new application of 1.8.
      assert result.files["assets/tsconfig.json"] =~ ~s|"jsxImportSource": "@solidjs/web"|
      assert result.files["mix.exs"] =~ "Mix.compilers() ++ [:gizzard]"
      assert result.files[@app_js] =~ "hooks: {...islands}"

      # The first is of `phoenix_vite`, for a package that 1.7 does not have.
      assert ["Failed to remove dependency :daisyui" <> _, warning] = result.warnings
      assert warning =~ "#{@layout}, which loads /assets/app.js, a file that Vite does not write"
      assert printed(result) =~ "Gizzard is not installed completely. 2 steps are left for you"

      # Done as it says, the application is complete.
      [tags] = Regex.run(~r/<PhoenixVite.*\/>/s, warning)
      Shapes.assert_parses(result.files, files)

      # The getting started guide shows the same ones, with the names of the example application.
      shown =
        "test/support/layout_tags.html.heex"
        |> File.read!()
        |> String.replace(
          ["DemoWeb", ":demo"],
          &%{"DemoWeb" => "MyAppWeb", ":demo" => ":my_app"}[&1]
        )

      assert String.split(shown) == String.split(tags)

      result.files
      |> Shapes.replace(@layout, ~r/<link phx-track-static.*?<\/script>/s, tags)
      |> Shapes.assert_compiles()
    end

    test "with Tailwind 3 is refused (2)", %{new: new} do
      files =
        new
        |> phoenix_1_7()
        |> put("assets/tailwind.config.js", "module.exports = {}\n")
        |> put("assets/css/app.css", ~s|@import "tailwindcss/base";\n|)

      assert_refused(files, "GZ703", "assets/tailwind.config.js is for Tailwind 3")

      assert_refused(
        Map.delete(files, "assets/tailwind.config.js"),
        "GZ703",
        "assets/css/app.css is for Tailwind 3"
      )
    end
  end

  # On the disk, because `Igniter.Test` adds a .gitignore.
  test "an application without a .gitignore, tsconfig.json or package.json gets them", %{new: new} do
    # `phoenix_vite` needs a .gitignore too.
    Shapes.in_app(named_gizzard(Map.delete(new, ".gitignore")), fn ->
      %{issues: [], rewrite: rewrite} = igniter_install(Igniter.new())

      assert Rewrite.Source.get(Rewrite.source!(rewrite, ".gitignore"), :content) ==
               "/priv/ssr/\n"
    end)

    files = Map.drop(own_vite(new), [".gitignore", "assets/tsconfig.json", @package])

    Shapes.in_app(named_gizzard(files), fn ->
      %{issues: [], rewrite: rewrite} = igniter_install(Igniter.new())
      content = &(rewrite |> Rewrite.source!(&1) |> Rewrite.Source.get(:content))

      assert content.(".gitignore") == "/priv/ssr/\n"

      assert {:ok, %{"include" => ["js/**/*" | _]}} =
               JSON.decode(content.("assets/tsconfig.json"))

      assert {:ok, %{"dependencies" => %{"gizzard" => _}}} = JSON.decode(content.(@package))
    end)
  end

  describe "an application that builds its assets its own way is refused (3)" do
    for {what, path, from, to, found} <- [
          {"a second esbuild entry", "config/config.exs", "~w(js/app.js ",
           "~w(js/app.js js/admin.js ",
           "the esbuild profile :my_app has the argument js/admin.js"},
          {"an esbuild loader", "config/config.exs", "--alias:@=.)",
           "--alias:@=. --loader:.svg=text)",
           "the esbuild profile :my_app has the argument --loader:.svg=text"},
          {"arguments that are not written out", "config/config.exs", ~r/~w\(js\/app\.js .*\)/,
           ~s|String.split("js/app.js --bundle")|,
           ~s|the esbuild profile :my_app has the argument String.split("js/app.js --bundle")|},
          {"a second esbuild profile", "config/config.exs", ~s|version: "0.25.4",|,
           ~s|version: "0.25.4",\n  admin: [args: ~w(js/admin.js)],|,
           "config/config.exs has not one profile for esbuild"},
          {"a second Tailwind profile", "config/config.exs", "config :tailwind,",
           "config :tailwind,\n  admin: [args: ~w(--input=assets/css/admin.css)],",
           "config/config.exs has not one profile for tailwind"},
          {"an environment variable for esbuild", "config/config.exs", ~s|env: %{|,
           ~s|env: %{"API" => "x", |, "sets other variables than NODE_PATH"},
          {"a watcher of its own", "config/dev.exs", "  watchers: [",
           ~s|  watchers: [\n    sass: {DartSass, :install_and_run, [:default, ~w(--watch)]},|,
           "config/dev.exs has the watcher :sass"},
          # So the names of chunks need not be known in priv/static/.
          {"chunks of esbuild", "config/config.exs", "--alias:@=.)", "--alias:@=. --splitting)",
           "the esbuild profile :my_app has the argument --splitting"},
          {"chunks in the watcher", "config/dev.exs", "--sourcemap=inline --watch)",
           "--sourcemap=inline --watch --splitting)",
           "the esbuild watcher in config/dev.exs has the argument --splitting"},
          {"chunks in an alias", "mix.exs", ~s|"esbuild my_app --minify"|,
           ~s|"esbuild my_app --minify --splitting"|,
           ~s|the alias :"assets.deploy" in mix.exs runs "esbuild my_app --minify --splitting"|},
          {"a step of its own in an alias", "mix.exs", ~s|"phx.digest"|,
           ~s|"phx.digest",\n        "sitemap.generate"|,
           ~s|the alias :"assets.deploy" in mix.exs runs "sitemap.generate"|},
          {"the bun package", "mix.exs", "      {:bandit, ",
           ~s|      {:bun, "~> 1.4", runtime: Mix.env() == :dev},\n      {:bandit, |,
           "the `bun` package is a dependency"}
        ] do
      test "with #{what}", %{new: new} do
        files = Shapes.replace(new, unquote(path), unquote(Macro.escape(from)), unquote(to))
        assert_refused(files, "GZ703", unquote(found))
      end
    end

    test "with a static_url of its own, which is all that has to go", %{new: new} do
      from = "  watchers: ["
      to = ~s|  static_url: [host: "cdn.local"],\n  watchers: [|
      files = Shapes.replace(new, "config/dev.exs", from, to)

      issue = assert_refused(files, "GZ703", "config/dev.exs sets static_url")
      assert issue =~ "Remove that line"
      refute issue =~ "Move the build to Vite"
    end

    for path <- ~w(vite.config.ts vite.config.mjs package.json) do
      test "with #{path} in the project's root", %{new: new} do
        issue =
          assert_refused(put(new, unquote(path), "{}\n"), "GZ703", "there is #{unquote(path)} in")

        assert issue =~ "which it keeps and adds to"
        assert issue =~ "the getting started guide has every step"
      end
    end

    for path <- ~w(assets/package.json assets/build.js) do
      test "with #{path}", %{new: new} do
        assert_refused(put(new, unquote(path), "{}\n"), "GZ703", "there is #{unquote(path)}")
      end
    end

    test "with app.ts, which `phoenix_vite` does not read (minor)", %{new: new} do
      {entry, files} = Map.pop!(new, @app_js)
      files = put(files, "assets/js/app.ts", entry)
      assert_refused(files, "GZ703", "the entry file is assets/js/app.ts")
    end

    test "generated without Tailwind, whose stylesheets Vite would delete" do
      assert_refused(
        Shapes.new(["--no-tailwind"]),
        "GZ703",
        "there is no assets/css/app.css, so the stylesheets are in priv/static/"
      )
    end
  end

  # `phoenix_vite.install` moves the files of priv/static/, except these, and then Vite's build empties that directory.
  # On the disk, because in memory there are no links and no files that are not text.
  describe "an application with files that Vite's first build would delete is refused:" do
    defp assert_kept(files, named, prepare \\ fn -> :ok end) do
      Shapes.in_app(named_gizzard(files), fn ->
        prepare.()
        error = assert_raise Mix.Error, fn -> igniter_install(Igniter.new()) end
        assert error.message =~ "gizzard GZ703: `mix gizzard.install` stopped and changed no file"
        assert error.message =~ "may have added gizzard and phoenix_vite to mix.exs and mix.lock"
        listed = for "    " <> path <- String.split(error.message, "\n"), do: path
        assert listed == named
        error.message
      end)
    end

    test "a dotfile, and what is not of a build in priv/static/assets/", %{new: new} do
      files =
        new
        |> put("priv/static/.well-known/assetlinks.json", "[]")
        |> put("priv/static/assets/fonts/mine.woff2", <<255, 0, 1>>)
        |> put("priv/static/assets/js/analytics.js", "")
        |> put("priv/static/assets/data.json", "{}")
        |> put("priv/static/assets/data.json.gz", <<31, 139>>)
        # Named as `mix phx.digest` names files, and not by it.
        |> put("priv/static/assets/theirs-#{String.duplicate("a", 32)}.js", "")
        |> put("priv/static/docs/moved.pdf", <<255, 0, 1>>)

      message =
        assert_kept(files, [
          "priv/static/.well-known/assetlinks.json",
          "priv/static/assets/data.json",
          "priv/static/assets/data.json.gz",
          "priv/static/assets/fonts/mine.woff2",
          "priv/static/assets/js/analytics.js",
          "priv/static/assets/theirs-#{String.duplicate("a", 32)}.js"
        ])

      assert message =~ "Move each to the same path under assets/public/"
    end

    test "a link, behind which `phoenix_vite` would take the files away", %{new: new} do
      assert_kept(new, ["priv/static/broken", "priv/static/shared"], fn ->
        File.mkdir_p!("shared")
        File.write!("shared/theirs.txt", "theirs")
        File.ln_s!("../../shared", "priv/static/shared")
        File.ln_s!("nowhere", "priv/static/broken")
      end)
    end

    test "a file that is in assets/public/ too", %{new: new} do
      files = put(new, "assets/public/robots.txt", "mine\n")
      message = assert_kept(files, ["priv/static/robots.txt"])
      assert message =~ "These are in assets/public/ too, at the same path. Delete one of the two"
    end

    for {link, target} <- [{"priv/static", "../shared"}, {"priv", "shared"}] do
      test "#{link}/ itself, where it is a link", %{new: new} do
        message =
          assert_kept(new, [unquote(link)], fn ->
            File.rename!(unquote(link), "shared")
            File.ln_s!(unquote(target), unquote(link))
          end)

        assert message =~ "Put a directory in place of the link"
      end
    end

    test "a file in priv/ssr/, with a Vite setup of its own too", %{new: new} do
      for files <- [new, own_vite(new)] do
        message = assert_kept(put(files, "priv/ssr/mine.js", ""), ["priv/ssr/mine.js"])
        assert message =~ "Move them to another directory"
      end
    end

    # Whatever file of Vite's configuration has the plugin.
    test "but not what Gizzard's own build wrote in priv/ssr/", %{new: new} do
      files =
        own_vite(new)
        |> put("assets/solid/gizzard.gen.ts", "")
        |> put("priv/ssr/server.mjs", "")

      Shapes.in_app(named_gizzard(files), fn ->
        assert igniter_install(Igniter.new()).issues == []
      end)
    end

    test "but not for what a build and the system wrote, or an empty directory", %{new: new} do
      built =
        for path <- ~w(app.js app.css js/app.js js/app.js.map js/app.css css/app.css),
            into: %{"priv/static/.DS_Store" => ""},
            do: {"priv/static/assets/#{path}", ""}

      Shapes.in_app(named_gizzard(Map.merge(new, built)), fn ->
        File.mkdir_p!("priv/static/uploads")
        assert igniter_install(Igniter.new()).issues == []
      end)
    end

    test "but not with a Vite setup of its own, where nothing is moved", %{new: new} do
      files = put(own_vite(new), "priv/static/.well-known/assetlinks.json", "[]")

      Shapes.in_app(named_gizzard(files), fn ->
        assert %{issues: [], moves: moves} = igniter_install(Igniter.new())
        assert moves == %{}
      end)
    end
  end

  # A file of the user, by what happens to it when the installer runs: `phoenix_vite` moves it, or the installer stops
  # for it. Many are named as a build names files.
  @yours %{
    "fonts/Inter-SemiBold.woff2" => :moved,
    "images/photo-1024x768.jpg" => :moved,
    "images/IMG-20240615.jpg" => :moved,
    "docs/invoice-2024-001.pdf" => :moved,
    "docs/annual report.pdf" => :moved,
    "js/sdk-VERSION2.js" => :moved,
    ".well-known/assetlinks.json" => :named,
    "assets/sdk-VERSION2.js" => :named,
    "assets/vendor/jquery-3.7.1.min.js" => :named,
    # Its directory is in .gitignore.
    "uploads/avatar-DK3x9aB2.png" => :ignored
  }

  # What tools leave in priv/static/, as real applications had it.
  @esbuild ~w(assets/css/app.css assets/js/app.js)
  @digest String.duplicate("0a", 16)
  @digested ~w(cache_manifest.json assets/css/app-#{@digest}.css assets/css/app-#{@digest}.css.gz assets/css/app.css.gz
               assets/js/app-#{@digest}.js assets/js/app-#{@digest}.js.gz assets/js/app.js.gz
               favicon-#{@digest}.ico images/logo-#{@digest}.svg images/logo-#{@digest}.svg.gz images/logo.svg.gz
               robots-#{@digest}.txt robots-#{@digest}.txt.gz robots.txt.gz)
  # `mix assets.deploy` writes the same as `mix assets.build` then.
  @vite ~w(.vite/manifest.json assets/Hello-CA675vGb.js assets/app-C1JOZcRU.js assets/app-DDI3lk9G.css
           assets/web-ZFItmU_D.js favicon.ico images/logo.svg robots.txt)
  @vite_manifest JSON.encode!(%{
                   "js/app.js" => %{
                     "file" => "assets/app-C1JOZcRU.js",
                     "css" => ["assets/app-DDI3lk9G.css"]
                   },
                   "solid/Hello.tsx" => %{"file" => "assets/Hello-CA675vGb.js"},
                   "_web.js" => %{"file" => "assets/web-ZFItmU_D.js"}
                 })

  describe "no file of the user is called safe that a build deletes, and no other is named:" do
    defp static(files, paths, content \\ ""),
      do: Enum.reduce(paths, files, &put(&2, "priv/static/#{&1}", content))

    defp yours(kinds), do: for({path, kind} <- Enum.sort(@yours), kind in kinds, do: path)

    defp with_uploads_ignored do
      File.write!(".gitignore", File.read!(".gitignore") <> "/priv/static/uploads/\n")
      {_, 0} = System.cmd("git", ["init", "-q"])
      :ok
    end

    for {state, built} <- [{"a new application", []}, {"after esbuild", @esbuild}] do
      test "the installer, on #{state}", %{new: new} do
        files = static(new, unquote(built))
        named = Enum.map(yours([:named]) ++ yours([:ignored]), &"priv/static/#{&1}")

        message =
          assert_kept(static(files, Map.keys(@yours), "mine"), named, &with_uploads_ignored/0)

        # `phoenix_vite` would let browsers keep them for a year in assets/, and publish the uploads.
        assert message =~ "another directory there, such as assets/public/fonts/"
        assert message =~ "git ignores these"
        assert message =~ "outside priv/static/"

        Shapes.in_app(named_gizzard(static(files, yours([:moved]))), fn ->
          with_uploads_ignored()
          assert %{issues: [], moves: moves} = igniter_install(Igniter.new())
          for path <- yours([:moved]), do: assert(moves["priv/static/#{path}"])
        end)
      end
    end

    # `phoenix_vite` would move the copies, and a browser would get robots.txt.gz after an edit of robots.txt.
    test "the installer, after `mix phx.digest`", %{new: new} do
      files = static(new, @esbuild ++ @digested ++ Map.keys(@yours))
      message = assert_kept(files, ["priv/static/cache_manifest.json"])
      assert message =~ "mix phx.digest.clean --all"
    end

    defp with_env(name, value) do
      before = System.get_env(name)

      on_exit(fn ->
        if before, do: System.put_env(name, before), else: System.delete_env(name)
      end)

      System.put_env(name, value)
    end

    test "the installer, where git prints more than the files", %{new: new} do
      with_env("GIT_TRACE", "1")
      files = static(new, ["uploads/a.png"])
      assert_kept(files, ["priv/static/uploads/a.png"], &with_uploads_ignored/0)
    end

    test "the installer, where git fails in a repository", %{new: new} do
      message =
        assert_kept(static(new, ["uploads/a.png"]), ["priv/static"], fn ->
          with_uploads_ignored()
          with_env("GIT_CONFIG_COUNT", "broken")
        end)

      assert message =~ "git did not say which files it ignores"
      assert message =~ "It answered: error: bogus count in GIT_CONFIG_COUNT"
      assert message =~ "until `git status` works here"
    end

    # Such as a scratch directory of another project. Else its own logo would be named.
    test "the installer, on an application that git ignores as a whole", %{new: new} do
      files = Map.new(named_gizzard(new), fn {path, content} -> {"tmp/app/#{path}", content} end)

      Shapes.in_app(put(files, ".gitignore", "/tmp/\n"), fn ->
        {_, 0} = System.cmd("git", ["init", "-q"])

        File.cd!("tmp/app", fn ->
          assert %{issues: [], moves: moves} = igniter_install(Igniter.new())
          assert moves["priv/static/images/logo.svg"]
        end)
      end)
    end

    test "the installer, without git", %{new: new} do
      Shapes.in_app(named_gizzard(static(new, ["uploads/a.png"])), fn ->
        with_uploads_ignored()
        with_env("PATH", "")
        assert %{issues: [], moves: moves} = igniter_install(Igniter.new())
        assert moves["priv/static/uploads/a.png"]
      end)
    end

    # The command deletes each file of that name, whoever wrote it.
    test "the installer, for a .gz that `mix phx.digest.clean --all` would delete", %{new: new} do
      manifest =
        JSON.encode!(%{
          "digests" =>
            for name <- ~w(data.csv backup.tar gone.csv robots.txt assets/js/app.js), into: %{} do
              {"#{name}-digested", %{"logical_path" => name}}
            end
        })

      files =
        new
        |> static(~w(data.csv backup.tar), "now")
        |> static(~w(data.csv.gz gone.csv.gz), :zlib.gzip("last year's"))
        |> static(~w(backup.tar.gz), "not even gzip")
        # Of `mix phx.digest`: the same as the file beside it, and of an older build.
        |> static(~w(robots.txt.gz), :zlib.gzip(new["priv/static/robots.txt"]))
        |> static(~w(assets/js/app.js.gz), :zlib.gzip("old"))
        |> static(~w(cache_manifest.json), manifest)

      message =
        assert_kept(files, [
          "priv/static/backup.tar.gz",
          "priv/static/data.csv.gz",
          "priv/static/gone.csv.gz",
          "priv/static/cache_manifest.json"
        ])

      assert message =~ "First move these to the same path under assets/public/"
    end

    # In place of the applications above, once it is installed: its public files are in assets/public/ too.
    defp installed(paths) do
      public =
        for path <- ~w(favicon.ico images/logo.svg robots.txt), do: {"assets/public/#{path}", ""}

      %{"assets/vite.config.mjs" => ""}
      |> Map.merge(Map.new(public))
      |> static(paths)
      |> Shapes.in_app(fn ->
        # What `phoenix_vite` writes, as far as this check reads it.
        File.write!(
          "assets/vite.config.mjs",
          ~s|export default { build: { manifest: true, outDir: "../priv/static", emptyOutDir: true } }|
        )

        if ".vite/manifest.json" in paths,
          do: File.write!("priv/static/.vite/manifest.json", @vite_manifest)

        Enum.find(Assets.checks(), &(&1.code == "GZ826"))
      end)
    end

    for {state, built, found} <- [
          {"after the install", [], :fail},
          # Of alpha.2, which moved the other copies and left these.
          {"after the install of a digested application",
           @esbuild ++ Enum.filter(@digested, &String.starts_with?(&1, "assets/")), :fail},
          {"after a build with Vite", @vite, :skip}
        ] do
      test "the doctor, #{state}" do
        assert %{status: :ok, message: message} = installed(unquote(built))
        assert message =~ "is in assets/public/ too, or has a name that a build writes"

        check = installed(unquote(built) ++ Map.keys(@yours))
        assert check.status == unquote(found)
        for path <- Map.keys(@yours), do: assert(check.message =~ "priv/static/#{path}")
        for path <- unquote(built), do: refute(check.message =~ "priv/static/#{path}")
      end
    end
  end

  describe "an application without what an Elixir change needs is refused:" do
    test "generated without assets" do
      assert_refused(Shapes.new(["--no-assets"]), "GZ704", "found no assets/js/app.js")
    end

    test "generated without LiveView" do
      assert_refused(
        Shapes.new(@plain ++ ["--no-live"]),
        "GZ704",
        "found no `socket \"/live\""
      )

      # With the dashboard it has the socket, and only its app.js does not connect.
      result = Shapes.install(Shapes.new(["--no-live"]))
      assert result.issues == []
      assert [warning] = result.warnings
      assert warning =~ "added nothing to assets/js/app.js, because Gizzard could not tell"
      assert warning =~ "it creates no LiveSocket"
    end

    test "without `phoenix_vite`, which `mix igniter.install` brings", %{new: new} do
      # As in a project that does not have it: there is no such task.
      loaded = Mix.Tasks.PhoenixVite.Install
      path = loaded |> :code.which() |> Path.dirname() |> String.to_charlist()
      on_exit(fn -> :code.add_pathz(path) end)
      :code.del_path(path)
      :code.purge(loaded)
      :code.delete(loaded)

      result = Shapes.install(new)
      assert result.changed == []
      assert [issue] = result.issues
      assert issue =~ "gizzard GZ703"
      assert issue =~ "Add {:phoenix_vite, \"~> 0.6\"} to deps"
    end

    test "whose endpoint `phoenix_vite` cannot change", %{new: new} do
      files =
        Shapes.replace(
          new,
          "lib/my_app_web/endpoint.ex",
          ~r/socket "\/live", Phoenix.LiveView.Socket,.*?\n\n/s,
          ~s|socket "/live", Phoenix.LiveView.Socket\n\n|
        )

      assert_refused(files, "GZ703", "`mix phoenix_vite.install` fails")
    end

    for {path, module} <- [
          {"lib/my_app_web/islands.ex", "MyAppWeb.Islands"},
          {"lib/my_app_web/live/hello_live.ex", "MyAppWeb.HelloLive"}
        ] do
      test "with #{path}, which has another module", %{new: new} do
        issue =
          assert_refused(
            put(new, unquote(path), "defmodule MyAppWeb.Mine do\nend\n"),
            "GZ704",
            "because #{unquote(path)} exists without the module #{unquote(module)}"
          )

        assert issue =~ "Give the file another name"
      end
    end

    @umbrella """
    defmodule Umbrella.MixProject do
      use Mix.Project
      def project, do: [apps_path: "apps", version: "0.1.0", deps: []]
    end
    """

    defp assert_no_umbrella(fun) do
      error =
        assert_raise Mix.Error, ~r/\Agizzard GZ704: .*this is an umbrella or an application/, fun

      assert error.message =~ "`ln -s ../../config config`"
      assert error.message =~ "in the umbrella's root"
      # It fails there too.
      refute error.message =~ "phoenix_vite.install"
    end

    # Its configuration is in the umbrella's own config/, whatever its mix.exs looks like.
    test "in an umbrella", %{new: new} do
      files = Map.new(named_gizzard(new), fn {path, content} -> {"apps/web/#{path}", content} end)

      Shapes.in_app(put(files, "mix.exs", @umbrella), fn ->
        File.cd!("apps/web", fn ->
          assert_no_umbrella(fn -> igniter_install(Igniter.new()) end)
        end)
      end)
    end

    # Igniter would refuse here itself, and `mix igniter.install` would exit with 0.
    test "at the root of an umbrella, where the doctor does not run either" do
      Shapes.in_app(%{"mix.exs" => @umbrella, ".formatter.exs" => "[]"}, fn ->
        Mix.Project.in_project(:gizzard_umbrella, ".", fn _ ->
          assert_no_umbrella(fn -> Install.run(["--yes"]) end)
          assert_raise Mix.Error, ~r/\Agizzard GZ828: /, fn -> Doctor.run([]) end
        end)
      end)
    end

    # Two projects side by side can share one.
    test "but not for a lock file in the directory above", %{new: new} do
      files =
        Shapes.replace(
          new,
          "mix.exs",
          ~s|version: "0.1.0",|,
          ~s|version: "0.1.0",\n      lockfile: "../mix.lock",|
        )

      assert Shapes.install(files).issues == []
    end

    test "without a router", %{new: new} do
      assert_refused(Map.delete(new, @router), "GZ704", "found no Phoenix router")
    end

    test "without an endpoint of the router", %{new: new} do
      files =
        Shapes.replace(new, "lib/my_app_web/endpoint.ex", "plug MyAppWeb.Router", "plug :route")

      assert_refused(files, "GZ704", "found no endpoint with `plug MyAppWeb.Router`")
    end
  end

  # The tests above read the issues, in Igniter's test mode. A command prints them, and Igniter would exit with 0.
  describe "an install that fails:" do
    setup %{new: new} do
      %{files: Map.delete(new, @router), refusal: ~r/\Agizzard GZ704: .* found no Phoenix router/}
    end

    # As `mix igniter.install` calls the installer. `test/install/` runs that command.
    defp igniter_install(igniter),
      do: Install.igniter(%{igniter | args: Install.parse_argv(["--yes"])})

    test "a refusal ends `mix igniter.install` with an error", %{files: files, refusal: refusal} do
      Shapes.in_app(files, fn ->
        assert_raise Mix.Error, refusal, fn -> igniter_install(Igniter.new()) end
      end)
    end

    test "a refusal ends `mix gizzard.install` with an error", %{files: files, refusal: refusal} do
      Shapes.in_app(files, fn ->
        assert_raise Mix.Error, refusal, fn -> Install.run(["--yes"]) end
      end)
    end

    test "a refusal prints the issues of the installers before it too", %{files: files} do
      earlier =
        Igniter.new()
        |> Igniter.add_issue("another package refuses")
        |> Igniter.add_issue(%RuntimeError{message: "with an exception"})

      Shapes.in_app(files, fn ->
        assert_raise Mix.Error,
                     ~r/\Aanother package refuses\n\nwith an exception\n\ngizzard GZ704/,
                     fn -> igniter_install(earlier) end
      end)
    end

    test "a refusal is an issue where another task composes the installer", %{files: files} do
      Shapes.in_app(files, fn ->
        composed = igniter_install(%{Igniter.new() | parent: "other.install"})
        assert ["gizzard GZ704" <> _] = composed.issues
      end)
    end

    # Outside test mode Igniter takes the application's name from this project.
    defp named_gizzard(files) do
      name = &(&1 |> String.replace("my_app", "gizzard") |> String.replace("MyApp", "Gizzard"))
      Map.new(files, fn {path, content} -> {name.(path), name.(content)} end)
    end

    test "an issue of another installer does not end this one", %{new: new} do
      Shapes.in_app(named_gizzard(new), fn ->
        igniter = igniter_install(Igniter.add_issue(Igniter.new(), "another package refuses"))
        assert igniter.issues == ["another package refuses"]
        assert Enum.any?(igniter.notices, &(&1 =~ "Gizzard is installed"))
      end)
    end

    # Igniter writes one file after the other, stops at the first that fails, and `mix igniter.install` exits with 0.
    test "what cannot be written is found before anything is", %{new: new} do
      Shapes.in_app(named_gizzard(new), fn ->
        File.mkdir_p!("assets/solid")
        File.ln_s!("missing/Hello.tsx", "assets/solid/Hello.tsx")
        # A file where the directory of a new one goes.
        File.write!("lib/gizzard_web/live", "")
        assert obstacles() == ["assets/solid/Hello.tsx", "lib/gizzard_web/live"]
      end)
    end

    # Nothing is read-only to root.
    @tag skip: System.cmd("id", ["-u"]) == {"0\n", 0}
    test "so are read-only files, and directories where a file is made, moved or deleted", %{
      new: new
    } do
      read_only = ~w(assets/vendor lib/gizzard_web lib/gizzard_web/router.ex priv/static/images)

      Shapes.in_app(named_gizzard(new), fn ->
        modes = Map.new(read_only, &{&1, File.stat!(&1).mode})

        try do
          Enum.each(read_only, &File.chmod!(&1, Bitwise.band(modes[&1], 0o555)))
          assert obstacles() == read_only
        after
          Enum.each(modes, fn {path, mode} -> File.chmod!(path, mode) end)
        end
      end)
    end

    # A shell that takes a file away once Igniter says what it is about to do, after GZ705 found nothing.
    defmodule LateShell do
      @moduledoc false
      def info(message) do
        if IO.iodata_to_binary(IO.ANSI.format(message, false)) =~ "files will be moved" do
          File.mkdir_p!("assets/solid")
          File.ln_s!("missing/Hello.tsx", "assets/solid/Hello.tsx")
        end
      end

      def error(_message), do: :ok
      def cmd(command, _options \\ []), do: raise("no task runs after a failed write: #{command}")
    end

    test "a write that fails all the same ends `mix gizzard.install` with status 1", %{new: new} do
      shell = Mix.shell()
      on_exit(fn -> Mix.shell(shell) end)
      Mix.shell(LateShell)

      Shapes.in_app(named_gizzard(new), fn ->
        # Some versions of Igniter print it past the shell.
        ExUnit.CaptureIO.capture_io(fn ->
          ExUnit.CaptureIO.capture_io(:stderr, fn ->
            assert catch_exit(Install.run(["--yes"])) == {:shutdown, 1}
          end)
        end)

        assert {:ok, _} = File.read_link("assets/solid/Hello.tsx")
      end)
    end

    # What is there when a write fails all the same: no file is moved or deleted, and one file is as it was.
    test "a run after one that stopped halfway does not call the application complete", %{
      new: new
    } do
      # Its formatter cannot be told of Gizzard here, which is no dependency of this project.
      complete = put(Shapes.install(new).files, ".formatter.exs", new[".formatter.exs"])
      unmoved = Map.filter(new, fn {path, _} -> path =~ ~r/^priv\/static\// end)
      halfway = complete |> Map.reject(&(elem(&1, 0) =~ "assets/public/")) |> Map.merge(unmoved)

      run = fn files ->
        Shapes.in_app(named_gizzard(files), fn -> igniter_install(Igniter.new()) end)
      end

      igniter = run.(Map.merge(halfway, Map.take(new, [@router])))
      assert [warning] = igniter.warnings
      assert warning =~ "which the next build with Vite deletes"
      assert warning =~ "    priv/static/images/logo.svg\n    priv/static/robots.txt"
      assert warning =~ "to the same path under assets/public/"
      assert warning =~ "restore the application from version control"
      assert Enum.any?(igniter.notices, &(&1 =~ "Gizzard is not installed completely"))
      assert Enum.any?(igniter.notices, &(&1 =~ ~s|live "/gizzard", GizzardWeb.HelloLive|))

      igniter = run.(Map.merge(halfway, Map.take(new, ["config/dev.exs"])))
      assert length(igniter.warnings) == 2
      assert Enum.any?(igniter.warnings, &(&1 =~ "vite: {PhoenixVite.Npm, :run"))

      # It says nothing of watchers that may be right, which the doctor skips.
      dev = Shapes.replace(new, "config/dev.exs", ~r/^    esbuild: .*\n/m, "    node: [],\n")
      igniter = run.(Map.merge(complete, Map.take(dev, ["config/dev.exs"])))
      assert igniter.warnings == []
      refute Enum.any?(igniter.notices, &(&1 =~ "watchers of"))

      # After a build it cannot know who wrote a file, and that is no step that is left.
      igniter = run.(put(halfway, "priv/static/.vite/manifest.json", "{}"))
      assert igniter.warnings == []
      assert Enum.any?(igniter.notices, &(&1 =~ "    priv/static/robots.txt"))
      refute Enum.any?(igniter.notices, &(&1 =~ "not installed completely"))

      # Complete, and with the example taken out.
      igniter = run.(complete)
      assert igniter.warnings == []
      refute Enum.any?(igniter.notices, &(&1 =~ "has no route"))

      igniter =
        complete
        |> Map.delete("lib/my_app_web/live/hello_live.ex")
        |> Shapes.replace(@router, ~r/^.*HelloLive.*\n/m, "")
        |> run.()

      refute Enum.any?(igniter.notices, &(&1 =~ "has no route"))
    end

    defp obstacles do
      error = assert_raise Mix.Error, fn -> igniter_install(Igniter.new()) end
      assert error.message =~ "gizzard GZ705: `mix gizzard.install` stopped and changed no file"
      assert error.message =~ "may have added gizzard and phoenix_vite"
      for "    " <> path <- String.split(error.message, "\n"), do: path
    end
  end

  describe "an application without a :browser pipeline (4)" do
    setup %{new: new} do
      %{files: Map.update!(new, @router, &String.replace(&1, ":browser", ":pages"))}
    end

    test "still compiles, and is told the route", %{files: files} do
      result = install!(files)

      assert result.files[@router] == files[@router]
      assert [warning] = result.warnings
      assert warning =~ "gizzard GZ704"
      assert warning =~ ~s|live "/gizzard", MyAppWeb.HelloLive|
      # There is no such page yet.
      refute printed(result) =~ "open /gizzard"
    end

    test "is told the plug as well with --ssr", %{files: files} do
      result = install!(files, ["--ssr"])

      assert result.files[@router] == files[@router]
      assert Enum.any?(result.warnings, &(&1 =~ "    plug Gizzard.SSR"))
      assert Enum.any?(result.warnings, &(&1 =~ ~s|live "/gizzard"|))
      assert printed(result) =~ "2 steps are left for you, in the warnings above"
    end
  end

  describe "an app.js that Gizzard's lines do not fit is left as it is (minor):" do
    for {what, from, to} <- [
          {"`ready` from a pattern", "const liveSocket =",
           "const { ready } = window.boot\nconst liveSocket ="},
          {"options that are spread in", "  hooks: {...colocatedHooks},", "  ...options,"},
          {"options that are spread over the hooks", "  hooks: {...colocatedHooks},",
           "  hooks: {...colocatedHooks},\n  ...options,"},
          {"a condition before the connect", "\nliveSocket.connect()",
           "\nif (window.live)\nliveSocket.connect()"}
        ] do
      test what, %{new: new} do
        files = Shapes.replace(new, @app_js, unquote(from), unquote(to))
        result = install!(files)

        # `phoenix_vite` changes the file, so this does not say that nothing did.
        assert result.files[@app_js] ==
                 ~s|import "vite/modulepreload-polyfill";\n| <>
                   String.replace(files[@app_js], "../vendor/topbar", "topbar")

        assert [warning] = result.warnings

        assert warning =~
                 "gizzard GZ702: `mix gizzard.install` added nothing to assets/js/app.js, because"

        assert warning =~ ~s|import {hooks as islands, ready} from "../solid/gizzard.gen"|
        assert warning =~ "hooks: {...islands},"
        assert warning =~ "await ready"
      end
    end
  end

  test "an application with a Dockerfile is told what fails in it, and nothing if nothing does",
       %{new: new} do
    generated =
      "FROM elixir AS builder\nRUN mix assets.setup\nCOPY assets assets\nRUN mix release\n"

    result = Shapes.install(put(new, "Dockerfile", generated))
    assert printed(result) =~ "your Dockerfile was not changed"
    assert printed(result) =~ "Move `COPY assets assets` above"

    good = File.read!("../examples/demo/Dockerfile")
    refute printed(Shapes.install(put(new, "Dockerfile", good), ["--ssr"])) =~ "Dockerfile"
  end

  test "an application without CoreComponents is told that form errors are not translated", %{
    new: new
  } do
    result = Shapes.install(Map.delete(new, "lib/my_app_web/components/core_components.ex"))
    assert printed(result) =~ "There is no MyAppWeb.CoreComponents"
  end
end
