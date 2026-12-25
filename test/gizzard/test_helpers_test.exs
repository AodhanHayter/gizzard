defmodule Gizzard.TestHelpersTest do
  use ExUnit.Case, async: true

  import Gizzard.Test
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  @endpoint Gizzard.TestApp.Endpoint

  defp message(fun), do: Exception.message(assert_raise(ArgumentError, fun))

  test "island/2 and props/1 read what the browser receives, by DOM id or by name" do
    {:ok, view, _html} = live(build_conn(), "/toggle")

    assert props(island(view, "stays")) == %{"label" => "stays", "count" => 1}
    assert %{id: "late", name: "counter"} = island(view, "late")

    view |> element("#inc") |> render_click()

    assert props(island(view, "stays"))["count"] == 2
  end

  test "island/2 takes a name when one island has it" do
    {:ok, view, _html} = live(build_conn(), "/probe")

    assert %{id: "named"} = island(view, "named")
    {:ok, rows, _html} = live(build_conn(), "/rows")
    assert %{id: "coded_rows"} = island(rows, :coded_rows)
  end

  test "island/2 takes the HTML of a dead render" do
    html = build_conn() |> get("/toggle") |> html_response(200)

    assert props(island(html, "late")) == %{"label" => "late", "count" => 1}
  end

  test "an element that does not hold an island's slots or streams is refused, one that does is read" do
    {:ok, view, _html} = live(build_conn(), "/slots?lock=1")

    assert message(fn -> view |> element("#other") |> island("other") end) == """
           gizzard GZ506: <.card id="other"> has the slot :footer, whose <template id="gz:other:footer"> is not in what \
           island/2 was given. LiveView renders it beside the island and not inside. Read the island from the \
           view, island(view, "other"), or from an element around the island.\
           """

    card = view |> element("#form") |> island("card")
    assert slot_html(card, :header) == ~s(<p id="head">head 0</p>)

    {:ok, view, _html} = live(build_conn(), "/streams?form=1")

    assert message(fn -> view |> element("#feed") |> island("feed") end) =~
             ~s(GZ506: <.feed id="feed"> has the stream :lines, whose <div id="gz:feed:lines"> is not in)

    feed = view |> element("#form") |> island("feed")
    assert [%{"text" => "Line 1"} | _] = props(feed)["lines"]
  end

  test "a missing island lists what is on the page" do
    {:ok, view, _html} = live(build_conn(), "/toggle")

    assert message(fn -> island(view, "cart") end) == """
           gizzard GZ501: no island "cart" on this page. The page has:

               <.counter id="stays">
               <.counter id="late">\
           """

    {:ok, basic, _html} = live(build_conn(), "/basic")

    assert message(fn -> island(basic, "cart") end) ==
             ~s(gizzard GZ501: no island "cart" on this page. The page has no islands.)
  end

  test "a name that two islands share lists their ids" do
    {:ok, view, _html} = live(build_conn(), "/toggle")

    assert message(fn -> island(view, "counter") end) == """
           gizzard GZ502: 2 islands are named "counter" on this page. Ask for one by its id:

               island(page, "stays")
               island(page, "late")\
           """
  end

  test "an id that two islands share says so" do
    host = ~s(<solid-island id="a" data-name="counter"></solid-island>)

    assert message(fn -> island(host <> host, "a") end) ==
             "gizzard GZ502: 2 islands have the id \"a\" on this page. " <>
               "Give each call of an island its own id."
  end
end
