defmodule Gizzard.Install.DoctorTest do
  # `mix gizzard.doctor` on a generated application that Gizzard is installed in, with each thing broken in turn.
  # `mix test.install` runs it, with the network, and it needs port 5173.
  use ExUnit.Case, async: false

  alias Gizzard.InstallApp

  @moduletag :install
  @moduletag timeout: 1_200_000

  setup_all do
    app = InstallApp.new!("doctor")
    InstallApp.vendor!(app)
    InstallApp.mix!(app, ["igniter.install", "gizzard@path:deps/gizzard", "--ssr", "--yes"])
    InstallApp.mix!(app, ["compile", "--warnings-as-errors"])

    InstallApp.serve!(
      System.find_executable("npm"),
      ["exec", "--", "vite"],
      Path.join(app, "assets"),
      [5173],
      [{"MIX_BUILD_PATH", Path.join(app, "_build/dev")}]
    )

    %{app: app}
  end

  # The checks by their codes, and the exit status.
  defp doctor(app, env \\ []) do
    {output, status} = InstallApp.stdout(app, ["gizzard.doctor", "--format", "json"], env)
    # The last line: Mix prints before it when it compiles a dependency that a test has touched.
    json = output |> String.trim() |> String.split("\n") |> List.last()

    assert {:ok, %{"ok" => ok, "checks" => checks}} = JSON.decode(json),
           "the last line is not JSON:\n#{output}"

    assert ok == (status == 0)
    {Enum.group_by(checks, & &1["code"]), status}
  end

  # One thing broken: the check with `code` fails with that fix, and the exit status is 1.
  defp assert_broken(app, path, change, code, message, fix) do
    original = InstallApp.read!(app, path)
    changed = change.(original)
    assert changed != original, "#{path} was not changed:\n#{original}"
    InstallApp.write!(app, path, changed)

    try do
      {checks, status} = doctor(app)

      assert status == 1

      assert [check | _] = Enum.filter(checks[code] || [], &(&1["status"] == "fail")),
             inspect(checks, pretty: true)

      assert check["message"] =~ message
      assert check["fix"] =~ fix
      check
    after
      InstallApp.write!(app, path, original)
    end
  end

  defp without(text), do: &String.replace(&1, text, "")
  defp replaced(from, to), do: &String.replace(&1, from, to)

  test "a healthy application is all ok", %{app: app} do
    {checks, status} = doctor(app)

    assert status == 0, inspect(checks, pretty: true)

    assert Enum.sort(Map.keys(checks)) ==
             ~w(GZ101 GZ201 GZ801 GZ802 GZ803 GZ804 GZ805 GZ806 GZ807 GZ808 GZ809 GZ810 GZ811 GZ812 GZ813 GZ814 GZ817
                GZ818 GZ820 GZ826)

    assert Enum.all?(Enum.concat(Map.values(checks)), &(&1["status"] == "ok")),
           inspect(checks, pretty: true)

    assert [%{"message" => message}] = checks["GZ820"]
    assert message =~ "<.hello> renders on the server through Gizzard.SSR.Vite"
  end

  test "in text, one line for each check, the fix under a failure, and the count", %{app: app} do
    assert {output, 0} = InstallApp.stdout(app, ["gizzard.doctor"])
    assert output =~ "ok    GZ812  compilers: :gizzard is listed"

    assert output =~
             "ok    GZ811  assets/js/app.js waits for the islands before it connects (read from assets/js/app.js)"

    assert output =~ ~r/^No problems\.$/m

    original = InstallApp.read!(app, "assets/js/app.js")
    InstallApp.write!(app, "assets/js/app.js", String.replace(original, "await ready\n", ""))

    try do
      assert {output, 1} = InstallApp.stdout(app, ["gizzard.doctor"])

      assert output =~
               ~r/^FAIL  GZ811  assets\/js\/app\.js connects before islands hydrate \(read from assets\/js\/app\.js\) at assets\/js\/app\.js:\d+\n      Add at the top level of the module, before `liveSocket\.connect\(\)`: await ready$/m

      assert output =~ ~r/^1 problem\.$/m
    after
      InstallApp.write!(app, "assets/js/app.js", original)
    end
  end

  test "the entry file", %{app: app} do
    path = "assets/js/app.js"

    check =
      assert_broken(
        app,
        path,
        without("await ready\n"),
        "GZ811",
        "connects before islands hydrate",
        "await ready"
      )

    assert check["file"] == path
    assert check["line"] > 1

    assert_broken(
      app,
      path,
      without("...islands, "),
      "GZ810",
      "does not give the island hooks",
      "hooks: {...islands},"
    )

    assert_broken(
      app,
      path,
      without(~s|import {hooks as islands, ready} from "../solid/gizzard.gen"\n|),
      "GZ809",
      "does not import the island hooks",
      ~s|from "../solid/gizzard.gen"|
    )
  end

  test "the Vite and TypeScript configuration", %{app: app} do
    assert_broken(
      app,
      "assets/vite.config.mjs",
      without("gizzard(solid),"),
      "GZ807",
      "does not have gizzard(solid)",
      "gizzard(solid)"
    )

    assert_broken(
      app,
      "assets/tsconfig.json",
      replaced("@solidjs/web", "react"),
      "GZ808",
      "does not have Solid's jsxImportSource",
      ~s|"jsxImportSource": "@solidjs/web"|
    )
  end

  test "the Mix project", %{app: app} do
    assert_broken(
      app,
      "mix.exs",
      without(" ++ [:gizzard]"),
      "GZ812",
      "does not list :gizzard",
      "++ [:gizzard]"
    )

    assert_broken(
      app,
      "mix.exs",
      replaced("[:phoenix_live_view] ++ Mix.compilers()", "Mix.compilers()"),
      "GZ812",
      "lost :phoenix_live_view",
      "[:phoenix_live_view]"
    )

    assert_broken(
      app,
      "config/dev.exs",
      replaced(", :gizzard]", "]"),
      "GZ813",
      "does not reload with :gizzard",
      "reloadable_compilers"
    )

    assert_broken(
      app,
      "mix.exs",
      replaced(~s|"assets.deploy": [|, ~s|"assets.deploy": ["phx.digest", |),
      "GZ814",
      "runs mix phx.digest",
      "Remove phx.digest"
    )
  end

  test "the declarations", %{app: app} do
    assert_broken(
      app,
      "assets/solid/gizzard.gen.ts",
      &(&1 <> "// edited\n"),
      "GZ201",
      "is stale",
      "mix gizzard.types"
    )

    check =
      assert_broken(
        app,
        "lib/my_app_web/islands.ex",
        replaced("solid :hello", ~s|solid :hello, from: "Nowhere.tsx"|),
        "GZ101",
        "<.hello> has no component at assets/solid/Nowhere.tsx",
        "Create the file"
      )

    assert check["file"] == "lib/my_app_web/islands.ex"
    assert check["line"] > 1
  end

  test "server rendering", %{app: app} do
    assert_broken(
      app,
      "lib/my_app_web/router.ex",
      without("plug Gizzard.SSR"),
      "GZ817",
      "no router has plug",
      "plug Gizzard.SSR"
    )

    assert_broken(
      app,
      "mix.exs",
      replaced(~r/\{:lazy_html, "[^"]*"/, "\\0, only: :test"),
      "GZ818",
      "not a dependency in every environment",
      "without only:"
    )

    assert_broken(
      app,
      "lib/my_app_web/router.ex",
      replaced("plug Gizzard.SSR", "plug Gizzard.SSR, nonce: :csp_nonce"),
      "GZ819",
      "no root layout has the csp-nonce meta tag",
      ~s|<meta property="csp-nonce" nonce={@conn.assigns[:csp_nonce]} />|
    )

    assert_broken(
      app,
      "assets/solid/Hello.tsx",
      replaced("const [clicks", "document.title = props.name;\n  const [clicks"),
      "GZ820",
      "<.hello> does not render on the server through Gizzard.SSR.Vite",
      "Do not read the browser"
    )
  end

  test "the packages", %{app: app} do
    other = "assets/node_modules/topbar/node_modules/solid-js/package.json"
    InstallApp.write!(app, other, ~s|{"name": "solid-js", "version": "1.9.21"}|)

    try do
      {checks, 1} = doctor(app)

      assert Enum.any?(checks["GZ806"], fn check ->
               check["message"] == "2 copies of solid-js are installed (1.9.21, 2.0.6)" and
                 check["fix"] =~ "npm --prefix assets ls solid-js"
             end),
             inspect(checks["GZ806"])
    after
      File.rm_rf!(Path.join(app, "assets/node_modules/topbar/node_modules"))
    end

    # A checkout of Gizzard has packages of its own, which `gizzard()` leaves out of the bundle.
    own = "deps/gizzard/node_modules/solid-js/package.json"
    InstallApp.write!(app, own, ~s|{"name": "solid-js", "version": "2.0.6"}|)

    try do
      {checks, 0} = doctor(app)
      assert Enum.all?(checks["GZ806"], &(&1["status"] == "ok")), inspect(checks["GZ806"])
    after
      File.rm_rf!(Path.join(app, "deps/gizzard/node_modules"))
    end

    assert_broken(
      app,
      "deps/gizzard/package.json",
      replaced(~s|"version": "0.1.0-alpha.4"|, ~s|"version": "0.0.9"|),
      "GZ805",
      "is version 0.0.9, and the dependency is 0.1.0-alpha.4",
      "npm --prefix assets install"
    )

    assert_broken(
      app,
      "deps/phoenix_live_view/package.json",
      replaced(~r/"version": "[^"]*"/, ~s|"version": "1.0.0"|),
      "GZ803",
      "the LiveView JavaScript client is 1.0.0",
      "file:../deps/phoenix_live_view"
    )
  end

  # As `mix phx.gen.release --docker` writes its steps.
  @dockerfile """
  FROM elixir AS builder
  COPY mix.exs mix.lock ./
  RUN mix assets.setup
  COPY lib lib
  RUN mix compile
  COPY assets assets
  RUN mix assets.deploy
  RUN mix release

  FROM debian AS final
  COPY --from=builder /app/_build/prod/rel/my_app ./
  """

  test "a Dockerfile", %{app: app} do
    path = Path.join(app, "Dockerfile")
    File.write!(path, @dockerfile)

    try do
      {checks, 1} = doctor(app)
      assert [%{"status" => "fail", "line" => 3, "fix" => fix}] = checks["GZ821"]
      assert fix =~ "Move `COPY assets assets` above"

      assert [
               %{
                 "status" => "fail",
                 "message" => "the Dockerfile has no Node in the stage that builds"
               }
             ] = checks["GZ822"]

      File.write!(
        path,
        @dockerfile
        |> String.replace(
          "RUN mix assets.setup\n",
          "COPY --from=node /usr/local/bin/node /usr/local/bin/node\n"
        )
        |> String.replace("COPY assets assets\n", "")
        |> String.replace(
          "RUN mix compile\n",
          "COPY assets assets\nRUN mix assets.setup\nRUN mix compile\n"
        )
      )

      {checks, 1} = doctor(app)
      assert [%{"status" => "ok"}] = checks["GZ821"]

      assert [
               %{
                 "message" =>
                   "the Dockerfile has no Node in the final stage, which renders on the server"
               }
             ] = checks["GZ822"]

      File.write!(
        path,
        File.read!(path) <> "COPY --from=node /usr/local/bin/node /usr/local/bin/node\n"
      )

      {checks, 0} = doctor(app)
      assert [%{"status" => "ok"}] = checks["GZ822"]
    after
      File.rm!(path)
    end
  end

  test "an application that does not compile is still checked for what can be read", %{app: app} do
    broken = "lib/my_app_web/broken.ex"
    InstallApp.write!(app, broken, "defmodule MyAppWeb.Broken do\n")

    try do
      {checks, 1} = doctor(app)
      assert [%{"status" => "fail", "message" => message}] = checks["GZ823"]
      assert message =~ "the application does not compile"
      assert [%{"status" => "ok"}] = checks["GZ811"]
      refute checks["GZ812"]
    after
      File.rm!(Path.join(app, broken))
    end
  end

  test "in production, the built server bundle renders through the Node pool", %{app: app} do
    env = [
      {"MIX_ENV", "prod"},
      {"DATABASE_URL", "ecto://postgres:postgres@localhost/my_app"},
      {"SECRET_KEY_BASE", String.duplicate("s", 64)}
    ]

    InstallApp.mix!(app, ["deps.get", "--only", "prod"], env)
    InstallApp.mix!(app, ["compile"], env)

    InstallApp.cmd!("npm", ["exec", "--", "vite", "build"], Path.join(app, "assets"), [
      {"MIX_BUILD_PATH", Path.join(app, "_build/prod")}
    ])

    {checks, 0} = doctor(app, env)
    assert [%{"status" => "ok", "message" => message}] = checks["GZ820"]
    assert message =~ "renders on the server through Gizzard.SSR.Node"

    File.rm!(Path.join(app, "priv/ssr/server.mjs"))
    {checks, 1} = doctor(app, env)
    assert [%{"status" => "fail", "fix" => "Run vite build" <> _}] = checks["GZ820"]

    # On a machine without the variables of production. The code compiles, and the rest is still checked.
    {checks, 1} = doctor(app, Enum.reject(env, &(elem(&1, 0) == "DATABASE_URL")))
    refute checks["GZ823"]
    assert [%{"status" => "skip", "message" => message}] = checks["GZ825"]
    assert message =~ "DATABASE_URL is missing"
    assert [%{"status" => "ok"}] = checks["GZ812"]

    # The plug alone renders nothing.
    path = "config/prod.exs"
    original = InstallApp.read!(app, path)

    InstallApp.write!(
      app,
      path,
      String.replace(original, ~r/^config :gizzard,\s+ssr:.*?\}\}\n/ms, "")
    )

    try do
      {checks, 1} = doctor(app, env)
      assert [%{"status" => "fail", "message" => message, "fix" => fix}] = checks["GZ817"]
      assert message =~ "no adapter is configured in production"
      assert fix =~ "config/prod.exs"
    after
      InstallApp.write!(app, path, original)
    end
  end

  test "without a development server, rendering is skipped, not passed or failed", %{app: app} do
    path = "config/dev.exs"
    original = InstallApp.read!(app, path)
    InstallApp.write!(app, path, String.replace(original, "localhost:5173\"", "localhost:5999\""))

    try do
      {checks, status} = doctor(app)

      assert status == 0
      assert [%{"status" => "skip", "fix" => "Start mix phx.server" <> _}] = checks["GZ820"]
    after
      InstallApp.write!(app, path, original)
    end
  end
end
