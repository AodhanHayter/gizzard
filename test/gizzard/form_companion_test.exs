defmodule Gizzard.FormCompanionTest do
  # What an island with a form and uploads renders, as `Phoenix.LiveViewTest` sees it.
  use ExUnit.Case, async: true

  import Gizzard.Test
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Gizzard.TestApp.Compile
  alias Gizzard.TestApp.Islands

  @endpoint Gizzard.TestApp.Endpoint

  defp form_attributes(html) do
    [{"form", attributes, _}] =
      html |> LazyHTML.from_fragment() |> LazyHTML.query("form") |> LazyHTML.to_tree()

    Map.new(attributes)
  end

  for source <- ["ecto", "ash"] do
    describe "with #{source}" do
      setup do
        {:ok, view, html} = live(build_conn(), "/checkout?source=#{unquote(source)}")
        %{view: view, html: html}
      end

      test "a hidden form beside the island holds the events and the file inputs", %{view: view} do
        attributes = form_attributes(render(view))

        assert attributes == %{
                 "id" => "gz:checkout:_form",
                 "phx-change" => "validate",
                 "phx-submit" => "save",
                 "hidden" => ""
               }

        for name <- ["photos", "docs"] do
          assert has_element?(view, "form[id='gz:checkout:_form'] input[type=file][name=#{name}]")
        end

        refute has_element?(view, "solid-island input[type=file]")
        refute has_element?(view, "form solid-island")
      end

      test "the island gets the form, with the form's id for its controls, and the uploads", %{
        view: view
      } do
        props = props(island(view, "checkout"))

        assert props["form"]["ref"] == "gz:checkout:_form"
        assert props["form"]["fields"]["email"]["value"] == "a@b.c"

        assert Enum.map(props["form"]["lists"]["lines"]["rows"], & &1["fields"]["name"]["value"]) ==
                 ["apple", "pear"]

        assert %{
                 "name" => "photos",
                 "accept" => ".png,.jpg",
                 "max_entries" => 2,
                 "max_file_size" => 100_000,
                 "entries" => [],
                 "errors" => []
               } = props["photos"]

        assert props["docs"]["ref"] != props["photos"]["ref"]
      end

      test "a change of the form, and an upload, arrive in the island", %{view: view} do
        view
        |> element("form[id='gz:checkout:_form']")
        |> render_change(%{"_target" => ["f", "email"]})

        # External controls are not inside the form, so a test sends their params to the event.
        render_change(view, "validate", %{"f" => %{"email" => "nope"}})

        assert props(island(view, "checkout"))["form"]["fields"]["email"]["errors"] == [
                 "must have an @"
               ]

        docs =
          file_input(view, "form[id='gz:checkout:_form']", :docs, [
            %{name: "a.txt", content: "abc", type: "text/plain"}
          ])

        render_upload(docs, "a.txt")

        assert [%{"client_name" => "a.txt", "progress" => 100, "errors" => []}] =
                 props(island(view, "checkout"))["docs"]["entries"]
      end

      test "no secret of the record is in the page", %{view: view, html: html} do
        refute html =~ "SECRET"
        refute render(view) =~ "SECRET"
      end
    end
  end

  test "an island with an upload and no form gets the form too" do
    namespace =
      Compile.load!([
        {"assets/solid/Avatar.tsx", ""},
        {"lib/avatar.ex",
         """
         defmodule NS.Islands do
           use Gizzard

           attr :photo, :upload, required: true
           solid :avatar
         end

         defmodule NS.Live do
           use Phoenix.LiveView
           import NS.Islands

           def mount(_params, _session, socket),
             do: {:ok, allow_upload(socket, :photo, accept: :any)}

           def render(assigns) do
             ~H|<.avatar photo={@uploads.photo} phx-change="validate" phx-submit="save" />|
           end
         end
         """}
      ])

    {:ok, view, _html} = live_isolated(build_conn(), Module.concat(namespace, Live))

    assert has_element?(view, "form[phx-change=validate] input[type=file][name=photo]")
    assert %{"accept" => "", "entries" => []} = props(island(view, "avatar"))["photo"]
  end

  test "the schema digest changes with the form's shape, and Info lists it" do
    island = Enum.find(Islands.__gizzard__(), &(&1.name == :checkout))
    form = Enum.find(island.props, &(&1.name == :form))
    {:form, shape} = form.type

    changed = %{form | type: {:form, Map.delete(shape, :note)}}
    props = [changed | List.delete(island.props, form)]

    refute Gizzard.Island.schema(%{island | props: props}) == Gizzard.Island.schema(island)
    assert shape.password == {:write_only, :string}
    assert island in Gizzard.Info.islands(:gizzard)
  end
end
