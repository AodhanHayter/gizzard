defmodule UiKitWebTest do
  @moduledoc "What the server gives the islands, and does with what they send."
  use ExUnit.Case, async: true

  import Gizzard.Test
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias UiKitWeb.UI.Combobox
  alias UiKitWeb.UI.Select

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

  test "a field takes the values that a schema has, such as an atom, a number and nil" do
    for {value, sent} <- [{:basic, "basic"}, {1, "1"}, {nil, nil}, {"", ""}],
        component <- [&Select.select_field/1, &Combobox.combobox_field/1] do
      form = Phoenix.Component.to_form(%{"plan" => value}, as: "booking")
      options = [%{value: :basic, label: "Basic"}, %{value: 1, label: 1}]
      html = render_component(component, field: form[:plan], label: "Plan", options: options)
      island = html |> LazyHTML.from_fragment() |> LazyHTML.query("solid-island")

      assert [JSON.encode!(sent)] == LazyHTML.attribute(island, "data-p-value")
      assert [json] = LazyHTML.attribute(island, "data-p-options")

      assert [
               %{"value" => "basic", "label" => "Basic"},
               %{"value" => "1", "label" => "1"}
             ] = JSON.decode!(json)
    end
  end

  test "the search replies with the cities that match" do
    {:ok, view, _html} = live(build_conn(), "/")
    emit(island(view, "booking"), :search, %{query: "BER"})
    assert_reply(view, %{"cities" => [%{"label" => "Bergen"}, %{"label" => "Berlin"} | _]})
  end
end
