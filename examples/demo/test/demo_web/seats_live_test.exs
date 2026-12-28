defmodule DemoWeb.SeatsLiveTest do
  # One box office serves all tests.
  use DemoWeb.ConnCase, async: false

  import Gizzard.Test
  import Phoenix.LiveViewTest

  alias Demo.Tickets.{BoxOffice, Venue}

  defp hold(view, seats, rival \\ false),
    do: emit(island(view, "seat_map"), :hold, %{seats: seats, rival: rival})

  defp free(count) do
    taken = MapSet.new(BoxOffice.taken(), & &1.id)
    Venue.seats() |> Enum.map(& &1.id) |> Enum.reject(&(&1 in taken)) |> Enum.take(-count)
  end

  test "one buyer gets a seat, and the other hears that it is taken", %{conn: conn} do
    [seat] = free(1)
    {:ok, ann, _html} = live(conn, ~p"/seats")
    {:ok, bob, _html} = live(conn, ~p"/seats")

    hold(ann, [seat])
    hold(bob, [seat])

    assert props(island(ann, "seat_map"))["mine"] == [seat]
    assert props(island(bob, "seat_map"))["mine"] == []

    assert %{"id" => ^seat, "sold" => false} =
             Enum.find(props(island(bob, "seat_map"))["taken"], &(&1["id"] == seat))

    emit(island(ann, "seat_map"), :release, %{seats: [seat]})
    refute Enum.any?(props(island(bob, "seat_map"))["taken"], &(&1["id"] == seat))
  end

  test "a seat that does not exist, and a seventh one, are refused", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/seats")
    six = free(7) |> tl()

    hold(view, ["Z-Z-1"])
    hold(view, six)
    hold(view, [hd(free(7))])

    assert Enum.sort(props(island(view, "seat_map"))["mine"]) == Enum.sort(six)
  end

  test "nobody can give back what another holds", %{conn: conn} do
    [seat] = free(1)
    {:ok, ann, _html} = live(conn, ~p"/seats")
    {:ok, bob, _html} = live(conn, ~p"/seats")
    hold(ann, [seat])

    emit(island(bob, "seat_map"), :release, %{seats: [seat]})

    assert Enum.any?(BoxOffice.taken(), &(&1.id == seat))
  end

  test "the best seats lie side by side and replace the hold", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/seats")
    [old] = free(1)
    hold(view, [old])

    emit(island(view, "seat_map"), :best, %{count: 4})

    mine = props(island(view, "seat_map"))["mine"]
    assert length(mine) == 4 and old not in mine
    [first | _] = seats = mine |> Enum.map(&Venue.seat/1) |> Enum.sort_by(& &1.x)
    assert Enum.all?(seats, &(abs(&1.y - first.y) < 20 and &1.x - first.x < 50))
  end

  test "the form sells the seats", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/seats")
    [seat] = free(1)
    hold(view, [seat])

    render_submit(view, "buy", %{"order" => %{"name" => "Ann", "email" => ""}})
    assert slot_html(island(view, "seat_map"), :checkout) =~ "can&#39;t be blank"

    render_submit(view, "buy", %{"order" => %{"name" => "Ann", "email" => "a@b.c"}})
    assert slot_html(island(view, "seat_map"), :checkout) =~ "1 ticket for a@b.c"
    assert %{sold: true} = Enum.find(BoxOffice.taken(), &(&1.id == seat))
  end

  test "a hold that ends frees the seat and says so", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/seats")
    [seat] = free(1)
    hold(view, [seat])

    # What the box office's timer sends after five minutes.
    %{seats: %{^seat => {buyer, :held}}, holds: holds} = :sys.get_state(BoxOffice)
    send(BoxOffice, {:expired, buyer, holds[buyer].ends_at})
    refute Enum.any?(BoxOffice.taken(), &(&1.id == seat))

    assert slot_html(island(view, "seat_map"), :checkout) =~ "five minutes are over"

    # The form was on its way already.
    render_submit(view, "buy", %{"order" => %{"name" => "Ann", "email" => "a@b.c"}})
    refute slot_html(island(view, "seat_map"), :checkout) =~ "ticket"
  end

  test "a full hall gets some seats back" do
    before = length(BoxOffice.taken())
    BoxOffice.return_tickets(5)
    assert length(BoxOffice.taken()) == before - 5
  end

  test "the plain version changes the same hold", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/seats?version=liveview")
    [seat] = free(1)

    view |> element("#seat-#{seat}") |> render_click()
    assert has_element?(view, "#seat-#{seat}[data-state=mine]")
    assert has_element?(view, ".basket li", Venue.seat(seat).name)

    view |> element("#seat-#{seat}") |> render_click()
    assert has_element?(view, "#seat-#{seat}[data-state=free]")
  end
end
