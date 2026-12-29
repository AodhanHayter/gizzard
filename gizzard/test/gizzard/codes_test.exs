defmodule Gizzard.CodesTest do
  use ExUnit.Case, async: true

  defp codes(paths) do
    for path <- paths,
        [code] <- Regex.scan(~r/GZ\d{3}/, File.read!(path)),
        into: MapSet.new(),
        do: code
  end

  test "docs/codes.md lists exactly the codes that the library and the client use" do
    sources = Path.wildcard("lib/**/*.ex") ++ Path.wildcard("assets/**/*.ts")

    assert Enum.sort(codes(["docs/codes.md"])) == Enum.sort(codes(sources))
  end
end
