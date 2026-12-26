defmodule Gizzard.Setup.ViteConfig do
  @moduledoc false
  # The application's Vite configuration: `gizzard(solid)` in `plugins`, and with server rendering `server.origin`,
  # without which an island with a `lazy()` part renders again in the browser during development.

  alias Gizzard.Setup.Source
  alias Gizzard.Setup.Step

  @solid "@solidjs/vite-plugin"

  @doc "The steps for the configuration. `origin: true` adds the step for server rendering."
  @spec steps(binary(), keyword()) :: [Step.t()]
  def steps(content, options \\ []) do
    code = Source.code(content, :js)

    plugins(code) ++ if(options[:origin], do: [origin_step(code)], else: [])
  end

  defp plugins(code) do
    solid = default_import(code, @solid)
    gizzard = default_import(code, "gizzard/vite")
    solid_name = solid || "solid"
    gizzard_name = gizzard || "gizzard"

    # `vite-plugin-solid` is for Solid 1, and beside the plugin for Solid 2 it compiles every component twice.
    safe? =
      not String.contains?(code, "vite-plugin-solid\"") and
        not String.contains?(code, "vite-plugin-solid'")

    anchor = if safe?, do: after_imports(code)

    [
      import_step(code, solid, solid_name, @solid, anchor),
      import_step(code, gizzard, gizzard_name, "gizzard/vite", anchor),
      call_step(code, "#{gizzard_name}(#{solid_name})", gizzard_name, safe?)
    ]
  end

  defp default_import(code, from) do
    case Regex.run(~r/^import\s+([A-Za-z_$][\w$]*)\s+from\s*["']#{Regex.escape(from)}["']/m, code) do
      [_, name] -> name
      nil -> nil
    end
  end

  defp import_step(code, found, name, from, anchor) do
    step = %Step{
      present?: found != nil,
      where: "with the other imports",
      line: ~s|import #{name} from "#{from}";|
    }

    taken? = Regex.match?(~r/(?:\b(?:const|let|var|function)\s+|^import\s+)#{name}\b/m, code)

    if anchor && not taken? do
      %{step | edit: {anchor, 0, step.line <> "\n"}}
    else
      step
    end
  end

  defp after_imports(code) do
    case Source.matches(code, ~r/^import\s[^\n]*\n/m) do
      [] -> nil
      imports -> imports |> List.last() |> elem(1)
    end
  end

  defp call_step(code, call, name, safe?) do
    step = %Step{
      present?: Regex.match?(~r/(?<![\w$.])#{name}\s*\(/, code),
      where: "in `plugins`",
      line: call <> ","
    }

    case Source.matches(code, ~r/\bplugins\s*:\s*\[/) do
      [{_, stop}] when safe? ->
        text =
          case Source.from(code, stop) do
            "\n" <> rest -> "\n#{leading(rest)}#{call},"
            "]" <> _ -> call
            _ -> "#{call}, "
          end

        %{step | edit: {stop, 0, text}}

      _ ->
        step
    end
  end

  defp leading(line), do: hd(Regex.run(~r/^[ \t]*/, line))

  defp origin_step(code) do
    port =
      case Regex.run(~r/\bport\s*:\s*(\d+)/, code) do
        [_, port] -> port
        nil -> "5173"
      end

    step = %Step{
      present?: false,
      where: "in `server`",
      line: ~s|origin: "http://localhost:#{port}",|
    }

    with [{_, stop}] <- Source.matches(code, ~r/\bserver\s*:\s*\{/),
         close when is_integer(close) <- Source.closing(code, stop - 1) do
      in_server(step, code, stop, close)
    else
      _ -> step
    end
  end

  # `cors: { origin: ... }` is inside `server` too, and is something else.
  defp in_server(step, code, open, close) do
    properties = Source.parts(code, open - 1, close)

    if Enum.any?(properties, fn {_, text} -> Regex.match?(~r/^origin\b/, text) end) do
      %{step | present?: true}
    else
      indent =
        case Source.from(code, open) do
          "\n" <> rest -> "\n" <> leading(rest)
          _ -> " "
        end

      %{step | edit: {open, 0, indent <> step.line}}
    end
  end
end
