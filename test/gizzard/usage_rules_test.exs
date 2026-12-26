defmodule Gizzard.UsageRulesTest do
  # The usage rules that an application's agent reads. Their snippets are checked by `guides_test.exs`, their
  # references by `mix usage_rules.validate` in `mix test.all`, and their claims about Solid here.
  use ExUnit.Case, async: true

  @sub_rules ~w(ash forms server-rendering streams testing)

  test "the rules are short, and there is one for each area that needs its own" do
    assert length(String.split(File.read!("usage-rules.md"), "\n")) <= 150
    assert Path.wildcard("usage-rules/*.md") == Enum.map(@sub_rules, &"usage-rules/#{&1}.md")
  end

  test "what the rules say about Solid 2 holds for the installed version" do
    assert {"ok\n", 0} =
             System.cmd(
               "node",
               [
                 "--conditions=browser",
                 "--conditions=development",
                 "test/support/solid_rules.mjs"
               ],
               stderr_to_stdout: true
             )
  end
end
