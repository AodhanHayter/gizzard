defmodule Gizzard.Setup.Source do
  @moduledoc false
  # Reading JavaScript and CSS well enough to find a few places in them, without a parser. A file is held twice, byte
  # for byte at the same positions: `code` is without comments, and `skeleton` also without what is inside strings,
  # templates and regular expressions. Brackets and names are looked for in the skeleton, where each one is code.

  @enforce_keys [:code, :skeleton]
  defstruct [:code, :skeleton]

  @type t :: %__MODULE__{code: binary(), skeleton: binary()}
  @type span :: {start :: non_neg_integer(), stop :: non_neg_integer()}

  @typedoc "An import statement: its span with its line break, the text before `from`, and the module's name."
  @type import :: %{
          start: non_neg_integer(),
          stop: non_neg_integer(),
          clause: binary(),
          from: binary()
        }

  @doc "Reads JavaScript or TypeScript."
  @spec js(binary()) :: t()
  def js(content) do
    {code, skeleton} = js(content, "", [], [])

    %__MODULE__{
      code: IO.iodata_to_binary(code),
      skeleton: IO.iodata_to_binary(skeleton)
    }
  end

  # `last` is the name or the character before, by which a `/` divides or begins a regular expression.
  defp js(<<>>, _last, code, skeleton), do: {code, skeleton}

  defp js(<<"//", rest::binary>>, last, code, skeleton) do
    size = line_size(rest)
    <<_::binary-size(^size), rest::binary>> = rest
    js(rest, last, [code | spaces(size + 2)], [skeleton | spaces(size + 2)])
  end

  defp js(<<"/*", rest::binary>>, last, code, skeleton) do
    {comment, rest} = block_comment(rest)
    js(rest, last, [code | comment], [skeleton | comment])
  end

  defp js(<<quote, rest::binary>> = content, _last, code, skeleton) when quote in [?", ?'] do
    literal(content, string_size(rest, quote, 1), code, skeleton)
  end

  defp js(<<"`", rest::binary>> = content, _last, code, skeleton),
    do: literal(content, template_size(rest, 1), code, skeleton)

  defp js(<<"/", rest::binary>> = content, last, code, skeleton) do
    case if(regex_after?(last), do: regex_size(rest, 1, false)) do
      nil -> js(rest, "/", [code | "/"], [skeleton | "/"])
      size -> literal(content, size, code, skeleton)
    end
  end

  defp js(<<byte, rest::binary>>, last, code, skeleton) do
    last =
      cond do
        byte in ~c" \t\r\n" -> if(last == "", do: "", else: last <> " ")
        name?(byte) and last != "" and name?(:binary.last(last)) -> last <> <<byte>>
        true -> <<byte>>
      end

    js(rest, last, [code | <<byte>>], [skeleton | <<byte>>])
  end

  defp name?(byte), do: byte in ?a..?z or byte in ?A..?Z or byte in ?0..?9 or byte in ~c"_$"

  defp literal(content, size, code, skeleton) do
    <<text::binary-size(^size), rest::binary>> = content
    # The delimiters stay, or what was there if the literal has no end.
    inside = binary_part(text, 1, max(size - 2, 0))

    masked = [
      binary_part(text, 0, 1),
      blank(inside),
      if(size > 1, do: binary_part(text, size - 1, 1), else: "")
    ]

    js(rest, "\"", [code | text], [skeleton | masked])
  end

  defp regex_after?(last) do
    word = String.trim_trailing(last)

    word == "" or String.last(word) in ~w|( , = : [ ! & ? { } ; + - * % > ~ ^| or
      String.last(word) == "|" or
      word in ~w(return typeof case in of delete void throw new else do)
  end

  # Sizes count from the opening delimiter. A string that does not end on its line ends there.
  defp string_size(<<?\\, _, rest::binary>>, quote, size), do: string_size(rest, quote, size + 2)
  defp string_size(<<quote, _::binary>>, quote, size), do: size + 1
  defp string_size(<<?\n, _::binary>>, _quote, size), do: size
  defp string_size(<<_, rest::binary>>, quote, size), do: string_size(rest, quote, size + 1)
  defp string_size(<<>>, _quote, size), do: size

  defp template_size(<<?\\, _, rest::binary>>, size), do: template_size(rest, size + 2)
  defp template_size(<<"`", _::binary>>, size), do: size + 1

  defp template_size(<<"${", rest::binary>>, size) do
    inside = js(rest)

    case closing(inside.skeleton, -1) do
      nil -> size + 2 + byte_size(rest)
      close -> template_size(from(rest, close + 1), size + 2 + close + 1)
    end
  end

  defp template_size(<<_, rest::binary>>, size), do: template_size(rest, size + 1)
  defp template_size(<<>>, size), do: size

  defp regex_size(<<?\\, _, rest::binary>>, size, class?), do: regex_size(rest, size + 2, class?)
  defp regex_size(<<"[", rest::binary>>, size, _), do: regex_size(rest, size + 1, true)
  defp regex_size(<<"]", rest::binary>>, size, _), do: regex_size(rest, size + 1, false)
  defp regex_size(<<"/", _::binary>>, size, false), do: size + 1
  defp regex_size(<<?\n, _::binary>>, _size, _), do: nil
  defp regex_size(<<_, rest::binary>>, size, class?), do: regex_size(rest, size + 1, class?)
  defp regex_size(<<>>, _size, _), do: nil

  @doc "The content of a stylesheet with every comment turned into spaces."
  @spec css(binary()) :: binary()
  def css(content),
    do: Regex.replace(~r{/\*.*?(?:\*/|\z)}s, content, &IO.iodata_to_binary(blank(&1)))

  defp line_size(rest) do
    case :binary.match(rest, "\n") do
      {at, _} -> at
      :nomatch -> byte_size(rest)
    end
  end

  defp block_comment(rest) do
    case :binary.split(rest, "*/") do
      [comment, rest] -> {["  ", blank(comment), "  "], rest}
      [comment] -> {["  ", blank(comment)], ""}
    end
  end

  defp spaces(size), do: String.duplicate(" ", size)
  defp blank(text), do: for(<<byte <- text>>, do: if(byte == ?\n, do: ?\n, else: ?\s))

  @doc "The position of the bracket that closes the one at `open`, or `nil`."
  @spec closing(binary(), integer()) :: non_neg_integer() | nil
  def closing(skeleton, open), do: closing(from(skeleton, open + 1), open + 1, 0)

  defp closing(<<byte, rest::binary>>, at, depth) when byte in [?{, ?(, ?[],
    do: closing(rest, at + 1, depth + 1)

  defp closing(<<byte, _::binary>>, at, 0) when byte in [?}, ?), ?]], do: at

  defp closing(<<byte, rest::binary>>, at, depth) when byte in [?}, ?), ?]],
    do: closing(rest, at + 1, depth - 1)

  defp closing(<<_, rest::binary>>, at, depth), do: closing(rest, at + 1, depth)
  defp closing(<<>>, _at, _depth), do: nil

  @doc "Whether no bracket that is open at `start` closes before `stop`."
  @spec same_block?(binary(), non_neg_integer(), non_neg_integer()) :: boolean()
  def same_block?(skeleton, start, stop),
    do: closing(binary_part(skeleton, 0, stop), start - 1) == nil

  @doc "Whether `at` is outside every bracket."
  @spec top_level?(binary(), non_neg_integer()) :: boolean()
  def top_level?(skeleton, at) do
    depth =
      for <<byte <- binary_part(skeleton, 0, at)>>, reduce: 0 do
        depth when byte in [?{, ?(, ?[] -> depth + 1
        depth when byte in [?}, ?), ?]] -> depth - 1
        depth -> depth
      end

    depth == 0
  end

  @doc """
  The comma-separated parts between the brackets at `open` and `close`, each as `{position, text}` of its first
  character. Commas inside brackets and strings do not separate.
  """
  @spec parts(t(), integer(), non_neg_integer()) :: [{non_neg_integer(), binary()}]
  def parts(%__MODULE__{} = source, open, close) do
    source.skeleton
    |> binary_part(open + 1, close - open - 1)
    |> commas(open + 1, 0, [])
    |> Enum.concat([close])
    |> Enum.map_reduce(open + 1, fn comma, start -> {{start, comma}, comma + 1} end)
    |> elem(0)
    |> Enum.flat_map(fn {start, stop} ->
      part = binary_part(source.code, start, stop - start)
      trimmed = String.trim_leading(part)

      if trimmed == "",
        do: [],
        else: [{start + byte_size(part) - byte_size(trimmed), String.trim_trailing(trimmed)}]
    end)
  end

  defp commas(<<?,, rest::binary>>, at, 0, found), do: commas(rest, at + 1, 0, [at | found])

  defp commas(<<byte, rest::binary>>, at, depth, found) when byte in [?{, ?(, ?[],
    do: commas(rest, at + 1, depth + 1, found)

  defp commas(<<byte, rest::binary>>, at, depth, found) when byte in [?}, ?), ?]],
    do: commas(rest, at + 1, depth - 1, found)

  defp commas(<<_, rest::binary>>, at, depth, found), do: commas(rest, at + 1, depth, found)
  defp commas(<<>>, _at, _depth, found), do: Enum.reverse(found)

  @doc """
  The property `name` of the object literal between `open` and `close`: `{:value, position, text}`, or `:shorthand`
  for `{name}`. `:unclear` if something spread into the object may set it, or if it is a method.
  """
  @spec property(t(), span(), String.t()) ::
          {:value, non_neg_integer(), binary()} | :shorthand | :none | :unclear
  def property(source, {open, close}, name) do
    # The last one wins.
    [first | _] =
      source
      |> parts(open, close)
      |> Enum.reverse()
      |> Enum.flat_map(fn {at, text} -> property_part(at, text, name) end)
      |> Enum.concat([:none])

    first
  end

  defp property_part(at, text, name) do
    cond do
      match = Regex.run(~r/\A(?:#{name}|"#{name}"|'#{name}')\s*:\s*/, text) ->
        size = byte_size(hd(match))
        [{:value, at + size, binary_part(text, size, byte_size(text) - size)}]

      text == name ->
        [:shorthand]

      # Something spread, or a method, a getter or a computed key.
      text =~ ~r/\A(?:\.\.\.|\[|(?:(?:async|get)\s+)?#{name}\s*\()/ ->
        [:unclear]

      true ->
        []
    end
  end

  @doc "Where the name stands as code, and not as the property of something else."
  @spec uses(t(), String.t()) :: [span()]
  def uses(source, name) do
    matches(
      source.skeleton,
      ~r/(?:(?<=\.\.\.)|(?<![\w$.]))#{Regex.escape(name)}(?![\w$])/
    )
  end

  @doc "Every import statement at the top level, or `:error` if one is written in a way that this does not read."
  @spec imports(t()) :: {:ok, [import()]} | :error
  def imports(source) do
    found =
      source.skeleton
      |> matches(~r/^[ \t]*\Kimport\b(?!\s*[(.])/m)
      |> Enum.filter(fn {at, _} -> top_level?(source.skeleton, at) end)
      |> Enum.map(fn {at, _} -> import_at(source, at) end)

    if nil in found, do: :error, else: {:ok, found}
  end

  @import ~r/\Gimport\s*((?:type\s+)?[\w$*{}\s,]*?)\s*(?:from\s*)?(["'][^"'\n]*["'])(?:\s*with\s*\{[^}]*\})?[ \t]*;?[ \t\r]*\n/

  defp import_at(source, at) do
    case Regex.run(@import, source.skeleton, offset: at, return: :index) do
      [{^at, size}, clause, {from, from_size}] ->
        %{
          start: at,
          stop: at + size,
          clause: text(source, clause),
          from: binary_part(source.code, from + 1, from_size - 2)
        }

      nil ->
        nil
    end
  end

  defp text(source, {at, size}), do: binary_part(source.code, at, size)

  @doc """
  What an import statement names, imported name to local name: `%{"hooks" => "islands"}`, with `"default"` and `"*"`.
  Types are left out.
  """
  @spec names(import()) :: %{String.t() => String.t()}
  def names(%{clause: "type " <> _}), do: %{}

  def names(%{clause: clause}) do
    {named, others} =
      case Regex.run(~r/\{([^}]*)\}/, clause, return: :index) do
        [{at, size}, {inside, inside_size}] ->
          {binary_part(clause, inside, inside_size),
           binary_part(clause, 0, at) <> from(clause, at + size)}

        nil ->
          {"", clause}
      end

    names =
      for name <- list(named), not String.starts_with?(name, "type ") do
        case String.split(name, ~r/\s+as\s+/) do
          [imported, local] -> {imported, local}
          [imported] -> {imported, imported}
        end
      end

    others =
      for name <- list(others) do
        case Regex.run(~r/\A\*\s*as\s+(\S+)\z/, name) do
          [_, local] -> {"*", local}
          nil -> {"default", name}
        end
      end

    Map.new(names ++ others)
  end

  defp list(text),
    do: text |> String.split(",") |> Enum.map(&String.trim/1) |> Enum.reject(&(&1 == ""))

  @doc "Where each match of `regex` starts and ends."
  @spec matches(binary(), Regex.t()) :: [span()]
  def matches(code, regex) do
    for [{at, length} | _] <- Regex.scan(regex, code, return: :index), do: {at, at + length}
  end

  @doc "The rest of `content` from `at`."
  @spec from(binary(), non_neg_integer()) :: binary()
  def from(content, at), do: binary_part(content, at, byte_size(content) - at)

  @doc "The indentation of the line that begins at `at`."
  @spec indentation(binary()) :: binary()
  def indentation(line), do: hd(Regex.run(~r/\A[ \t]*/, line))
end
