defmodule UiKit.MixProject do
  use Mix.Project

  def project do
    [
      app: :ui_kit,
      version: "0.1.0",
      elixir: "~> 1.20",
      aliases: aliases(),
      deps: deps(),
      compilers: [:phoenix_live_view] ++ Mix.compilers() ++ [:gizzard],
      listeners: [Phoenix.CodeReloader]
    ]
  end

  def application, do: [mod: {UiKit.Application, []}, extra_applications: [:logger]]

  defp deps do
    [
      # An application names a version from Hex. This one lives in Gizzard's repository.
      {:gizzard, path: "../../gizzard", override: true},
      {:phoenix, "~> 1.8.19"},
      {:phoenix_html, "~> 4.1"},
      {:phoenix_live_view, "~> 1.2.0"},
      {:phoenix_live_reload, "~> 1.2", only: :dev},
      {:phoenix_vite, "~> 0.6"},
      {:phoenix_ecto, "~> 4.7"},
      {:ecto, "~> 3.15"},
      {:lazy_html, ">= 0.1.0"},
      {:bandit, "~> 1.5"}
    ]
  end

  defp aliases do
    [
      setup: ["deps.get", "assets.setup"],
      "assets.setup": ["phoenix_vite.npm assets ci"],
      "assets.build": ["phoenix_vite.npm vite build"]
    ]
  end
end
