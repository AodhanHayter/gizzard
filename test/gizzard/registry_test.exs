defmodule Gizzard.RegistryTest do
  use ExUnit.Case, async: true

  alias Gizzard.TestApp.Islands

  @registry Path.expand("../support/assets/solid/gizzard.gen.ts", __DIR__)

  # The registry is written by hand, so a changed declaration must show up here and not only in a browser.
  test "the hand-written registry carries each declaration's schema" do
    registry = File.read!(@registry)

    for island <- Islands.declarations() do
      entry = ~r/\b#{island.name}: \{\s*schema: "#{Gizzard.Island.schema(island)}"/

      assert registry =~ entry,
             ~s(expected `#{island.name}: { schema: "#{Gizzard.Island.schema(island)}", ...` in #{@registry})
    end
  end
end
