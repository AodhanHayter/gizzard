defmodule Gizzard.Doctor.Dockerfile do
  @moduledoc false
  # The order of a Dockerfile's steps, where there is one. It is read, not built: `mix phx.gen.release --docker`
  # writes one that cannot build an application with Vite. A Dockerfile that runs no `mix` is not the application's,
  # and nothing is said of it. What the text does not show, such as what a base image holds, is a `skip`.

  alias Gizzard.Doctor.Check

  @mix ~r/^(?:RUN|CMD|ENTRYPOINT)\b.*\bmix\b/
  @compiles ~r/^RUN\b.*\bmix\s+(?:compile|release)\b/
  @assets_task ~r/^RUN\b.*\bmix\s+assets\.\w+/
  @assets ~r/^RUN\b.*(?:\bmix\s+assets\.\w+|\b(?:npm|npx|pnpm|yarn|vite)\b)/
  # A shell's here-document and a mounted directory hold steps and files that no line of their own shows.
  @hidden ~r/^RUN\b.*(?:<<|--mount=type=bind|\bgit\s+clone\b)/

  @node ~r/(?:\bnode:|--from=node\b|\bnodejs\b|bin\/node\b|nodesource|setup_\d+\.x|\b(?:apt|apt-get|apk)\b.*\bnpm\b)/i
  # What may bring Node without its name.
  @installs ~r/^RUN\b.*(?:\b(?:curl|wget|asdf|mise|nvm|fnm|volta|nix|brew|bun)\b|\.sh\b)/
  # Images that are known to have no Node.
  @without_node ~r/^(?:\S+\/)?(?:elixir|erlang|debian|ubuntu|alpine)(?:[:@]\S*)?$/

  @doc "The checks. `renders?` says whether the release renders pages with Node, which must then be in the image."
  @spec checks(boolean()) :: [Check.t()]
  def checks(renders?) do
    case File.read("Dockerfile") do
      {:ok, content} -> checks(content, renders?)
      _ -> []
    end
  end

  @spec checks(String.t(), boolean()) :: [Check.t()]
  def checks(content, renders?) do
    stages = stages(content)

    if Enum.any?(stages, &find(&1.steps, @mix)),
      do: [order(stages), node(stages, renders?)],
      else: []
  end

  defp order(stages) do
    steps = build(stages)
    copy = Enum.find(steps, &copies_assets?/1)
    task = find(steps, @assets_task)
    late? = before?(task, copy) or before?(find(steps, @compiles), copy)

    cond do
      copy && not late? ->
        Check.ok("GZ821", "the Dockerfile copies assets before it installs and compiles",
          read: "Dockerfile"
        )

      find(steps, @hidden) ->
        undecided("GZ821", "has steps that Gizzard does not read")

      before?(task, copy) ->
        Check.fail(
          "GZ821",
          "the Dockerfile does not copy assets before `mix assets.setup` and `mix compile`, which read it",
          "#{if copy, do: "Move", else: "Add"} `COPY assets assets` above `RUN mix assets.setup` and `RUN mix compile`.",
          file: "Dockerfile",
          line: elem(task, 0),
          read: "Dockerfile"
        )

      copy ->
        undecided(
          "GZ821",
          "copies assets after `mix compile`, which then only warns that the components are missing"
        )

      true ->
        undecided("GZ821", "copies no assets/ into the stage that compiles")
    end
  end

  # The steps up to the end of the stage that builds the application.
  defp build(stages) do
    stage =
      Enum.find(
        stages,
        List.last(stages),
        &(find(&1.steps, @compiles) || find(&1.steps, @assets_task))
      )

    chain(stages, stage)
  end

  # Whether the step is there and comes before `other`, or `other` is not there.
  defp before?(nil, _other), do: false
  defp before?(_step, nil), do: true
  defp before?({line, _}, {other, _}), do: line < other

  defp undecided(code, what) do
    Check.skip(
      code,
      "the Dockerfile #{what}, so this was not checked",
      "Compare it with the one in the deployment guide.",
      read: "Dockerfile"
    )
  end

  # One source of the copy is `assets`, a part of it, or everything.
  defp copies_assets?({_, text}) do
    case Regex.run(~r/^(?:COPY|ADD)\s+(.*)$/, text) do
      [_, arguments] ->
        arguments
        |> String.replace(~r/[\[\]",]/, " ")
        |> String.split()
        |> Enum.reject(&String.starts_with?(&1, "--"))
        |> Enum.drop(-1)
        |> Enum.any?(&(&1 =~ ~r/^(?:\.\/?|\*|(?:\.\/)?assets(?:\/.*)?)$/))

      nil ->
        false
    end
  end

  # Each stage that builds assets needs Node, and the last one if the release renders with it.
  defp node(stages, renders?) do
    building =
      for stage <- stages, find(stage.steps, @assets), do: {"the stage that builds", stage}

    final =
      if renders?,
        do: [{"the final stage, which renders on the server", List.last(stages)}],
        else: []

    found = for {name, stage} <- building ++ final, do: {name, node_in(stages, stage)}
    missing = List.keyfind(found, :no, 1)

    cond do
      missing ->
        Check.fail(
          "GZ822",
          "the Dockerfile has no Node in #{elem(missing, 0)}",
          "Copy node from a node:24 image into it, as the deployment guide shows.",
          file: "Dockerfile",
          read: "Dockerfile"
        )

      found == [] ->
        undecided("GZ822", "has no step that builds the assets")

      List.keymember?(found, :unknown, 1) ->
        undecided("GZ822", "does not say whether there is Node where it needs it")

      true ->
        Check.ok("GZ822", "the Dockerfile has Node where it needs it", read: "Dockerfile")
    end
  end

  defp node_in(stages, stage) do
    steps = chain(stages, stage)
    {_, from} = hd(steps)

    cond do
      find(steps, @node) -> :yes
      Enum.any?(steps, &copies_node?(stages, &1)) -> :unknown
      find(steps, @installs) || find(steps, @hidden) -> :unknown
      image(from) =~ @without_node -> :no
      true -> :unknown
    end
  end

  # From a stage with Node, under whatever name, something that may be Node.
  defp copies_node?(stages, {_, text}) do
    with [_, name] <- Regex.run(~r/^COPY\b.*--from=(\S+)/, text),
         %{} = stage <- Enum.find(stages, &(&1.name == name)) do
      find(chain(stages, stage), @node) != nil and text =~ ~r/\/usr\/local|\/bin\b/
    else
      _ -> false
    end
  end

  # The steps of a stage after those of the stages that it is built from.
  defp chain(stages, stage) do
    earlier = Enum.take_while(stages, &(&1 != stage))
    base = image(elem(hd(stage.steps), 1))

    case Enum.find(earlier, &(&1.name == base)) do
      nil -> stage.steps
      parent -> chain(earlier, parent) ++ tl(stage.steps)
    end
  end

  defp image(from) do
    from |> String.split() |> tl() |> Enum.find("", &(not String.starts_with?(&1, "--")))
  end

  defp find(steps, regex), do: Enum.find(steps, fn {_, text} -> text =~ regex end)

  # `%{name: "builder", steps: [{line, text}]}` for each `FROM`, which is the first of its steps. A line that ends in
  # `\` goes on. Before the first `FROM` there are only arguments.
  defp stages(content) do
    steps = steps(content)

    arguments =
      for {_, "ARG " <> argument} <- steps,
          [_, _] = pair <- [String.split(argument, "=", parts: 2)],
          do: pair

    steps
    |> Enum.map(fn {line, text} -> {line, filled(text, arguments)} end)
    |> Enum.chunk_while(
      [],
      fn
        {_, "FROM " <> _} = from, [] -> {:cont, [from]}
        {_, "FROM " <> _} = from, stage -> {:cont, Enum.reverse(stage), [from]}
        _step, [] -> {:cont, []}
        step, stage -> {:cont, [step | stage]}
      end,
      fn
        [] -> {:cont, []}
        stage -> {:cont, Enum.reverse(stage), []}
      end
    )
    |> Enum.map(fn [{_, from} | _] = steps ->
      name =
        case Regex.run(~r/\sAS\s+(\S+)/i, from) do
          [_, name] -> name
          nil -> nil
        end

      %{name: name, steps: steps}
    end)
  end

  # The defaults of `ARG`, in the order in which they can name each other.
  defp filled(text, arguments) do
    arguments
    |> Enum.reverse()
    |> Enum.reduce(text, fn [name, value], text ->
      value = value |> String.trim() |> String.trim("\"")
      String.replace(text, ["${#{name}}", "$#{name}"], value)
    end)
  end

  defp steps(content) do
    content
    |> String.split("\n")
    |> Enum.map(&String.trim_trailing/1)
    |> Enum.with_index(1)
    |> Enum.reject(fn {text, _} -> String.starts_with?(String.trim(text), "#") end)
    |> Enum.chunk_while(
      nil,
      fn {text, number}, open ->
        {start, joined} = open || {number, ""}
        joined = joined <> String.trim_trailing(text, "\\")

        if String.ends_with?(text, "\\"),
          do: {:cont, {start, joined}},
          else: {:cont, {start, String.trim(joined)}, nil}
      end,
      fn
        nil -> {:cont, nil}
        open -> {:cont, open, nil}
      end
    )
    |> Enum.reject(fn {_, text} -> text == "" end)
    # Instructions can be written in any case.
    |> Enum.map(fn {line, text} -> {line, Regex.replace(~r/^\w+/, text, &String.upcase/1)} end)
  end
end
