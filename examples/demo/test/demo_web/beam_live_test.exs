defmodule DemoWeb.BeamLiveTest do
  # It measures the system that the other tests run in.
  use DemoWeb.ConnCase, async: false

  import Gizzard.Test
  import Phoenix.LiveViewTest

  alias Demo.Beam

  test "each sample is pushed, with a value for every scheduler", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/beam")
    assert_push(island(view, "beam"), :sample, %{n: first, values: values}, 500)
    assert length(values) == 6 + Beam.facts().schedulers
    assert Enum.all?(Enum.drop(values, 6), &(&1 in 0..100))

    assert_push(island(view, "beam"), :sample, %{n: second}, 500)
    assert second > first
  end

  test "the history has a place for each number up to its last" do
    Process.sleep(200)
    {last, samples} = Beam.history(3)
    assert length(samples) >= 3 and List.last(samples)
    assert_in_delta last * 50, System.system_time(:millisecond), 1000
  end

  test "only a process of the list is described, and not what it holds", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/beam")
    # `Beam.top/0` can be before the first measurement.
    assert_push(island(view, "beam"), :top, %{rows: [%{"id" => id} | _]}, 1500)

    emit(island(view, "beam"), :select, %{id: id})
    assert slot_html(island(view, "beam"), :process) =~ "Messages waiting"

    # A process, but too new to be in the list.
    new = spawn_link(fn -> Process.sleep(:infinity) end)
    emit(island(view, "beam"), :select, %{id: new |> :erlang.pid_to_list() |> to_string()})
    refute slot_html(island(view, "beam"), :process) =~ "Messages waiting"
    emit(island(view, "beam"), :select, %{id: "no pid"})
    assert props(island(view, "beam"))["selected"] == nil
  end

  test "one load runs at a time, and an unknown one never", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/beam")
    emit(island(view, "beam"), :start, %{kind: "everything"})
    assert props(island(view, "beam"))["started"] == 0

    emit(island(view, "beam"), :start, %{kind: "memory"})
    emit(island(view, "beam"), :start, %{kind: "work"})
    assert %{"started" => 1, "running" => "memory"} = props(island(view, "beam"))
  end

  test "the plain version draws lines and sorts the list", %{conn: conn} do
    Process.sleep(200)
    {:ok, view, _html} = live(conn, ~p"/beam?version=liveview")
    assert has_element?(view, "#plain .trace path[d^=M]")
    view |> element("#plain [phx-value-by=memory]") |> render_click()
    assert has_element?(view, "#plain [phx-value-by=memory][aria-pressed=true]")
  end
end
