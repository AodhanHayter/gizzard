defmodule UiKit.Application do
  @moduledoc false
  use Application

  @impl true
  def start(_type, _args) do
    children = [{Phoenix.PubSub, name: UiKit.PubSub}, UiKitWeb.Endpoint]
    Supervisor.start_link(children, strategy: :one_for_one, name: UiKit.Supervisor)
  end

  @impl true
  def config_change(changed, _new, removed), do: UiKitWeb.Endpoint.config_change(changed, removed)
end
