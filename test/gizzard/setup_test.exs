defmodule Gizzard.SetupTest do
  # The changes that `mix gizzard.install` makes to files that are not Elixir. `test/install/` runs the installer on
  # generated applications. This covers the shapes of file that a person may have.
  use ExUnit.Case, async: true

  alias Gizzard.Setup.Entry
  alias Gizzard.Setup.JsonFiles
  alias Gizzard.Setup.Lines
  alias Gizzard.Setup.Step
  alias Gizzard.Setup.ViteConfig

  # What `mix phx.new` writes, without the comments that do not matter here.
  @app_js """
  import "phoenix_html"
  import {Socket} from "phoenix"
  import {LiveSocket} from "phoenix_live_view"
  import {hooks as colocatedHooks} from "phoenix-colocated/my_app"
  import topbar from "topbar"

  const liveSocket = new LiveSocket("/live", Socket, {
    longPollFallbackMs: 2500,
    hooks: {...colocatedHooks},
  })

  // connect if there are any LiveViews on the page
  liveSocket.connect()

  // >> liveSocket.disableLatencySim()
  window.liveSocket = liveSocket
  """

  defp apply!(content, steps) do
    assert {:ok, changed} = Step.apply(steps.(content), content)
    changed
  end

  defp entry(content), do: apply!(content, &Entry.steps/1)

  defp missing(content, steps \\ &Entry.steps/1) do
    assert {:manual, missing} = Step.apply(steps.(content), content)
    Enum.map(missing, & &1.line)
  end

  @import ~s|import {hooks as islands, ready} from "../solid/gizzard.gen"|
  @hooks "hooks: {...islands},"
  @await "await ready"

  describe "the entry file" do
    test "of a new application gets the three lines" do
      assert entry(@app_js) == """
             import "phoenix_html"
             import {Socket} from "phoenix"
             import {LiveSocket} from "phoenix_live_view"
             import {hooks as islands, ready} from "../solid/gizzard.gen"
             import {hooks as colocatedHooks} from "phoenix-colocated/my_app"
             import topbar from "topbar"

             const liveSocket = new LiveSocket("/live", Socket, {
               longPollFallbackMs: 2500,
               hooks: {...islands, ...colocatedHooks},
             })

             // connect if there are any LiveViews on the page
             await ready
             liveSocket.connect()

             // >> liveSocket.disableLatencySim()
             window.liveSocket = liveSocket
             """
    end

    test "that has them is left as it is" do
      once = entry(@app_js)
      assert entry(once) == once
      assert Enum.all?(Entry.steps(once), & &1.present?)
    end

    for {what, from, to} <- [
          {"no hooks of its own", "  hooks: {...colocatedHooks},\n", ""},
          {"hooks in a variable", "hooks: {...colocatedHooks},", "hooks: Hooks,"},
          {"hooks written over lines", "hooks: {...colocatedHooks},",
           "hooks: {\n    Chart: {mounted() { this.el.textContent = \"}\" }},\n  },"},
          {"an empty hooks object", "hooks: {...colocatedHooks},", "hooks: {},"},
          {"another library's hooks", "{...colocatedHooks}",
           "{...getHooks(Components), ...colocatedHooks}"},
          {"its socket under another name", "liveSocket", "socket"}
        ] do
      test "with #{what} gets them, and says so afterwards" do
        content = String.replace(@app_js, unquote(from), unquote(to))
        assert content != @app_js

        changed = entry(content)

        assert Enum.all?(Entry.steps(changed), & &1.present?)
        assert changed =~ "...islands"
      end
    end

    test "keeps the hooks that are there" do
      content = String.replace(@app_js, "hooks: {...colocatedHooks},", "hooks: Hooks,")
      assert entry(content) =~ "hooks: {...Hooks, ...islands},"
    end

    for {what, from, to} <- [
          {"connects inside a function", "liveSocket.connect()\n\n// >>",
           "function start() {\n  liveSocket.connect()\n}\nstart()\n\n// >>"},
          {"does not import LiveSocket by itself", "import {LiveSocket} from",
           "import {LiveSocket, ViewHook} from"},
          {"builds its hooks with a call", "hooks: {...colocatedHooks},", "hooks: buildHooks(),"},
          {"uses the name ready for something else", "const liveSocket",
           "const ready = 1\nconst liveSocket"}
        ] do
      test "that #{what} is not changed, and all three lines are printed" do
        content = String.replace(@app_js, unquote(from), unquote(to))
        assert content != @app_js

        assert missing(content) == [@import, @hooks, @await]
      end
    end

    test "prints only what it lacks" do
      content =
        @app_js
        |> entry()
        |> String.replace(
          "await ready\nliveSocket.connect()",
          "const go = () => liveSocket.connect()\ngo()"
        )

      assert missing(content) == [@await]
    end

    test "that waits with ready.then needs no await" do
      content =
        @app_js
        |> entry()
        |> String.replace(
          "await ready\nliveSocket.connect()",
          "ready.then(() => liveSocket.connect())"
        )

      assert Enum.all?(Entry.steps(content), & &1.present?)
    end

    test "with a line that is only in a comment does not count it" do
      content = String.replace(entry(@app_js), "\nawait ready", "\n// await ready")
      assert [%{present?: true}, %{present?: true}, %{present?: false}] = Entry.steps(content)
    end

    test "uses the names under which the file imports" do
      content =
        String.replace(
          @app_js,
          ~s|import topbar from "topbar"\n|,
          ~s|import topbar from "topbar"\nimport {hooks as solid, ready as hydrated} from "../solid/gizzard.gen"\n|
        )

      changed = entry(content)

      assert changed =~ "hooks: {...solid, ...colocatedHooks},"
      assert changed =~ "await hydrated\nliveSocket.connect()"
    end
  end

  @vite """
  import { defineConfig } from 'vite'
  import { phoenixVitePlugin } from 'phoenix_vite'

  export default defineConfig({
    server: {
      port: 5173,
      cors: { origin: "http://localhost:4000" },
    },
    plugins: [
      phoenixVitePlugin({
        pattern: /\\.(ex|heex)$/
      })
    ]
  });
  """

  describe "the Vite configuration" do
    test "gets the plugin, and for server rendering the origin" do
      changed = apply!(@vite, &ViteConfig.steps(&1, origin: 5173))

      assert changed =~
               ~s|import solid from "@solidjs/vite-plugin";\nimport gizzard from "gizzard/vite";\n\n|

      assert changed =~ "plugins: [\n    gizzard(solid),\n    phoenixVitePlugin({"
      assert changed =~ ~s|server: {\n    origin: "http://localhost:5173",\n    port: 5173,|
      assert Enum.all?(ViteConfig.steps(changed, origin: 5173), & &1.present?)
    end

    test "has no origin step without server rendering" do
      refute apply!(@vite, &ViteConfig.steps/1) =~ "origin: \"http://localhost:5173\""
    end

    test "with the plugin of Solid 1 is not changed" do
      content =
        String.replace(
          @vite,
          "'phoenix_vite'\n",
          "'phoenix_vite'\nimport solid from \"vite-plugin-solid\"\n"
        )

      assert missing(content, &ViteConfig.steps/1) == [
               ~s|import solid from "@solidjs/vite-plugin";|,
               ~s|import gizzard from "gizzard/vite";|,
               "gizzard(solid),"
             ]
    end

    test "without a list of plugins is not changed" do
      content = String.replace(@vite, "plugins: [", "plugins: plugins.concat([")
      assert "gizzard(solid)," in missing(content, &ViteConfig.steps/1)
    end
  end

  describe "app.css" do
    test "gets the components' directory where Tailwind does not look by itself" do
      css =
        ~s|@import "tailwindcss" source(none);\n@source "../css";\n@source "../js";\n\n.a {}\n|

      assert apply!(css, &Lines.stylesheet/1) ==
               ~s|@import "tailwindcss" source(none);\n@source "../css";\n@source "../js";\n@source "../solid";\n\n.a {}\n|
    end

    test "needs nothing where Tailwind does" do
      assert Lines.stylesheet(~s|@import "tailwindcss";\n|) == []
      assert Lines.stylesheet("body { margin: 0 }\n") == []
    end
  end

  test ".gitignore gets the server bundle, once, with or without a last line break" do
    for content <- ["/deps/\n", "/deps/"] do
      changed = apply!(content, &Lines.gitignore/1)
      assert changed == "/deps/\n/priv/ssr/\n"
      assert apply!(changed, &Lines.gitignore/1) == changed
    end
  end

  @package """
  {
    "name": "assets",
    "dependencies": {
      "phoenix": "file:../deps/phoenix",
      "topbar": "^3.0.0"
    },
    "devDependencies": {
      "daisyui": "^5.0.0",
      "vite": "^6.3.0"
    }
  }
  """

  describe "package.json" do
    test "gets the packages, keeps what is there and raises Vite to 8" do
      assert {:ok, changed} = JsonFiles.package(@package, "../deps/gizzard")

      assert JSON.decode!(changed) == %{
               "name" => "assets",
               "dependencies" => %{
                 "@solidjs/web" => "^2.0.6",
                 "gizzard" => "file:../deps/gizzard",
                 "phoenix" => "file:../deps/phoenix",
                 "solid-js" => "^2.0.6",
                 "topbar" => "^3.0.0"
               },
               "devDependencies" => %{
                 "@solidjs/vite-plugin" => "^3.0.1",
                 "daisyui" => "^5.0.0",
                 "typescript" => "^7.1.2",
                 "vite" => "^8.4.6"
               }
             }

      # The order of the keys stays, and a second run finds nothing to do.
      assert changed =~ ~r/"name".*"dependencies".*"devDependencies"/s
      assert JsonFiles.package(changed, "../deps/gizzard") == {:ok, changed}
    end

    test "keeps null, an empty object and a number as they were" do
      content =
        String.replace(
          @package,
          ~s|"name": "assets",|,
          ~s|"name": "assets", "a": null, "b": {}, "c": 1.5,|
        )

      assert {:ok, changed} = JsonFiles.package(content, "../deps/gizzard")
      assert %{"a" => nil, "b" => %{}, "c" => 1.5} = JSON.decode!(changed)
    end

    test "that asks for Solid 1 is not changed" do
      content = String.replace(@package, ~s|"topbar": "^3.0.0"|, ~s|"solid-js": "^1.9.0"|)

      assert {:manual, reason, lines} = JsonFiles.package(content, "../deps/gizzard")
      assert reason =~ ~s|"solid-js": "^1.9.0"|
      assert ~s|dependencies: "solid-js": "^2.0.6"| in lines
    end
  end

  @tsconfig """
  // Phoenix's own note.
  {
    "compilerOptions": {
      "baseUrl": ".",
      "paths": {
        "*": ["../deps/*"]
      },
      "allowJs": true,
      "noEmit": true
    },
    "include": ["js/**/*"]
  }
  """

  describe "tsconfig.json" do
    test "gets Solid's JSX and `solid/`, loses the generator's paths and keeps its comment" do
      assert {:ok, "// Phoenix's own note.\n" <> json = changed} = JsonFiles.tsconfig(@tsconfig)

      assert JSON.decode!(json) == %{
               "compilerOptions" => %{
                 "allowJs" => true,
                 "noEmit" => true,
                 "target" => "es2022",
                 "jsx" => "preserve",
                 "jsxImportSource" => "@solidjs/web",
                 "skipLibCheck" => true,
                 "preserveSymlinks" => true,
                 "module" => "preserve",
                 "moduleResolution" => "bundler"
               },
               "include" => ["js/**/*", "solid/**/*"]
             }

      assert JsonFiles.tsconfig(changed) == {:ok, changed}
    end

    test "loses the generator's note on the paths that it removes, and no other comment" do
      note = "// We include a generic paths alias to deps to mimic how esbuild resolves\n"

      assert {:ok, "{" <> _} =
               JsonFiles.tsconfig(String.replace(@tsconfig, "// Phoenix's own note.\n", note))
    end

    test "keeps paths that are the application's own" do
      content = String.replace(@tsconfig, ~s|"*": ["../deps/*"]|, ~s|"@/*": ["./js/*"]|)

      assert {:ok, changed} = JsonFiles.tsconfig(content)
      assert changed =~ ~s|"@/*"|
      assert changed =~ ~s|"baseUrl"|
    end

    test "for another library's JSX is not changed" do
      content = String.replace(@tsconfig, ~s|"allowJs": true,|, ~s|"jsx": "react-jsx",|)

      assert {:manual, reason, _} = JsonFiles.tsconfig(content)
      assert reason =~ "react-jsx"
    end

    test "with comments inside it is not changed" do
      content = String.replace(@tsconfig, ~s|"allowJs": true,|, "// mine\n\"allowJs\": true,")

      assert {:manual, "it is not plain JSON" <> _, _} = JsonFiles.tsconfig(content)
    end
  end
end
