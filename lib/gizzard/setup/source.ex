defmodule Gizzard.Setup.Source do
  @moduledoc false
  # Reading JavaScript and CSS well enough to find a few places in them, without a parser: comments blanked out byte
  # for byte, so that a position in the result is the same position in the file, and brackets matched.

  @type language :: :js | :css

  @doc "The content with every comment turned into spaces. Strings stay as they are."
  @spec code(binary(), language()) :: binary()
  def code(content, language), do: content |> mask(language, []) |> IO.iodata_to_binary()

  defp mask(<<"//", rest::binary>>, :js, acc) do
    {comment, rest} = upto(rest, "\n")
    mask(rest, :js, [acc, "  ", blank(comment)])
  end

  defp mask(<<"/*", rest::binary>>, language, acc) do
    case :binary.split(rest, "*/") do
      [comment, rest] -> mask(rest, language, [acc, "  ", blank(comment), "  "])
      [comment] -> [acc, "  ", blank(comment)]
    end
  end

  defp mask(<<quote, rest::binary>>, language, acc) when quote in [?", ?', ?`] do
    {string, rest} = string(rest, quote, [quote])
    mask(rest, language, [acc, string])
  end

  defp mask(<<byte, rest::binary>>, language, acc), do: mask(rest, language, [acc, byte])
  defp mask(<<>>, _language, acc), do: acc

  # To the end of the string, or of the line for a quote that cannot span lines, so that a quote inside a regular
  # expression literal spoils one line only.
  defp string(<<?\\, byte, rest::binary>>, quote, acc), do: string(rest, quote, [acc, ?\\, byte])
  defp string(<<quote, rest::binary>>, quote, acc), do: {[acc, quote], rest}

  defp string(<<?\n, rest::binary>>, quote, acc) when quote != ?`,
    do: {acc, <<?\n, rest::binary>>}

  defp string(<<byte, rest::binary>>, quote, acc), do: string(rest, quote, [acc, byte])
  defp string(<<>>, _quote, acc), do: {acc, <<>>}

  defp upto(content, mark) do
    case :binary.match(content, mark) do
      {at, _} -> {binary_part(content, 0, at), binary_part(content, at, byte_size(content) - at)}
      :nomatch -> {content, ""}
    end
  end

  defp blank(comment), do: for(<<byte <- comment>>, do: if(byte == ?\n, do: ?\n, else: ?\s))

  @doc "The position of the bracket that closes the one at `open`, or `nil`. `code` is without comments."
  @spec closing(binary(), non_neg_integer()) :: non_neg_integer() | nil
  def closing(code, open), do: closing(from(code, open + 1), open + 1, 0)

  defp closing(<<byte, rest::binary>>, at, depth) when byte in [?{, ?(, ?[],
    do: closing(rest, at + 1, depth + 1)

  defp closing(<<byte, _::binary>>, at, 0) when byte in [?}, ?), ?]], do: at

  defp closing(<<byte, rest::binary>>, at, depth) when byte in [?}, ?), ?]],
    do: closing(rest, at + 1, depth - 1)

  defp closing(<<quote, rest::binary>>, at, depth) when quote in [?", ?', ?`] do
    {string, rest} = string(rest, quote, [quote])
    closing(rest, at + IO.iodata_length(string), depth)
  end

  defp closing(<<_, rest::binary>>, at, depth), do: closing(rest, at + 1, depth)
  defp closing(<<>>, _at, _depth), do: nil

  @doc """
  The comma-separated parts between the brackets at `open` and `close`, each as `{position, text}` of its first
  character. Commas inside brackets and strings do not separate.
  """
  @spec parts(binary(), non_neg_integer(), non_neg_integer()) :: [{non_neg_integer(), binary()}]
  def parts(code, open, close) do
    body = binary_part(code, open + 1, close - open - 1)

    body
    |> commas(0, 0, [])
    |> Enum.concat([byte_size(body)])
    |> Enum.map_reduce(0, fn comma, start -> {{start, comma}, comma + 1} end)
    |> elem(0)
    |> Enum.flat_map(fn {start, stop} ->
      part = binary_part(body, start, stop - start)
      trimmed = String.trim_leading(part)

      if trimmed == "" do
        []
      else
        [{open + 1 + start + byte_size(part) - byte_size(trimmed), String.trim_trailing(trimmed)}]
      end
    end)
  end

  defp commas(<<?,, rest::binary>>, at, 0, found), do: commas(rest, at + 1, 0, [at | found])

  defp commas(<<byte, rest::binary>>, at, depth, found) when byte in [?{, ?(, ?[],
    do: commas(rest, at + 1, depth + 1, found)

  defp commas(<<byte, rest::binary>>, at, depth, found) when byte in [?}, ?), ?]],
    do: commas(rest, at + 1, depth - 1, found)

  defp commas(<<quote, rest::binary>>, at, depth, found) when quote in [?", ?', ?`] do
    {string, rest} = string(rest, quote, [quote])
    commas(rest, at + IO.iodata_length(string), depth, found)
  end

  defp commas(<<_, rest::binary>>, at, depth, found), do: commas(rest, at + 1, depth, found)
  defp commas(<<>>, _at, _depth, found), do: Enum.reverse(found)

  @doc "Where each match of `regex` starts and ends."
  @spec matches(binary(), Regex.t()) :: [{non_neg_integer(), non_neg_integer()}]
  def matches(code, regex) do
    for [{at, length} | _] <- Regex.scan(regex, code, return: :index), do: {at, at + length}
  end

  @doc "The rest of `content` from `at`."
  @spec from(binary(), non_neg_integer()) :: binary()
  def from(content, at), do: binary_part(content, at, byte_size(content) - at)
end
