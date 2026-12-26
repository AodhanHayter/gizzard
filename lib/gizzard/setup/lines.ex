defmodule Gizzard.Setup.Lines do
  @moduledoc false
  # The two files that need one line each: `app.css` and `.gitignore`.

  alias Gizzard.Setup.Source
  alias Gizzard.Setup.Step

  @doc """
  Tailwind finds class names by itself, unless `source(none)` turns that off, as Phoenix's `app.css` does. Then it
  must be told of the components' directory, or it drops every class that only a component names.
  """
  @spec stylesheet(binary()) :: [Step.t()]
  def stylesheet(content) do
    code = Source.code(content, :css)

    if Regex.match?(~r/source\(\s*none\s*\)/, code) do
      step = %Step{
        present?: Regex.match?(~r/@source\s+["']\.\.\/solid\/?["']/, code),
        where: "beside the other `@source` lines",
        line: ~s|@source "../solid";|
      }

      anchors =
        Source.matches(code, ~r/^@source\s+["'][^"'\n]*["'];[ \t]*\n/m) ++
          Source.matches(code, ~r/^@import\s+["']tailwindcss["'][^\n]*;[ \t]*\n/m)

      case anchors do
        [] ->
          [step]

        _ ->
          [
            %{
              step
              | edit: {anchors |> Enum.map(&elem(&1, 1)) |> Enum.max(), 0, step.line <> "\n"}
            }
          ]
      end
    else
      []
    end
  end

  @doc "The server bundle is built, so it is not committed."
  @spec gitignore(binary()) :: [Step.t()]
  def gitignore(content) do
    lines = content |> String.split("\n") |> Enum.map(&String.trim/1)
    break = if content == "" or String.ends_with?(content, "\n"), do: "", else: "\n"

    [
      %Step{
        present?: Enum.any?(lines, &(&1 in ["/priv/ssr/", "/priv/ssr", "priv/ssr/", "/priv/"])),
        where: "on its own line",
        line: "/priv/ssr/",
        edit: {byte_size(content), 0, break <> "/priv/ssr/\n"}
      }
    ]
  end
end
