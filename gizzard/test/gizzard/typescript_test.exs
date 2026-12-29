defmodule Gizzard.TypeScriptTest do
  use ExUnit.Case, async: false

  alias Gizzard.Island
  alias Gizzard.Island.Prop
  alias Gizzard.TestApp.Account
  alias Gizzard.TestApp.Compile
  alias Gizzard.TestApp.EveryType
  alias Gizzard.TypeScript
  alias Gizzard.TypeScript.Stale

  # Reviewed by hand. Regenerate it only for an intended change of the generated file.
  @golden Path.expand("golden/every_type.gen.ts.golden", __DIR__)
  @external_resource @golden

  test "writes a props interface per island and the registry, for every type" do
    islands = EveryType.load!()

    assert [{path, content}] = TypeScript.files(islands.__gizzard__())

    assert String.ends_with?(path, "/assets/solid/gizzard.gen.ts")
    assert String.replace(content, inspect(islands), "NS") == File.read!(@golden)
  end

  test "the test application's committed file is current" do
    assert Stale.files(Gizzard.Info.islands(:gizzard)) == []
  end

  test "GZ202: two islands of one name are refused" do
    islands =
      Compile.load!([
        {"assets/solid/Cart.tsx", ""},
        {"lib/islands.ex",
         """
         defmodule NS.Shop do
           use Gizzard
           solid :cart
         end

         defmodule NS.Admin do
           use Gizzard
           solid :cart
         end

         defmodule NS do
           def all, do: NS.Shop.__gizzard__() ++ NS.Admin.__gizzard__()
         end
         """}
      ])

    error = assert_raise CompileError, fn -> TypeScript.files(islands.all()) end

    message =
      error
      |> Exception.message()
      |> String.replace(inspect(islands), "NS")
      |> String.replace(~r"tmp/compiled/\w+/", "")

    assert message ==
             "lib/islands.ex:8: gizzard GZ202: two islands are named :cart: one at lib/islands.ex:3 " <>
               "(NS.Shop) and one here (NS.Admin). Rename one, for example solid :cart_2."
  end

  test "the schema digest follows what the browser is sent" do
    island = fn type, component ->
      %Island{
        name: :cart,
        solid_dir: "assets/solid",
        component: component,
        props: [%Prop{name: :x, type: type}]
      }
    end

    digest = fn type, component -> Island.schema(island.(type, component)) end
    base = digest.(:string, "assets/solid/Cart.tsx")

    # The same TypeScript, so the same bundle serves it.
    assert digest.(:atom, "assets/solid/Cart.tsx") == base
    refute digest.(:integer, "assets/solid/Cart.tsx") == base
    refute digest.(:string, "assets/solid/Basket.tsx") == base
    refute digest.({:nullable, :string}, "assets/solid/Cart.tsx") == base

    # A field list whose columns have other types is another contract.
    refute digest.({Account, [:name]}, "assets/solid/Cart.tsx") ==
             digest.({Account, [:balance, :name]}, "assets/solid/Cart.tsx")
  end
end
