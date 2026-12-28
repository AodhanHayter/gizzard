defmodule DemoWeb.BoardLiveTest do
  # One board serves all tests.
  use DemoWeb.ConnCase, async: false

  import Gizzard.Test
  import Phoenix.LiveViewTest

  alias Demo.Board

  setup do
    id = "ctest-#{System.unique_integer([:positive])}"
    {:ok, _} = Board.add(%{id: id, title: "A card", column: "ideas", rank: 500})
    %{id: id}
  end

  defp shown(view, id), do: Enum.find(props(island(view, "board"))["cards"], &(&1["id"] == id))

  defp place(view, id, column, rank, refuse \\ false),
    do:
      emit(island(view, "board"), :place, %{
        places: [%{id: id, column: column, rank: rank}],
        refuse: refuse
      })

  test "a move reaches everybody", %{conn: conn, id: id} do
    {:ok, ann, _html} = live(conn, ~p"/board")
    {:ok, bob, _html} = live(conn, ~p"/board")

    place(ann, id, "done", 1.5)

    assert %{"column" => "done", "rank" => 1.5} = shown(bob, id)
    assert props(island(ann, "board"))["saved"] == 1
    assert props(island(bob, "board"))["saved"] == 0
  end

  test "a place that makes no sense, or is refused, changes nothing", %{conn: conn, id: id} do
    {:ok, view, _html} = live(conn, ~p"/board")

    place(view, id, "nowhere", 1)
    place(view, id, "done", 1.0e12)
    place(view, id, "done", 1, true)
    place(view, "cnobody", "done", 1)
    # Not what `emit/3` lets through, but what a browser can send.
    render_hook(view, "place", %{
      "places" => [%{"id" => id, "column" => "done", "rank" => "1"}],
      "refuse" => false
    })

    render_hook(view, "add", %{"id" => "<b>", "title" => "x", "column" => "done", "rank" => 1})

    assert %{"column" => "ideas", "rank" => 500.0} = shown(view, id)
    assert props(island(view, "board"))["saved"] == 0
    refute Board.card("<b>")
  end

  test "what one points at is pushed to the others, not back", %{conn: conn, id: id} do
    {:ok, ann, _html} = live(conn, ~p"/board")
    {:ok, bob, _html} = live(conn, ~p"/board")

    emit(island(ann, "board"), :point, %{card: id, column: "ideas", x: 0.5, y: 0.5, holding: [id]})

    assert_push(island(bob, "board"), :cursor, %{card: ^id, holding: [^id], name: "Guest " <> _})
    refute_received {_, {:push_event, _, _}}
  end

  test "a cursor stays on the board, whatever a browser sends", %{conn: conn} do
    {:ok, ann, _html} = live(conn, ~p"/board")
    {:ok, bob, _html} = live(conn, ~p"/board")
    long = String.duplicate("x", 100)
    point = %{"card" => long, "x" => -5, "y" => 100_000, "holding" => [long, 1]}

    render_hook(ann, "point", Map.put(point, "column", "nowhere"))
    render_hook(ann, "point", Map.put(point, "column", "done"))

    assert_push(island(bob, "board"), :cursor, %{
      column: "done",
      x: x,
      y: y,
      card: nil,
      holding: []
    })

    assert {x, y} == {0.0, 1.0}
  end

  test "the simulated colleagues rest when every card is in somebody's hand" do
    [person | _] = Board.people()

    held = %{self() => Enum.map(Board.cards(), & &1.id)}
    assert {:noreply, ^held} = Board.Team.handle_info({:look, person}, held)
    assert {:noreply, ^held} = Board.Team.handle_info({:take, person, "cgone"}, held)
  end

  test "a card that a visitor added leaves", %{conn: conn, id: id} do
    {:ok, view, _html} = live(conn, ~p"/board?card=#{id}")
    send(Board, {:remove, id})
    refute Board.card(id)
    refute shown(view, id)
    assert props(island(view, "board"))["opened"] == nil
  end

  test "the open card is edited in the slot", %{conn: conn, id: id} do
    {:ok, view, _html} = live(conn, ~p"/board?card=#{id}")
    assert slot_html(island(view, "board"), :details) =~ "A card"

    render_change(view, "edit", %{
      "card" => %{"title" => "Another", "label" => "Nonsense", "owner" => "lin", "text" => ""}
    })

    render_submit(view, "comment", %{"text" => "<script>"})

    assert %{"title" => "Another", "label" => "Stage", "owner" => "lin", "comments" => 1} =
             shown(view, id)

    assert slot_html(island(view, "board"), :details) =~ "&lt;script&gt;"
  end

  test "the plain version steps a card", %{conn: conn, id: id} do
    {:ok, view, _html} = live(conn, ~p"/board?version=liveview")
    view |> element("#plain-#{id} [phx-value-to=right]") |> render_click()
    assert Board.card(id).column == "next"

    view |> element("#search") |> render_change(%{"search" => "no such card"})
    refute has_element?(view, "#plain-#{id}")
  end
end
