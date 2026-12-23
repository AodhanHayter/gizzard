defmodule GizzardTest do
  use ExUnit.Case
  doctest Gizzard

  test "greets the world" do
    assert Gizzard.hello() == :world
  end
end
