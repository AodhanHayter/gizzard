defmodule Gizzard.Setup.Entry do
  @moduledoc false
  # The application's entry file, `assets/js/app.js`: it must import the hooks and `ready` of `gizzard.gen`, give the
  # hooks to the `LiveSocket`, and wait for `ready` before it connects. `mix gizzard.install` adds what is missing
  # and `mix gizzard.doctor` looks for it.

  alias Gizzard.Setup.Source
  alias Gizzard.Setup.Step

  # Whatever the way to it: `assets/solid` can have an alias.
  @registry ~r/(?:^|\/)gizzard\.gen(?:\.[jt]s)?$/
  @mention ~r/["'][^"'\n]*\bgizzard\.gen(?:\.[jt]s)?["']/
  # How many names to follow, from `hooks: Hooks` to `const Hooks = {...islands}`.
  @follow 3

  @doc """
  The three steps, in the order in which the file holds them. `elsewhere:` names another file that imports from
  `gizzard.gen`, by which this one may get what it lacks.
  """
  @spec steps(binary(), keyword()) :: [Step.t()]
  def steps(content, options \\ []) do
    source = Source.js(content)
    imports = Source.imports(source)
    names = names(imports)
    other = other(source, names, options[:elsewhere])
    hooks = names["hooks"] || "islands"
    ready = names["ready"] || "ready"

    [
      import_step(source, imports, names, other),
      hooks_step(source, hooks, other || used(source, imports, hooks)),
      await_step(
        source,
        ready,
        uses(source, imports, ready),
        other || used(source, imports, ready)
      )
    ]
  end

  @doc "Whether a file imports or exports more than types of `gizzard.gen`."
  @spec registry?(binary()) :: boolean()
  def registry?(content) do
    source = Source.js(content)

    case Source.imports(source) do
      {:ok, imports} ->
        types = Enum.count(imports, &(&1.from =~ @registry and Source.names(&1) == %{}))
        length(Regex.scan(@mention, source.code)) > types

      :error ->
        source.code =~ @mention
    end
  end

  # `%{"hooks" => "islands", "ready" => "ready"}`, or `gen.hooks` for `import * as gen`.
  defp names(:error), do: %{}

  defp names({:ok, imports}) do
    imports
    |> Enum.filter(&(&1.from =~ @registry))
    |> Enum.map(&Source.names/1)
    |> Enum.reduce(%{}, &Map.merge/2)
    |> case do
      %{"*" => all} -> %{"hooks" => all <> ".hooks", "ready" => all <> ".ready"}
      names -> names
    end
  end

  # Why something that this file does not have may be in another one.
  defp other(source, names, elsewhere) do
    cond do
      names != %{} -> nil
      source.code =~ @mention -> "it names gizzard.gen in a way that Gizzard does not read"
      elsewhere -> "#{elsewhere} imports from gizzard.gen"
      sockets(source) == [] -> "it creates no LiveSocket, so another file may do this"
      true -> nil
    end
  end

  defp import_step(source, imports, names, other) do
    step = %Step{
      present?: Map.has_key?(names, "hooks") and Map.has_key?(names, "ready"),
      where: "with the other imports",
      line: ~s|import {hooks as islands, ready} from "../solid/gizzard.gen"|,
      unclear: other
    }

    with false <- step.present?,
         true <- names == %{} and other == nil,
         {:ok, imports} <- imports,
         [%{stop: stop}] <-
           Enum.filter(
             imports,
             &(&1.from == "phoenix_live_view" and &1.clause =~ ~r/\A\{\s*LiveSocket\s*,?\s*\}\z/)
           ),
         # A second declaration of a name does not parse, in whatever form the first one is.
         true <- Enum.all?(["islands", "ready"], &(Source.uses(source, &1) == [])) do
      %{step | edit: {stop, 0, step.line <> "\n"}}
    else
      _ -> step
    end
  end

  defp sockets(source),
    do: Source.matches(source.skeleton, ~r/(?<![\w$.])new\s+LiveSocket\s*\(/)

  # Where a name is used, without its import.
  defp uses(source, imports, name) do
    statements = if imports == :error, do: [], else: elem(imports, 1)

    for {start, stop} <- Source.uses(source, name),
        not Enum.any?(statements, &(start >= &1.start and stop <= &1.stop)),
        do: {start, stop}
  end

  # `gen.hooks` can be reached through any use of `gen`.
  defp used(source, imports, name) do
    if uses(source, imports, hd(String.split(name, "."))) != [],
      do: "it uses `#{name}` in a way that Gizzard does not follow"
  end

  defp hooks_step(source, hooks, unclear) do
    step = %Step{
      present?: false,
      where: "in the options of `new LiveSocket(...)`, beside your own hooks",
      line: "hooks: {...#{hooks}},",
      unclear: unclear
    }

    case options(source) do
      {_, _} = span -> in_options(step, source, span, hooks)
      nil -> step
    end
  end

  # The braces of the third argument of the one `new LiveSocket(...)`.
  defp options(source) do
    with [{_, stop}] <- sockets(source),
         close when is_integer(close) <- Source.closing(source.skeleton, stop - 1),
         [_, _, {at, "{" <> _} | _] <- Source.parts(source, stop - 1, close),
         last when is_integer(last) <- Source.closing(source.skeleton, at) do
      {at, last}
    else
      _ -> nil
    end
  end

  defp in_options(step, source, {open, _} = span, hooks) do
    case Source.property(source, span, "hooks") do
      {:value, at, value} ->
        in_value(step, source, at, value, hooks)

      :shorthand ->
        if holds?(source, "hooks", hooks, @follow), do: found(step), else: step

      :none ->
        indent = indent(source.code, open + 1)
        %{step | edit: if(!step.unclear, do: {open + 1, 0, "\n#{indent}#{step.line}"})}

      # What is spread into the options may set `hooks` again.
      :unclear ->
        step
    end
  end

  defp in_value(step, source, at, value, hooks) do
    cond do
      holds?(source, value, hooks, @follow) ->
        found(step)

      step.unclear ->
        step

      String.starts_with?(value, "{") ->
        %{step | edit: {at + 1, 0, spread(source.code, at + 1, hooks)}}

      value =~ ~r/\A[A-Za-z_$][\w$.]*\z/ ->
        %{step | edit: {at, byte_size(value), "{...#{value}, ...#{hooks}}"}}

      true ->
        step
    end
  end

  defp found(step), do: %{step | present?: true, unclear: nil}

  # Whether the expression is an object with the hooks in it, through names that the file declares.
  defp holds?(_source, hooks, hooks, _), do: true
  defp holds?(_source, _expression, _hooks, 0), do: false

  defp holds?(source, expression, hooks, follow) do
    text = Source.js(expression)

    cond do
      String.starts_with?(expression, "{") ->
        text
        |> inside(0)
        |> Enum.any?(fn
          "..." <> spread -> holds?(source, String.trim(spread), hooks, follow - 1)
          _ -> false
        end)

      expression =~ ~r/\AObject\s*\.\s*assign\s*\(/ ->
        assigned?(source, text, 0, hooks, follow)

      expression =~ ~r/\A[A-Za-z_$][\w$]*\z/ ->
        Enum.any?(initial(source, expression), &holds?(source, &1, hooks, follow - 1)) or
          source.skeleton
          |> Source.matches(
            ~r/(?<![\w$.])Object\s*\.\s*assign\s*\(\s*#{Regex.escape(expression)}\s*,/
          )
          |> Enum.any?(fn {at, _} -> assigned?(source, source, at, hooks, follow) end)

      true ->
        false
    end
  end

  defp assigned?(source, text, at, hooks, follow) do
    [{open, _} | _] = Source.matches(Source.from(text.skeleton, at), ~r/\(/)

    text
    |> inside(at + open)
    |> Enum.any?(&(&1 == hooks or holds?(source, &1, hooks, follow - 1)))
  end

  defp inside(source, open) do
    case Source.closing(source.skeleton, open) do
      nil -> []
      close -> for {_, text} <- Source.parts(source, open, close), do: text
    end
  end

  # What a name is declared as, up to the end of the object, the call or the line.
  defp initial(source, name) do
    for {_, at} <-
          Source.matches(
            source.skeleton,
            ~r/(?<![\w$.])(?:const|let|var)\s+#{Regex.escape(name)}\b[^=\n]*=\s*/
          ) do
      rest = Source.from(source.skeleton, at)

      size =
        case Regex.run(~r/\A[^\n;{(]*[{(]/, rest) do
          [upto] -> (Source.closing(rest, byte_size(upto) - 1) || byte_size(rest) - 1) + 1
          nil -> byte_size(hd(Regex.run(~r/\A[^\n;]*/, rest)))
        end

      String.trim(binary_part(source.code, at, size))
    end
  end

  # A spread as the first thing in an object is valid whatever follows it.
  defp spread(code, at, hooks) do
    case Source.from(code, at) do
      "}" <> _ -> "...#{hooks}"
      "\n" <> _ -> "\n#{indent(code, at)}...#{hooks},"
      _ -> "...#{hooks}, "
    end
  end

  # The indentation of the first line after `at` that holds something.
  defp indent(code, at) do
    case Regex.run(~r/\n([ \t]*)\S/, Source.from(code, at)) do
      [_, indent] -> indent
      nil -> "  "
    end
  end

  defp await_step(source, ready, uses, unclear) do
    socket = socket(source)
    connects = connects(source, socket)

    step = %Step{
      present?: connects != [] and Enum.all?(connects, &waits?(source, &1, uses)),
      where: "at the top level of the module, before `#{socket}.connect()`",
      line: "await #{ready}"
    }

    cond do
      step.present? -> step
      # The page connects while the file runs, before anything that comes later in it.
      uses != [] and Enum.any?(connects, &too_early?(source, &1, uses)) -> step
      unclear -> %{step | unclear: unclear}
      connects == [] -> %{step | unclear: "it does not call `#{socket}.connect()`"}
      true -> %{step | edit: before_connect(source, connects, step.line)}
    end
  end

  # `const liveSocket = new LiveSocket(`, with a type or without, or `window.liveSocket = new LiveSocket(`.
  @named ~r/(?:\b(?:const|let|var)\s+([A-Za-z_$][\w$]*)\s*(?::[^=\n]*)?|([A-Za-z_$][\w$]*)\s*)=\s*new\s+LiveSocket\s*\(/

  defp socket(source) do
    case Regex.run(@named, source.skeleton) do
      nil -> "liveSocket"
      match -> List.last(match)
    end
  end

  defp connects(source, socket) do
    for {start, _} <-
          Source.matches(
            source.skeleton,
            ~r/(?<![\w$.])(?:window\.)?#{Regex.escape(socket)}\s*\.\s*connect\s*\(/
          ),
        do: start
  end

  # `await ready` before the connect in the same block or one around it, or the connect in `ready.then(...)`.
  defp waits?(source, connect, uses) do
    Enum.any?(uses, fn {start, stop} ->
      before = binary_part(source.skeleton, 0, start)

      cond do
        before =~ ~r/\bawait\s+\z/ ->
          start < connect and Source.same_block?(source.skeleton, start, connect)

        match =
            Regex.run(~r/\G\s*\.\s*(?:then|finally)\s*\(/, source.skeleton,
              offset: stop,
              return: :index
            ) ->
          [{_, size}] = match
          close = Source.closing(source.skeleton, stop + size - 1)
          start < connect and close != nil and connect < close

        true ->
          false
      end
    end)
  end

  defp too_early?(source, connect, uses) do
    Source.top_level?(source.skeleton, connect) and
      Enum.all?(uses, fn {start, _} -> start > connect end)
  end

  # Only a statement of its own, at the start of a line and outside every bracket, can have one before it.
  defp before_connect(source, [at], line) do
    before = binary_part(source.skeleton, 0, at)
    last = before |> String.split("\n") |> Enum.reject(&(String.trim(&1) == "")) |> List.last("")

    if (before == "" or String.ends_with?(before, "\n")) and
         Source.top_level?(source.skeleton, at) and
         last =~ ~r/(?:\A|[\w$;)}\]"'`])\s*\z/ and
         not (last =~ ~r/^\s*(?:\}\s*)?(?:if|else|for|while|do)\b/),
       do: {at, 0, line <> "\n"}
  end

  defp before_connect(_source, _connects, _line), do: nil
end
