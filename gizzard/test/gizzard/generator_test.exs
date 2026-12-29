defmodule Gizzard.GeneratorTest do
  # What `mix gizzard.gen.island` writes. `test/install/installer_test.exs` runs it in a generated application.
  use ExUnit.Case, async: true

  alias Gizzard.Generator

  defp attrs(arguments),
    do: Enum.map(arguments, fn argument -> elem(Generator.attribute(argument), 1) end)

  test "writes each type as a declaration" do
    attrs =
      attrs(
        ~w(label:string cents:integer at:datetime tags:list:string by_id:map:integer note:nullable:date)
      )

    assert Generator.declaration("price_tag", attrs, "assets/solid/PriceTag.tsx") == """
           @doc "Renders assets/solid/PriceTag.tsx."
           attr :label, :string, required: true
           attr :cents, :integer, required: true
           attr :at, DateTime, required: true
           attr :tags, {:list, :string}, required: true
           attr :by_id, {:map, :integer}, required: true
           attr :note, Date, default: nil
           solid :price_tag\
           """
  end

  test "writes a component that uses the generated props type" do
    component = Generator.component("price_tag", attrs(~w(label:string paid:boolean)))

    assert component =~ ~s|import type { PriceTagProps } from "./gizzard.gen";|
    assert component =~ "export default function PriceTag(props: PriceTagProps) {"
    assert component =~ "<dd>{props.label}</dd>"
    assert component =~ "<dd>{JSON.stringify(props.paid)}</dd>"
  end

  test "writes a component without attributes that does not leave its argument unused" do
    assert Generator.component("logo", []) =~ "function Logo(_props: LogoProps)"
  end

  test "refuses names and types that it cannot write" do
    for argument <-
          ~w(Label:string id:string class:string label label:money tags:list:list:string f:form) do
      assert {:error, message} = Generator.attribute(argument), argument
      assert message != ""
    end

    assert {:error, message} = Generator.island("PriceTag")
    assert message =~ ~s|the island "PriceTag" is not a name of lowercase letters|
  end

  test "refuses an island with a name that Elixir has, and suggests one" do
    for name <-
          ~w(node length def defp defmodule defstruct import case quote hd raise slot attr push) do
      assert {:error, message} = Generator.island(name), name
      assert message =~ "such as #{name}_card"
    end

    assert {:ok, "price_tag"} = Generator.island("price_tag")
    # A prop is no function.
    assert {:ok, {"length", _}} = Generator.attribute("length:integer")
  end

  # Each name that is let through is one that a view can call beside what Elixir imports.
  test "an island with a name that is let through compiles, and `<.name>` calls it" do
    for name <- ~w(cart node_card max self) do
      assert {:ok, ^name} = Generator.island(name)
      module = Module.concat(__MODULE__, "View#{Macro.camelize(name)}")

      Code.compile_string("""
      defmodule #{inspect(module)}.Islands do
        def #{name}(assigns), do: assigns.value
      end

      defmodule #{inspect(module)} do
        import #{inspect(module)}.Islands
        def call, do: #{name}(%{value: 1})
      end
      """)

      assert module.call() == 1
    end
  end

  test "puts the declaration before the end of its module, whatever follows the module" do
    source = """
    defmodule MyAppWeb.Islands do
      use Gizzard

      attr :name, :string, required: true
      solid :hello

      defp note, do: "end"
    end

    defmodule MyAppWeb.Other do
    end
    """

    assert {:ok, changed} = Generator.insert(source, MyAppWeb.Islands, "solid :logo")

    assert changed == """
           defmodule MyAppWeb.Islands do
             use Gizzard

             attr :name, :string, required: true
             solid :hello

             defp note, do: "end"

             solid :logo
           end

           defmodule MyAppWeb.Other do
           end
           """
  end

  test "finds a module inside another one" do
    source = "defmodule A do\n  defmodule B do\n  end\nend\n"

    assert Generator.insert(source, A.B, "solid :logo") ==
             {:ok, "defmodule A do\n  defmodule B do\n\n    solid :logo\n  end\nend\n"}

    assert Generator.insert(source, A.C, "solid :logo") == :error
  end
end
