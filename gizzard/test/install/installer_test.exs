defmodule Gizzard.Install.InstallerTest do
  # `mix igniter.install gizzard` on generated applications, with no prompts: what a person or an agent runs. The
  # package stands in `deps/gizzard`, where a Hex dependency is. `mix test.install` runs it, with the network, and
  # it needs ports 4000, 4750, 5173 and 5200. `test/gizzard/installer_shapes_test.exs` covers more shapes, in memory.
  use ExUnit.Case, async: false

  alias Gizzard.InstallApp

  @moduletag :install
  @moduletag timeout: 1_200_000

  @island %{
    island: "hello",
    text: "Hello, Gizzard!",
    click: ["Clicked 0 times", "Clicked 1 times"]
  }

  defp install!(app, arguments) do
    InstallApp.vendor!(app)
    InstallApp.mix!(app, ["igniter.install", "gizzard@path:deps/gizzard", "--yes"] ++ arguments)
  end

  defp check!(app) do
    InstallApp.mix!(app, ["compile", "--warnings-as-errors"])
    InstallApp.tsc!(app)
  end

  # The same command again changes no file.
  defp unchanged!(app, arguments) do
    before = InstallApp.snapshot(app)
    InstallApp.mix!(app, ["igniter.install", "gizzard@path:deps/gizzard", "--yes"] ++ arguments)
    assert InstallApp.snapshot(app) == before
  end

  # What a person does over weeks, on the package that `mix hex.build` makes and not on the checkout, which has files
  # that a package may lack.
  test "a fresh application installs the built package, renders on the server once asked, and gets a new island" do
    # Without Ecto, so that the application's own tests run: there is no database here.
    app = InstallApp.new!(["--no-ecto"])
    build_package!(app)
    output = InstallApp.mix!(app, ["igniter.install", "gizzard@path:deps/gizzard", "--yes"])
    refute output =~ "GZ70", output
    # Where Phoenix's live reload looks.
    assert InstallApp.read!(app, "lib/my_app_web/live/hello_live.ex") =~ "MyAppWeb.HelloLive"

    check!(app)
    # Production too, where an application without server rendering has no `lazy_html`.
    prod = [{"MIX_ENV", "prod"}]
    InstallApp.mix!(app, ["deps.get", "--only", "prod"], prod)
    InstallApp.mix!(app, ["compile", "--warnings-as-errors"], prod)
    InstallApp.dev!(app, "/gizzard", Map.put(@island, :ssr, false))
    unchanged!(app, [])

    # The archive took Igniter out again, so the installer runs again the way it ran first.
    output =
      InstallApp.mix!(app, ["igniter.install", "gizzard@path:deps/gizzard", "--ssr", "--yes"])

    refute output =~ "GZ70", output

    unchanged!(app, ["--ssr"])
    generate_islands!(app)

    ssr = Map.put(@island, :ssr, true)

    server =
      InstallApp.serve!(System.find_executable("mix"), ["phx.server"], app, [4000, 5173])

    InstallApp.browser!("http://localhost:4000/gizzard", ssr)
    page = InstallApp.cmd!("curl", ["-s", "http://localhost:4000/gizzard"], app)
    # What the server render of the generated component holds.
    assert page =~ ~r/<solid-island ssr[^>]*data-name="price_tag"/
    assert page =~ "Tea"
    assert page =~ "[&quot;hot&quot;]" or page =~ ~s|["hot"]|
    assert page =~ ~r/<solid-island ssr[^>]*data-name="site_logo"/

    refute InstallApp.stop!(server) =~ "gizzard GZ"
    refute InstallApp.release!(app, "/gizzard", ssr) =~ "gizzard GZ"
  end

  defp build_package!(app) do
    package = Path.join(app, "deps/gizzard")

    InstallApp.cmd!("mix", ["hex.build", "--unpack", "-o", package], File.cwd!())

    files =
      for path <- Path.wildcard(Path.join(package, "**"), match_dot: true),
          File.regular?(path),
          do: Path.relative_to(path, package)

    for file <-
          ~w(priv/static/index.js priv/static/index.d.ts priv/static/server.js priv/static/vite.js
                   priv/static/runner.js package.json LICENSE usage-rules.md usage-rules/forms.md) do
      assert file in files, "the package has no #{file}"
    end

    refute Enum.any?(files, &(&1 =~ ~r{^(test|examples|tmp|assets|node_modules|guides|docs)/})),
           inspect(files)
  end

  defp generate_islands!(app) do
    # The application's own tests render its layout, on a checkout whose assets were never built.
    InstallApp.mix!(app, ["test"])

    output =
      InstallApp.mix!(
        app,
        ~w(gizzard.gen.island price_tag label:string cents:integer tags:list:string
                              note:nullable:string at:date paid:boolean)
      )

    assert output =~
             "Declared <.price_tag> in lib/my_app_web/islands.ex and wrote assets/solid/PriceTag.tsx."

    assert InstallApp.read!(app, "assets/solid/gizzard.gen.ts") =~
             "export interface PriceTagProps"

    # A second island, without attributes, under a name of two words.
    InstallApp.mix!(app, ["gizzard.gen.island", "site_logo"])

    InstallApp.replace!(
      app,
      "lib/my_app_web/live/hello_live.ex",
      "<.hello name={@name} />",
      ~s|<.hello name={@name} />\n    <.price_tag label="Tea" cents={250} tags={["hot"]} at={~D[2026-01-02]} paid={false} />\n    <.site_logo />|
    )

    InstallApp.mix!(app, ["format", "--check-formatted", "lib/my_app_web/islands.ex"])
    InstallApp.mix!(app, ["compile", "--warnings-as-errors"])
    InstallApp.tsc!(app)

    before = InstallApp.snapshot(app)

    for {arguments, reason} <- [
          {~w(price_tag), "GZ902: <.price_tag> is already declared"},
          {~w(link), "GZ902: <.link> would clash with the component of Phoenix.Component"},
          {~w(header),
           "GZ902: <.header> would clash with the component of MyAppWeb.CoreComponents"},
          {~w(Card), "GZ901: the island \"Card\" is not a name"},
          {~w(card size:huge), "GZ901: \"size:huge\" is not name:type"}
        ] do
      {output, status} = InstallApp.run(app, "mix", ["gizzard.gen.island" | arguments])
      assert status != 0
      assert output =~ reason
    end

    assert InstallApp.snapshot(app) == before
  end

  # Colocated hooks, hooks of another LiveView library, and a connect that waits for something of its own.
  @app_js """
  import "phoenix_html"
  import {Socket} from "phoenix"
  import {LiveSocket} from "phoenix_live_view"
  import {hooks as colocatedHooks} from "phoenix-colocated/my_app"
  import topbar from "../vendor/topbar"

  const Charts = {Chart: {mounted() { this.el.textContent = "chart" }}}
  const csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content")
  const liveSocket = new LiveSocket("/live", Socket, {
    params: {_csrf_token: csrfToken},
    hooks: {...colocatedHooks, ...Charts},
  })

  document.addEventListener("DOMContentLoaded", () => {
    liveSocket.connect()
  })
  window.liveSocket = liveSocket
  """

  test "an application with an app.js of its own gets instructions, and no part of them" do
    app = InstallApp.new!()
    InstallApp.write!(app, "assets/js/app.js", @app_js)
    # This one already uses Igniter, so that `mix gizzard.install` runs in it.
    InstallApp.replace!(
      app,
      "mix.exs",
      "{:bandit, ",
      ~s|{:igniter, "~> 0.6", only: [:dev, :test]},\n      {:bandit, |
    )

    output = install!(app, ["--ssr"])

    assert output =~ "Gizzard is not installed completely. One step is left for you", output

    # What `phoenix_vite` does to the file, and nothing of Gizzard's.
    assert InstallApp.read!(app, "assets/js/app.js") ==
             ~s|import "vite/modulepreload-polyfill";\n| <>
               String.replace(@app_js, "../vendor/topbar", "topbar")

    assert output =~ "gizzard GZ702: `mix gizzard.install` added nothing to assets/js/app.js",
           output

    # The lines to paste are indented under their step, which Igniter indents under its warning.
    lines = for [_, line] <- Regex.scan(~r/^ {8,}(\S.*)$/m, output), do: line

    assert lines == [
             ~s|import {hooks as islands, ready} from "../solid/gizzard.gen"|,
             "hooks: {...islands},",
             "await ready"
           ]

    # The rest is installed, and the printed lines are all that was missing.
    InstallApp.replace!(
      app,
      "assets/js/app.js",
      "import topbar",
      ~s|#{Enum.at(lines, 0)}\nimport topbar|
    )

    InstallApp.replace!(app, "assets/js/app.js", "...Charts}", "...Charts, ...islands}")

    InstallApp.replace!(
      app,
      "assets/js/app.js",
      ~s|document.addEventListener("DOMContentLoaded", () => {\n  liveSocket.connect()\n})|,
      "await ready\nliveSocket.connect()"
    )

    check!(app)
    refute InstallApp.dev!(app, "/gizzard", Map.put(@island, :ssr, true)) =~ "gizzard GZ"

    before = InstallApp.snapshot(app)
    output = InstallApp.mix!(app, ["gizzard.install", "--ssr", "--yes"])
    refute output =~ "GZ70", output
    assert InstallApp.snapshot(app) == before
  end

  test "an application that builds its assets its own way is not changed" do
    app = InstallApp.new!()
    InstallApp.write!(app, "assets/build.js", "// esbuild with the plugins of another library\n")
    InstallApp.vendor!(app)
    # The dependencies are added before any installer runs.
    installed = fn -> Map.drop(InstallApp.snapshot(app), ["mix.exs", "mix.lock"]) end
    before = installed.()

    {output, status} =
      InstallApp.run(app, "mix", ["igniter.install", "gizzard@path:deps/gizzard", "--yes"])

    assert output =~
             "gizzard GZ703: `mix gizzard.install` stopped and changed no file, because there is assets/build.js"

    assert status == 1, output
    assert installed.() == before
    # The archive has still taken out what it adds for the one command.
    refute InstallApp.read!(app, "mix.exs") =~ ":igniter"
  end

  # Vite as its documentation sets it up beside a server: no `phoenix_vite`, another port, an older version, and
  # files with names of its own.
  @vite_config """
  import tailwindcss from "@tailwindcss/vite";
  import {
    defineConfig,
  } from "vite";

  export default defineConfig(() => {
    return {
      publicDir: false,
      plugins: [
        tailwindcss(),
        { name: "stop-with-phoenix", configureServer: () => void process.stdin.resume() },
      ],
      server: { port: 5200, strictPort: true },
      resolve: {
        alias: { "phoenix-colocated": `${process.env.MIX_BUILD_PATH}/phoenix-colocated` },
      },
      build: {
        outDir: "../priv/static",
        emptyOutDir: false,
        rollupOptions: {
          input: ["js/app.js", "css/app.css"],
          output: {
            entryFileNames: "assets/js/[name].js",
            chunkFileNames: "assets/js/[name]-[hash].js",
            assetFileNames: "assets/css/[name][extname]",
          },
        },
      },
    };
  });
  """

  @vite_package """
  {
    "private": true,
    "dependencies": {
      "phoenix": "file:../deps/phoenix",
      "phoenix_html": "file:../deps/phoenix_html",
      "phoenix_live_view": "file:../deps/phoenix_live_view",
      "topbar": "^3.0.0"
    },
    "devDependencies": {
      "@tailwindcss/vite": "^4.1.0",
      "daisyui": "^5.0.0",
      "tailwindcss": "^4.1.0",
      "vite": "^6.3.0"
    }
  }
  """

  @vite_tags """
      <%= if Application.get_env(:my_app, :vite) do %>
        <script type="module" src="http://localhost:5200/@vite/client">
        </script>
        <script type="module" src="http://localhost:5200/js/app.js">
        </script>
        <link rel="stylesheet" href="http://localhost:5200/css/app.css" />
      <% else %>
        <script type="module" src={~p"/assets/js/app.js"}>
        </script>
        <link rel="stylesheet" href={~p"/assets/css/app.css"} />
      <% end %>
  """

  test "an application with a Vite setup of its own keeps it, and renders the example" do
    app = InstallApp.new!()
    InstallApp.write!(app, "assets/vite.config.js", @vite_config)
    InstallApp.write!(app, "assets/package.json", @vite_package)
    layout = "lib/my_app_web/components/layouts/root.html.heex"

    for {path, from, to} <- [
          {layout, ~r/^    <link phx-track-static.*?<\/script>\n/ms, @vite_tags},
          {"assets/js/app.js", "../vendor/topbar", "topbar"},
          {"assets/css/app.css", "daisyui/packages/bundle/daisyui-theme", "daisyui/theme"},
          {"assets/css/app.css", "daisyui/packages/bundle/daisyui", "daisyui"},
          {"mix.exs", ~r/^      \{:(?:esbuild|tailwind), .*\n/m, ""},
          {"mix.exs", ~r/"assets\.setup": \[.*?\n      \],/s,
           ~s|"assets.setup": ["cmd npm --prefix assets install"],|},
          {"config/config.exs", ~r/^# Configure (?:esbuild|tailwind).*?^  \]\n/ms, ""},
          {"config/dev.exs", ~r/^    esbuild: .*?\n    tailwind: .*?\n/m,
           ~s|    node: ["node_modules/vite/bin/vite.js", cd: Path.expand("../assets", __DIR__),\n| <>
             ~s|      env: [{"MIX_BUILD_PATH", Mix.Project.build_path()}]]\n|},
          {"config/dev.exs", "dev_routes: true", "dev_routes: true, vite: true"}
        ] do
      content = InstallApp.read!(app, path)
      changed = String.replace(content, from, to)
      assert changed != content, "#{path} does not hold #{inspect(from)}:\n#{content}"
      InstallApp.write!(app, path, changed)
    end

    tags = InstallApp.read!(app, layout)
    output = install!(app, ["--ssr"])

    refute output =~ "GZ70", output
    assert output =~ ~s|raised vite from "^6.3.0" to "^8.4.6"|
    assert output =~ "Your Vite setup was kept"
    assert InstallApp.read!(app, layout) == tags

    check!(app)
    island = Map.put(@island, :ssr, true)
    refute InstallApp.dev!(app, "/gizzard", island, 5200) =~ "gizzard GZ"
    refute InstallApp.release!(app, "/gizzard", island) =~ "gizzard GZ"
    unchanged!(app, ["--ssr"])

    # Nothing of this is broken, and the doctor does not say so.
    {output, status} = InstallApp.run(app, "mix", ["gizzard.doctor"])
    assert status == 0, output
    assert output =~ ~r/^skip  GZ814 /m
  end
end
