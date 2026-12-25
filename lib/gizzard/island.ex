defmodule Gizzard.Island do
  @moduledoc """
  The declaration of one island, as `solid` builds it: its name, its component, its props with their types and
  what it says to the server and hears from it.

  `Module.__gizzard__/0` returns the islands of a declaration module.
  """

  alias Gizzard.EncodeError
  alias Gizzard.Island.Event
  alias Gizzard.Island.Prop
  alias Gizzard.Island.Push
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
    props: [],
    events: [],
    pushes: []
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
          props: [Prop.t()],
          events: [Event.t()],
          pushes: [Push.t()]
        }

  @doc "Encodes one prop of the island whose host has the DOM id `id`."
  @spec encode!(t, String.t(), atom, term) :: String.t()
  def encode!(%__MODULE__{} = island, id, name, value) do
    prop = Enum.find(island.props, &(&1.name == name))
    named(island, id, prop.line, fn -> Wire.encode!(value, prop.type, [name]) end)
  end

  @doc """
  The LiveView event name that `on_<name>` was given, for the host's `data-e-<name>`. `nil` leaves the
  attribute out.
  """
  @spec event!(t, String.t(), atom, term) :: String.t() | nil
  def event!(%__MODULE__{} = island, id, name, value) do
    event = Enum.find(island.events, &(&1.name == name))

    named(island, id, event.line, fn ->
      Wire.to_plain!(value, {:nullable, :string}, [:"on_#{name}"])
    end)
  end

  @doc false
  # Where a declaration is, for a message.
  def declared_at(%{file: nil}, _line), do: nil
  def declared_at(%{file: file}, nil), do: Path.relative_to_cwd(file)
  def declared_at(%{file: file}, line), do: "#{Path.relative_to_cwd(file)}:#{line}"

  defp named(island, id, line, encode) do
    encode.()
  rescue
    error in EncodeError ->
      error = %{error | island: island.name, id: id, declared_at: declared_at(island, line)}
      reraise error, __STACKTRACE__
  end

  @doc """
  A digest of what the server and the browser bundle must agree on: the island's name and component file, the
  name, TypeScript type and list key of each prop, and the names and TypeScript types of its events, their
  replies and its pushes. A change of an Ecto schema or an Ash resource that changes a type changes it.

  The host carries it in `data-schema` and the browser's registry carries the one it was built with. An island
  whose digests differ does not start.
  """
  @spec schema(t) :: String.t()
  def schema(%__MODULE__{name: name, props: props} = island) do
    file = island.component && Path.relative_to(island.component, island.solid_dir, force: true)
    props = props |> Enum.map(&{&1.name, TypeScript.type(&1.type), &1.key}) |> Enum.sort()

    events =
      island.events
      |> Enum.map(
        &{&1.name, TypeScript.type(&1.payload), &1.reply && TypeScript.type(&1.reply),
         &1.required}
      )
      |> Enum.sort()

    pushes = island.pushes |> Enum.map(&{&1.name, TypeScript.type(&1.payload)}) |> Enum.sort()
    contract = {name, file, props, events, pushes}

    # phash2 gives the same hash on every machine and Erlang version.
    contract |> :erlang.phash2(4_294_967_296) |> Integer.to_string(16)
  end
end
