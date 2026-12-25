defmodule Gizzard.TestApp.KeylessLive do
  @moduledoc false
  # A list whose rows have no `id`, which the development build warns of.
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  def mount(_params, _session, socket),
    do: {:ok, assign(socket, items: [%{name: "tea", qty: 1}])}

  def render(assigns) do
    ~H"""
    <.keyless_rows items={@items} />
    """
  end
end

defmodule Gizzard.TestApp.RootedLive do
  @moduledoc false
  # A LiveView whose root layout has an island of its own, outside the LiveView.
  use Phoenix.LiveView

  def mount(_params, _session, socket), do: {:ok, socket}

  def render(assigns) do
    ~H"""
    <p>a LiveView under a root layout with an island</p>
    <.link id="other" navigate="/sticky/other">other page</.link>
    """
  end
end

defmodule Gizzard.TestApp.DeadPage do
  @moduledoc false
  # A page that no LiveView renders, with an island, as a controller's would be.
  @behaviour Plug

  use Phoenix.Component

  import Gizzard.TestApp.Islands

  alias Gizzard.TestApp.Layouts
  alias Phoenix.HTML.Safe
  alias Phoenix.LiveView.JS
  alias Plug.Conn

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(conn, _opts) do
    html = Safe.to_iodata(page(%{__changed__: nil, conn: conn}))

    conn
    |> Conn.put_resp_content_type("text/html")
    |> Conn.send_resp(200, html)
  end

  def page(assigns) do
    ~H"""
    <Layouts.root conn={@conn} inner_content={island(%{__changed__: nil})} />
    """
  end

  defp island(assigns) do
    ~H"""
    <p id="flag">flag</p>
    <.panel id="dead" qty={1} on_set_qty="set_a" toggle={JS.add_class("flagged", to: "#flag")} />
    <.counter id="dead-counter" label="dead" count={1} />
    """
  end
end
