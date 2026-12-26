defmodule Gizzard.Setup.Entry do
  @moduledoc false
  # The application's entry file, `assets/js/app.js`: it must import the hooks and `ready` of `gizzard.gen`, give the
  # hooks to the `LiveSocket`, and wait for `ready` before it connects. `mix gizzard.install` adds what is missing
  # and `mix gizzard.doctor` looks for it.

  alias Gizzard.Setup.Source
  alias Gizzard.Setup.Step

  @registry ~r/import\s*\{([^}]*)\}\s*from\s*["']\.\.\/solid\/gizzard\.gen(?:\.ts)?["']/
  @live_socket ~r/\bnew\s+LiveSocket\s*\(/
  @named ~r/\b(?:const|let|var)\s+([A-Za-z_$][\w$]*)\s*=\s*new\s+LiveSocket\s*\(/

  @doc "The three steps, in the order in which the file holds them."
  @spec steps(binary()) :: [Step.t()]
  def steps(content) do
    code = Source.code(content, :js)
    imported = imported(code)
    hooks = Map.get(imported, "hooks", "islands")
    ready = Map.get(imported, "ready", "ready")

    [
      import_step(code, imported),
      hooks_step(code, hooks),
      await_step(code, socket(code), ready)
    ]
  end

  # `%{"hooks" => "islands", "ready" => "ready"}`, imported name to local name.
  defp imported(code) do
    case Regex.run(@registry, code) do
      [_, names] ->
        for name <- String.split(names, ","),
            name = String.trim(name),
            name != "",
            into: %{},
            do: imported_name(name)

      nil ->
        %{}
    end
  end

  defp imported_name(name) do
    case String.split(name, ~r/\s+as\s+/) do
      [imported, local] -> {imported, local}
      [imported] -> {imported, imported}
    end
  end

  defp import_step(code, imported) do
    step = %Step{
      present?: Map.has_key?(imported, "hooks") and Map.has_key?(imported, "ready"),
      where: "with the other imports",
      line: ~s|import {hooks as islands, ready} from "../solid/gizzard.gen"|
    }

    anchor = ~r/^import\s*\{\s*LiveSocket\s*\}\s*from\s*["']phoenix_live_view["'];?[ \t]*\n/m

    case Source.matches(code, anchor) do
      [{_, stop}] ->
        if imported == %{} and not bound?(code, "islands") and not bound?(code, "ready") do
          %{step | edit: {stop, 0, step.line <> "\n"}}
        else
          step
        end

      _ ->
        step
    end
  end

  # Whether the file already gives the name to something else.
  defp bound?(code, name) do
    Regex.match?(~r/\b(?:const|let|var|function|class)\s+#{name}\b/, code) or
      Regex.match?(~r/^import\s[^\n]*\b#{name}\b[^\n]*\bfrom\b/m, code)
  end

  defp socket(code) do
    case Regex.run(@named, code) do
      [_, name] -> name
      nil -> "liveSocket"
    end
  end

  defp hooks_step(code, hooks) do
    step = %Step{
      present?: false,
      where: "in the options of `new LiveSocket(...)`, beside your own hooks",
      line: "hooks: {...#{hooks}},"
    }

    case options(code) do
      {open, close} -> in_options(step, code, open, close, hooks)
      nil -> step
    end
  end

  # The braces of the third argument of the one `new LiveSocket(...)`.
  defp options(code) do
    with [{_, stop}] <- Source.matches(code, @live_socket),
         close when is_integer(close) <- Source.closing(code, stop - 1),
         [_, _, {at, "{" <> _} | _] <- Source.parts(code, stop - 1, close),
         last when is_integer(last) <- Source.closing(code, at) do
      {at, last}
    else
      _ -> nil
    end
  end

  defp in_options(step, code, open, close, hooks) do
    properties = Source.parts(code, open, close)
    named = Enum.find(properties, fn {_, text} -> Regex.match?(~r/^hooks\s*:/, text) end)
    shorthand? = Enum.any?(properties, fn {_, text} -> text == "hooks" end)

    case named do
      {at, text} ->
        [key] = Regex.run(~r/^hooks\s*:\s*/, text)
        value = String.replace_prefix(text, key, "")
        in_value(step, code, at + byte_size(key), value, hooks)

      nil when shorthand? ->
        %{step | present?: hooks == "hooks"}

      nil ->
        indent = indent(code, open + 1)
        %{step | edit: {open + 1, 0, "\n#{indent}hooks: {...#{hooks}},"}}
    end
  end

  defp in_value(step, code, at, value, hooks) do
    spread? = Regex.match?(~r/\.\.\.\s*#{Regex.escape(hooks)}(?![\w$])/, value)

    cond do
      spread? or value == hooks ->
        %{step | present?: true}

      String.starts_with?(value, "{") ->
        %{step | edit: {at + 1, 0, spread(code, at + 1, hooks)}}

      Regex.match?(~r/^[A-Za-z_$][\w$.]*$/, value) ->
        %{step | edit: {at, byte_size(value), "{...#{value}, ...#{hooks}}"}}

      true ->
        step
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

  defp await_step(code, socket, ready) do
    name = Regex.escape(socket)
    connects = Source.matches(code, ~r/(?<![\w$.])#{name}\s*\.\s*connect\s*\(/)

    step = %Step{
      present?: waits?(code, connects, ready),
      where: "at the top level of the module, before `#{socket}.connect()`",
      line: "await #{ready}"
    }

    # Only a call at the start of a line is at the top level, where `await` can be.
    case {connects, Source.matches(code, ~r/^#{name}\s*\.\s*connect\s*\(/m)} do
      {[{at, _}], [{at, _}]} -> %{step | edit: {at, 0, step.line <> "\n"}}
      _ -> step
    end
  end

  # `await ready` before the first connect, or `ready.then(...)` around it.
  defp waits?(code, connects, ready) do
    name = Regex.escape(ready)

    Regex.match?(~r/(?<![\w$.])#{name}\s*\.\s*(?:then|finally)\s*\(/, code) or
      case {Source.matches(code, ~r/\bawait\s+#{name}(?![\w$])/), connects} do
        {[{await, _} | _], [{connect, _} | _]} -> await < connect
        _ -> false
      end
  end
end
