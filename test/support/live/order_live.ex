defmodule Gizzard.TestApp.OrderLive do
  @moduledoc false
  # An island, and a hook that does what an island's would, to record the order in which a reply, a server push
  # and the new props arrive. `?lock=` puts both inside an element that LiveView locks: a form for `change` and
  # `submit`, for `click` an element that a button beside them names with `loading:`, and for `own-click` and
  # `disable-with` an element with a `phx-click` of its own, which a click in the island sends too. The event is
  # slow, so that a test can lock the element while it is unanswered, and the locking event is slower, so that the
  # element is still locked when the reply arrives.
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  alias Phoenix.LiveView.JS

  def mount(params, _session, socket),
    do: {:ok, assign(socket, lock: params["lock"], count: 0, native: "")}

  # `?lock=patch` does nothing by itself: a test follows the link.
  def handle_params(_params, _uri, socket), do: {:noreply, socket}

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

  # A `phx-click`, which has no field.
  def handle_event("change", _params, socket) do
    Process.sleep(500)
    {:noreply, socket}
  end

  defp bump(socket) do
    Process.sleep(300)
    update(socket, :count, &(&1 + 1))
  end

  def render(assigns) do
    ~H"""
    <.link id="patch" patch="/order?tab=two">patch</.link>
    <.dynamic_tag
      tag_name={if @lock in ["change", "submit"], do: "form", else: "div"}
      id="around"
      phx-change={@lock == "change" && "change"}
      phx-submit={@lock == "submit" && "change"}
      phx-click={@lock in ["own-click", "disable-with"] && "change"}
      phx-disable-with={@lock == "disable-with" && "saving"}
    >
      <input id="native" name="native" value={@native} autocomplete="off" />
      <button :if={@lock == "submit"} id="lock" phx-disable-with="saving">save</button>
      <button
        :if={@lock == "click"}
        id="lock"
        phx-click={JS.push("change", loading: "#around")}
        phx-disable-with="saving"
      >
        save
      </button>
      <div id="measure" phx-hook="Measure" phx-update="ignore">
        <button type="button">measure</button>
      </div>
      <.order count={@count} on_bump="bump" />
    </.dynamic_tag>
    """
  end
end
