defmodule Gizzard.Template do
  @moduledoc false
  # The function body of an island's component. Each prop and event gets its own interpolation, so that LiveView
  # resends only the attributes that changed. A stream is rendered as a stream container before the host, so that
  # its rows are in the page when the host's element is connected. An island with a form or an upload gets a
  # `<form>` of LiveView's own before it, which the component's controls join by their `form` attribute. Beside it
  # and not around it: an island inside a locked form shows nothing new until the reply.

  alias Gizzard.Island

  @spec body(Island.t()) :: Macro.t()
  def body(%Island{} = island),
    do: quote(do: Phoenix.Component.sigil_H(unquote({:<<>>, [], [host(island)]}), []))

  defp host(island) do
    data = "__gizzard__(#{inspect(island.name)})"

    {streams, props} = Enum.split_with(island.props, &match?({:stream, _}, &1.type))

    holders = Enum.map_join(streams, &holder(&1.name, data))

    rows =
      Enum.map_join(streams, fn %{name: name} ->
        "  data-r-#{name}={#{part_id(name)}}\n"
      end)

    props =
      Enum.map_join(props, fn %{name: name} = prop ->
        "  data-#{kind(prop)}-#{name}={Gizzard.Island.encode!(#{data}, @id, #{inspect(name)}, assigns[#{inspect(name)}])}\n"
      end)

    events =
      Enum.map_join(island.events, fn %{name: name} ->
        "  data-e-#{name}={Gizzard.Island.event!(#{data}, @id, #{inspect(name)}, assigns[:on_#{name}])}\n"
      end)

    slots =
      Enum.map_join(island.slots, fn %{name: name} ->
        "  data-s-#{name}={@#{name} != []}\n"
      end)

    portals = Enum.map_join(island.slots, &portal(&1.name))

    form(island, data) <>
      holders <>
      """
      <solid-island
        id={@id}
        class={@class}
        data-class={@class}
        phx-hook="Gizzard"
        phx-update="ignore"
        phx-target={assigns[:"phx-target"]}
        data-target={assigns[:"phx-target"]}
        data-name="#{island.name}"
        data-schema={Gizzard.Island.schema(#{data})}
        data-ssr={!@ssr && "false"}
      #{props}#{rows}#{slots}#{events}>
        <div data-root></div>
      </solid-island>
      """ <> portals
  end

  # LiveView keeps what a user would otherwise have to rebuild: `_target`, `_unused_`, debouncing, locking a
  # submit, recovery after a reconnect and uploads. The hidden inputs of nested forms are not here: the form is
  # locked while a change is unanswered, and they would fall behind the controls beside it.
  defp form(island, data) do
    if Island.form?(island) do
      inputs =
        for %{type: :upload, name: name} <- island.props, into: "" do
          upload =
            "Gizzard.Island.upload!(#{data}, @id, #{inspect(name)}, assigns[#{inspect(name)}])"

          "  <.live_file_input upload={#{upload}} />\n"
        end

      """
      <form
        id={Gizzard.Island.form_id(@id)}
        phx-change={assigns[:"phx-change"]}
        phx-submit={assigns[:"phx-submit"]}
        phx-target={assigns[:"phx-target"]}
        hidden
      >
      #{inputs}</form>
      """
    else
      ""
    end
  end

  defp portal(name) do
    "<.portal :if={@#{name} != []} id={#{part_id(name)}} target={Gizzard.Island.portal_target(@id, #{inspect(name)})}>" <>
      "{render_slot(@#{name})}</.portal>\n"
  end

  # One inert element per row. LiveView applies each stream operation to them as to any stream container.
  defp holder(name, data) do
    stream = "Gizzard.Island.stream!(#{data}, @id, #{inspect(name)}, assigns[#{inspect(name)}])"
    row = "Gizzard.Island.encode_row!(#{data}, @id, #{inspect(name)}, row)"

    ~s(<div id={#{part_id(name)}} data-rows="#{name}" phx-update="stream" phx-hook="GizzardRows" hidden>) <>
      "<i :for={{dom_id, row} <- #{stream}} id={dom_id} data-row={#{row}}></i></div>\n"
  end

  defp part_id(name), do: "Gizzard.Island.part_id(@id, #{inspect(name)})"

  # A JS command becomes a function in the browser; every other prop is data.
  defp kind(%{type: Phoenix.LiveView.JS}), do: "j"
  defp kind(%{type: {:nullable, Phoenix.LiveView.JS}}), do: "j"
  defp kind(_prop), do: "p"
end
