defmodule Gizzard.TestApp.LinksLive do
  @moduledoc false
  # `?links=` holds a JSON list of `[kind, to]`. An island renders each with `Link`, and `#theirs` says what
  # LiveView's own `<.link>` makes of the same value: its `href`, or nothing where it raises.
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  def mount(params, _session, socket) do
    links =
      for {[kind, to], index} <- params["links"] |> JSON.decode!() |> Enum.with_index(),
          do: %{id: "link-#{index}", kind: kind, to: to}

    {:ok, assign(socket, links: links)}
  end

  # Gives the first link another destination.
  def handle_event("change", %{"to" => to}, socket),
    do: {:noreply, update(socket, :links, fn [first | rest] -> [%{first | to: to} | rest] end)}

  def render(assigns) do
    ~H"""
    <button id="spoil" phx-click="change" phx-value-to="javascript:window.ran=true">spoil</button>
    <button id="mend" phx-click="change" phx-value-to="/nav/other">mend</button>
    <ul id="theirs">
      <li :for={link <- @links} data-href={accepted(link)}></li>
    </ul>
    <.links links={@links} />
    """
  end

  defp accepted(%{kind: kind, to: to}) do
    kind = String.to_existing_atom(kind)

    Phoenix.Component.link(%{
      kind => to,
      __changed__: nil,
      replace: false,
      method: "get",
      rest: %{},
      inner_block: []
    })

    to
  rescue
    ArgumentError -> nil
  end
end
