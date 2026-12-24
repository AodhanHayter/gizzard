defmodule Gizzard.TestApp.RowsLive do
  @moduledoc false
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  def mount(_params, _session, socket), do: {:ok, assign(socket, items: rows())}

  def rows, do: for(n <- 1..3, do: %{id: "r#{n}", name: "item #{n}", qty: n, tags: []})

  def handle_event("rename", _params, socket) do
    [first, second, third] = socket.assigns.items
    {:noreply, assign(socket, items: [first, %{second | name: "renamed"}, third])}
  end

  def handle_event("reverse", _params, socket),
    do: {:noreply, update(socket, :items, &Enum.reverse/1)}

  def render(assigns) do
    ~H"""
    <button id="rename" phx-click="rename">rename</button>
    <button id="reverse" phx-click="reverse">reverse</button>
    <.rows items={@items} />
    <.coded_rows items={coded(@items)} />
    """
  end

  defp coded(items), do: Enum.map(items, &Map.put(&1, :code, &1.id))
end

defmodule Gizzard.TestApp.IsolationLive do
  @moduledoc false
  # Islands that fail come first, so that LiveView updates them before the good one.
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  def mount(_params, _session, socket), do: {:ok, assign(socket, count: 0)}

  def handle_event("inc", _params, socket), do: {:noreply, update(socket, :count, &(&1 + 1))}

  def render(assigns) do
    ~H"""
    <button id="inc" phx-click="inc">inc</button>
    <.boom_render id="boom-now" count={@count} fail_at={0} />
    <.boom_render id="boom-later" count={@count} fail_at={1} />
    <.boom_effect count={@count} />
    <.counter id="good" label="good" count={@count} />
    """
  end
end

defmodule Gizzard.TestApp.ToggleLive do
  @moduledoc false
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  def mount(_params, _session, socket), do: {:ok, assign(socket, count: 1, show: true)}

  def handle_event("inc", _params, socket), do: {:noreply, update(socket, :count, &(&1 + 1))}
  def handle_event("toggle", _params, socket), do: {:noreply, update(socket, :show, &(not &1))}

  def render(assigns) do
    ~H"""
    <button id="inc" phx-click="inc">inc</button>
    <button id="toggle" phx-click="toggle">toggle</button>
    <.counter id="stays" label="stays" count={@count} />
    <.counter :if={@show} id="late" label="late" count={@count} />
    """
  end
end

defmodule Gizzard.TestApp.SsrLive do
  @moduledoc false
  # Served through the test SSR plug. The dead and the connected render differ, so that the join has to carry an
  # update. The island that waits for data comes before the ordinary ones, which is the order that once made
  # their rows appear twice.
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  alias Gizzard.TestApp.RowsLive

  def mount(_params, _session, socket) do
    count = if connected?(socket), do: 2, else: 1
    {:ok, assign(socket, count: count, items: RowsLive.rows())}
  end

  def handle_event("inc", _params, socket), do: {:noreply, update(socket, :count, &(&1 + 1))}

  def render(assigns) do
    ~H"""
    <button id="inc" phx-click="inc">inc</button>
    <.slow label="slow" />
    <.rows items={@items} />
    <.counter label="ssr" count={@count} />
    """
  end
end

defmodule Gizzard.TestApp.StaleLive do
  @moduledoc false
  # Two counters. The browser test gives the first another digest, as a server built from newer declarations
  # than the browser bundle would.
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  def mount(_params, _session, socket), do: {:ok, assign(socket, count: 1)}

  def handle_event("inc", _params, socket), do: {:noreply, update(socket, :count, &(&1 + 1))}

  def render(assigns) do
    ~H"""
    <button id="inc" phx-click="inc">inc</button>
    <.counter id="stale" label="stale" count={@count} />
    <.counter id="fresh" label="fresh" count={@count} />
    """
  end
end
