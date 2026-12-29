defmodule Gizzard.TestApp.ControlsLive do
  @moduledoc false
  # Islands that are each one field of a form that HEEx renders. `#server` has what the last change and the last
  # submit carried, and the process, which a rejoin replaces.
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  @first %{"note" => "", "color" => "red", "tags" => ["a"]}

  def mount(_params, _session, socket),
    do: {:ok, assign(socket, form: to_form(@first, as: "o"), changed: nil, saved: nil)}

  def handle_event("change", %{"o" => params} = all, socket) do
    changed = %{target: all["_target"], params: params}
    {:noreply, assign(socket, form: to_form(params, as: "o"), changed: changed)}
  end

  def handle_event("save", %{"o" => params}, socket),
    do: {:noreply, assign(socket, form: to_form(@first, as: "o"), saved: params)}

  def handle_event("force", _params, socket) do
    params = %{"note" => "", "color" => "blue", "tags" => ["b", "c"]}
    {:noreply, assign(socket, form: to_form(params, as: "o"))}
  end

  def render(assigns) do
    ~H"""
    <button id="force" type="button" phx-click="force">force</button>
    <pre id="server">{JSON.encode!(%{changed: @changed, saved: @saved, pid: inspect(self())})}</pre>
    <.form for={@form} id="order" phx-change="change" phx-submit="save">
      <input id="note" name={@form[:note].name} value={@form[:note].value} />
      <%!-- region: picker --%>
      <.picker
        name={@form[:color].name}
        value={@form[:color].value}
        label="Color"
        options={~w(red green blue)}
      />
      <%!-- endregion --%>
      <.tag_picker
        name={@form[:tags].name}
        value={Enum.reject(@form[:tags].value, &(&1 == ""))}
        options={~w(a b c)}
      />
      <button id="undo" type="reset">undo</button>
      <button id="save">save</button>
    </.form>
    <form id="another"><button id="undo-another" type="reset">undo another</button></form>
    """
  end
end
