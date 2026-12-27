defmodule Gizzard.Setup.Static do
  @moduledoc false
  # The application's own files in the directories that Vite's builds write to: `priv/static/`, and `priv/ssr/` for the
  # bundle of the server. With `emptyOutDir: true`, as `phoenix_vite` writes it, a build deletes them.
  #
  # It reads the disk and not Igniter, which passes over dotfiles and does not tell a link from what it leads to.

  @static "priv/static"
  @public "assets/public"
  @server "priv/ssr"

  # What esbuild and Tailwind write in `priv/static/assets/`, with the names of `mix phx.new` 1.7 and 1.8. A chunk of
  # esbuild ends in eight letters of base 32. `mix phx.digest` adds 32 digits.
  @built ~r/\Aassets\/(?:js\/|css\/)?(?:app|[^\/]+-[A-Z2-7]{8})(?:-[0-9a-f]{32})?\.(?:js|css)(?:\.map)?\z/
  @compressed ~r/\.(?:gz|br|zst)\z/

  @doc """
  The files that an installation would lose, each as a line for a person: those that `phoenix_vite.install` leaves
  in `priv/static/` or cannot move. It moves files, and not dotfiles or what is in `priv/static/assets/`. Behind a link
  to a directory it would take the files out of that directory.
  """
  @spec left_behind() :: [String.t()]
  def left_behind do
    for path <- own(), line = left_behind(path), do: line
  end

  defp left_behind(path) do
    public = Path.join(@public, path)

    cond do
      exists?(public) ->
        "#{@static}/#{path}, and #{public} is there too"

      String.starts_with?(path, "assets/") or path =~ ~r/(?:\A|\/)\./ or not regular?(path) ->
        "#{@static}/#{path}"

      true ->
        nil
    end
  end

  @doc "The files in the directory of the server bundle, before there is one."
  @spec server() :: [String.t()]
  def server, do: files(@server)

  # The files of `priv/static/`, from there, without those that a tool wrote and writes again.
  defp own do
    digests = digests()

    @static
    |> files()
    |> Enum.map(&Path.relative_to(&1, @static))
    |> Enum.reject(&generated?(Regex.replace(@compressed, &1, ""), digests))
  end

  defp generated?(path, digests) do
    path =~ @built or path in digests or path == "cache_manifest.json" or
      Path.basename(path) == ".DS_Store"
  end

  # The names that `mix phx.digest` gave. Without its list, a name with 32 digits can be anyone's.
  defp digests do
    with {:ok, content} <- File.read(Path.join(@static, "cache_manifest.json")),
         {:ok, %{"digests" => %{} = digests}} <- JSON.decode(content) do
      Map.keys(digests)
    else
      _ -> []
    end
  end

  # Links are not followed. A directory that cannot be read is named itself.
  defp files(directory) do
    case File.ls(directory) do
      {:ok, names} -> names |> Enum.sort() |> Enum.flat_map(&entry(Path.join(directory, &1)))
      {:error, :enoent} -> []
      {:error, _} -> [directory]
    end
  end

  defp entry(path) do
    if match?({:ok, %{type: :directory}}, File.lstat(path)), do: files(path), else: [path]
  end

  defp regular?(path),
    do: match?({:ok, %{type: :regular}}, File.lstat(Path.join(@static, path)))

  defp exists?(path), do: match?({:ok, _}, File.lstat(path))
end
