defmodule Gizzard.TscTest do
  # The generated file against real components: `tsc` accepts a component that takes what the declaration
  # sends, and names the prop when it does not. Needs the npm packages: `npm ci`.
  use ExUnit.Case, async: false

  alias Gizzard.TestApp.Compile
  alias Gizzard.TestApp.EveryType
  alias Gizzard.TypeScript

  @moduletag timeout: 120_000
  @oxfmt Path.expand("../node_modules/.bin/oxfmt")

  @correct """
  import type { EverythingProps } from "../gizzard.gen";

  export default function Everything(props: EverythingProps) {
    return <p>{props.text}</p>;
  }
  """

  @nothing """
  export default function Nothing() {
    return <p />;
  }
  """

  setup_all do
    [{_path, generated}] = TypeScript.files(EveryType.load!().__gizzard__())
    %{generated: generated}
  end

  defp check(generated, everything) do
    Compile.type_check([
      {"gizzard.gen.ts", generated},
      {"shop/Everything.tsx", everything},
      {"Nothing.tsx", @nothing}
    ])
  end

  test "a component that takes the generated props passes", %{generated: generated} do
    assert {"", 0} = check(generated, @correct)
  end

  test "a field path that the shape does not declare fails", %{generated: generated} do
    component = fn path ->
      """
      import type { FieldPath, ListPath } from "gizzard";
      import type { EverythingProps } from "../gizzard.gen";

      type Shape = NonNullable<EverythingProps["form"]["~shape"]>;

      export default function Everything(props: EverythingProps) {
        const field: FieldPath<Shape> = "#{path}";
        const list: ListPath<Shape> = "lines";
        return <p>{props.form.id + field + list}</p>;
      }
      """
    end

    for path <- ["email", "password", "tags", "address.city"] do
      assert {"", 0} = check(generated, component.(path))
    end

    for path <- ["emial", "address", "address.zip", "lines", "lines.name"] do
      assert {output, status} = check(generated, component.(path))
      assert status != 0
      assert output =~ "Type '\"#{path}\"' is not assignable"
    end
  end

  test "createForm takes the declared paths, and types what each control holds", %{
    generated: generated
  } do
    component = fn body ->
      """
      import { createForm } from "gizzard";
      import type { EverythingProps } from "../gizzard.gen";

      export default function Everything(props: EverythingProps) {
        const form = createForm(() => props.form);
        #{body}
        return <p />;
      }
      """
    end

    correct = """
    const flag: boolean = form.field("express").value();
      const tags: ReadonlyArray<string> = form.field("tags").value();
      const city: string = form.field("address.city").value();
      const names = form.list("lines").rows().map((row) => row.field("name").value());
      form.field("express").set(true);
      form.field("tags").set([...tags, "a"]);
      form.field("address.city").set("Oslo");
      const there: boolean = form.field("email").available() && form.list("lines").available();
      console.log(flag, tags, city, names, there);
    """

    assert {"", 0} = check(generated, component.(correct))

    for call <- [
          ~s|form.field("express").set("yes");|,
          ~s|form.field("tags").set("a");|,
          ~s|form.field("address.city").set(1);|
        ] do
      assert {output, status} = check(generated, component.(call))
      assert status != 0
      assert output =~ "is not assignable to parameter of type"
    end

    # What the prop itself has for a field that the user may not see is no value.
    read = """
    const email = props.form.fields.email;
      if (email !== undefined CHECK) {
        const value: string | boolean | ReadonlyArray<string> = email.value;
        console.log(value);
      }
    """

    checked = String.replace(read, "CHECK", "&& email.unavailable !== true")
    assert {"", 0} = check(generated, component.(checked))
    assert {output, status} = check(generated, component.(String.replace(read, "CHECK", "")))
    assert status != 0
    assert output =~ "Type 'undefined' is not assignable"

    for {body, path} <- [
          {~s|form.field("emial");|, "emial"},
          {~s|form.list("email");|, "email"},
          {~s|form.list("lines").rows()[0]?.field("nmae");|, "nmae"}
        ] do
      assert {output, status} = check(generated, component.(body))
      assert status != 0
      assert output =~ "Argument of type '\"#{path}\"' is not assignable"
    end
  end

  test "createControl takes a text, a boolean or a list, and no list that can be null", %{
    generated: generated
  } do
    component = fn body ->
      """
      import { createControl } from "gizzard";

      declare const text: string | null;
      declare const list: ReadonlyArray<string> | null;

      export default function Everything() {
        #{body}
        return <p />;
      }
      """
    end

    correct = """
    createControl(() => ({ name: "a", value: text })).set(null);
      createControl(() => ({ name: "b", value: list ?? [] })).set(["c"]);
    """

    assert {"", 0} = check(generated, component.(correct))

    assert {output, status} =
             check(generated, component.(~s|createControl(() => ({ name: "b", value: list }));|))

    assert status != 0
    assert output =~ "No overload matches this call"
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

  # A component that sends events and reads a reply.
  defp sending(body) do
    """
    import type { EverythingProps } from "../gizzard.gen";

    export default function Everything(props: EverythingProps) {
      const send = async () => {
        #{body}
      };
      return <button onClick={send} />;
    }
    """
  end

  test "an event takes its payload and replies with what is declared", %{generated: generated} do
    right = """
    await props.on_remove({ id: "a" });
    const reply = await props.on_set_qty({ id: "a", qty: 2 });
    await props.on_refresh?.({});
    return reply.qty.toFixed() + reply.at.toUpperCase();
    """

    assert {"", 0} = check(generated, sending(right))
  end

  test "an event with a wrong payload fails, naming the field", %{generated: generated} do
    assert {output, status} = check(generated, sending("await props.on_remove({ id: 1 });"))
    assert status != 0
    assert output =~ "Type 'number' is not assignable to type 'string'"

    assert {output, _} = check(generated, sending("await props.on_remove({ idd: \"a\" });"))
    assert output =~ "'idd' does not exist in type"
  end

  test "reading a reply field that is not declared fails, naming it", %{generated: generated} do
    wrong = "return (await props.on_set_qty({ id: \"a\", qty: 2 })).total;"

    assert {output, status} = check(generated, sending(wrong))
    assert status != 0
    assert output =~ "Property 'total' does not exist on type"
  end

  test "an event that the declaration does not know fails, naming it", %{generated: generated} do
    assert {output, status} = check(generated, sending("await props.on_remov({ id: \"a\" });"))
    assert status != 0
    assert output =~ "Property 'on_remov' does not exist on type 'EverythingProps'"
  end

  test "an event that a call site may leave out has to be checked before it is called", %{
    generated: generated
  } do
    assert {output, status} = check(generated, sending("await props.on_refresh({});"))
    assert status != 0
    assert output =~ "possibly 'undefined'"
  end

  # A component that listens for pushes.
  defp listening(subscription) do
    """
    import { useServerEvent } from "gizzard";

    import type { EverythingProps, EverythingPushes } from "../gizzard.gen";

    export default function Everything(props: EverythingProps) {
      #{subscription}
      return <p>{props.text}</p>;
    }
    """
  end

  test "a push handler takes the payload of the push that its name says", %{generated: generated} do
    right = """
    useServerEvent<EverythingPushes, "highlight">("highlight", ({ id }) => id.toUpperCase());
    useServerEvent<EverythingPushes, "moved">("moved", ({ rows }) => rows[0]?.sku.toUpperCase());
    useServerEvent<EverythingPushes>("highlight", (push) => "id" in push && push.id);
    """

    assert {"", 0} = check(generated, listening(right))

    wrong = ~s|useServerEvent<EverythingPushes, "highlight">("highlight", ({ rows }) => rows);|
    assert {output, status} = check(generated, listening(wrong))
    assert status != 0
    assert output =~ "Property 'rows' does not exist"

    unknown = ~s|useServerEvent<EverythingPushes>("highlihgt", () => {});|
    assert {output, status} = check(generated, listening(unknown))
    assert status != 0
    assert output =~ "highlihgt"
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
