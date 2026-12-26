defmodule DemoWeb.HomeLive do
  @moduledoc "The first page: what the others show."
  use DemoWeb, :live_view

  @pages [
    {"/shop", "Shop", "props, events with an optimistic update, replies and a push"},
    {"/feed", "Feed", "a LiveView stream"},
    {"/panel", "Panel", "HEEx slots inside an island"},
    {"/signup", "Signup", "a form with an Ecto changeset, and an upload"},
    {"/rsvp", "RSVP", "the same island with an AshPhoenix form"},
    {"/gizzard", "Hello", "the island that the installer writes"}
  ]

  def mount(_params, _session, socket), do: {:ok, assign(socket, pages: @pages)}

  def render(assigns) do
    ~H"""
    <.nav_bar current="home" />
    <main class="p-4">
      <h1 class="text-xl">Gizzard by example</h1>
      <ul>
        <li :for={{path, name, shows} <- @pages}>
          <.link navigate={path} class="link">{name}</.link>: {shows}
        </li>
      </ul>
    </main>
    """
  end
end
