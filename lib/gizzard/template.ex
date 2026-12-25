defmodule Gizzard.Template do
  @moduledoc false
  # The function body of an island's component. Each prop and event gets its own interpolation, so that LiveView
  # resends only the attributes that changed. A stream is rendered as a stream container before the host, so that
  # its rows are in the page when the host's element is connected.

  alias Gizzard.Island

  @spec body(Island.t()) :: Macro.t()
  def body(%Island{} = island) do
    case Enum.find_value(island.props, &later_prop/1) do
      nil ->
        quote do: Phoenix.Component.sigil_H(unquote({:<<>>, [], [host(island)]}), [])

      {prop, type, what, phase} ->
        quote do
          Gizzard.Template.__later__(var!(assigns), unquote(Macro.escape(island)), %{
            prop: unquote(prop),
            type: unquote(Macro.escape(type)),
            what: unquote(what),
            phase: unquote(phase)
          })
        end
    end
  end

  @doc false
  @spec __later__(map, Island.t(), map) :: no_return
  def __later__(_assigns, island, %{prop: prop, type: type, what: what, phase: phase}) do
    raise CompileError,
      file: island.file,
      line: island.line,
      description:
        "gizzard GZ107: <.#{island.name}> cannot be rendered yet. attr #{inspect(prop)} has type " <>
          "#{inspect(type)}, and #{what} arrive in phase #{phase} of Gizzard. Remove the attr until then."
  end

  defp later_prop(prop) do
    with {what, phase} <- later(prop.type), do: {prop.name, prop.type, what, phase}
  end

  defp later({:form, _}), do: {"forms", 6}
  defp later(:upload), do: {"uploads", 6}

  defp later({wrapper, type}) when wrapper in [:list, :map, :nullable, :page, :async],
    do: later(type)

  defp later(shape) when is_non_struct_map(shape),
    do: Enum.find_value(Map.values(shape), &later/1)

  defp later(_type), do: nil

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
