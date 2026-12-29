defmodule Gizzard.MixProject do
  use Mix.Project

  @version "0.1.0-alpha.5"
  @source_url "https://github.com/AodhanHayter/gizzard"

  # `GIZZARD_LIVE_VIEW=main` runs everything against the `main` branch of LiveView, and `GIZZARD_DEPS=oldest` against
  # the versions in `@oldest`. Each has dependencies, a build and a lock file of its own, all under `tmp/`.
  @live_view_main System.get_env("GIZZARD_LIVE_VIEW") == "main"
  @oldest_deps not @live_view_main and System.get_env("GIZZARD_DEPS") == "oldest"

  @tmp (cond do
          @live_view_main -> "tmp/live_view_main"
          @oldest_deps -> "tmp/oldest"
          true -> "tmp"
        end)

  def project do
    paths() ++
      [
        app: :gizzard,
        version: @version,
        elixir: "~> 1.20",
        elixirc_paths: elixirc_paths(Mix.env()),
        start_permanent: Mix.env() == :prod,
        aliases: aliases(),
        deps: deps(),
        docs: docs(),
        description: "SolidJS 2 islands in Phoenix LiveView",
        source_url: @source_url,
        package: package()
      ]
  end

  @doc "The directory for what this run writes, from the project's root."
  def tmp, do: @tmp

  if @tmp == "tmp" do
    defp paths, do: []
  else
    defp paths,
      do: [lockfile: "#{@tmp}/mix.lock", deps_path: "#{@tmp}/deps", build_path: "#{@tmp}/_build"]
  end

  def cli do
    [
      preferred_envs: [
        "test.all": :test,
        "test.quick": :test,
        "test.browser": :test,
        "test.example": :test,
        "test.ui_sdk": :test,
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

  # What an application may have. Each floor is the oldest version that the whole of `mix test.all` and
  # `mix test.install` pass with, or a newer one for the reason beside it. docs/design/phase-7-notes.md has the evidence.
  def requirements do
    [
      # Before 1.7.21 its client loses a connect that follows a disconnect at once.
      {:phoenix, "~> 1.7 and >= 1.7.21"},
      # Before 1.2.12 a slot in a locked form stops the page. 1.2.17 has the last security fixes.
      {:phoenix_live_view, "~> 1.2 and >= 1.2.18"},
      # As LiveView asks for them.
      {:phoenix_html, "~> 3.3 or ~> 4.0"},
      {:plug, "~> 1.15"},
      # For `Gizzard.SSR` and `Gizzard.Test`. Optional as in LiveView, because `mix phx.new` asks for it in tests
      # only, and Mix refuses a second, unrestricted requirement. 0.1.13 has the fix of CVE-2026-92106.
      {:lazy_html, "~> 0.1.13", optional: true},
      {:telemetry, "~> 1.0"},
      {:decimal, "~> 2.0 or ~> 3.0", optional: true},
      # For `mix gizzard.install` only. With an older one, `mix igniter.install` of `igniter_new` 0.5.35 never ends.
      {:igniter, "~> 0.6 and >= 0.6.18", optional: true},
      {:ecto, "~> 3.12", optional: true},
      # Older ones lose the place of an error in a list of a form. Those before 3.24 hand over a forbidden field of an
      # embedded resource in plain, and it reaches the browser.
      {:ash, "~> 3.33 and >= 3.33.10", optional: true},
      # Gizzard does not call it. Older ones mix up the rows of a list that are moved or removed, without an error.
      {:ash_phoenix, "~> 2.3 and >= 2.3.27", optional: true},
      {:phoenix_ecto, "~> 4.4 and >= 4.4.3", only: :test},
      # The SAT solver that Ash policies need.
      {:simple_sat, "~> 0.1 and >= 0.1.1", only: :test},
      {:bandit, "~> 1.0", only: :test},
      # The installer's tests run it in memory on what `mix phx.new` writes.
      {:phx_new, "~> 1.8.19", only: :test, runtime: false},
      {:phoenix_vite, "~> 0.6", only: :test, runtime: false},
      {:credo, "~> 1.7.19", only: [:dev, :test], runtime: false},
      {:ex_doc, "~> 0.40", only: :dev, runtime: false},
      # Validates the usage rules that applications' agents read.
      {:usage_rules, "~> 1.3 and >= 1.3.1", only: :dev, runtime: false}
    ]
  end

  # The oldest version that each requirement above allows. Change both together: `test/gizzard/package_test.exs` fails
  # when they disagree.
  @oldest [
    phoenix: "1.7.21",
    phoenix_live_view: "1.2.18",
    phoenix_html: "3.3.0",
    plug: "1.15.0",
    lazy_html: "0.1.13",
    telemetry: "1.0.0",
    decimal: "2.0.0",
    igniter: "0.6.18",
    ecto: "3.12.0",
    ash: "3.33.10",
    ash_phoenix: "2.3.27",
    phoenix_ecto: "4.4.3",
    simple_sat: "0.1.1",
    bandit: "1.0.0",
    phx_new: "1.8.19",
    phoenix_vite: "0.6.0",
    credo: "1.7.19",
    ex_doc: "0.40.0",
    usage_rules: "1.3.1"
  ]

  def oldest, do: @oldest

  cond do
    @live_view_main ->
      # Overrides, because the requirement of `ash_phoenix` does not match a development version.
      defp deps do
        List.keystore(
          requirements(),
          :phoenix_live_view,
          0,
          {:phoenix_live_view,
           github: "phoenixframework/phoenix_live_view", branch: "main", override: true}
        )
      end

    @oldest_deps ->
      # Overrides, because the oldest version of one can ask for a newer one of another: Ash does for Ecto.
      defp deps do
        for dependency <- requirements() do
          {name, options} =
            case dependency do
              {name, _} -> {name, []}
              {name, _, options} -> {name, options}
            end

          {name, "== #{Keyword.fetch!(@oldest, name)}", [override: true] ++ options}
        end
      end

    true ->
      defp deps, do: requirements()
  end

  # `priv/static/` is built by `npm run build`, which the `hex.build` and `hex.publish` aliases run first.
  defp package do
    [
      licenses: ["MIT"],
      links: %{
        "GitHub" => @source_url,
        "Changelog" => "#{@source_url}/blob/v#{@version}/gizzard/CHANGELOG.md"
      },
      files: ~w(lib priv/static mix.exs package.json .formatter.exs README.md CHANGELOG.md LICENSE
                usage-rules.md usage-rules)
    ]
  end

  @guides ~w(getting-started declaring-islands events-and-pushes streams slots forms-and-uploads server-rendering
             ash ui-sdk testing deployment troubleshooting)

  defp docs do
    [
      main: "readme",
      source_ref: "v#{@version}",
      source_url_pattern: "#{@source_url}/blob/v#{@version}/gizzard/%{path}#L%{line}",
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

  # `npm ci`, and for the oldest versions the oldest that `peerDependencies` allows, until the next `npm ci`.
  if @oldest_deps do
    defp npm do
      %{"peerDependencies" => peers} = JSON.decode!(File.read!("package.json"))
      oldest = for {name, "^" <> version} <- peers, do: " #{name}@#{version}"
      ["cmd --cd .. npm ci", "cmd --cd .. npm install --no-save --workspace gizzard#{oldest}"]
    end

    defp npm_again, do: ["cmd --cd .. npm ci"]
  else
    defp npm, do: ["cmd --cd .. npm ci"]
    defp npm_again, do: []
  end

  defp aliases do
    # The lint is of the whole repository, and reads the types that the example application imports.
    browser = [
      "cmd --cd ../examples/demo env GIZZARD_LIVE_VIEW= GIZZARD_DEPS= MIX_ENV=dev mix deps.get",
      "cmd --cd ../examples/demo/assets npm ci",
      "cmd npx playwright install chromium",
      "cmd npm run build",
      "cmd --cd .. npm run lint",
      "cmd --cd .. npm run fmt:check",
      "cmd npm run test:browser"
    ]

    # The example application, with its own dependencies: compiled, type-checked, tested and driven in Chromium.
    # The two variables are this repository's own, so they are emptied for it. For the oldest versions it is a copy that
    # has them in its lock file.
    {directory, copy} =
      if @oldest_deps,
        do: {"tmp/oldest/demo", ["run --no-start -e Gizzard.OldestDeps.example!()"]},
        else: {"../examples/demo", []}

    demo = "cmd --cd #{directory} env GIZZARD_LIVE_VIEW= GIZZARD_DEPS= "

    example =
      copy ++
        [
          demo <> "MIX_ENV=dev mix deps.get",
          demo <> "MIX_ENV=dev mix compile --warnings-as-errors",
          demo <> "MIX_ENV=dev mix assets.setup",
          "cmd --cd #{directory}/assets npm exec -- tsc -p .",
          demo <> "MIX_ENV=test mix test --warnings-as-errors",
          "cmd npx playwright test -c #{directory}/playwright.config.ts"
        ]

    ui_sdk = "cmd --cd ../examples/ui_sdk env GIZZARD_LIVE_VIEW= GIZZARD_DEPS= "

    # A package without the built JavaScript installs and then does nothing.
    package = ["cmd --cd .. npm ci", "cmd npm run build"]

    [
      "hex.build": package ++ ["hex.build"],
      "hex.publish": package ++ ["hex.publish"],
      # The npm packages and the bundles come first: the Elixir tests type-check generated files with `tsc`, and
      # render islands with the test application's server bundle.
      "test.all":
        ["deps.get"] ++
          npm() ++
          ["cmd npm run build", "cmd npm run build:test-app", "test"] ++
          browser ++
          [
            "test.example",
            "cmd env MIX_ENV=dev mix docs --warnings-as-errors",
            "cmd env MIX_ENV=dev mix usage_rules.validate usage-rules.md usage-rules/*.md"
          ],
      # While working: no lint, no example, and none of the tests that start VMs or applications of their own.
      "test.quick": [
        "cmd npm run build",
        "cmd npm run build:test-app",
        "test --exclude slow",
        "cmd npx playwright test"
      ],
      "test.browser": npm() ++ browser ++ npm_again(),
      guides: ["run --no-start -e Gizzard.Guides.write!()"],
      "test.example":
        npm() ++
          ["cmd npm run build", "cmd npx playwright install chromium"] ++ example ++ npm_again(),
      # The example with UI SDK, and `gizzard_ui`. Not in `test.all`, because UI SDK is in beta and Gizzard does not depend on it.
      "test.ui_sdk":
        [
          "cmd --cd .. npm ci",
          "cmd npm run build",
          "cmd npx playwright install chromium"
        ] ++
          [
            ui_sdk <> "MIX_ENV=dev mix deps.get",
            ui_sdk <> "MIX_ENV=dev mix compile --warnings-as-errors",
            ui_sdk <> "MIX_ENV=dev mix assets.setup",
            "cmd --cd ../examples/ui_sdk/assets npm exec -- tsc -p .",
            ui_sdk <> "MIX_ENV=test mix test --warnings-as-errors",
            "cmd npx playwright test -c ../examples/ui_sdk/playwright.config.ts",
            # The package that copies its components, also into a generated application.
            "cmd --cd ../gizzard_ui env MIX_ENV=test mix deps.get",
            "cmd --cd ../gizzard_ui env MIX_ENV=test mix test --warnings-as-errors --include install"
          ],
      # Gizzard installed into generated applications: minutes, and the network.
      "test.install":
        ["deps.get"] ++
          npm() ++
          [
            "cmd npm run build",
            "cmd npx playwright install chromium",
            "test --only install"
          ] ++ npm_again(),
      "test.server": ["run test/support/server.exs"]
    ]
  end
end
