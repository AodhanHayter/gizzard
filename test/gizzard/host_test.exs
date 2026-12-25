defmodule Gizzard.HostTest do
  use ExUnit.Case, async: true

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Gizzard.Island
  alias Gizzard.Island.Prop
  alias Gizzard.TestApp.Islands

  @endpoint Gizzard.TestApp.Endpoint

  defp host(view, id) do
    [{"solid-island", attributes, children}] =
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("##{id}")
      |> LazyHTML.to_tree()

    {Map.new(attributes), children}
  end

  defp op(view, op) do
    render_click(view, "ops", %{"ops" => JSON.encode!([op])})
    render(view)
  end

  defp changed(before, after_) do
    for {name, value} <- after_, before[name] != value, into: %{}, do: {name, value}
  end

  test "the host renders one attribute per prop and an empty root for the island" do
    {:ok, view, _html} = live(build_conn(), "/probe")

    {attributes, children} = host(view, "named")

    assert [{"div", [{"data-root", _}], []}] = Enum.filter(children, &is_tuple/1)

    assert %{
             "id" => "named",
             "class" => "probe step-0",
             "data-class" => "probe step-0",
             "phx-hook" => "Gizzard",
             "phx-update" => "ignore",
             "data-name" => "probe",
             "data-schema" => schema
           } = attributes

    assert schema =~ ~r/\A[0-9A-F]+\z/

    props =
      for {"data-p-" <> name, json} <- attributes, into: %{}, do: {name, JSON.decode!(json)}

    assert Map.keys(props) |> Enum.sort() ==
             ~w(count currency flag items mode note open_items ratio tags title user)

    assert %{
             "currency" => "EUR",
             "count" => 1,
             "ratio" => 1.5,
             "flag" => false,
             "mode" => "idle",
             "note" => nil,
             "title" => "probe",
             "tags" => ["a"],
             "user" => %{
               "id" => 1,
               "name" => "Ann",
               "address" => %{"city" => "Oslo", "zip" => nil}
             }
           } = props

    assert [%{"id" => "r1", "name" => "item 1", "qty" => 1, "tags" => []}, _, _] = props["items"]
    assert [%{"id" => "r1", "name" => "item 1"}, _, _] = props["open_items"]
    refute render(view) =~ "SECRET"
  end

  test "changing one assign changes one attribute" do
    {:ok, view, _html} = live(build_conn(), "/probe")

    {before, _} = host(view, "named")
    op(view, ["set", "currency", "USD"])
    {after_, _} = host(view, "named")

    # The class follows the step counter, which every operation bumps.
    assert changed(before, after_) |> Map.drop(~w(class data-class)) == %{
             "data-p-currency" => ~s("USD")
           }
  end

  test "a value that does not match names the island, the prop and the declaration" do
    error =
      assert_raise Gizzard.EncodeError, fn ->
        render_component(&Islands.counter/1, label: "x", count: "2")
      end

    assert Exception.message(error) == """
           gizzard GZ301: <.counter id="counter"> cannot send prop `count`.

             at:       count
             expected: :integer
             got:      a string of 1 byte

           The type is declared at test/support/islands.ex:30.
           """

    error =
      assert_raise Gizzard.EncodeError, fn ->
        render_component(&Islands.probe/1, probe_assigns(items: [%{id: "a", qty: "2"}]))
      end

    assert Exception.message(error) =~ ~r"""
           \Agizzard GZ301: <\.probe id="probe"> cannot send prop `items`\.
           .*The type is declared at test/support/islands\.ex:\d+\.
           """s
  end

  test "the schema changes with the contract and with nothing else" do
    island = %Island{
      name: :cart,
      file: "a.ex",
      props: [%Prop{name: :items, type: {:list, %{id: :string}}}, %Prop{name: :n, type: :integer}]
    }

    schema = Island.schema(island)
    [items, n] = island.props

    assert Island.schema(%{island | file: "b.ex", props: [%{n | line: 3}, items]}) == schema

    for changed <- [
          %{island | name: :basket},
          %{island | props: [items]},
          %{island | props: [items, %{n | type: :string}]},
          %{island | props: [%{items | key: :uuid}, n]},
          %{island | props: [%{items | type: {:list, %{id: :integer}}}, n]}
        ] do
      refute Island.schema(changed) == schema
    end
  end

  defp probe_assigns(changes) do
    Keyword.merge(
      [
        currency: "EUR",
        count: 1,
        ratio: 1.5,
        flag: false,
        mode: :idle,
        note: nil,
        user: nil,
        items: [],
        open_items: [],
        title: "t",
        tags: []
      ],
      changes
    )
  end
end
