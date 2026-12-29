defmodule Gizzard.OptionalDepsTest do
  use ExUnit.Case, async: true

  @moduletag :slow
  @moduletag timeout: 600_000

  test "Gizzard compiles without its optional dependencies, without a warning" do
    {output, status} =
      System.cmd(
        "mix",
        ["compile", "--no-optional-deps", "--warnings-as-errors", "--force"],
        env: [
          {"MIX_ENV", "prod"},
          {"MIX_BUILD_PATH", nil},
          {"MIX_BUILD_ROOT", Path.join(Path.expand(Gizzard.MixProject.tmp()), "no_optional_deps")}
        ],
        stderr_to_stdout: true
      )

    assert status == 0, output
  end
end
