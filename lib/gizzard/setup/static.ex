defmodule Gizzard.Setup.Static do
  @moduledoc false
  # The application's own files in the directories that Vite's builds write to: `priv/static/`, and `priv/ssr/` for the
  # bundle of the server. With `emptyOutDir: true`, as `phoenix_vite` writes it, a build deletes them.
  #
  # It reads the disk and not Igniter, which passes over dotfiles and does not tell a link from what it leads to.

  alias Gizzard.Setup.ViteConfig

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

  @doc """
  The files of `priv/static/` that the next build with this Vite configuration deletes and does not write again.
  `nil` where the configuration does not say that it empties the directory.
  """
  @spec doomed(binary()) :: [Path.t()] | nil
  def doomed(vite_config) do
    if ViteConfig.empties_static?(vite_config) do
      built = built()

      for path <- own(),
          name = Regex.replace(@compressed, path, ""),
          not exists?(Path.join(@public, path)),
          not exists?(Path.join(@public, name)),
          not built?(String.replace_suffix(name, ".map", ""), built),
          do: "#{@static}/#{path}"
    end
  end

  @doc "What to do with the files of `doomed/1`."
  @spec rescue_them() :: String.t()
  def rescue_them do
    "Move each to the same path under assets/public/, from where Vite copies it, or delete it. What the application " <>
      "writes itself, such as uploads, belongs outside priv/static/."
  end

  @doc "What to do where the setup is half done."
  @spec halfway() :: String.t()
  def halfway do
    "If an install stopped halfway, restore the application from version control instead and install Gizzard again."
  end

  defp built?(".vite/" <> _, _built), do: true
  defp built?(_path, nil), do: false

  # Vite's list lacks some files, such as the script of a worker. Their names end in a hash of eight characters, which
  # is told from a word by a digit or a capital.
  defp built?(path, built),
    do: path in built or path =~ ~r/-(?=[^.]*[A-Z0-9])[A-Za-z0-9_-]{8}\.\w+\z/

  # The files that Vite's manifest names, or `nil` where it has not built yet.
  defp built do
    with {:ok, content} <- File.read(Path.join(@static, ".vite/manifest.json")),
         {:ok, %{} = manifest} <- JSON.decode(content) do
      for {_, %{} = chunk} <- manifest,
          file <- [chunk["file"] | List.wrap(chunk["css"]) ++ List.wrap(chunk["assets"])],
          do: file
    else
      _ -> nil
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
