defmodule Gizzard.Install.BaselineTest do
  # The setup of a fresh `phx.new` application by hand, step by step, without Gizzard's installer. It is the
  # installer's specification: what fails here is wrong in Gizzard or in the guides. `mix test.install` runs it, with
  # the network, and it needs ports 4000, 4750 and 5173.
  use ExUnit.Case, async: false

  alias Gizzard.InstallApp

  @moduletag :install
  @moduletag timeout: 1_200_000

  @island %{
    island: "hello",
    text: "Hello, Gizzard!",
    click: ["Clicked 0 times", "Clicked 1 times"],
    ssr: true
  }

  test "a fresh application works in development and in a release, with server rendering" do
    app = InstallApp.new!("baseline")
    InstallApp.vendor!(app)
    dependencies(app)
    InstallApp.mix!(app, ["deps.get"])
    InstallApp.mix!(app, ["phoenix_vite.install", "--yes"])
    elixir(app)
    assets(app)

    InstallApp.mix!(app, ["compile", "--warnings-as-errors"])
    InstallApp.mix!(app, ["assets.setup"])
    InstallApp.tsc!(app)

    refute InstallApp.dev!(app, "/gizzard", @island) =~ "gizzard GZ"
    refute InstallApp.release!(app, "/gizzard", @island) =~ "gizzard GZ"
  end

  defp dependencies(app) do
    # Gizzard needs `lazy_html` in every environment, and Mix refuses the two declarations together.
    InstallApp.replace!(
      app,
      "mix.exs",
      ~s|{:lazy_html, ">= 0.1.0", only: :test},|,
      ~s|{:lazy_html, ">= 0.1.0"},
      {:gizzard, path: "vendor/gizzard"},
      {:phoenix_vite, "~> 0.6"},
      {:igniter, "~> 0.9", only: [:dev, :test]},|
    )
  end

  defp elixir(app) do
    InstallApp.replace!(
      app,
      "mix.exs",
      "compilers: [:phoenix_live_view] ++ Mix.compilers(),",
      "compilers: [:phoenix_live_view] ++ Mix.compilers() ++ [:gizzard],"
    )

    InstallApp.write!(app, "lib/my_app_web/islands.ex", """
    defmodule MyAppWeb.Islands do
      use Gizzard

      @doc "A greeting with a button. Renders assets/solid/Hello.tsx."
      attr :name, :string, required: true
      solid :hello
    end
    """)

    InstallApp.write!(app, "lib/my_app_web/live/hello_live.ex", """
    defmodule MyAppWeb.HelloLive do
      use MyAppWeb, :live_view

      def mount(_params, _session, socket), do: {:ok, assign(socket, name: "Gizzard")}

      def render(assigns) do
        ~H"<.hello name={@name} />"
      end
    end
    """)

    InstallApp.replace!(
      app,
      "lib/my_app_web.ex",
      "import MyAppWeb.CoreComponents\n",
      "import MyAppWeb.CoreComponents\n      import MyAppWeb.Islands\n"
    )

    InstallApp.replace!(
      app,
      "lib/my_app_web/router.ex",
      "plug :put_secure_browser_headers\n",
      "plug :put_secure_browser_headers\n    plug Gizzard.SSR\n"
    )

    InstallApp.replace!(
      app,
      "lib/my_app_web/router.ex",
      ~s|get "/", PageController, :home\n|,
      ~s|get "/", PageController, :home\n    live "/gizzard", HelloLive\n|
    )

    InstallApp.replace!(app, "config/config.exs", "config :my_app,\n", """
    config :gizzard, :translate_error, {MyAppWeb.CoreComponents, :translate_error}

    config :my_app,
    """)

    # So that a change of a declaration rewrites gizzard.gen.ts while the server runs.
    InstallApp.replace!(app, "config/dev.exs", "watchers: [", """
    reloadable_compilers: [:phoenix_live_view, :gettext, :elixir, :app, :gizzard],
      watchers: [\
    """)

    InstallApp.replace!(app, "config/dev.exs", "config :my_app, dev_routes: true\n", """
    config :my_app, dev_routes: true

    config :gizzard, :ssr, {Gizzard.SSR.Vite, url: "http://localhost:5173"}
    """)

    InstallApp.replace!(app, "config/prod.exs", "# Force using SSL", """
    config :gizzard, :ssr, {Gizzard.SSR.Node, bundle: {:my_app, "priv/ssr/server.mjs"}}

    # Force using SSL\
    """)

    InstallApp.replace!(app, ".formatter.exs", ":phoenix]", ":phoenix, :gizzard]")
  end

  defp assets(app) do
    package = app |> InstallApp.read!("assets/package.json") |> JSON.decode!()

    package =
      package
      |> Map.update!(
        "dependencies",
        &Map.merge(&1, %{
          "gizzard" => "file:../vendor/gizzard",
          "solid-js" => "^2.0.6",
          "@solidjs/web" => "^2.0.6"
        })
      )
      |> Map.update!(
        "devDependencies",
        &Map.merge(&1, %{
          "@solidjs/vite-plugin" => "^3.0.1",
          "typescript" => "^7.1.2",
          # `phoenix_vite` asks for Vite 6.
          "vite" => "^8.4.6"
        })
      )

    InstallApp.write!(app, "assets/package.json", JSON.encode!(package))

    # Without `baseUrl`, which TypeScript 7 refuses. `preserveSymlinks`, so that the types of a package that npm links
    # from `deps/` find `solid-js` in `assets/node_modules`.
    InstallApp.write!(app, "assets/tsconfig.json", """
    {
      "compilerOptions": {
        "target": "es2022",
        "module": "preserve",
        "moduleResolution": "bundler",
        "lib": ["es2022", "dom", "dom.iterable"],
        "jsx": "preserve",
        "jsxImportSource": "@solidjs/web",
        "strict": true,
        "allowJs": true,
        "noEmit": true,
        "skipLibCheck": true,
        "preserveSymlinks": true
      },
      "include": ["js/**/*", "solid/**/*"]
    }
    """)

    InstallApp.replace!(app, "assets/vite.config.mjs", "export default defineConfig({", """
    import solid from "@solidjs/vite-plugin";
    import gizzard from "gizzard/vite";

    export default defineConfig({\
    """)

    InstallApp.replace!(
      app,
      "assets/vite.config.mjs",
      "plugins: [",
      "plugins: [\n    gizzard(solid),"
    )

    # A lazy part of an island asks Vite, not Phoenix, for its module.
    InstallApp.replace!(app, "assets/vite.config.mjs", "port: 5173,", """
    port: 5173,
        origin: "http://localhost:5173",\
    """)

    InstallApp.replace!(app, "assets/js/app.js", "const csrfToken", """
    import {hooks as islands, ready} from "../solid/gizzard.gen"

    const csrfToken\
    """)

    InstallApp.replace!(
      app,
      "assets/js/app.js",
      "{...colocatedHooks}",
      "{...colocatedHooks, ...islands}"
    )

    InstallApp.replace!(
      app,
      "assets/js/app.js",
      "\nliveSocket.connect()",
      "\nawait ready\nliveSocket.connect()"
    )

    InstallApp.write!(app, "assets/solid/Hello.tsx", """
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
    """)

    # Tailwind looks for class names only where this says.
    InstallApp.replace!(app, "assets/css/app.css", ~s|@source "../js";\n|, """
    @source "../js";
    @source "../solid";
    """)

    InstallApp.replace!(app, ".gitignore", "/priv/static/*\n", "/priv/static/*\n/priv/ssr/\n")
  end
end
