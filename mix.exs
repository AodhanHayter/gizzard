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
        deps: deps()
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
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false}
    ]
  end

  defp aliases do
    browser = [
      "cmd npx playwright install chromium firefox webkit",
      "cmd npm run test:browser"
    ]

    [
      # The npm packages and the bundles come first: the Elixir tests type-check generated files with `tsc`, and
      # render islands with the test application's server bundle.
      "test.all":
        ["deps.get", "cmd npm ci", "cmd npm run build", "cmd npm run build:test-app", "test"] ++
          browser,
      "test.browser": ["cmd npm ci" | browser],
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
