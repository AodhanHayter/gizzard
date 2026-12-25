defmodule Gizzard.Application do
  @moduledoc false
  # Starts the process of the server rendering adapter that `config :gizzard, :ssr` names. Whatever becomes of it,
  # this application starts and runs on, because in a release the VM ends with it.

  use Application

  alias Gizzard.SSR.Keeper

  @impl Application
  def start(_type, _args) do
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
