defmodule Gizzard.Install.InstallerTest do
  # `mix igniter.install gizzard` on generated applications, with no prompts: what a person or an agent runs. The
  # package stands in `deps/gizzard`, where a Hex dependency is. `mix test.install` runs it, with the network, and
  # it needs ports 4000, 4750 and 5173.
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

  test "a fresh application renders the example in the browser, and on the server once asked" do
    app = InstallApp.new!("installer")
    output = install!(app, [])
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

    check!(app)
    refute InstallApp.dev!(app, "/gizzard", Map.put(@island, :ssr, true)) =~ "gizzard GZ"
    refute InstallApp.release!(app, "/gizzard", Map.put(@island, :ssr, true)) =~ "gizzard GZ"
    unchanged!(app, ["--ssr"])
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
    app = InstallApp.new!("custom")
    InstallApp.write!(app, "assets/js/app.js", @app_js)
    # This one already uses Igniter, so that `mix gizzard.install` runs in it.
    InstallApp.replace!(
      app,
      "mix.exs",
      "{:bandit, ",
      ~s|{:igniter, "~> 0.9", only: [:dev, :test]},\n      {:bandit, |
    )

    output = install!(app, ["--ssr"])

    # What `phoenix_vite` does to the file, and nothing of Gizzard's.
    assert InstallApp.read!(app, "assets/js/app.js") ==
             ~s|import "vite/modulepreload-polyfill";\n| <>
               String.replace(@app_js, "../vendor/topbar", "topbar")

    assert output =~ "gizzard GZ702: `mix gizzard.install` did not change assets/js/app.js",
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
    app = InstallApp.new!("own_build")
    InstallApp.write!(app, "assets/build.js", "// esbuild with the plugins of another library\n")
    InstallApp.vendor!(app)
    # The dependencies are added before any installer runs.
    installed = fn -> Map.drop(InstallApp.snapshot(app), ["mix.exs", "mix.lock"]) end
    before = installed.()

    {output, _status} =
      InstallApp.run(app, "mix", ["igniter.install", "gizzard@path:deps/gizzard", "--yes"])

    assert output =~
             "gizzard GZ703: `mix gizzard.install` changed nothing, because assets/build.js"

    assert installed.() == before
  end
end
