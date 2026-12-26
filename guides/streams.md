# Streams

Declare a list that the server does not keep as `{:stream, t}`, and pass `@streams.name`:

<!-- code: examples/demo/lib/demo_web/islands.ex#feed -->
```elixir
@doc "The activity feed. Renders assets/solid/Feed.tsx."
attr :activity, {:stream, %{id: :string, text: :string}}, required: true
solid :feed
```
<!-- /code -->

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

The component gets the rows as a list, in LiveView's order, each with its DOM id in `__dom_id`:

<!-- code: examples/demo/assets/solid/Feed.tsx#component -->
```tsx
import { For } from "solid-js";

import type { FeedProps } from "./gizzard.gen";

export default function Feed(props: FeedProps) {
  // The rows of the stream, in LiveView's order. Each has its DOM id in `__dom_id`.
  return (
    <ul>
      <For each={props.activity}>{(line) => <li>{line.text}</li>}</For>
    </ul>
  );
}
```
<!-- /code -->

The rows are rendered into a hidden `phx-update="stream"` container beside the island, so `stream/4`,
`stream_insert/4` with `at:`, `limit:` and `update_only:`, `stream_delete/3` and `reset:` do what they do for any
stream. The island mirrors the container.

## Rules

- A row is stricter than a prop: a key that the shape does not name, or a struct where you declared a shape,
  raises `Gizzard.EncodeError`. Declare `{MyApp.Activity, [:id, :text]}` to send fields of a struct.
- A stream that you leave out is an empty list, never `null`.
- **One stream feeds one island**, because the DOM ids of its rows are unique on the page.
- Keep a stream that feeds an island to a few thousand rows. A change to any row costs time in proportion to the
  number of rows: with 10,000 rows one insert took 13 ms in Chromium, against 3 ms for a native stream.
- A server-rendered page sends the rows twice, as JSON for the browser and as HTML.

## A stream inside a locked form

**Keep an island with a stream out of a `phx-change` form.** LiveView 1.2 has a defect: while a form is waiting for
the server, an insert at the start or at an index, an insert with a limit, or an insert followed by a delete or a
reset leaves a stream inside it wrong for good. A native stream is wrong in the same way, and the island mirrors it.
[phoenix_live_view#4558](https://github.com/phoenixframework/phoenix_live_view/pull/4558) fixes it for LiveView
1.3.

If the island has to be inside such a form, render the whole call through `<.portal>` with a `target` that is
inside your LiveView and outside the form. It is then right in every case.

## Islands in a native stream

The slots, streams and forms of an island are rendered beside it, not inside. So when such an island is a row of a
native stream, put one element around it and give that element the row's DOM id. Without it, LiveView counts and
removes the parts of a row one by one, and with `limit: -3` one insert removes the islands themselves. The browser
logs `GZ417`. DOM ids that start with `gz:` are Gizzard's own.
