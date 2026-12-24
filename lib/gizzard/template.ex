defmodule Gizzard.Template do
  @moduledoc false
  # The function body of an island's component. Each prop gets its own interpolation, so that LiveView resends
  # only the attributes that changed.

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
  defp later(Phoenix.LiveView.JS), do: {"JS commands", 3}

  defp later({wrapper, type}) when wrapper in [:list, :map, :nullable, :page, :async],
    do: later(type)

  defp later(shape) when is_non_struct_map(shape),
    do: Enum.find_value(Map.values(shape), &later/1)

  defp later(_type), do: nil

  defp host(island) do
    data = "__gizzard__(#{inspect(island.name)})"

    props =
      Enum.map_join(island.props, fn %{name: name} ->
        "  data-p-#{name}={Gizzard.Island.encode!(#{data}, @id, #{inspect(name)}, assigns[#{inspect(name)}])}\n"
      end)

    """
    <solid-island
      id={@id}
      class={@class}
      data-class={@class}
      phx-hook="Gizzard"
      phx-update="ignore"
      data-name="#{island.name}"
      data-schema={Gizzard.Island.schema(#{data})}
      data-ssr={!@ssr && "false"}
    #{props}>
      <div data-root></div>
    </solid-island>
    """
  end
end
