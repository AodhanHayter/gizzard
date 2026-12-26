defmodule Gizzard.Island do
  @moduledoc """
  The declaration of one island, as `solid` builds it: its name, its component, its props with their types, its
  slots and what it says to the server and hears from it.

  The `__gizzard__` function of a declaration module returns its islands.
  """

  alias Gizzard.EncodeError
  alias Gizzard.Events
  alias Gizzard.Island.Event
  alias Gizzard.Island.Prop
  alias Gizzard.Island.Push
  alias Gizzard.Island.Slot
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
    pushes: [],
    slots: []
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
          pushes: [Push.t()],
          slots: [Slot.t()]
        }

  @doc """
  The DOM id of what the island with the DOM id `id` renders beside its host: the container of the stream `name`, or
  the template of the slot `name`. Ids that start with `gz:` are Gizzard's, so it is never the id of another island.
  """
  @spec part_id(String.t(), atom | String.t()) :: String.t()
  def part_id(id, name), do: "gz:#{id}:#{name}"

  @doc """
  The selector of the element that LiveView teleports the slot `name` into, for the host whose DOM id is `id`.

  LiveView moves a slot's node to its target on every patch, and throws when there is no target, which stops the
  patch for the whole page. So the target is always there and never moves the node. It is:

    1. the node's parent, wherever the component has placed it;
    2. before there is a node, the host;
    3. `body`, while the host is not in the document. An island that first appears inside a locked form is in a
       hidden copy of the form until the acknowledgement.

  `querySelector` takes the first match in the document, so only one of the three may match.
  """
  @spec portal_target(String.t(), atom) :: String.t()
  def portal_target(id, name) do
    host = by_id(id)
    # The id that `<.portal>` gives the node that it teleports.
    node = by_id("_lv_portal_wrap_#{part_id(id, name)}")

    ":has(>#{node}),html:not(:has(#{node})) #{host},body:not(:has(#{node},#{host}))"
  end

  defp by_id(id), do: "[id='" <> String.replace(id, ["\\", "'"], &("\\" <> &1)) <> "']"

  @doc "Encodes one prop of the island whose host has the DOM id `id`."
  @spec encode!(t, String.t(), atom, term) :: String.t()
  def encode!(%__MODULE__{} = island, id, name, value) do
    prop = Enum.find(island.props, &(&1.name == name))
    named(island, id, prop.line, fn -> encode_prop(value, prop, id, name) end)
  end

  # A form's controls join the companion form by its DOM id, which only the host's id gives.
  defp encode_prop(value, %{type: {:form, _} = type}, id, name) do
    value
    |> Wire.to_plain!(type, [name])
    |> Map.put("ref", form_id(id))
    |> JSON.encode!()
  end

  defp encode_prop(value, prop, _id, name), do: Wire.encode!(value, prop.type, [name])

  @doc """
  The DOM id of the `<form>` that is rendered beside the island whose host has the DOM id `id`, for its `:form`
  and `:upload` props. No prop or slot name starts with `_`, so it is never the id of a part of an island.
  """
  @spec form_id(String.t()) :: String.t()
  def form_id(id), do: part_id(id, "_form")

  @doc "Whether the island has a form or an upload prop, and so a `<form>` beside it."
  @spec form?(t) :: boolean
  def form?(%__MODULE__{props: props}), do: Enum.any?(props, &joins_form?(&1.type))

  defp joins_form?({:form, _shape}), do: true
  defp joins_form?(type), do: type == :upload

  @doc """
  The upload of the prop `name`, for its `live_file_input`. Anything else raises `Gizzard.EncodeError`.
  """
  @spec upload!(t, String.t(), atom, term) :: Phoenix.LiveView.UploadConfig.t()
  def upload!(%__MODULE__{}, _id, _name, value)
      when is_struct(value, Phoenix.LiveView.UploadConfig),
      do: value

  def upload!(%__MODULE__{} = island, id, name, value) do
    prop = Enum.find(island.props, &(&1.name == name))
    named(island, id, prop.line, fn -> Wire.to_plain!(value, :upload, [name]) end)
  end

  @doc """
  What the stream holder of the prop `name` enumerates: the stream itself, or no rows for `nil` and `[]`.
  Anything else raises `Gizzard.EncodeError`, since its rows would be left out without a word.
  """
  @spec stream!(t, String.t(), atom, term) :: Phoenix.LiveView.LiveStream.t() | []
  def stream!(%__MODULE__{}, _id, _name, value)
      when is_struct(value, Phoenix.LiveView.LiveStream),
      do: value

  def stream!(%__MODULE__{}, _id, _name, value) when value in [nil, []], do: []

  def stream!(%__MODULE__{} = island, id, name, value) do
    prop = Enum.find(island.props, &(&1.name == name))

    named(island, id, prop.line, fn ->
      raise EncodeError,
        at: [name],
        expected: "a stream",
        got: Wire.describe(value),
        hint: "Fill it with stream/4 and pass #{name}={@streams.#{name}}."
    end)
  end

  @doc """
  Encodes one row of the stream prop `name`. A row is stricter than a prop: a key that its shape does not name,
  or a struct where a shape is declared, raises.
  """
  @spec encode_row!(t, String.t(), atom, term) :: String.t()
  def encode_row!(%__MODULE__{} = island, id, name, row) do
    %{type: {:stream, type}, line: line} = Enum.find(island.props, &(&1.name == name))

    named(island, id, line, fn ->
      try do
        Events.strict!(row, type, [name])
        Wire.encode!(row, type, [name])
      rescue
        error in EncodeError -> reraise %{error | row: true}, __STACKTRACE__
      end
    end)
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
  name, TypeScript type and list key of each prop, its slots, and the names and TypeScript types of its events,
  their replies and its pushes. A change of an Ecto schema or an Ash resource that changes a type changes it.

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
    slots = island.slots |> Enum.map(&{&1.name, &1.required}) |> Enum.sort()
    # An island without slots keeps the digest it had.
    contract =
      if slots == [],
        do: {name, file, props, events, pushes},
        else: {name, file, props, events, pushes, slots}

    # phash2 gives the same hash on every machine and Erlang version.
    contract |> :erlang.phash2(4_294_967_296) |> Integer.to_string(16)
  end
end
