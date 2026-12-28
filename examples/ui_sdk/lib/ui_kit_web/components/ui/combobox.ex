defmodule UiKitWeb.UI.Combobox do
  @moduledoc "A combobox of UI SDK, a select with a search, as a field of a HEEx form."
  use Gizzard

  alias UiKitWeb.UI.Field

  @doc "The combobox, which `combobox_field/1` gives its field. Renders assets/solid/UiCombobox.tsx."
  attr :name, :string, required: true
  attr :value, :string
  attr :control_id, :string, required: true
  attr :label, :string, required: true
  attr :options, {:list, %{value: :string, label: :string}}, required: true, key: :value
  attr :errors, {:list, :string}, required: true
  solid :ui_combobox

  @doc """
  A combobox for a field of a form. `options` is a list of `%{value: "oslo", label: "Oslo"}`, which the browser
  searches.

      <.combobox_field field={@form[:city]} label="City" options={@cities} />
  """
  attr :field, Phoenix.HTML.FormField, required: true
  attr :label, :string, required: true
  attr :options, :list, required: true

  def combobox_field(assigns) do
    ~H"""
    <.ui_combobox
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
end
