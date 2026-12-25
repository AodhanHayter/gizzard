defmodule Gizzard.SlotsTest do
  # A slot of an island, as it is rendered: a `<.portal>` into the host, and `data-s-<slot>` on the host.
  use ExUnit.Case, async: false

  import Gizzard.Test
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Gizzard.TestApp.Compile

  @endpoint Gizzard.TestApp.Endpoint

  defp document(view), do: view |> render() |> LazyHTML.from_document()

  defp attributes(document, selector) do
    [attributes] = document |> LazyHTML.query(selector) |> LazyHTML.attributes()
    Map.new(attributes)
  end

  test "each slot that is given is a portal into the host, which says that it is there" do
    {:ok, view, _html} = live(build_conn(), "/slots")
    page = document(view)

    host = attributes(page, "solid-island#card")
    assert %{"data-s-inner_block" => "", "data-s-header" => "", "data-s-footer" => ""} = host

    for slot <- ~w(inner_block header footer)a do
      target = Gizzard.Island.portal_target("card", slot)
      assert %{"data-phx-portal" => ^target} = attributes(page, "template[id='gz:card:#{slot}']")
    end

    # As for any LiveView component: a call with a body gives the default slot, also when the body holds only
    # named slots.
    assert %{"data-s-inner_block" => ""} = attributes(page, "solid-island#other")
  end

  test "no element that an island adds has the id of another island" do
    # LiveViewTest raises on a page with a duplicate id.
    {:ok, view, _html} = live(build_conn(), "/slot-places?ids=1")

    assert %{"lines" => [%{"text" => "Line 1"}]} = props(island(view, "feed"))
    assert slot_html(island(view, "card-footer"), :footer) =~ "namesake text 0"
    assert slot_html(island(view, "card"), :footer) =~ ~s(<p id="card-text">text 0</p>)
  end

  test "a slot that the call does not give has no portal and no mark" do
    islands =
      Compile.load!([
        {"assets/solid/Cart.tsx", ""},
        {"lib/islands.ex",
         "defmodule NS do\n  use Gizzard\n\n  slot :inner_block\n  slot :footer\n  solid :cart\nend\n"}
      ])

    html = render_component(&islands.cart/1, [])

    refute html =~ "data-s-"
    refute html =~ "data-phx-portal"
  end

  test "a slot that the server takes away, and gives again" do
    {:ok, view, _html} = live(build_conn(), "/slots")

    render_hook(view, "ops", %{"ops" => [%{op: "set", set: %{footer: false}}]})
    refute Map.has_key?(attributes(document(view), "solid-island#card"), "data-s-footer")
    assert slot_html(island(view, "card"), :footer) == nil

    render_hook(view, "ops", %{"ops" => [%{op: "set", set: %{footer: true}}]})
    assert slot_html(island(view, "card"), :footer) =~ ~s(<p id="text">footer 0</p>)
  end

  test "slot_html/2 reads what LiveView renders into a slot, which follows the assigns" do
    {:ok, view, html} = live(build_conn(), "/slots")

    assert slot_html(island(view, "card"), :inner_block) == ~s(<em id="body">body 0</em>)
    assert slot_html(island(view, "card"), :header) == ~s(<p id="head">head 0</p>)
    assert slot_html(island(html, "other"), :header) == ~s(<span id="other-head">head 0</span>)

    render_hook(view, "ops", %{"ops" => [%{op: "set", set: %{body: "body 1", text: "new"}}]})

    assert slot_html(island(view, "card"), :inner_block) == ~s(<em id="body">body 1</em>)
    assert slot_html(island(view, "card"), :footer) =~ ~s(<p id="text">new</p>)
  end

  test "slot_html/2 reads a slot on a page with debug_heex_annotations" do
    # What LiveView 1.2.18 renders when it was compiled with that setting.
    caller = "<!-- @caller lib/phoenix_component.ex:3628 (phoenix_live_view) -->"
    html = build_conn() |> get("/slots") |> html_response(200)
    annotated = String.replace(html, ~s(<div id="_lv_portal_wrap_), &(caller <> &1))
    assert annotated != html

    assert slot_html(island(annotated, "card"), :header) == ~s(<p id="head">head 0</p>)
  end

  test "an event in a slot is clicked through the view" do
    {:ok, view, _html} = live(build_conn(), "/slots")

    render_click(view, "clicked")

    assert slot_html(island(view, "card"), :footer) =~ "clicked 1"
  end

  test "slot_html/2 refuses a slot that the island does not declare" do
    {:ok, view, _html} = live(build_conn(), "/slots")

    error = assert_raise ArgumentError, fn -> slot_html(island(view, "card"), :foter) end

    assert Exception.message(error) ==
             "gizzard GZ504: <.card> has no slot :foter. It declares :footer, :header, :inner_block. " <>
               "Use one of those, or add it with slot :name, %{...}."
  end

  defp declare(body) do
    source = """
    defmodule NS.Islands do
      use Gizzard

      #{body}
    end
    """

    Compile.compile([{"assets/solid/Cart.tsx", ""}, {"lib/islands.ex", source}])
  end

  test "GZ106: a slot with attributes" do
    assert declare("slot :item do\n    attr :label, :string\n  end\n\n  solid :cart") == """
           == Compilation error in file lib/islands.ex ==
           ** (CompileError) lib/islands.ex:4: gizzard GZ106: slot :item of solid :cart declares attributes (:label). A slot of an island takes no
           attributes and no :let: the component receives its content as one element. Declare it with:

               slot :item

           and pass what differs as a prop, with attr.
               lib/islands.ex:4: NS.Islands (module)\
           """
  end

  test "GZ105: a slot name with capitals, and a name that the default slot takes" do
    assert declare("slot :sideBar\n  solid :cart") =~
             "gizzard GZ105: slot :sideBar of solid :cart: a slot name has lowercase letters"

    assert declare("slot :inner_block\n  attr :children, :string\n  solid :cart") == """
           == Compilation error in file lib/islands.ex ==
           ** (CompileError) lib/islands.ex:5: gizzard GZ105: attr :children of solid :cart: the slot :inner_block arrives as children too. Give this one
           another name.
               lib/islands.ex:5: NS.Islands (module)\
           """

    assert declare("slot :inner_block\n  slot :children\n  solid :cart") =~
             "gizzard GZ105: slot :children of solid :cart"
  end

  test "an attribute on a slot at a call site is LiveView's own warning" do
    page = """
    defmodule NS.Page do
      use Phoenix.Component
      import NS.Islands

      def render(assigns) do
        ~H\"\"\"
        <.cart><:footer label="x">text</:footer></.cart>
        \"\"\"
      end
    end
    """

    islands = """
    defmodule NS.Islands do
      use Gizzard

      slot :footer
      solid :cart
    end
    """

    assert Compile.compile([
             {"assets/solid/Cart.tsx", ""},
             {"lib/islands.ex", islands},
             {"lib/page.ex", page}
           ]) =~ ~s(undefined attribute "label" in slot "footer" for component NS.Islands.cart/1)
  end

  test "a :let on a slot compiles without a warning: a variable is nil, and a pattern raises at render" do
    page = fn pattern ->
      """
      defmodule NS.Page do
        use Phoenix.Component
        import NS.Islands

        def render(assigns) do
          ~H\"\"\"
          <.cart><:footer :let={#{pattern}}>got {inspect(row)}</:footer></.cart>
          \"\"\"
        end
      end
      """
    end

    islands =
      "defmodule NS.Islands do\n  use Gizzard\n\n  slot :footer\n  solid :cart\nend\n"

    files = &[{"assets/solid/Cart.tsx", ""}, {"lib/islands.ex", islands}, {"lib/page.ex", &1}]

    # `load!` raises if the compiler prints anything.
    variable = Module.concat(Compile.load!(files.(page.("row"))), Page)
    assert render_component(&variable.render/1, []) =~ "got nil"

    pattern = Module.concat(Compile.load!(files.(page.("%{row: row}"))), Page)

    assert_raise RuntimeError, ~r/cannot match arguments sent from render_slot.* :let/s, fn ->
      render_component(&pattern.render/1, [])
    end
  end

  test "a slot becomes a JSX.Element prop, optional unless it is required" do
    namespace =
      Compile.load!([
        {"assets/solid/Cart.tsx", ""},
        {"lib/islands.ex",
         """
         defmodule NS do
           use Gizzard

           slot :inner_block, required: true
           @doc false
           slot :footer, doc: "Under the rows."
           solid :cart
         end
         """}
      ])

    [{_path, generated}] = Gizzard.TypeScript.files(namespace.__gizzard__())

    assert generated =~ ~s(import type { JSX } from "@solidjs/web";\n)

    assert generated =~ """
           export interface CartProps {
             readonly children: JSX.Element;
             /** Under the rows. */
             readonly footer?: JSX.Element;
           }
           """
  end

  test "a slot's target escapes a quote in the id" do
    target = Gizzard.Island.portal_target("a'b\\c", :footer)

    assert target =~ "[id='a\\'b\\\\c']"
    assert target =~ "[id='_lv_portal_wrap_gz:a\\'b\\\\c:footer']"
  end

  test "the dead render holds the slot's content in a template" do
    html = build_conn() |> get("/slots") |> html_response(200)

    assert slot_html(island(html, "card"), :header) == ~s(<p id="head">head 0</p>)
  end
end
