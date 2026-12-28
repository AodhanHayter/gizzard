defmodule UiKitWeb.UI.Select do
  @moduledoc "A select of UI SDK, as a field of a HEEx form."
  use Gizzard

  alias UiKitWeb.UI.Field

  # region: ui_select
  @doc "The select, which `select_field/1` gives its field. Renders assets/solid/UiSelect.tsx."
  attr :name, :string, required: true
  attr :value, :string
  attr :control_id, :string, required: true
  attr :label, :string, required: true
  attr :options, {:list, %{value: :string, label: :string}}, required: true, key: :value
  attr :errors, {:list, :string}, required: true
  solid :ui_select
  # endregion

  # region: select_field
  @doc """
  A select for a field of a form. `options` is a list of `%{value: "pro", label: "Pro"}`.

      <.select_field field={@form[:plan]} label="Plan" options={@plans} />
  """
  attr :field, Phoenix.HTML.FormField, required: true
  attr :label, :string, required: true
  attr :options, :list, required: true

  def select_field(assigns) do
    ~H"""
    <.ui_select
      id={"#{@field.id}_island"}
      control_id={@field.id}
      name={@field.name}
      value={Field.value(@field)}
      label={@label}
      options={Field.options(@options)}
      errors={Field.errors(@field)}
    />
    """
  end

  # endregion
end
