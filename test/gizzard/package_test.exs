defmodule Gizzard.PackageTest do
  # What the metadata of the package must hold. `test/install/package_test.exs` builds the package and installs it.
  use ExUnit.Case, async: true

  test "the Elixir and npm packages have one version and one licence" do
    npm = JSON.decode!(File.read!("package.json"))
    config = Mix.Project.config()

    assert npm["version"] == config[:version]
    assert npm["license"] == "MIT"
    assert config[:package][:licenses] == ["MIT"]
    assert File.read!("LICENSE") =~ "MIT License\n\nCopyright (c) 2026 Aodhan Hayter\n"
    assert "LICENSE" in config[:package][:files]
    assert npm["private"]
  end
end
