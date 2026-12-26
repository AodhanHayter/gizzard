# Streams in islands

Declare `{:stream, shape}` and pass `@streams.name`. The island gets a list in LiveView's order, each row with its
DOM id in `__dom_id`.

<!-- code: examples/demo/lib/demo_web/live/feed_live.ex#live -->
```elixir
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
```
<!-- /code -->

- One stream feeds one island.
- A row sends only the fields of its shape, and an extra key raises.
- Keep it to a few thousand rows.
- **Keep the island out of a `phx-change` form**: LiveView 1.2 puts rows in the wrong place while the form is locked.
  If it must be inside, render the call through a `<.portal>` to a target outside the form.
- As a row of a native stream, wrap an island that has a slot, a stream or a form in one element with the row's DOM
  id.
