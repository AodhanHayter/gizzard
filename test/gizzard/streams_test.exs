defmodule Gizzard.StreamsTest do
  # A `{:stream, t}` prop as it is rendered: the stream container that LiveView applies every operation to.
  use ExUnit.Case, async: false

  import Gizzard.Test
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Gizzard.EncodeError
  alias Gizzard.TestApp.Compile
  alias Phoenix.LiveView.LiveStream

  @endpoint Gizzard.TestApp.Endpoint
  # The refused pages are logged by the endpoint.
  @moduletag :capture_log

  @operations [
    {"insert at the end", [%{op: "insert", id: 4}]},
    {"insert at the start", [%{op: "insert", id: 5, at: 0}]},
    {"insert at an index", [%{op: "insert", id: 6, at: 2}]},
    {"update of an existing row", [%{op: "insert", id: 2, text: "two"}]},
    {"update with at: 0, which does not move", [%{op: "insert", id: 3, text: "3", at: 0}]},
    {"update_only of an existing row", [%{op: "insert", id: 1, text: "one", update_only: true}]},
    {"update_only of a missing row", [%{op: "insert", id: 40, update_only: true}]},
    {"delete", [%{op: "delete", id: 2}]},
    {"a positive limit", [%{op: "insert", id: 7, at: 0, limit: 3}]},
    {"a negative limit", [%{op: "insert", id: 8, limit: -3}]},
    {"several in one render",
     [%{op: "delete", id: 8}, %{op: "insert", id: 8, at: 0}, %{op: "insert", id: 9}]},
    {"reset", [%{op: "reset", ids: [10, 11, 12]}]},
    {"reset with a positive limit", [%{op: "reset", ids: [1, 2, 3, 4], limit: 2}]},
    {"reset with a negative limit", [%{op: "reset", ids: [1, 2, 3, 4], limit: -2}]},
    {"a prop and a stream in one render", [%{op: "insert", id: 13}, %{op: "prop"}]},
    {"reset to nothing", [%{op: "reset", ids: []}]},
    {"an insert after that", [%{op: "insert", id: 14}]},
    {"delete of the last row", [%{op: "delete", id: 14}]}
  ]

  defp island_rows(view),
    do: for(row <- props(island(view, "feed"))["lines"], do: [row["id"], row["text"]])

  defp native_rows(view) do
    view
    |> render()
    |> LazyHTML.from_document()
    |> LazyHTML.query("#native > li")
    |> Enum.map(fn li ->
      ["native-" <> id] = LazyHTML.attribute(li, "id")
      [id, String.trim(LazyHTML.text(li))]
    end)
  end

  defp truth(view) do
    [rows] =
      view
      |> render()
      |> LazyHTML.from_document()
      |> LazyHTML.query("#truth")
      |> LazyHTML.attribute("data-rows")

    for row <- String.split(rows, "\n", trim: true), do: String.split(row, ":", parts: 2)
  end

  test "each stream operation changes the rows of the island as it changes a native stream" do
    {:ok, view, _html} = live(build_conn(), "/streams")

    assert island_rows(view) == native_rows(view)

    for {name, ops} <- @operations do
      render_hook(view, "ops", %{
        "ops" => Enum.map(ops, &(&1 |> JSON.encode!() |> JSON.decode!()))
      })

      assert {name, island_rows(view)} == {name, native_rows(view)}
      assert {name, island_rows(view)} == {name, truth(view)}
    end
  end

  test "props/1 gives stream rows as the component receives them, from a live view or from a dead render" do
    {:ok, view, html} = live(build_conn(), "/streams")

    assert %{"v" => 0, "lines" => [first | _]} = props(island(view, "feed"))
    assert first == %{"__dom_id" => "lines-1", "id" => "1", "text" => "Line 1"}
    assert props(island(html, "feed"))["lines"] == props(island(view, "feed"))["lines"]
  end

  test "the rows are in the page before the host, in a container that LiveView streams into" do
    html = build_conn() |> get("/streams") |> html_response(200)

    assert [{"div", attributes, [_, _, _]}] =
             html
             |> LazyHTML.from_document()
             |> LazyHTML.query("[id='gz:feed:lines']")
             |> LazyHTML.to_tree()

    assert %{
             "phx-update" => "stream",
             "phx-hook" => "GizzardRows",
             "data-rows" => "lines",
             "hidden" => ""
           } = Map.new(attributes)

    assert html =~ ~s(data-r-lines="gz:feed:lines")
    assert :binary.match(html, "id=\"gz:feed:lines\"") < :binary.match(html, "<solid-island")
  end

  defp refused(query) do
    error = assert_raise EncodeError, fn -> get(build_conn(), "/streams?bad=#{query}") end
    message = Exception.message(error)
    refute message =~ "SECRET"
    message
  end

  test "a row that holds a struct where a shape is declared raises without printing it" do
    assert refused("struct") == """
           gizzard GZ301: <.feed id="feed"> cannot send prop `lines`.

             at:       lines
             expected: a map with the keys :id, :text
             got:      a %URI{} struct

           Pass the declared keys only, for example Map.take(value, [:id, :text]), or declare {URI, [:id, :text]} in place of the shape.

           The type is declared at test/support/islands.ex:81.
           """
  end

  test "a row with a key that the shape does not name raises without printing it" do
    assert refused("extra") == """
           gizzard GZ301: <.feed id="feed"> cannot send prop `lines`.

             at:       lines
             expected: only the keys :id, :text
             got:      a map that also has the key :password

           Add the key to the shape, or leave it out, for example with Map.take(value, [:id, :text]).

           The type is declared at test/support/islands.ex:81.
           """
  end

  test "a list where a stream belongs raises, rather than showing no rows" do
    assert refused("list") == """
           gizzard GZ301: <.feed id="feed"> cannot send prop `lines`.

             at:       lines
             expected: a stream
             got:      a list

           Fill it with stream/4 and pass lines={@streams.lines}.

           The type is declared at test/support/islands.ex:81.
           """
  end

  @source """
  defmodule NS do
    use Gizzard

    attr :rows, {:stream, %{id: :string, meta: :map}}, required: true
    attr :people, {:stream, {Gizzard.TestApp.Account, [:id, :name]}}
    solid :feed
  end
  """

  describe "a declaration" do
    setup do
      %{islands: Compile.load!([{"assets/solid/Feed.tsx", ""}, {"lib/islands.ex", @source}])}
    end

    test "a stream that is left out has no rows, and is never nil", %{islands: islands} do
      assert [%{props: [%{type: {:stream, _}}, %{type: {:stream, _}}]}] = islands.__gizzard__()

      assert [{"div", _, []}, {"div", _, []}, {"solid-island", _, _}] =
               render_component(&islands.feed/1, rows: [])
               |> LazyHTML.from_fragment()
               |> LazyHTML.to_tree(skip_whitespace_nodes: true)
    end

    # What `stream/4` puts in the assigns, which a component test cannot otherwise make.
    defp stream(name, rows), do: LiveStream.new(name, 0, rows, [])

    test "a struct row sends the fields that the type names", %{islands: islands} do
      account = %Gizzard.TestApp.Account{id: 1, name: "Ann", password_hash: "SECRET"}
      html = render_component(&islands.feed/1, rows: [], people: stream(:people, [account]))

      assert [%{"name" => "Ann"} = row] =
               Gizzard.Test.props(Gizzard.Test.island(html, "feed"))["people"]

      assert Map.keys(row) == ["__dom_id", "id", "name"]
    end

    test "a struct inside a row says how to name its fields", %{islands: islands} do
      stream = stream(:rows, [%{id: "1", meta: %{owner: URI.parse("/SECRET")}}])

      error =
        assert_raise EncodeError, fn -> render_component(&islands.feed/1, rows: stream) end

      assert Exception.message(error) =~
               "attr :rows, {:stream, %{meta: %{owner: {URI, [:id, :name]}}}}\n"

      refute Exception.message(error) =~ "SECRET"
    end
  end

  defp declare(type) do
    source = """
    defmodule NS.Islands do
      use Gizzard

      attr :rows, #{type}, required: true
      solid :feed
    end
    """

    Compile.compile([{"assets/solid/Feed.tsx", ""}, {"lib/islands.ex", source}])
  end

  test "GZ102: rows that are not objects" do
    assert declare("{:stream, :string}") == """
           == Compilation error in file lib/islands.ex ==
           ** (CompileError) lib/islands.ex:4: gizzard GZ102: attr :rows has type {:stream, :string}, whose rows are not objects with known fields.
           A component identifies a row by the __dom_id that it adds to it. Write, for example:

               attr :rows, {:stream, %{id: :string, text: :string}}
               lib/islands.ex:4: NS.Islands (module)\
           """
  end

  test "GZ102: a row that holds what only a prop can be" do
    assert declare("{:stream, %{close: Phoenix.LiveView.JS}}") =~
             "attr :rows has type {:stream, %{close: Phoenix.LiveView.JS}}, which holds a JS command"

    assert declare("{:stream, %{photos: :upload}}") =~
             "gizzard GZ102: attr :rows has type {:stream, %{photos: :upload}}, in which :upload cannot be part of a row."
  end

  test "GZ102: a stream inside another type" do
    assert declare("{:nullable, {:stream, %{id: :string}}}") == """
           == Compilation error in file lib/islands.ex ==
           ** (CompileError) lib/islands.ex:4: gizzard GZ102: attr :rows has type {:nullable, {:stream, %{id: :string}}}, which holds a stream inside a value. A stream is a prop
           of its own, and is empty rather than nil. Declare it with:

               attr :rows, {:stream, %{id: :string}}
               lib/islands.ex:4: NS.Islands (module)\
           """

    assert declare("%{inner: {:stream, :map}}") =~ "which holds a stream inside a value"
  end
end
