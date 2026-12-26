defmodule Gizzard.MixProject do
  use Mix.Project

  # `GIZZARD_LIVE_VIEW=main` runs everything against the `main` branch of LiveView, with dependencies, a build and
  # a lock file of its own, all under `tmp/`.
  @live_view_main System.get_env("GIZZARD_LIVE_VIEW") == "main"

  def project do
    paths() ++
      [
        app: :gizzard,
        version: "0.1.0",
        elixir: "~> 1.20",
        elixirc_paths: elixirc_paths(Mix.env()),
        start_permanent: Mix.env() == :prod,
        aliases: aliases(),
        deps: deps(),
        docs: docs(),
        description: "SolidJS 2 islands in Phoenix LiveView",
        package: package()
      ]
  end

  if @live_view_main do
    defp paths do
      [
        lockfile: "tmp/live_view_main/mix.lock",
        deps_path: "tmp/live_view_main/deps",
        build_path: "tmp/live_view_main/_build"
      ]
    end

    # Overrides, because the requirement of `ash_phoenix` does not match a development version.
    defp live_view do
      {:phoenix_live_view,
       github: "phoenixframework/phoenix_live_view", branch: "main", override: true}
    end
  else
    defp paths, do: []
    defp live_view, do: {:phoenix_live_view, "~> 1.2"}
  end

  def cli do
    [
      preferred_envs: [
        "test.all": :test,
        "test.browser": :test,
        "test.example": :test,
        guides: :test,
        "test.install": :test,
        "test.server": :test
      ]
    ]
  end

  def application do
    [
      mod: {Gizzard.Application, []},
      # `:inets` is for the development adapter's HTTP client.
      extra_applications: [:logger, :inets]
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_env), do: ["lib"]

  defp deps do
    [
      {:phoenix, "~> 1.8"},
      live_view(),
      # For `Gizzard.SSR` and `Gizzard.Test`. Optional as in LiveView, because `mix phx.new` asks for it in tests
      # only, and Mix refuses a second, unrestricted requirement.
      {:lazy_html, "~> 0.1", optional: true},
      {:telemetry, "~> 1.0"},
      {:decimal, "~> 2.0 or ~> 3.0", optional: true},
      # For `mix gizzard.install` only.
      {:igniter, "~> 0.9", optional: true},
      {:ecto, "~> 3.15", optional: true},
      {:ash, "~> 3.42", optional: true},
      {:ash_phoenix, "~> 2.3", only: :test},
      {:phoenix_ecto, "~> 4.7", only: :test},
      # The SAT solver that Ash policies need.
      {:simple_sat, "~> 0.1", only: :test},
      {:bandit, "~> 1.0", only: :test},
      # The installer's tests run it in memory on what `mix phx.new` writes.
      {:phx_new, "~> 1.8", only: :test, runtime: false},
      {:phoenix_vite, "~> 0.6", only: :test, runtime: false},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:ex_doc, "~> 0.40", only: :dev, runtime: false},
      # Validates the usage rules that applications' agents read.
      {:usage_rules, "~> 1.3", only: :dev, runtime: false}
    ]
  end

  # `priv/static/` is built by `npm run build`, which the `hex.build` and `hex.publish` aliases run first.
  defp package do
    [
      licenses: ["MIT"],
      links: %{},
      files: ~w(lib priv/static mix.exs package.json .formatter.exs README.md CHANGELOG.md LICENSE
                usage-rules.md usage-rules)
    ]
  end

  @guides ~w(getting-started declaring-islands events-and-pushes streams slots forms-and-uploads server-rendering
             ash testing deployment troubleshooting)

  defp docs do
    [
      main: "readme",
      extras:
        ["README.md"] ++
          Enum.map(@guides, &"guides/#{&1}.md") ++ ["docs/codes.md", "CHANGELOG.md", "LICENSE"],
      groups_for_extras: [Guides: ~r{guides/}],
      groups_for_modules: [
        "Declaring islands": [Gizzard, Gizzard.Type, Gizzard.Info, ~r/^Gizzard\.Island/],
        "Server rendering": [~r/^Gizzard\.SSR/],
        Testing: [~r/^Gizzard\.Test/],
        Errors: [Gizzard.EncodeError]
      ]
    ]
  end

  defp aliases do
    browser = [
      "cmd npx playwright install chromium firefox webkit",
      "cmd npm run test:browser"
    ]

    # The example application, with its own dependencies: compiled, type-checked, tested and driven in Chromium.
    # `GIZZARD_LIVE_VIEW` is this repository's own, so it is emptied for it.
    demo = "cmd --cd examples/demo env GIZZARD_LIVE_VIEW= "

    example = [
      demo <> "MIX_ENV=dev mix deps.get",
      demo <> "MIX_ENV=dev mix compile --warnings-as-errors",
      demo <> "MIX_ENV=dev mix assets.setup",
      "cmd --cd examples/demo/assets npm exec -- tsc -p .",
      demo <> "MIX_ENV=test mix test --warnings-as-errors",
      "cmd npx playwright test -c examples/demo/playwright.config.ts"
    ]

    # A package without the built JavaScript installs and then does nothing.
    package = ["cmd npm ci", "cmd npm run build"]

    [
      "hex.build": package ++ ["hex.build"],
      "hex.publish": package ++ ["hex.publish"],
      # The npm packages and the bundles come first: the Elixir tests type-check generated files with `tsc`, and
      # render islands with the test application's server bundle.
      "test.all":
        ["deps.get", "cmd npm ci", "cmd npm run build", "cmd npm run build:test-app", "test"] ++
          browser ++
          [
            "test.example",
            "cmd env MIX_ENV=dev mix docs --warnings-as-errors",
            "cmd env MIX_ENV=dev mix usage_rules.validate usage-rules.md usage-rules/*.md"
          ],
      "test.browser": ["cmd npm ci" | browser],
      guides: ["run --no-start -e Gizzard.Guides.write!()"],
      "test.example":
        ["cmd npm ci", "cmd npm run build", "cmd npx playwright install chromium"] ++ example,
      # Gizzard installed into generated applications: minutes, and the network.
      "test.install": [
        "deps.get",
        "cmd npm ci",
        "cmd npm run build",
        "cmd npx playwright install chromium",
        "test --only install"
      ],
      "test.server": ["run test/support/server.exs"]
    ]
  end
end
