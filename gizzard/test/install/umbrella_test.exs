defmodule Gizzard.Install.UmbrellaTest do
  # The steps of the guide for an umbrella, on one that `mix phx.new --umbrella` writes. `mix test.install` runs it,
  # with the network, and it needs ports 4000, 4750 and 5173.
  use ExUnit.Case, async: false

  alias Gizzard.InstallApp
  alias Gizzard.OldestDeps

  @moduletag :install
  @moduletag timeout: 1_200_000
  # `OldestDeps.lock!/3` locks the versions of an application that is not in an umbrella.
  @moduletag skip: OldestDeps.on?() && "the oldest versions are not locked in an umbrella"

  @island %{
    island: "hello",
    text: "Hello, Gizzard!",
    click: ["Clicked 0 times", "Clicked 1 times"],
    ssr: true
  }

  test "the installer sets up the web application, and the root compiles, tests, serves and releases it" do
    root = InstallApp.new!("umbrella", ["--umbrella", "--no-ecto"]) <> "_umbrella"
    web = Path.join(root, "apps/my_app_web")
    InstallApp.vendor!(root)
    install = ["igniter.install", "gizzard@path:../../deps/gizzard", "--ssr", "--yes"]

    output = InstallApp.mix!(web, install)
    refute output =~ "GZ70", output
    before = InstallApp.snapshot(root)
    InstallApp.mix!(web, install)
    assert InstallApp.snapshot(root) == before

    # `phoenix_vite` makes one change of this file by its name, and one by that of the umbrella's.
    runtime = InstallApp.read!(root, "config/runtime.exs")
    assert runtime =~ "cache_static_manifest_latest"
    refute runtime =~ "priv/static"
    refute File.exists?(Path.join(web, "config"))

    InstallApp.mix!(root, ["compile", "--force", "--warnings-as-errors"])
    InstallApp.mix!(root, ["gizzard.types", "--check"])
    InstallApp.mix!(root, ["test"])
    InstallApp.tsc!(web)
    refute InstallApp.dev!(root, "/gizzard", @island) =~ "gizzard GZ"

    InstallApp.replace!(
      root,
      "mix.exs",
      "      deps: deps(),",
      "      deps: deps(),\n      releases: [my_app: [applications: [my_app_web: :permanent]]],"
    )

    # What Phoenix reads from `PHX_SERVER` and `PHX_HOST` elsewhere, its umbrella leaves to its owner.
    InstallApp.replace!(
      root,
      "config/runtime.exs",
      "    secret_key_base: secret_key_base,",
      ~s|    server: true,\n    url: [host: "localhost", port: 443, scheme: "https"],\n    secret_key_base: secret_key_base,|
    )

    refute InstallApp.release!(root, "/gizzard", @island, web) =~ "gizzard GZ"
  end
end
