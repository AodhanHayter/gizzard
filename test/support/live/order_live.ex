defmodule Gizzard.TestApp.OrderLive do
  @moduledoc false
  # An island beside a button that pushes an event, inside a `<form phx-change>` when `?form=1`, to record the
  # order in which the reply, a server push and the new props arrive. The event is slow, so that a test can type
  # in the form while it is unanswered, and the form's change is slower, so that the form is still locked when
  # the reply arrives.
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  def mount(params, _session, socket),
    do: {:ok, assign(socket, form: params["form"] == "1", count: 0, native: "")}

  def handle_event("bump", _params, socket) do
    Process.sleep(300)
    count = socket.assigns.count + 1

    socket
    |> assign(count: count)
    |> push_event("bumped", %{count: count})
    |> push_order("order", :bumped, %{count: count})
    |> reply_order(:bump, %{count: count})
  end

  def handle_event("change", %{"native" => native}, socket) do
    Process.sleep(500)
    {:noreply, assign(socket, native: native)}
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
        <button type="button">bump</button>
      </div>
      <.order count={@count} on_bump="bump" />
    </.dynamic_tag>
    """
  end
end
