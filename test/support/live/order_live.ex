defmodule Gizzard.TestApp.OrderLive do
  @moduledoc false
  # An island, and a hook that does what an island's would, inside a `<form phx-change>` when `?form=1`, to
  # record the order in which a reply, a server push and the new props arrive. The event is slow, so that a test
  # can type in the form while it is unanswered, and the form's change is slower, so that the form is still
  # locked when the reply arrives.
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  def mount(params, _session, socket),
    do: {:ok, assign(socket, form: params["form"] == "1", count: 0, native: "")}

  # What the island sends.
  def handle_event("bump", _params, socket) do
    socket = bump(socket)
    %{count: count} = socket.assigns

    socket
    |> push_order("order", :bumped, %{count: count})
    |> reply_order(:bump, %{count: count})
  end

  # What the hook beside it sends, with LiveView's API alone.
  def handle_event("measure", _params, socket) do
    socket = bump(socket)
    %{count: count} = socket.assigns
    {:reply, %{count: count}, push_event(socket, "measured", %{count: count})}
  end

  def handle_event("change", %{"native" => native}, socket) do
    Process.sleep(500)
    {:noreply, assign(socket, native: native)}
  end

  defp bump(socket) do
    Process.sleep(300)
    update(socket, :count, &(&1 + 1))
  end

  def render(assigns) do
    ~H"""
    <.dynamic_tag
      tag_name={if @form, do: "form", else: "div"}
      id="around"
      phx-change={@form && "change"}
    >
      <input id="native" name="native" value={@native} autocomplete="off" />
      <div id="measure" phx-hook="Measure" phx-update="ignore">
        <button type="button">measure</button>
      </div>
      <.order count={@count} on_bump="bump" />
    </.dynamic_tag>
    """
  end
end
