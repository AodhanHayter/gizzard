defmodule Gizzard.PackageTest do
  # What the metadata of the package must hold. `test/install/installer_test.exs` builds the package and installs it.
  use ExUnit.Case, async: true

  alias Gizzard.MixProject

  test "the Elixir and npm packages have one version, one licence and one repository" do
    npm = JSON.decode!(File.read!("package.json"))
    config = Mix.Project.config()

    assert npm["version"] == config[:version]
    assert npm["license"] == "MIT"
    assert config[:package][:licenses] == ["MIT"]
    assert File.read!("LICENSE") =~ "MIT License\n\nCopyright (c) 2026 Aodhan Hayter\n"
    assert "LICENSE" in config[:package][:files]
    assert npm["private"]
    assert npm["repository"]["url"] == "git+#{config[:source_url]}.git"
    assert config[:package][:links]["GitHub"] == config[:source_url]
  end

  # `GIZZARD_DEPS=oldest` would otherwise prove versions that are not the oldest an application can have.
  test "the oldest versions in mix.exs are the floors of the requirements beside them" do
    requirements = for dependency <- MixProject.requirements(), do: Tuple.to_list(dependency)

    assert Enum.sort(Keyword.keys(MixProject.oldest())) ==
             Enum.sort(for [name | _] <- requirements, do: name)

    for [name, requirement | _] <- requirements do
      assert {name, lowest(requirement)} == {name, MixProject.oldest()[name]}
    end
  end

  # The lowest of the versions that a requirement names and allows. `~> 1.2` names 1.2.0.
  defp lowest(requirement) do
    ~r/\d+(?:\.\d+)*/
    |> Regex.scan(requirement)
    |> Enum.map(fn [version] ->
      version |> String.split(".") |> Kernel.++(["0", "0"]) |> Enum.take(3) |> Enum.join(".")
    end)
    |> Enum.filter(&Version.match?(&1, requirement))
    |> Enum.min(Version)
  end
end
