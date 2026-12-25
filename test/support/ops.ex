defmodule Gizzard.TestApp.Ops do
  @moduledoc false
  # Operations that a test sends to one page from outside it, with `POST /ops/<topic>`. An event from the page
  # itself would not do: LiveView takes the reply to a later event as the acknowledgement of an earlier one, so it
  # would unlock a locked form.

  @behaviour Plug

  @doc "Subscribes the calling LiveView, and returns its topic: the one that it was given, or one of its own."
  def subscribe(topic) do
    topic = topic || Integer.to_string(System.unique_integer([:positive]))
    :ok = Phoenix.PubSub.subscribe(Gizzard.TestApp.PubSub, "ops:" <> topic)
    topic
  end

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts) do
    {:ok, body, conn} = Plug.Conn.read_body(conn)

    :ok =
      Phoenix.PubSub.broadcast(
        Gizzard.TestApp.PubSub,
        "ops:" <> conn.path_params["topic"],
        {:ops, JSON.decode!(body)}
      )

    Plug.Conn.send_resp(conn, 204, "")
  end
end
