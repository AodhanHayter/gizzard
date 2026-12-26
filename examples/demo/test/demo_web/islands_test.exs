defmodule DemoWeb.IslandsTest do
  @moduledoc "The islands of each page, read and spoken for without a browser."
  use DemoWeb.ConnCase, async: true

  # region: setup
  import Gizzard.Test
  import Phoenix.LiveViewTest

  # endregion

  test "an island's props and component are found without reading the source" do
    # region: introspection
    # Every island of the application, as `mix gizzard.list --json` prints them.
    cart = Enum.find(Gizzard.Info.islands(:demo), &(&1.name == :cart))

    # Where it is declared, and the file of its component.
    assert cart.file == "lib/demo_web/islands.ex"
    assert cart.component == "assets/solid/Cart.tsx"

    # What the component gets and what it can send.
    assert Enum.map(cart.props, & &1.name) == [:items, :currency]
    assert Enum.map(cart.events, & &1.name) == [:remove, :set_qty]
    assert Enum.map(cart.pushes, & &1.name) == [:highlight]
    # endregion
  end

  # region: props
  test "the cart gets its lines, and a removed one goes", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/shop")

    cart = island(view, "cart")
    assert %{"items" => [%{"name" => "Tea", "price" => "3.90"} | _]} = props(cart)

    # `emit/3` checks the event and its payload against the declaration.
    emit(cart, :remove, %{id: "tea"})
    assert %{"items" => [%{"name" => "Cup"} | _]} = props(island(view, "cart"))
  end

  # endregion

  # region: push
  test "a restock is pushed to the cart", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/shop")

    render_click(view, "restock")

    assert_push(island(view, "cart"), :highlight, %{id: id})
    assert id == "tea"
  end

  # endregion

  # region: stream
  test "the feed's rows are the stream's", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/feed")

    view |> form("#say", %{text: "Hello"}) |> render_submit()

    assert %{"activity" => [%{"text" => "Hello"}, %{"text" => "Opened the feed"}]} =
             props(island(view, "feed"))
  end

  # endregion

  # region: slot
  test "a slot is read with slot_html, and clicked through the view", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/panel")
    assert slot_html(island(view, "panel"), :footer) =~ "Add one"

    # A slot is a portal, which `element/2` cannot see into.
    render_click(view, "add")

    assert slot_html(island(view, "panel"), :inner_block) =~ "1 orders"
  end

  # endregion

  # region: form
  test "the signup validates and saves", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/signup")

    # The controls are not inside the `<form>` that the test sees, so their params go with the event.
    render_change(view, "validate", %{"signup" => %{"email" => "", "password" => "hunter2"}})

    %{"form" => form} = props(island(view, "signup"))
    assert [_ | _] = form["fields"]["email"]["errors"]
    # A write-only field never comes back.
    assert form["fields"]["password"]["value"] == ""

    render_submit(view, "save", %{"signup" => %{"email" => "a@b.c"}})
    assert render(view) =~ "Saved a@b.c"
  end

  # endregion

  test "the RSVP validates and saves through AshPhoenix", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/rsvp")

    render_change(view, "validate", %{"rsvp" => %{"email" => ""}})
    %{"form" => form} = props(island(view, "signup"))
    assert [_ | _] = form["fields"]["email"]["errors"]

    render_submit(view, "save", %{"rsvp" => %{"email" => "a@b.c"}})
    assert render(view) =~ "Saved a@b.c"
  end
end
