defmodule UiKitWebTest do
  @moduledoc "What the server gives the islands, and does with what they send."
  use ExUnit.Case, async: true

  import Gizzard.Test
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  @endpoint UiKitWeb.Endpoint

  # region: test
  test "a select of a HEEx form gets the errors of its field, once it is used" do
    {:ok, view, _html} = live(build_conn(), "/heex")
    assert %{"value" => "basic", "errors" => []} = props(island(view, "booking_plan_island"))

    params = %{"email" => "", "_unused_email" => "", "plan" => "first"}
    render_change(view, "validate", %{"booking" => params})

    assert %{"value" => "first", "errors" => ["is sold out"]} =
             props(island(view, "booking_plan_island"))
  end

  # endregion

  test "the search replies with the cities that match" do
    {:ok, view, _html} = live(build_conn(), "/")
    emit(island(view, "booking"), :search, %{query: "BER"})
    assert_reply(view, %{"cities" => [%{"label" => "Bergen"}, %{"label" => "Berlin"} | _]})
  end
end
