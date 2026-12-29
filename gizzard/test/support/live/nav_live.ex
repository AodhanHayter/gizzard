defmodule Gizzard.TestApp.NavLive do
  @moduledoc false
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  def mount(_params, _session, socket), do: {:ok, socket}

  def handle_params(params, _uri, socket),
    do: {:noreply, assign(socket, tab: params["tab"] || "one")}

  def render(assigns) do
    ~H"""
    <h1 id="page">nav</h1>
    <.nav_bar tab={@tab} />
    <.counter id="nav-counter" label="nav" count={1} />
    """
  end
end

defmodule Gizzard.TestApp.NavOtherLive do
  @moduledoc false
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  def mount(_params, _session, socket), do: {:ok, socket}

  def render(assigns) do
    ~H"""
    <h1 id="page">other</h1>
    <.counter id="other-counter" label="other" count={2} />
    """
  end
end
