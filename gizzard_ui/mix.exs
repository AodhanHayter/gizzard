defmodule GizzardUI.MixProject do
  use Mix.Project

  @version "0.1.0-alpha.1"
  @source_url "https://github.com/AodhanHayter/gizzard"

  def project do
    [
      app: :gizzard_ui,
      version: @version,
      elixir: "~> 1.20",
      deps: deps(),
      description: "Copies UI SDK components for Gizzard islands into a Phoenix application",
      source_url: @source_url,
      docs: [
        main: "readme",
        extras: ["README.md", "CHANGELOG.md", "LICENSE"],
        source_ref: "gizzard_ui-v#{@version}",
        source_url_pattern:
          "#{@source_url}/blob/gizzard_ui-v#{@version}/gizzard_ui/%{path}#L%{line}"
      ],
      package: [
        licenses: ["MIT"],
        links: %{"GitHub" => "#{@source_url}/tree/master/gizzard_ui"},
        files: ~w(lib priv mix.exs .formatter.exs README.md CHANGELOG.md LICENSE)
      ]
    ]
  end

  # `:mix` is not started, because the application is only a Mix task.
  def application, do: [extra_applications: [:logger]]

  defp deps do
    [
      # The first version with `createControl`, which the components use.
      {:gizzard, "~> 0.1.0-alpha.4"},
      {:ex_doc, "~> 0.40", only: :dev, runtime: false}
    ]
  end
end
