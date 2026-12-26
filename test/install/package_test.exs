defmodule Gizzard.Install.PackageTest do
  # The package that `mix hex.build` makes, installed into a generated application: not the checkout, which has
  # files that a package may lack. Nothing is published. `mix test.install` runs it, with the network, and it needs
  # ports 4000, 4750 and 5173.
  use ExUnit.Case, async: false

  alias Gizzard.InstallApp

  @moduletag :install
  @moduletag timeout: 1_200_000

  @repository Path.expand("../..", __DIR__)

  @island %{
    island: "hello",
    text: "Hello, Gizzard!",
    click: ["Clicked 0 times", "Clicked 1 times"],
    ssr: true
  }

  test "the built package installs, renders in development and serves a release" do
    app = InstallApp.new!("package")
    package = Path.join(app, "deps/gizzard")

    InstallApp.cmd!("mix", ["hex.build", "--unpack", "-o", package], @repository)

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

    InstallApp.mix!(app, ["igniter.install", "gizzard@path:deps/gizzard", "--ssr", "--yes"])
    InstallApp.mix!(app, ["compile", "--warnings-as-errors"])
    InstallApp.tsc!(app)

    refute InstallApp.dev!(app, "/gizzard", @island) =~ "gizzard GZ"
    refute InstallApp.release!(app, "/gizzard", @island) =~ "gizzard GZ"
  end
end
