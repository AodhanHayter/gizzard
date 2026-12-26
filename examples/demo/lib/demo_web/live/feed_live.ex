# region: live
defmodule DemoWeb.FeedLive do
  @moduledoc "A LiveView stream that an island shows."
  use DemoWeb, :live_view

  def mount(_params, _session, socket),
    do: {:ok, stream(socket, :activity, [%{id: "start", text: "Opened the feed"}])}

  def handle_event("say", %{"text" => text}, socket) when is_binary(text) and text != "" do
    line = %{id: Integer.to_string(System.unique_integer([:positive])), text: text}
    {:noreply, stream_insert(socket, :activity, line, at: 0, limit: 20)}
  end

  def handle_event("say", _params, socket), do: {:noreply, socket}

  def render(assigns) do
    ~H"""
    <.nav_bar current="feed" />
    <main class="p-4">
      <form id="say" phx-submit="say">
        <input name="text" aria-label="Line" class="input" autocomplete="off" />
        <button class="btn">Say</button>
      </form>
      <.feed activity={@streams.activity} />
    </main>
    """
  end
end

# endregion
