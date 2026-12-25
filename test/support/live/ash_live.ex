defmodule Gizzard.TestApp.AshLive do
  @moduledoc false
  # An island fed from Ash with secrets in every place that must not reach the browser: a private attribute, a
  # field the actor may not see (its real value is in `original_value` on the embedded address), an embedded
  # private attribute and, in the page's `rerun`, the actor.
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  require Ash.Query

  alias Gizzard.TestApp.Person

  @actor %{role: :user, token: "SECRET-actor"}

  def mount(_params, _session, socket) do
    person =
      Ash.create!(
        Person,
        %{
          name: "Ann",
          salary: "SECRET-salary",
          internal_note: "SECRET-private",
          address: %{city: "Oslo", street: "SECRET-street", door_code: "SECRET-door"}
        },
        authorize?: false
      )

    {:ok, read(assign(socket, id: person.id))}
  end

  def handle_event("rename", _params, socket) do
    Person
    |> Ash.get!(socket.assigns.id, authorize?: false)
    |> Ash.update!(%{name: "Bea"}, authorize?: false)

    {:noreply, read(socket)}
  end

  def render(assigns) do
    ~H"""
    <button id="rename" phx-click="rename">rename</button>
    <.person_card person={@person} people={@people} page={@page} />
    """
  end

  defp read(socket) do
    query = Ash.Query.filter(Person, id == ^socket.assigns.id)
    page = Ash.read!(query, actor: @actor, page: [limit: 1, offset: 0])
    people = Ash.read!(query, actor: @actor, load: [:greeting, :note_count])

    assign(socket, person: hd(people), people: people, page: page)
  end
end
