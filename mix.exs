defmodule Gizzard.MixProject do
  use Mix.Project

  def project do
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

  def cli do
    [preferred_envs: ["test.all": :test, "test.browser": :test, "test.server": :test]]
  end

  def application do
    [
      extra_applications: [:logger]
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_env), do: ["lib"]

  defp deps do
    [
      {:phoenix, "~> 1.8"},
      {:phoenix_live_view, "~> 1.2"},
      {:lazy_html, "~> 0.1"},
      {:decimal, "~> 2.0 or ~> 3.0", optional: true},
      {:ecto, "~> 3.15", optional: true},
      {:ash, "~> 3.42", optional: true},
      {:ash_phoenix, "~> 2.3", only: :test},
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
      # The npm packages come first: the Elixir tests type-check generated files with `tsc`.
      "test.all": ["deps.get", "cmd npm ci", "test"] ++ browser,
      "test.browser": ["cmd npm ci" | browser],
      "test.server": ["run test/support/server.exs"]
    ]
  end
end
