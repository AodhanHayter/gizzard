defmodule Gizzard.Template do
  @moduledoc false
  # The function body of an island's component. Each prop and event gets its own interpolation, so that LiveView
  # resends only the attributes that changed.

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

  defp later({:stream, _}), do: {"streams", 4}
  defp later({:form, _}), do: {"forms", 6}
  defp later(:upload), do: {"uploads", 6}

  defp later({wrapper, type}) when wrapper in [:list, :map, :nullable, :page, :async],
    do: later(type)

  defp later(shape) when is_non_struct_map(shape),
    do: Enum.find_value(Map.values(shape), &later/1)

  defp later(_type), do: nil

  defp host(island) do
    data = "__gizzard__(#{inspect(island.name)})"

    props =
      Enum.map_join(island.props, fn %{name: name} = prop ->
        "  data-#{kind(prop)}-#{name}={Gizzard.Island.encode!(#{data}, @id, #{inspect(name)}, assigns[#{inspect(name)}])}\n"
      end)

    events =
      Enum.map_join(island.events, fn %{name: name} ->
        "  data-e-#{name}={Gizzard.Island.event!(#{data}, @id, #{inspect(name)}, assigns[:on_#{name}])}\n"
      end)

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
    #{props}#{events}>
      <div data-root></div>
    </solid-island>
    """
  end

  # A JS command becomes a function in the browser; every other prop is data.
  defp kind(%{type: Phoenix.LiveView.JS}), do: "j"
  defp kind(%{type: {:nullable, Phoenix.LiveView.JS}}), do: "j"
  defp kind(_prop), do: "p"
end
