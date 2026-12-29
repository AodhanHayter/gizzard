defmodule Gizzard.TestApp.TodosLive do
  @moduledoc false
  # A list whose island writes optimistically. The server is slow, so that the optimistic state can be seen. It
  # refuses to add a todo titled "reject" and to remove the one with the id "keep". With `?form=1` the island is
  # inside a `<form phx-change>` whose change takes longer than the events, so that the island is locked when
  # their replies arrive. As a nested LiveView it takes the same options from its session.
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  def mount(:not_mounted_at_router, session, socket), do: mount(session, session, socket)

  def mount(params, _session, socket) do
    todos = [%{id: "milk", title: "Milk"}, %{id: "keep", title: "Rent"}]
    {:ok, assign(socket, todos: todos, form: params["form"] == "1", native: "")}
  end

  def handle_event("add_todo", %{"id" => id, "title" => title}, socket) do
    Process.sleep(300)

    if title == "reject",
      do: {:noreply, socket},
      else: {:noreply, update(socket, :todos, &(&1 ++ [%{id: id, title: title}]))}
  end

  def handle_event("remove_todo", %{"id" => id}, socket) do
    Process.sleep(300)

    if id == "keep",
      do: {:noreply, socket},
      else: {:noreply, update(socket, :todos, fn todos -> Enum.reject(todos, &(&1.id == id)) end)}
  end

  def handle_event("change", %{"native" => native}, socket) do
    Process.sleep(500)
    {:noreply, assign(socket, native: native)}
  end

  def render(assigns) do
    ~H"""
    <p id="server">{Enum.map_join(@todos, ",", & &1.title)}</p>
    <.dynamic_tag
      tag_name={if @form, do: "form", else: "div"}
      id="around"
      phx-change={@form && "change"}
    >
      <input id="native" name="native" value={@native} autocomplete="off" />
      <.todos todos={@todos} on_add="add_todo" on_remove="remove_todo" />
    </.dynamic_tag>
    """
  end
end
