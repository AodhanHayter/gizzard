defmodule Gizzard.Doctor.Dockerfile do
  @moduledoc false
  # The order of a Dockerfile's steps, where there is one. It is read, not built: `mix phx.gen.release --docker`
  # writes one that cannot build an application with Vite.

  alias Gizzard.Doctor.Check

  @copies_assets ~r/^COPY\s+(?:--\S+\s+)*(?:\.\/?\s|(?:\.\/)?assets\b)/
  @installs ~r/^RUN\b.*(?:mix assets\.setup|npm (?:ci|install))/
  @compiles ~r/^RUN\b.*mix (?:compile|release|assets\.deploy)\b/
  @node ~r/(?:\bnode:|--from=node\b|\bnodejs\b|bin\/node\b|nodesource|setup_\d+\.x)/i

  @doc "The checks. `renders?` says whether pages are rendered on the server, which needs Node in the image."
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
    build = Enum.find(stages, List.last(stages) || [], &find(&1, @compiles))
    [order(build), node(stages, build, renders?)]
  end

  defp order(build) do
    copy = find(build, @copies_assets)
    first = Enum.find(build, fn {_, text} -> text =~ @compiles or text =~ @installs end)

    Check.that(
      copy != nil and (first == nil or elem(copy, 0) < elem(first, 0)),
      "GZ821",
      {"the Dockerfile copies assets before it installs and compiles",
       "the Dockerfile does not copy assets before `mix assets.setup` and `mix compile`, which read it",
       "Move `COPY assets assets` above `RUN mix assets.setup` and `RUN mix compile`."},
      file: "Dockerfile",
      line: first && elem(first, 0),
      read: "Dockerfile"
    )
  end

  defp node(stages, build, renders?) do
    final = List.last(stages) || []

    missing =
      cond do
        !find(build, @node) -> "the stage that builds"
        renders? and !find(final, @node) -> "the final stage, which renders on the server"
        true -> nil
      end

    Check.that(
      missing == nil,
      "GZ822",
      {"the Dockerfile has Node where it needs it", "the Dockerfile has no Node in #{missing}",
       "Copy node from a node:24 image into it, as the deployment guide shows."},
      file: "Dockerfile",
      read: "Dockerfile"
    )
  end

  defp find(stage, regex), do: Enum.find(stage, fn {_, text} -> text =~ regex end)

  # The instructions of each stage, each with the number of its first line. A line that ends in `\` goes on.
  defp stages(content) do
    content
    |> String.split("\n")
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
    |> Enum.chunk_while(
      [],
      fn
        {_, "FROM " <> _} = from, [] -> {:cont, [from]}
        {_, "FROM " <> _} = from, stage -> {:cont, Enum.reverse(stage), [from]}
        instruction, stage -> {:cont, [instruction | stage]}
      end,
      fn
        [] -> {:cont, []}
        stage -> {:cont, Enum.reverse(stage), []}
      end
    )
    # Before the first `FROM` there are only arguments.
    |> Enum.filter(&find(&1, ~r/^FROM /))
  end
end
