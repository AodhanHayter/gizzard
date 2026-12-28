defmodule Demo.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  alias Demo.Board
  alias Demo.Tickets.{BoxOffice, Crowd}

  @impl true
  def start(_type, _args) do
    children = [
      DemoWeb.Telemetry,
      {DNSCluster, query: Application.get_env(:demo, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Demo.PubSub},
      {BoxOffice, sold: Crowd.sold_before()},
      Board,
      Demo.Beam,
      Demo.Beam.Load,
      # Start to serve requests, typically the last entry
      DemoWeb.Endpoint
    ]

    # The tests need the seats to stay as they are.
    children =
      if Application.get_env(:demo, :crowd, true),
        do: children ++ [Crowd, Board.Team],
        else: children

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Demo.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    DemoWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
