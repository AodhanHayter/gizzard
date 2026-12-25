defmodule Gizzard.TestEventsTest do
  # `Gizzard.Test.emit/3` and `assert_push/3`: they speak and listen as an island's component does, and refuse
  # what the declaration does not allow.
  use ExUnit.Case, async: true

  import Gizzard.Test
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  @endpoint Gizzard.TestApp.Endpoint

  setup do
    {:ok, view, _html} = live(build_conn(), "/panels")
    %{view: view}
  end

  defp message(fun), do: Exception.message(assert_raise(ArgumentError, fun))

  defp qty(view, id), do: props(island(view, id))["qty"]

  # Where `:set_qty` and the island are declared, without pinning line numbers.
  defp where(message), do: Regex.replace(~r/islands\.ex:\d+/, message, "islands.ex:N")

  test "emit/3 sends the payload to the handler, which the reply answers", %{view: view} do
    emit(island(view, "a"), :set_qty, %{qty: 5})

    assert qty(view, "a") == 5
    assert qty(view, "b") == 1
    assert_reply(view, %{"qty" => 5})
  end

  test "emit/3 follows the island's phx-target to its LiveComponent", %{view: view} do
    emit(island(view, "inner"), :set_qty, %{qty: 9})

    assert qty(view, "inner") == 9
    assert view |> element("#got") |> render() =~ ~s(<p id="got"></p>)
  end

  test "assert_push/3 takes a push of the one island, with atom keys, and binds", %{view: view} do
    view |> element("#push-a") |> render_click()

    assert_push island(view, "a"), :highlight, %{note: note}
    assert note == "for a"
  end

  test "assert_push/3 does not take another island's push", %{view: view} do
    view |> element("#push-a") |> render_click()
    island = island(view, "b")

    assert_raise ExUnit.AssertionError, fn -> assert_push island, :highlight, %{} end
  end

  test "an event that the island does not declare", %{view: view} do
    assert message(fn -> emit(island(view, "a"), :set_quantity, %{qty: 2}) end) ==
             "gizzard GZ504: <.panel> has no event :set_quantity. It declares :note, :set_qty. " <>
               "Use one of those, or add it with event :name, %{...}."
  end

  test "a payload of the wrong type", %{view: view} do
    assert where(message(fn -> emit(island(view, "a"), :set_qty, %{qty: "SECRET"}) end)) == """
           gizzard GZ505: emit(island, :set_qty, payload) cannot send this payload from <.panel id="a">.

             at:       payload.qty
             expected: :integer
             got:      a string of 6 bytes

           The type is declared at test/support/islands.ex:N.\
           """
  end

  test "a payload with a key too many, or one too few", %{view: view} do
    assert message(fn -> emit(island(view, "a"), :set_qty, %{qty: 2, extra: 1}) end) =~ """
             at:       payload
             expected: only the declared keys
             got:      the key "extra" too
           """

    assert message(fn -> emit(island(view, "a"), :set_qty) end) =~ """
             at:       payload.qty
             expected: :integer
             got:      no :qty key
           """
  end

  test "an event that the call does not wire", %{view: view} do
    island = island(view, "a")

    assert message(fn -> emit(island, :note, %{text: "a", on: "2026-01-02"}) end) ==
             "gizzard GZ504: <.panel id=\"a\"> has no event name for :note, so the browser's component " <>
               "could not send it. Pass on_note=\"event_name\" where the island is called."
  end

  test "a date is written as the browser sends it, a string", %{view: view} do
    island = island(view, "a")

    assert message(fn -> emit(island, :note, %{text: "a", on: ~D[2026-01-02]}) end) =~ """
             at:       payload.on
             expected: a string
             got:      a %Date{} struct
           """
  end

  test "a push that the island does not declare, or a key that the push does not send", %{
    view: view
  } do
    island = island(view, "a")

    assert message(fn -> assert_push island, :highlite, %{} end) ==
             "gizzard GZ504: <.panel> has no push :highlite. It declares :highlight. " <>
               "Use one of those, or add it with push :name, %{...}."

    assert message(fn -> assert_push island, :highlight, %{text: _} end) ==
             "gizzard GZ505: assert_push(island, :highlight, pattern) names the key \"text\", " <>
               "which the push does not send. It sends :note."
  end

  test "an island read from HTML cannot send or listen" do
    island = island(build_conn() |> get("/panels") |> html_response(200), "a")

    assert message(fn -> emit(island, :set_qty, %{qty: 2}) end) ==
             "gizzard GZ504: emit/3 needs an island that was read from a live view: " <>
               "island(view, \"cart\"), not from an element or from HTML."
  end
end
