defmodule Gizzard.Setup.Static do
  @moduledoc false
  # The application's own files in the directories that Vite's builds write to: `priv/static/`, and `priv/ssr/` for the
  # bundle of the server. With `emptyOutDir: true`, as `phoenix_vite` writes it, a build deletes them.
  #
  # A file is a build's only by a name that is known: what `mix phx.new` has esbuild and Tailwind write, and what
  # Vite's manifest lists. A name that only looks like a build's can be the user's.
  #
  # It reads the disk and not Igniter, which passes over dotfiles and does not tell a link from what it leads to.

  alias Gizzard.Setup.ViteConfig

  @static "priv/static"
  @public "assets/public"
  @server "priv/ssr"

  # Of Phoenix 1.7 and 1.8, and after `mix phx.digest`.
  @built ~r/\Aassets\/(?:js\/|css\/)?app(?:-[0-9a-f]{32})?\.(?:js|css)(?:\.map)?(?:\.gz)?\z/

  @move "Move each to the same path under assets/public/, from where Vite copies it to priv/static/. Move those of " <>
          "priv/static/assets/ to another directory there, such as assets/public/fonts/, name it in static_paths/0 " <>
          "and change their links: `phoenix_vite` lets browsers keep what is under /assets/ for a year. What the " <>
          "application writes itself, such as uploads, belongs outside priv/static/."

  @doc """
  The files that an installation would lose or give away, in groups of what to do and the lines that name them.
  `phoenix_vite.install` moves the files of `priv/static/`, and not dotfiles or what is in `priv/static/assets/`.
  Behind a link to a directory it would take the files out of that directory.
  """
  @spec left_behind() :: [{String.t(), [String.t()]}]
  def left_behind do
    link = Enum.find([Path.dirname(@static), @static], &match?({:ok, _}, File.read_link(&1)))

    cond do
      link ->
        [
          {"This is a link, and its files would be taken out of the directory behind it. Put a directory in place of " <>
             "the link.", [link]}
        ]

      exists?(Path.join(@static, "cache_manifest.json")) ->
        own_compressed() ++
          [
            {"`mix phx.digest` wrote this, and copies of your files that would stay as they are for good. Delete " <>
               "them with `mix phx.digest.clean --all`. It also deletes a .gz of yours that lies beside a file of the " <>
               "same name.", [Path.join(@static, "cache_manifest.json")]}
          ]

      true ->
        left_behind(ignored())
    end
  end

  defp left_behind({:error, answer}) do
    [
      {"git did not say which files it ignores here, and in assets/public/ it could see uploads that it ignores now. " <>
         "Do what it says until `git status` works here. It answered: #{answer}", [@static]}
    ]
  end

  defp left_behind({:ok, ignored}) do
    own()
    |> Enum.group_by(&advice(&1, ignored), &"#{@static}/#{&1}")
    |> Map.delete(nil)
    |> Enum.sort_by(&elem(&1, 1))
  end

  # `mix phx.digest.clean --all` deletes the .gz of each digested file. One that does not hold that file is not the
  # work of `mix phx.digest`, or of an older one.
  defp own_compressed do
    with {:ok, content} <- File.read(Path.join(@static, "cache_manifest.json")),
         {:ok, %{"digests" => %{} = digests}} <- JSON.decode(content),
         names = for({_, %{"logical_path" => name}} <- digests, not (name =~ @built), do: name),
         [_ | _] = own <- names |> Enum.uniq() |> Enum.sort() |> Enum.filter(&own_compressed?/1) do
      [
        {"First move these to the same path under assets/public/, or they are deleted with the files below. They " <>
           "do not hold the file of that name beside them.",
         Enum.map(own, &"#{@static}/#{&1}.gz")}
      ]
    else
      _ -> []
    end
  end

  defp own_compressed?(name) do
    path = Path.join(@static, name)

    case File.read(path <> ".gz") do
      {:ok, compressed} -> File.read(path) != {:ok, gunzip(compressed)}
      {:error, reason} -> reason != :enoent
    end
  end

  defp gunzip(content) do
    :zlib.gunzip(content)
  rescue
    ErlangError -> nil
  end

  defp advice(path, ignored) do
    cond do
      exists?(Path.join(@public, path)) ->
        "These are in assets/public/ too, at the same path. Delete one of the two."

      String.starts_with?(path, "assets/") or not regular?(path) ->
        @move

      path in ignored ->
        "git ignores these, so they may be uploads or other files that the application writes itself. In " <>
          "assets/public/ git would see them, and each build would copy them. Let the application write them to a " <>
          "directory outside priv/static/, and move them there."

      path =~ ~r/(?:\A|\/)\./ ->
        @move

      true ->
        nil
    end
  end

  # Nothing without git, outside a repository, or in an application that git ignores as a whole. What git says beside
  # the paths goes to the terminal.
  defp ignored do
    git = System.find_executable("git")
    arguments = ~w(ls-files -z --others --ignored --exclude-standard -- #{@static})

    if git && repository?(File.cwd!()) && not ignored_whole?(git) do
      case System.cmd(git, arguments) do
        {paths, 0} ->
          paths = String.split(paths, <<0>>, trim: true)
          {:ok, MapSet.new(paths, &Path.relative_to(&1, @static))}

        _ ->
          {answer, _} = System.cmd(git, arguments, stderr_to_stdout: true)
          {:error, answer |> String.split() |> Enum.join(" ")}
      end
    else
      {:ok, MapSet.new()}
    end
  end

  defp ignored_whole?(git) do
    {_, status} = System.cmd(git, ~w(check-ignore -q mix.exs), stderr_to_stdout: true)
    status == 0
  end

  defp repository?(directory) do
    above = Path.dirname(directory)
    exists?(Path.join(directory, ".git")) or (above != directory and repository?(above))
  end

  @doc "The same for the directory of the server bundle, before Gizzard has built one."
  @spec server() :: [{String.t(), [String.t()]}]
  def server do
    case files(@server) do
      [] ->
        []

      files ->
        [{"Gizzard's server bundle goes to priv/ssr/. Move them to another directory.", files}]
    end
  end

  @doc """
  The files of `priv/static/` that the next build with this Vite configuration deletes and may not write again.
  `:certain` before the first build, and `:unclear` after one, when a plugin of Vite can have written them. `nil`
  where the configuration does not say that a build empties the directory.
  """
  @spec doomed(binary()) :: {:certain | :unclear, [Path.t()]} | nil
  def doomed(vite_config) do
    if ViteConfig.empties_static?(vite_config) do
      built = built()

      files =
        for path <- own(),
            not copied?(path, built != nil),
            not String.starts_with?(path, ".vite/"),
            String.replace_suffix(path, ".map", "") not in (built || []),
            do: "#{@static}/#{path}"

      # Without a manifest to write, that there is none says nothing.
      certain? = built == nil and ViteConfig.writes_manifest?(vite_config)
      {if(certain?, do: :certain, else: :unclear), files}
    end
  end

  # Whether the next build writes the same again, or a newer one that replaced what the last build copied.
  defp copied?(path, built?) do
    [copy, public] = [Path.join(@static, path), Path.join(@public, path)]

    case {File.stat(copy), File.stat(public)} do
      {{:ok, %{mtime: copied}}, {:ok, %{mtime: changed}}} when built? and copied < changed -> true
      {{:ok, _}, {:ok, _}} -> File.read(copy) == File.read(public)
      _ -> false
    end
  end

  @doc "What to do with the files of `doomed/1`."
  @spec rescue_them(:certain | :unclear) :: String.t()
  def rescue_them(:certain), do: "#{@move} #{halfway()}"

  def rescue_them(:unclear),
    do:
      "If a plugin of Vite writes them, leave them. If not, they were put there after the last build. #{@move}"

  @doc "What to do where the setup is half done."
  @spec halfway() :: String.t()
  def halfway do
    "If an install stopped halfway, restore the application from version control instead and install Gizzard again."
  end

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

  # The files of `priv/static/`, from there, without those of the old build.
  defp own do
    for path <- files(@static),
        relative = Path.relative_to(path, @static),
        not (relative =~ @built or Path.basename(relative) == ".DS_Store"),
        do: relative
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
