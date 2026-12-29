defmodule Gizzard.Application do
  @moduledoc false
  # Starts the process of the server rendering adapter that `config :gizzard, :ssr` names. Whatever becomes of it,
  # this application starts and runs on, because in a release the VM ends with it.

  use Application

  alias Gizzard.SSR.Keeper

  @doc "A secret of this VM's own, for what no other machine reads."
  @spec secret :: binary
  def secret, do: :persistent_term.get(__MODULE__)

  @impl Application
  def start(_type, _args) do
    :persistent_term.put(__MODULE__, :crypto.strong_rand_bytes(32))

    children =
      case Application.get_env(:gizzard, :ssr) do
        {adapter, opts} when is_atom(adapter) and is_list(opts) -> child(adapter, opts)
        adapter when is_atom(adapter) -> child(adapter, [])
        # The plug logs it.
        _ -> []
      end

    Supervisor.start_link(children, strategy: :one_for_one, name: Gizzard.Supervisor)
  end

  defp child(nil, _opts), do: []
  defp child(adapter, opts), do: Keeper.children(adapter, opts)
end
