defmodule Gizzard.TscTest do
  # The generated file against real components: `tsc` accepts a component that takes what the declaration
  # sends, and names the prop when it does not. Needs the npm packages: `npm ci`.
  use ExUnit.Case, async: false

  alias Gizzard.TestApp.EveryType
  alias Gizzard.TypeScript

  @moduletag timeout: 120_000
  @tsc Path.expand("node_modules/.bin/tsc")
  @oxfmt Path.expand("node_modules/.bin/oxfmt")

  @correct """
  import type { EverythingProps } from "../gizzard.gen";

  export default function Everything(props: EverythingProps) {
    return <p>{props.text}</p>;
  }
  """

  setup_all do
    if not File.exists?(@tsc),
      do: flunk("node_modules is missing. Run `npm ci` before `mix test`.")

    [{_path, generated}] = TypeScript.files(EveryType.load!().__gizzard__())
    %{generated: generated}
  end

  # Writes the generated file beside components in a directory of its own, and type-checks it.
  defp check(generated, everything) do
    directory = "tmp/tsc/#{System.unique_integer([:positive])}"
    File.mkdir_p!("#{directory}/shop")

    File.write!("#{directory}/gizzard.gen.ts", generated)
    File.write!("#{directory}/shop/Everything.tsx", everything)

    File.write!("#{directory}/Nothing.tsx", """
    export default function Nothing() {
      return <p />;
    }
    """)

    File.write!(
      "#{directory}/tsconfig.json",
      ~s({ "extends": "../../../tsconfig.json", "include": ["**/*.ts", "**/*.tsx"] })
    )

    System.cmd(@tsc, ["-p", "#{directory}/tsconfig.json", "--pretty", "false"])
  end

  test "a component that takes the generated props passes", %{generated: generated} do
    assert {"", 0} = check(generated, @correct)
  end

  test "a prop of another type fails, naming the prop", %{generated: generated} do
    wrong = """
    export default function Everything(props: { readonly whole: string }) {
      return <p>{props.whole}</p>;
    }
    """

    assert {output, status} = check(generated, wrong)
    assert status != 0
    assert output =~ "gizzard.gen.ts"
    assert output =~ "Types of property 'whole' are incompatible."
  end

  test "a prop that the declaration does not send fails, naming the prop", %{generated: generated} do
    wrong = """
    export default function Everything(props: { readonly missing: string }) {
      return <p>{props.missing}</p>;
    }
    """

    assert {output, status} = check(generated, wrong)
    assert status != 0
    assert output =~ "Property 'missing' is missing"
  end

  test "reading a prop that does not exist fails, naming it", %{generated: generated} do
    wrong = String.replace(@correct, "props.text", "props.txet")

    assert {output, status} = check(generated, wrong)
    assert status != 0
    assert output =~ "Property 'txet' does not exist on type 'EverythingProps'"
  end

  test "oxfmt leaves the generated file as it is", %{generated: generated} do
    # Not under tmp/, which the formatter's configuration ignores.
    path = "test/gizzard/golden/zz_formatted.gen.ts"
    File.write!(path, generated)
    on_exit(fn -> File.rm!(path) end)

    assert {output, 0} = System.cmd(@oxfmt, ["--check", path], stderr_to_stdout: true)

    assert output =~ "correct format"
  end
end
