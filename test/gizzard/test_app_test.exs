defmodule Gizzard.TestAppTest do
  use ExUnit.Case, async: true

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  @endpoint Gizzard.TestApp.Endpoint

  test "the test application serves a LiveView" do
    {:ok, view, _html} = live(build_conn(), "/basic")

    assert view |> element("#inc") |> render_click() =~ ~s(<p id="count">1</p>)
  end
end
