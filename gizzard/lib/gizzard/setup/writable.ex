defmodule Gizzard.Setup.Writable do
  @moduledoc false
  # Whether Igniter can do all that it is about to do. It writes one file after the other and stops at the first that
  # fails, with the application half changed, and `mix igniter.install` then exits with 0.

  @compile {:no_warn_undefined, [Rewrite, Rewrite.Source]}

  @doc "The files and directories that stand in the way of the changes in `igniter`."
  @spec obstacles(term()) :: [Path.t()]
  def obstacles(igniter) do
    written =
      for source <- Rewrite.sources(igniter.rewrite),
          Rewrite.Source.from?(source, :string) or Rewrite.Source.updated?(source),
          do: source.path

    # To move or delete a file is to change its directory.
    left = Enum.map(Map.keys(igniter.moves) ++ igniter.rms, &Path.dirname/1)

    (Enum.map(written ++ Map.values(igniter.moves), &file/1) ++
       Enum.map(left ++ igniter.mkdirs, &directory/1))
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp file(path), do: obstacle(path, :regular)
  defp directory(path), do: obstacle(path, :directory)

  # What is not there is created, in the nearest directory above that is.
  defp obstacle(path, type) do
    case {File.stat(path), File.lstat(path)} do
      {{:ok, %{type: ^type, access: access}}, _} when access in [:write, :read_write] -> nil
      {{:error, :enoent}, {:error, :enoent}} -> directory(Path.dirname(path))
      # A file under something that is not a directory: that is the obstacle, and not the file.
      {{:error, :enotdir}, _} -> directory(Path.dirname(path))
      _ -> path
    end
  end
end
