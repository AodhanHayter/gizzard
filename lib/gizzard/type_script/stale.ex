defmodule Gizzard.TypeScript.Stale do
  @moduledoc false
  # Which generated files differ from the declarations, for the compiler and for `mix gizzard.types`.

  alias Gizzard.TypeScript

  @typedoc """
  A file whose content is not what the declarations give: `current` is nil if there is none. `test_island` is an
  island in it that is declared under `test/`, while the file is not.
  """
  @type t :: %{
          path: Path.t(),
          current: String.t() | nil,
          content: String.t(),
          test_island: Gizzard.Island.t() | nil
        }

  @spec files([Gizzard.Island.t()]) :: [t]
  def files(islands) do
    for {path, content} <- TypeScript.files(islands),
        # A generator, since `current = read(path)` would filter out a file that does not exist yet.
        current <- [read(path)],
        current != content,
        do: %{
          path: path,
          current: current,
          content: content,
          test_island: if(not test?(path), do: Enum.find(islands, &in_test?(&1, path)))
        }
  end

  defp in_test?(island, path), do: island.solid_dir == Path.dirname(path) and test?(island.file)

  defp test?(path), do: String.starts_with?(path, "test/")

  @spec message(t) :: String.t()
  def message(%{path: path, test_island: %{name: name, file: file}}) do
    "gizzard GZ201: #{path} is stale. <.#{name}> is declared in #{file}, which only the test environment " <>
      "compiles, so no one file fits every environment. Move its component to " <>
      "#{Path.dirname(file)}/assets/solid/ and run MIX_ENV=test mix gizzard.types."
  end

  def message(%{path: path, current: nil}) do
    "gizzard GZ201: #{path} does not exist. Run mix gizzard.types and commit it. A Dockerfile must copy " <>
      "assets/ before it runs mix compile."
  end

  def message(%{path: path}),
    do: "gizzard GZ201: #{path} is stale. Run mix gizzard.types and commit it."

  @spec write!(t) :: :ok
  def write!(%{path: path, content: content}) do
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, content)
  end

  defp read(path) do
    case File.read(path) do
      {:ok, content} -> content
      {:error, :enoent} -> nil
      {:error, reason} -> raise File.Error, reason: reason, action: "read file", path: path
    end
  end
end
