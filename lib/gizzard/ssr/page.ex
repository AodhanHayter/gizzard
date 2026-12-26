defmodule Gizzard.SSR.Page do
  @moduledoc false
  # Finds the islands of a finished HTML page, and splices their server HTML into the page's own bytes.
  #
  # A parser knows which `<solid-island` in the text is an element, but not where it is. So each candidate gets a
  # number in a copy of the page, the copy is parsed, and the numbers that are found on elements are offsets into
  # the original. Templates, which slots are rendered into, are numbered the same way. Their end tags are no
  # elements, so a marker element is put before each `</template`: the one that ends up in a template is its end.
  #
  # The parser reads a page as a browser without scripting, for which a `<noscript>` holds elements. With scripting
  # it is text up to its end tag, as a `<noframes>` always is, so the copy has that tag in its place.

  alias Gizzard.Island

  # Optional, and `Gizzard.SSR.init/1` says so where it is missing.
  @compile {:no_warn_undefined, LazyHTML}

  defmodule Host do
    @moduledoc false
    # `at` is where the attribute `ssr` goes, `root` where the empty `<div data-root>` starts and `content` where
    # its HTML goes. `scope` is the number of the template that the host is in, if it is in one.
    defstruct [:id, :name, :attributes, :at, :root, :content, :scope]

    @type t :: %__MODULE__{
            id: String.t() | nil,
            name: String.t() | nil,
            attributes: %{String.t() => String.t()},
            at: non_neg_integer,
            root: non_neg_integer,
            content: non_neg_integer,
            scope: non_neg_integer | nil
          }
  end

  defstruct [:body, hosts: [], templates: %{}, rows: %{}]

  @type t :: %__MODULE__{
          body: binary,
          hosts: [Host.t()],
          templates: %{String.t() => {non_neg_integer, non_neg_integer, non_neg_integer}},
          rows: %{String.t() => [%{id: String.t(), row: String.t()}]}
        }

  # What Gizzard itself writes. Anything else comes from HTML of the application's own, and is left alone.
  @name ~r/\A[a-z_][a-z0-9_]*[?!]?\z/
  # Solid writes the render id into unquoted attributes and into scripts without escaping it. None of these can end
  # either, or is the `~` that ends the render id.
  @safe_id ~r/\A[A-Za-z0-9_:.-]+\z/
  @attributes ~S{(?:\s+[^\s"'>\/=]+(?:\s*=\s*(?:"[^"]*"|'[^']*'|[^\s"'>][^\s>]*))?|\s*\/)*\s*>}
  @space ~S{(?:\s|<!--(?:(?!-->).)*-->)*}
  @carries ["data-p-", "data-j-", "data-e-", "data-r-", "data-s-"]

  @doc "The page's islands, or `nil` if its text has none."
  @spec parse(binary) :: t | nil
  def parse(body) do
    case offsets(body, ~r/<solid-island(?=[\t\n\f\r \/>])/i) do
      [] -> nil
      islands -> parse(body, islands)
    end
  end

  # Where each match ends.
  defp offsets(body, pattern),
    do: for([{at, length}] <- Regex.scan(pattern, body, return: :index), do: at + length)

  defp parse(body, islands) do
    templates = offsets(body, ~r/<template(?=[\t\n\f\r \/>])/i)

    ends =
      if Regex.match?(~r/<gz-end/i, body),
        do: [],
        else:
          for(
            [{at, _}] <- Regex.scan(~r/<\/template(?=[\t\n\f\r \/>])/i, body, return: :index),
            do: at
          )

    found =
      body
      |> number(islands ++ templates, ends)
      |> String.replace(~r/<(\/?)noscript(?=[\t\n\f\r \/>])/i, "<\\1noframes")
      |> LazyHTML.from_document()
      |> LazyHTML.to_tree()
      |> walk(nil, %{hosts: [], templates: [], ends: %{}, rows: %{}})

    count = length(islands)

    %__MODULE__{
      body: body,
      hosts: hosts(found.hosts, body, List.to_tuple(islands)),
      templates: templates(found, body, List.to_tuple(templates), count, List.to_tuple(ends)),
      rows: found.rows
    }
  end

  # The copy that is parsed. The numbers are unquoted, so that one inside a quoted attribute value stays there.
  defp number(body, opened, ends) do
    numbers = for {at, n} <- Enum.with_index(opened), do: {at, [" gz-n=", to_string(n), " "]}

    markers =
      for {at, n} <- Enum.with_index(ends),
          do: {at, ["<gz-end gz-e=", to_string(n), "></gz-end>"]}

    {parts, from} =
      (numbers ++ markers)
      |> Enum.sort_by(&elem(&1, 0))
      |> Enum.map_reduce(0, fn {at, insert}, from -> {[slice(body, from, at), insert], at} end)

    IO.iodata_to_binary([parts, slice(body, from, byte_size(body))])
  end

  # `scope` is the number of the innermost template around the nodes, or `nil`.
  defp walk(nodes, scope, found) when is_list(nodes),
    do: Enum.reduce(nodes, found, &walk(&1, scope, &2))

  defp walk({tag, attributes, children}, scope, found) do
    {scope, found} = visit(tag, attributes, children, scope, found)
    walk(children, scope, found)
  end

  defp walk(_text_or_comment, _scope, found), do: found

  defp visit("solid-island", attributes, _children, scope, found) do
    case number_of(attributes, "gz-n") do
      nil -> {scope, found}
      n -> {scope, %{found | hosts: [{n, Map.new(attributes), scope} | found.hosts]}}
    end
  end

  defp visit("template", attributes, _children, scope, found) do
    case number_of(attributes, "gz-n") do
      nil -> {scope, found}
      n -> {n, %{found | templates: [{Map.new(attributes)["id"], n} | found.templates]}}
    end
  end

  defp visit("gz-end", attributes, _children, scope, found) do
    case number_of(attributes, "gz-e") do
      n when n != nil and scope != nil ->
        {scope, %{found | ends: Map.update(found.ends, scope, n, &max(&1, n))}}

      _ ->
        {scope, found}
    end
  end

  defp visit(_tag, attributes, children, scope, found) do
    with {"data-rows", _} <- List.keyfind(attributes, "data-rows", 0),
         {"id", id} <- List.keyfind(attributes, "id", 0) do
      rows =
        for {_, attributes, _} <- children,
            attributes = Map.new(attributes),
            row = attributes["data-row"],
            do: %{id: attributes["id"], row: row}

      {scope, %{found | rows: Map.put_new(found.rows, id, rows)}}
    else
      _ -> {scope, found}
    end
  end

  defp number_of(attributes, name) do
    with {_, text} <- List.keyfind(attributes, name, 0),
         {n, ""} <- Integer.parse(text) do
      n
    else
      _ -> nil
    end
  end

  # The hosts that can be filled: those with an empty root right after their start tag.
  defp hosts(found, body, offsets) do
    start_tag = Regex.compile!("\\G" <> @attributes, "s")

    root =
      Regex.compile!(
        "\\G#{@space}(<div(?=[^>]*\\sdata-root[\\s=>\\/])#{@attributes})<\\/div>",
        "s"
      )

    for {n, attributes, scope} <- Enum.sort_by(found, &elem(&1, 0)),
        n < tuple_size(offsets),
        at = elem(offsets, n),
        [{_, length}] <- [Regex.run(start_tag, body, offset: at, return: :index)],
        [_, {root_at, root_length}] <- [
          Regex.run(root, body, offset: at + length, return: :index)
        ] do
      %Host{
        id: attributes["id"],
        name: attributes["data-name"],
        attributes: Map.delete(attributes, "gz-n"),
        at: at,
        root: root_at,
        content: root_at + root_length,
        scope: scope
      }
    end
  end

  # The content of each template whose end was found, by its id. Where ids repeat, the first one counts.
  defp templates(found, body, offsets, islands, ends) do
    start_tag = Regex.compile!("\\G" <> @attributes, "s")

    for {id, n} <- Enum.reverse(found.templates),
        id != nil,
        marker = found.ends[n],
        marker != nil and marker < tuple_size(ends),
        at = elem(offsets, n - islands),
        [{_, length}] <- [Regex.run(start_tag, body, offset: at, return: :index)],
        reduce: %{} do
      templates -> Map.put_new(templates, id, {n, at + length, elem(ends, marker)})
    end
  end

  @doc """
  The islands to render: those on the page that ask for it, and those in the slots of one that is rendered. With
  them, those that ask and cannot be rendered, because their DOM id cannot be a render id.
  """
  @spec wanted(t) :: {[Host.t()], [Host.t()]}
  def wanted(%__MODULE__{} = page) do
    page
    |> in_scope(nil)
    |> Enum.flat_map(&with_slotted(page, &1))
    |> Enum.uniq_by(& &1.id)
    |> Enum.split_with(&Regex.match?(@safe_id, &1.id))
  end

  defp in_scope(page, scope),
    do: Enum.filter(page.hosts, &(&1.scope == scope and asks?(&1)))

  defp asks?(%Host{id: id, name: name, attributes: attributes}) do
    id not in [nil, ""] and name != nil and Regex.match?(@name, name) and
      attributes["data-ssr"] != "false" and not Map.has_key?(attributes, "ssr")
  end

  defp with_slotted(page, host) do
    slotted =
      for {_, {scope, _, _}} <- slots(page, host),
          inner <- in_scope(page, scope),
          found <- with_slotted(page, inner),
          do: found

    [host | slotted]
  end

  # The templates of the host's slots, by the slot's name.
  defp slots(page, host) do
    for {"data-s-" <> name, _} <- host.attributes,
        template = page.templates[Island.part_id(host.id, name)],
        do: {name, template}
  end

  @doc "What the adapter is given for one host."
  @spec input(t, Host.t()) :: Gizzard.SSR.Adapter.island()
  def input(%__MODULE__{} = page, %Host{} = host) do
    %{
      id: host.id,
      name: host.name,
      attributes:
        Map.filter(host.attributes, fn {name, _} ->
          name == "data-schema" or String.starts_with?(name, @carries)
        end),
      rows:
        for(
          {"data-r-" <> prop, container} <- host.attributes,
          into: %{},
          do: {prop, Map.get(page.rows, container, [])}
        )
    }
  end

  @doc """
  The page with the HTML of `rendered`, by host offset, in the roots of those hosts, each marked with `ssr`. `head`
  goes before the root of the first. Every other byte is the page's own.
  """
  @spec fill(t, %{non_neg_integer => String.t()}, iodata) :: iodata
  def fill(%__MODULE__{} = page, rendered, head),
    do: splice(page, nil, {0, byte_size(page.body)}, rendered, head)

  defp splice(page, scope, {from, to}, rendered, head) do
    {parts, {last, _head}} =
      page.hosts
      |> Enum.filter(&(&1.scope == scope and is_map_key(rendered, &1.at)))
      |> Enum.map_reduce({from, head}, fn host, {from, head} ->
        part = [
          slice(page.body, from, host.at),
          " ssr",
          slice(page.body, host.at, host.root),
          head,
          slice(page.body, host.root, host.content),
          fill_slots(page, host, rendered[host.at], rendered)
        ]

        {part, {host.content, []}}
      end)

    [parts, slice(page.body, last, to)]
  end

  # The server build writes an empty `<gz-slot>` where the component places a slot. Its content is LiveView's, and
  # is copied from the slot's template. Nothing that Solid escapes can look like one of those elements.
  defp fill_slots(page, host, html, rendered) do
    places =
      for {name, {scope, from, to}} <- slots(page, host),
          pattern =
            Regex.compile!(
              "<gz-slot\\b[^<>]*\\sdata-slot=\"#{Regex.escape(name)}\"[^<>]*>(?=</gz-slot>)"
            ),
          [{at, length}] <- [Regex.run(pattern, html, return: :index)] do
        {at + length, splice(page, scope, {from, to}, rendered, [])}
      end

    {parts, last} =
      places
      |> Enum.sort_by(&elem(&1, 0))
      |> Enum.map_reduce(0, fn {at, content}, from -> {[slice(html, from, at), content], at} end)

    [parts, slice(html, last, byte_size(html))]
  end

  defp slice(binary, from, to), do: binary_part(binary, from, to - from)
end
