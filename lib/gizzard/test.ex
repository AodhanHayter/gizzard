defmodule Gizzard.Test do
  @moduledoc """
  Reads the islands of a page in tests, and speaks for them, without a browser.

      import Gizzard.Test

      {:ok, view, _html} = live(conn, ~p"/cart")
      cart = island(view, "cart")
      assert %{"items" => [%{"name" => "Tea"}]} = props(cart)

      emit(cart, :remove, %{id: "a1"})
      assert %{"items" => []} = props(island(view, "cart"))
      assert_push cart, :highlight, %{id: "a1"}

  The props are read from the host's `data-p-*` attributes, which are what the browser's component receives.
  An island is read as the page is when `island/2` is called: call it again after an update.
  """

  alias Gizzard.Info
  alias Gizzard.Test.Payload
  alias Phoenix.LiveViewTest.Element
  alias Phoenix.LiveViewTest.View

  # Optional, and `Phoenix.LiveViewTest` needs it, so a test environment has it.
  @compile {:no_warn_undefined, LazyHTML}

  defmodule Island do
    @moduledoc """
    One island on a page: its DOM id, its name, the attributes of its host, the rows of its streams and the HTML
    of its slots. `view` is the live view it was read from, which `emit/3` and `assert_push/3` need.
    """

    @enforce_keys [:id, :name, :attributes]
    defstruct [:id, :name, :attributes, :view, rows: %{}, slots: %{}]

    @type t :: %__MODULE__{
            id: String.t(),
            name: String.t(),
            attributes: %{String.t() => String.t()},
            view: Phoenix.LiveViewTest.View.t() | nil,
            rows: %{String.t() => [map]},
            slots: %{String.t() => String.t()}
          }
  end

  @doc """
  The island on the page whose DOM id is `id_or_name`, or else the only island of that name.

  `page` is a `Phoenix.LiveViewTest` view or element, or HTML, such as a `html_response/2`. Raises
  `ArgumentError`, which lists the islands on the page, if there is none or more than one. The slots and streams of
  an island are rendered beside it, so an element must be one around the island, and not the island itself.
  """
  @spec island(View.t() | Element.t() | String.t(), atom | String.t()) :: Island.t()
  def island(page, id_or_name) do
    wanted = to_string(id_or_name)
    view = if is_struct(page, View), do: page
    islands = page |> html() |> islands() |> Enum.map(&%{&1 | view: view})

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

  @doc """
  Sends an event as the island's component would with `props.on_<name>(payload)`, and returns what
  `Phoenix.LiveViewTest.render_hook/3` returns. The event goes to the island's `phx-target`, if it has one.

  The name and the payload are checked against the declaration first, so that a test cannot send what the
  browser never would. Write the payload as the component builds it: `%{id: "a1"}`, with dates and decimals as
  strings. For an event with a reply, `Phoenix.LiveViewTest.assert_reply/2` reads it from the view.
  """
  @spec emit(Island.t(), atom, map) :: String.t() | {:error, term}
  def emit(%Island{} = island, name, payload \\ %{}) do
    view = view!(island, "emit/3")
    declaration = declaration!(island)
    event = declared!(island, declaration.events, "event", name)

    sent =
      case Payload.check(payload, event.payload) do
        {:ok, sent} ->
          sent

        {:error, problem} ->
          raise ArgumentError,
                "gizzard GZ505: emit(island, #{inspect(name)}, payload) cannot send this payload from " <>
                  "<.#{island.name} id=#{inspect(island.id)}>.\n\n" <>
                  describe(problem, declaration, event)
      end

    case island.attributes["data-e-#{name}"] do
      nil ->
        raise ArgumentError,
              "gizzard GZ504: <.#{island.name} id=#{inspect(island.id)}> has no event name for " <>
                "#{inspect(name)}, so the browser's component could not send it. Pass on_#{name}=" <>
                "\"event_name\" where the island is called."

      to ->
        selector = "solid-island[id=#{inspect(island.id)}]"

        view
        |> Phoenix.LiveViewTest.element(selector)
        |> Phoenix.LiveViewTest.render_hook(to, sent)
    end
  end

  @doc """
  Waits for a push of this name to this island, as `push_<island>` sends it. `pattern` matches the payload that
  the component receives, whose keys are strings: atom keys and atoms written in the pattern match those
  strings, and variables bind.

      assert_push cart, :highlight, %{id: id}

  The name and the keys of the pattern are checked against the declaration.
  """
  defmacro assert_push(island, name, pattern, timeout \\ 100) do
    pattern = as_sent(pattern)
    keys = keys(pattern)

    quote do
      {view, event, name} =
        Gizzard.Test.__push__(unquote(island), unquote(name), unquote(Macro.escape(keys)))

      Phoenix.LiveViewTest.assert_push_event(
        view,
        ^event,
        %{name: ^name, payload: unquote(pattern)},
        unquote(timeout)
      )
    end
  end

  @doc false
  def __push__(%Island{} = island, name, keys) do
    view = view!(island, "assert_push/3")
    declaration = declaration!(island)
    push = declared!(island, declaration.pushes, "push", name)

    with [key | _] <-
           Enum.reject(keys, &Enum.any?(Map.keys(push.payload), fn k -> "#{k}" == &1 end)) do
      raise ArgumentError,
            "gizzard GZ505: assert_push(island, #{inspect(name)}, pattern) names the key " <>
              "#{inspect(key)}, which the push does not send. It sends " <>
              "#{push.payload |> Map.keys() |> Enum.sort() |> Enum.map_join(", ", &inspect/1)}."
    end

    {view, "gz:" <> island.id, Atom.to_string(name)}
  end

  # A payload arrives as JSON, so its keys and atoms are strings.
  defp as_sent({:%{}, meta, pairs}) do
    pairs = for {key, value} <- pairs, do: {as_sent(key), as_sent(value)}
    {:%{}, meta, pairs}
  end

  defp as_sent(atom) when is_atom(atom) and atom not in [nil, true, false],
    do: Atom.to_string(atom)

  defp as_sent(list) when is_list(list), do: Enum.map(list, &as_sent/1)
  defp as_sent({left, right}), do: {as_sent(left), as_sent(right)}
  defp as_sent(other), do: other

  defp keys({:%{}, _meta, pairs}), do: for({key, _value} <- pairs, is_binary(key), do: key)
  defp keys(_pattern), do: []

  defp view!(%Island{view: nil}, function) do
    raise ArgumentError,
          "gizzard GZ504: #{function} needs an island that was read from a live view: " <>
            "island(view, \"cart\"), not from an element or from HTML."
  end

  defp view!(%Island{view: view}, _function), do: view

  # The declaration whose digest the host carries. It is loaded, because it rendered the host.
  defp declaration!(%Island{name: name, attributes: attributes} = island) do
    modules = for {module, _file} <- :code.all_loaded(), do: module

    Enum.find(
      Info.of_modules(modules),
      &(Atom.to_string(&1.name) == name and Gizzard.Island.schema(&1) == attributes["data-schema"])
    ) ||
      raise(
        ArgumentError,
        "gizzard GZ504: no loaded module declares <.#{name} id=#{inspect(island.id)}> as the page " <>
          "has it. Compile the application and read the page again."
      )
  end

  defp declared!(island, declarations, kind, name) do
    Enum.find(declarations, &(&1.name == name)) ||
      raise ArgumentError,
            "gizzard GZ504: <.#{island.name}> has no #{kind} #{inspect(name)}. " <>
              declares(declarations, kind)
  end

  defp declares([], "slot"), do: "It declares no slot: add one with slot :name."
  defp declares([], kind), do: "It declares no #{kind}: add one with #{kind} :name, %{...}."

  defp declares(declarations, kind) do
    names = declarations |> Enum.map(& &1.name) |> Enum.sort() |> Enum.map_join(", ", &inspect/1)
    "It declares #{names}. Use one of those, or add it with #{kind} :name, %{...}."
  end

  defp describe(%{at: at, expected: expected, got: got}, declaration, event) do
    "  at:       #{path(at)}\n  expected: #{expected}\n  got:      #{got}\n\n" <>
      "The type is declared at #{Gizzard.Island.declared_at(declaration, event.line)}."
  end

  defp path([root | rest]), do: Enum.reduce(rest, to_string(root), &(&2 <> segment(&1)))
  defp segment(index) when is_integer(index), do: "[#{index}]"
  defp segment(name), do: ".#{name}"

  @doc """
  The island's props as the browser receives them: names and values as decoded JSON. A stream is the list of its
  rows, each with the `__dom_id` that the browser gives it.
  """
  @spec props(Island.t()) :: %{String.t() => term}
  def props(%Island{attributes: attributes, rows: rows}) do
    for {"data-p-" <> name, json} <- attributes, into: rows, do: {name, JSON.decode!(json)}
  end

  @doc """
  The HTML that LiveView renders into the slot of the island: `:inner_block` for the default one. `nil` if the
  call did not give it.

  `Phoenix.LiveViewTest` cannot see inside a slot, which is a `<.portal>`: `element/2` cannot click there, so
  call `render_click/2` on the view with the event's name.
  """
  @spec slot_html(Island.t(), atom) :: String.t() | nil
  def slot_html(%Island{} = island, name) do
    declaration = declaration!(island)
    declared!(island, declaration.slots, "slot", name)
    island.slots[Atom.to_string(name)]
  end

  defp html(html) when is_binary(html), do: html

  defp html(%module{} = page) when module in [View, Element],
    do: Phoenix.LiveViewTest.render(page)

  defp islands(html) do
    document = LazyHTML.from_document(html)

    document
    |> LazyHTML.query("solid-island")
    |> LazyHTML.attributes()
    |> Enum.map(fn attributes ->
      attributes = Map.new(attributes)

      %Island{
        id: attributes["id"],
        name: attributes["data-name"],
        attributes: attributes,
        rows: rows(document, attributes),
        slots: slots(document, attributes)
      }
    end)
  end

  # A portal's template holds one wrapper around what the slot renders.
  defp slots(document, attributes) do
    for {"data-s-" <> name, _} <- attributes, into: %{} do
      id = Gizzard.Island.part_id(attributes["id"], name)
      [{_, _, nodes}] = document |> part!(attributes, "slot", name, id) |> LazyHTML.to_tree()
      # `debug_heex_annotations` puts comments around the wrapper.
      [children] = for {_tag, _attributes, children} <- nodes, do: children
      {name, children |> LazyHTML.from_tree() |> LazyHTML.to_html() |> String.trim()}
    end
  end

  defp rows(document, attributes) do
    for {"data-r-" <> name, holder} <- attributes, into: %{} do
      rows =
        document
        |> part!(attributes, "stream", name, holder)
        |> LazyHTML.query("[data-row]")
        |> LazyHTML.attributes()
        |> Enum.map(fn row ->
          row = Map.new(row)
          row["data-row"] |> JSON.decode!() |> Map.put("__dom_id", row["id"])
        end)

      {name, rows}
    end
  end

  # LiveView renders these beside the host, so the HTML of the host alone does not have them.
  defp part!(document, attributes, kind, name, id) do
    part = LazyHTML.query(document, "[id=#{inspect(id)}]")

    if Enum.empty?(part) do
      host = inspect(attributes["id"])
      tag = if kind == "slot", do: "template", else: "div"

      raise ArgumentError,
            "gizzard GZ506: <.#{attributes["data-name"]} id=#{host}> has the #{kind} :#{name}, whose " <>
              "<#{tag} id=#{inspect(id)}> is not in what island/2 was given. LiveView renders it beside " <>
              "the island and not inside. Read the island from the view, island(view, #{host}), or from " <>
              "an element around the island."
    end

    part
  end

  defp describe([]), do: "The page has no islands."

  defp describe(islands) do
    "The page has:\n\n" <>
      Enum.map_join(islands, "\n", &"    <.#{&1.name} id=#{inspect(&1.id)}>")
  end
end
