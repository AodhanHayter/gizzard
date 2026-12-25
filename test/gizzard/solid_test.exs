defmodule Gizzard.SolidTest do
  # What the components that `solid` defines render, and what `__gizzard__/0` says of them.
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest

  alias Gizzard.EncodeError
  alias Gizzard.TestApp.Compile

  @source """
  defmodule NS do
    use Gizzard

    @row %{id: :string, name: :string}

    @doc "A cart."
    attr :items, {:list, @row}, required: true, doc: "The rows."
    attr :currency, :string, values: ~w(EUR USD), default: "EUR"
    attr :note, :string
    attr :size, {:nullable, :string}, values: ~w(s l), required: true
    attr :count, :integer, default: nil
    attr :at, Date
    attr :codes, {:list, %{code: :string}}, key: :code, default: []
    solid :cart, from: "shop/Cart.tsx", ssr: false

    attr :items, {:stream, %{id: :string}}, required: true
    solid :feed

    attr :item, URI, required: true
    def badge(assigns), do: ~H"<b>{URI.to_string(@item)}</b>"

    solid :empty
  end
  """

  setup_all do
    module =
      Compile.load!([
        {"assets/solid/shop/Cart.tsx", ""},
        {"assets/solid/Feed.tsx", ""},
        {"assets/solid/Empty.tsx", ""},
        {"lib/islands.ex", @source}
      ])

    %{islands: module}
  end

  # The host's attributes, with the props decoded.
  defp host(islands, component, assigns) do
    [{"solid-island", attributes, _}] =
      Function.capture(islands, component, 1)
      |> render_component(assigns)
      |> LazyHTML.from_fragment()
      |> LazyHTML.to_tree()

    Map.new(attributes, fn
      {"data-p-" <> prop, json} -> {prop, JSON.decode!(json)}
      other -> other
    end)
  end

  defp message(islands, component, assigns) do
    error =
      assert_raise EncodeError, fn ->
        render_component(Function.capture(islands, component, 1), assigns)
      end

    Exception.message(error)
  end

  test "an attribute that is left out arrives as null, and a default is applied", %{
    islands: islands
  } do
    host = host(islands, :cart, items: [%{id: "a", name: "Tea", secret: "SECRET"}], size: nil)

    assert %{
             "id" => "cart",
             "data-name" => "cart",
             "phx-hook" => "Gizzard",
             "phx-update" => "ignore",
             "items" => [%{"id" => "a", "name" => "Tea"}],
             "currency" => "EUR",
             "note" => nil,
             "size" => nil,
             "count" => nil,
             "at" => nil,
             "codes" => []
           } = host
  end

  test "solid ssr: false, or ssr={false}, marks the host for a server renderer to leave alone", %{
    islands: islands
  } do
    assert host(islands, :cart, items: [], size: "s")["data-ssr"] == "false"
    refute Map.has_key?(host(islands, :empty, []), "data-ssr")
    assert host(islands, :empty, ssr: false)["data-ssr"] == "false"
  end

  test "id and class reach the host", %{islands: islands} do
    host = host(islands, :empty, id: "second", class: "wide")

    assert %{"id" => "second", "class" => "wide", "data-class" => "wide"} = host
  end

  test "a computed value outside values: is refused with the values it may have", %{
    islands: islands
  } do
    assert message(islands, :cart, items: [], size: "s", currency: "GBP") =~ """
           gizzard GZ301: <.cart id="cart"> cannot send prop `currency`.

             at:       currency
             expected: one of ["EUR", "USD"]
             got:      a string of 3 bytes
           """
  end

  test "a wrong struct is Gizzard's error and not a FunctionClauseError", %{islands: islands} do
    assert message(islands, :cart, items: [], size: "s", at: "2026-01-01") =~
             "at:       at\n  expected: Date\n  got:      a string of 10 bytes"
  end

  test "a required prop missing from a spread is nil, which its type refuses", %{islands: islands} do
    assert message(islands, :cart, %{size: "s"}) =~ """
             at:       items
             expected: {:list, %{id: :string, name: :string}}
             got:      nil

           If it may be nil, declare it as {:nullable, {:list, %{id: :string, name: :string}}}.
           """
  end

  test "an island with a type of a later phase raises when it renders, naming the phase", %{
    islands: islands
  } do
    error =
      assert_raise CompileError, fn ->
        render_component(Function.capture(islands, :feed, 1), items: [])
      end

    assert Regex.replace(~r"tmp/compiled/\w+/", Exception.message(error), "") ==
             "lib/islands.ex:17: gizzard GZ107: <.feed> cannot be rendered yet. attr :items has type " <>
               "{:stream, %{id: :string}}, and streams arrive in phase 4 of Gizzard. " <>
               "Remove the attr until then."
  end

  test "an ordinary component between islands keeps LiveView's behaviour", %{islands: islands} do
    assert render_component(Function.capture(islands, :badge, 1), item: URI.parse("/a")) ==
             "<b>/a</b>"

    assert_raise FunctionClauseError, fn ->
      render_component(Function.capture(islands, :badge, 1), item: "not a URI")
    end
  end

  test "__gizzard__/0 lists the islands with what was declared", %{islands: islands} do
    assert [cart, feed, empty] = islands.__gizzard__()

    assert %{name: :cart, ssr: false, doc: "A cart.", module: ^islands} = cart
    assert String.ends_with?(cart.component, "/assets/solid/shop/Cart.tsx")
    assert String.ends_with?(cart.solid_dir, "/assets/solid")

    assert Enum.map(cart.props, &{&1.name, &1.type, &1.key}) == [
             {:items, {:list, %{id: :string, name: :string}}, :id},
             {:currency, {:values, :string, ["EUR", "USD"]}, :id},
             {:note, {:nullable, :string}, :id},
             {:size, {:nullable, {:values, :string, ["s", "l"]}}, :id},
             {:count, {:nullable, :integer}, :id},
             {:at, {:nullable, Date}, :id},
             {:codes, {:list, %{code: :string}}, :code}
           ]

    assert [%{doc: "The rows."} | _] = cart.props
    assert %{name: :feed, ssr: true} = feed
    assert %{name: :empty, props: []} = empty
  end
end
