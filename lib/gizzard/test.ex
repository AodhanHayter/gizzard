defmodule Gizzard.Test do
  @moduledoc """
  Reads the islands of a page in tests, without a browser.

      import Gizzard.Test

      {:ok, view, _html} = live(conn, ~p"/cart")
      assert %{"items" => [%{"name" => "Tea"}]} = props(island(view, "cart"))

  The props are read from the host's `data-p-*` attributes, which are what the browser's component receives.
  An island is read as the page is when `island/2` is called: call it again after an update.
  """

  alias Phoenix.LiveViewTest.Element
  alias Phoenix.LiveViewTest.View

  defmodule Island do
    @moduledoc "One island on a page: its DOM id, its name and the attributes of its host."

    @enforce_keys [:id, :name, :attributes]
    defstruct [:id, :name, :attributes]

    @type t :: %__MODULE__{
            id: String.t(),
            name: String.t(),
            attributes: %{String.t() => String.t()}
          }
  end

  @doc """
  The island on the page whose DOM id is `id_or_name`, or else the only island of that name.

  `page` is a `Phoenix.LiveViewTest` view or element, or HTML, such as a `html_response/2`. Raises
  `ArgumentError`, which lists the islands on the page, if there is none or more than one.
  """
  @spec island(View.t() | Element.t() | String.t(), atom | String.t()) :: Island.t()
  def island(page, id_or_name) do
    wanted = to_string(id_or_name)
    islands = page |> html() |> islands()

    case {Enum.filter(islands, &(&1.id == wanted)), Enum.filter(islands, &(&1.name == wanted))} do
      {[island], _} ->
        island

      {[], [island]} ->
        island

      {[], []} ->
        raise ArgumentError,
              "gizzard GZ501: no island #{inspect(wanted)} on this page. #{describe(islands)}"

      {[], named} ->
        raise ArgumentError,
              "gizzard GZ502: #{length(named)} islands are named #{inspect(wanted)} on this page. " <>
                "Ask for one by its id:\n\n" <>
                Enum.map_join(named, "\n", &"    island(page, #{inspect(&1.id)})")

      {[_ | _] = same_id, _} ->
        raise ArgumentError,
              "gizzard GZ502: #{length(same_id)} islands have the id #{inspect(wanted)} on this " <>
                "page. Give each call of an island its own id."
    end
  end

  @doc "The island's props as the browser receives them: names and values as decoded JSON."
  @spec props(Island.t()) :: %{String.t() => term}
  def props(%Island{attributes: attributes}) do
    for {"data-p-" <> name, json} <- attributes, into: %{}, do: {name, JSON.decode!(json)}
  end

  defp html(html) when is_binary(html), do: html

  defp html(%module{} = page) when module in [View, Element],
    do: Phoenix.LiveViewTest.render(page)

  defp islands(html) do
    html
    |> LazyHTML.from_document()
    |> LazyHTML.query("solid-island")
    |> LazyHTML.attributes()
    |> Enum.map(fn attributes ->
      attributes = Map.new(attributes)
      %Island{id: attributes["id"], name: attributes["data-name"], attributes: attributes}
    end)
  end

  defp describe([]), do: "The page has no islands."

  defp describe(islands) do
    "The page has:\n\n" <>
      Enum.map_join(islands, "\n", &"    <.#{&1.name} id=#{inspect(&1.id)}>")
  end
end
