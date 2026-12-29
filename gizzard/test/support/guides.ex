defmodule Gizzard.Guides do
  @moduledoc false
  # The code of the guides, the README and the usage rules. A document holds no code of its own: between
  #
  #     <!-- code: ../examples/demo/lib/demo_web/islands.ex#cart -->
  #     <!-- /code -->
  #
  # goes the region `cart` of that file, or the whole file without `#cart`. The example application is compiled,
  # type-checked and driven in a browser, and the tests run, so a document cannot show code that does not work.
  # `mix guides` writes the documents, and `test/gizzard/guides_test.exs` fails if one is not as written.
  #
  # A region starts at a comment `region: name` and ends at the next `endregion` comment of its own level. A name is
  # there once in a file, but for `module`: its regions are joined, so that a module can be shown without all it holds.

  @marker ~r/^<!-- code: (\S+?)(?:#([\w-]+))? -->\n.*?^<!-- \/code -->$/ms
  @begins ~r/^\s*(?:#|\/\/|\{?\/\*|<%!--)\s*region:\s*([\w-]+)/
  @ends ~r/^\s*(?:#|\/\/|\{?\/\*|<%!--)\s*endregion\b/

  @languages %{
    ".ex" => "elixir",
    ".exs" => "elixir",
    ".tsx" => "tsx",
    ".ts" => "ts",
    ".js" => "js",
    ".mjs" => "js",
    ".sh" => "sh",
    ".heex" => "heex",
    ".css" => "css",
    ".json" => "json"
  }

  @doc "Every document whose code comes from elsewhere."
  @spec documents() :: [Path.t()]
  def documents do
    ["../README.md", "README.md" | Path.wildcard("guides/*.md")] ++
      Path.wildcard("usage-rules.md") ++ Path.wildcard("usage-rules/*.md")
  end

  @doc "Writes each document with its code as the files are now."
  @spec write!() :: :ok
  def write!, do: Enum.each(documents(), &File.write!(&1, render(File.read!(&1))))

  @doc "The document with each marked place filled. Raises for a file or a region that is not there."
  @spec render(String.t()) :: String.t()
  def render(document) do
    Regex.replace(@marker, document, fn _, path, region ->
      name = if region == "", do: path, else: "#{path}##{region}"

      "<!-- code: #{name} -->\n```#{language(path)}\n#{code(path, region)}```\n<!-- /code -->"
    end)
  end

  # A fence of either kind, also in a quotation or a list, and HTML's own block.
  @fence ~r/^[\s>]*(?:(?:[-*+]|\d+[.)])\s+)*(?:```|~~~|<pre\b)/
  @item ~r/^(\s*(?:[-*+]|\d+[.)])\s+)\S/

  @doc """
  The lines of a document that begin or end a block of code, or are an indented one, and are not between markers.
  """
  @spec typed_blocks(String.t()) :: [String.t()]
  def typed_blocks(document) do
    document
    |> String.replace(@marker, "")
    |> String.split("\n")
    |> Enum.reduce({[], 0, true}, &typed_line/2)
    |> elem(0)
    |> Enum.reverse()
  end

  # Four spaces more than the text around it make a line code, unless it goes on a paragraph. `margin` is where the
  # text of the list item begins that the line may be in, and `blank?` whether an empty line or code came before.
  defp typed_line(line, {found, margin, blank?}) do
    text = String.replace(line, "\t", "    ")
    indent = byte_size(text) - byte_size(String.trim_leading(text))
    margin = if indent == 0, do: 0, else: margin

    cond do
      String.trim(line) == "" -> {found, margin, true}
      line =~ @fence -> {[line | found], margin, true}
      blank? and indent >= margin + 4 -> {[line | found], margin, true}
      match = Regex.run(@item, text) -> {found, String.length(Enum.at(match, 1)), false}
      true -> {found, margin, false}
    end
  end

  defp language(path) do
    cond do
      Path.basename(path) == "Dockerfile" -> "dockerfile"
      language = @languages[Path.extname(path)] -> language
      true -> raise ArgumentError, "#{path}: no language for this kind of file"
    end
  end

  defp code(path, region) do
    lines = path |> File.read!() |> String.split("\n")

    lines =
      case region do
        "" -> lines
        _ -> region!(lines, path, region)
      end

    lines
    |> Enum.reject(&(&1 =~ @begins or &1 =~ @ends))
    |> trim_blank()
    |> dedent()
    |> Enum.map_join(&(&1 <> "\n"))
  end

  defp region!(lines, path, name) do
    case regions(lines, path, name) do
      [] -> raise ArgumentError, "#{path} has no region #{name}"
      [region] -> region
      regions when name == "module" -> Enum.concat(regions)
      _ -> raise ArgumentError, "#{path} has more than one region #{name}"
    end
  end

  defp regions(lines, path, name) do
    case Enum.drop_while(lines, &(not match?([_, ^name], Regex.run(@begins, &1)))) do
      [_ | rest] -> [upto_end(rest, path, name, 0, []) | regions(rest, path, name)]
      [] -> []
    end
  end

  defp upto_end([], path, name, _depth, _taken),
    do: raise(ArgumentError, "#{path}: region #{name} has no endregion")

  defp upto_end([line | rest], path, name, depth, taken) do
    cond do
      match?([_, ^name], Regex.run(@begins, line)) ->
        raise ArgumentError, "#{path}: region #{name} is inside itself"

      line =~ @ends and depth == 0 ->
        Enum.reverse(taken)

      line =~ @ends ->
        upto_end(rest, path, name, depth - 1, [line | taken])

      line =~ @begins ->
        upto_end(rest, path, name, depth + 1, [line | taken])

      true ->
        upto_end(rest, path, name, depth, [line | taken])
    end
  end

  defp trim_blank(lines) do
    lines
    |> Enum.drop_while(&(String.trim(&1) == ""))
    |> Enum.reverse()
    |> Enum.drop_while(&(String.trim(&1) == ""))
    |> Enum.reverse()
  end

  defp dedent(lines) do
    indent =
      lines
      |> Enum.reject(&(String.trim(&1) == ""))
      |> Enum.map(&(byte_size(&1) - byte_size(String.trim_leading(&1, " "))))
      |> Enum.min(fn -> 0 end)

    Enum.map(lines, fn line ->
      if String.trim(line) == "",
        do: "",
        else: binary_part(line, indent, byte_size(line) - indent)
    end)
  end
end
