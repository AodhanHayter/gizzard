defmodule Gizzard.Island do
  @moduledoc """
  The declaration of one island, as `solid` builds it: its name, its component and its props with their types.

  `Module.__gizzard__/0` returns the islands of a declaration module.
  """

  alias Gizzard.EncodeError
  alias Gizzard.Island.Prop
  alias Gizzard.TypeScript
  alias Gizzard.Wire

  @enforce_keys [:name]
  defstruct [
    :name,
    :module,
    :file,
    :line,
    :solid_dir,
    :component,
    :doc,
    ssr: true,
    props: []
  ]

  @typedoc """
  `file` and `line` are where the island is declared. `component` is its Solid component and `solid_dir` the
  directory that holds `gizzard.gen.ts`. Paths are relative to the project.
  """
  @type t :: %__MODULE__{
          name: atom,
          module: module | nil,
          file: String.t() | nil,
          line: pos_integer | nil,
          solid_dir: String.t() | nil,
          component: String.t() | nil,
          doc: String.t() | nil,
          ssr: boolean,
          props: [Prop.t()]
        }

  @doc "Encodes one prop of the island whose host has the DOM id `id`."
  @spec encode!(t, String.t(), atom, term) :: String.t()
  def encode!(%__MODULE__{} = island, id, name, value) do
    prop = Enum.find(island.props, &(&1.name == name))

    try do
      Wire.encode!(value, prop.type, [name])
    rescue
      error in EncodeError ->
        error = %{error | island: island.name, id: id, declared_at: declared_at(island, prop)}
        reraise error, __STACKTRACE__
    end
  end

  @doc """
  A digest of what the server and the browser bundle must agree on: the island's name and component file, and
  the name, TypeScript type and list key of each prop. A change of an Ecto schema or an Ash resource that
  changes a type changes it.

  The host carries it in `data-schema` and the browser's registry carries the one it was built with. An island
  whose digests differ does not start.
  """
  @spec schema(t) :: String.t()
  def schema(%__MODULE__{name: name, props: props} = island) do
    file = island.component && Path.relative_to(island.component, island.solid_dir, force: true)
    props = props |> Enum.map(&{&1.name, TypeScript.type(&1.type), &1.key}) |> Enum.sort()
    contract = {name, file, props}

    # phash2 gives the same hash on every machine and Erlang version.
    contract |> :erlang.phash2(4_294_967_296) |> Integer.to_string(16)
  end

  defp declared_at(%{file: nil}, _prop), do: nil
  defp declared_at(%{file: file}, %{line: nil}), do: Path.relative_to_cwd(file)
  defp declared_at(%{file: file}, %{line: line}), do: "#{Path.relative_to_cwd(file)}:#{line}"
end
