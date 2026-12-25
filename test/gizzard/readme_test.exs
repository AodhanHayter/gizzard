defmodule Gizzard.ReadmeTest do
  # The island of the README's example compiles, renders and type-checks as it is written there.
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest

  alias Gizzard.TestApp.Compile
  alias Gizzard.TypeScript

  @moduletag timeout: 120_000
  @external_resource "README.md"
  @blocks Regex.scan(~r/^```(\w+)\n(.*?)^```$/ms, File.read!("README.md"),
            capture: :all_but_first
          )

  defp block(language, start) do
    [source] =
      for [^language, source] <- @blocks, String.starts_with?(source, start), do: source

    source
  end

  test "the example compiles, renders and type-checks" do
    islands = String.replace(block("elixir", "defmodule MyAppWeb.Islands"), "MyAppWeb", "NS")
    page = String.replace(block("elixir", "defmodule MyAppWeb.TallyLive"), "MyAppWeb", "NS")
    component = block("tsx", "// assets/solid/Tally.tsx")

    # `load!` fails on any warning, so the example is clean as well as valid.
    namespace =
      Compile.load!([
        {"assets/solid/Tally.tsx", component},
        {"lib/islands.ex", islands},
        {"lib/tally_live.ex", page}
      ])

    live = Module.concat(namespace, TallyLive)

    assert render_component(&live.render/1, count: 3) =~ ~s(data-p-count="3")

    [{_path, generated}] = TypeScript.files(Module.concat(namespace, Islands).__gizzard__())

    assert {"", 0} =
             Compile.type_check([{"gizzard.gen.ts", generated}, {"Tally.tsx", component}])
  end

  test "the setup keeps LiveView's compiler, in the README and in the compiler's own documentation" do
    for path <- ["README.md", "lib/mix/tasks/compile.gizzard.ex"] do
      [_, compilers] = Regex.run(~r/\[compilers: (.+), \.\.\.\]/, File.read!(path))

      assert {[:phoenix_live_view | others], []} = Code.eval_string(compilers)
      assert others == Mix.compilers() ++ [:gizzard]
    end
  end

  test "the README's Dockerfile copies the assets before it compiles" do
    assert block("dockerfile", "COPY") =~ ~r/^COPY assets assets
RUN mix compile/m
  end
end
