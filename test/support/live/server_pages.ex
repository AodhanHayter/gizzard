defmodule Gizzard.TestApp.LayoutsLive do
  @moduledoc false
  # An island in each place of a server-rendered page: the root layout (which the router gives), the app layout,
  # the LiveView, and a nested LiveView.
  use Phoenix.LiveView, layout: {Gizzard.TestApp.Layouts, :app}

  import Gizzard.TestApp.Islands

  def mount(_params, _session, socket) do
    {:ok, assign(socket, count: if(connected?(socket), do: 2, else: 1))}
  end

  def render(assigns) do
    ~H"""
    <.counter id="in-view" label="view" count={@count} />
    {live_render(@socket, Gizzard.TestApp.ChildLive, id: "child")}
    """
  end
end

defmodule Gizzard.TestApp.ChildLive do
  @moduledoc false
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  def mount(_params, _session, socket) do
    {:ok, assign(socket, count: if(connected?(socket), do: 2, else: 1))}
  end

  def render(assigns) do
    ~H"""
    <.counter id="in-child" label="child" count={@count} />
    """
  end
end

defmodule Gizzard.TestApp.ServerOnlyLive do
  @moduledoc false
  # An island that misbehaves only on the server, beside an ordinary one.
  #
  #   ?fail=throw   it throws
  #   ?fail=event   it waits for the reply to an event
  #   ?fail=data    it reads data that Solid cannot send to the browser
  #   ?fail=forget  it leaves a rejected promise that nobody catches, and renders
  #   ?ms=1000      it takes that long
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  def mount(params, _session, socket) do
    {:ok,
     assign(socket,
       count: if(connected?(socket), do: 2, else: 1),
       fail: params["fail"] || "no",
       ms: String.to_integer(params["ms"] || "0")
     )}
  end

  def render(assigns) do
    ~H"""
    <.server_only id="unruly" count={@count} fail={@fail} ms={@ms} />
    <.counter id="beside" label="beside" count={@count} />
    """
  end
end
