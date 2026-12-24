defmodule Gizzard.TypeScript.Stale do
  @moduledoc false
  # Which generated files differ from the declarations, for the compiler and for `mix gizzard.types`.

  alias Gizzard.TypeScript

  @typedoc "A file whose content is not what the declarations give: `current` is nil if there is none."
  @type t :: %{path: Path.t(), current: String.t() | nil, content: String.t()}

  @spec files([Gizzard.Island.t()]) :: [t]
  def files(islands) do
    for {path, content} <- TypeScript.files(islands),
        # A generator, since `current = read(path)` would filter out a file that does not exist yet.
        current <- [read(path)],
        current != content,
        do: %{path: path, current: current, content: content}
  end

  @spec message(t) :: String.t()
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
