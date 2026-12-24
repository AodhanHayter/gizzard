defmodule Gizzard.Island do
  @moduledoc """
  The declaration of one island: its name and its props with their types.

  A host component renders from it. It is written by hand for now; the planned macros will produce the same
  struct.

  The host must write one `data-p-<prop>` attribute per prop, each as its own interpolation, so that LiveView
  resends only the props that changed:

      <solid-island
        id={@id}
        phx-hook="Gizzard"
        phx-update="ignore"
        data-name="counter"
        data-schema={Gizzard.Island.schema(counter())}
        data-p-count={Gizzard.Island.encode!(counter(), @id, :count, @count)}
      >
        <div data-root></div>
      </solid-island>
  """

  alias Gizzard.EncodeError
  alias Gizzard.Island.Prop
  alias Gizzard.Wire

  @enforce_keys [:name]
  defstruct [:name, :file, props: []]

  @type t :: %__MODULE__{name: atom, file: String.t() | nil, props: [Prop.t()]}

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
  A digest of what the server and the browser bundle must agree on: the name of the island, and the name,
  type and list key of each prop.

  The host carries it in `data-schema` and the browser's registry carries the one it was built with. An island
  whose digests differ does not start.
  """
  @spec schema(t) :: String.t()
  def schema(%__MODULE__{name: name, props: props}) do
    contract = {name, props |> Enum.map(&{&1.name, &1.type, &1.key}) |> Enum.sort()}

    # phash2 gives the same hash on every machine and Erlang version.
    contract |> :erlang.phash2(4_294_967_296) |> Integer.to_string(16)
  end

  defp declared_at(%{file: nil}, _prop), do: nil
  defp declared_at(%{file: file}, %{line: nil}), do: Path.relative_to_cwd(file)
  defp declared_at(%{file: file}, %{line: line}), do: "#{Path.relative_to_cwd(file)}:#{line}"
end
