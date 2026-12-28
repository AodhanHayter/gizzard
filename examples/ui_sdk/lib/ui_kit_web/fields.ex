defmodule UiKitWeb.Fields do
  @moduledoc "The fields of HEEx forms: they take a form's field, as the `<.input>` of Phoenix does."
  use Phoenix.Component

  import UiKitWeb.Islands

  # region: select_field
  attr :field, Phoenix.HTML.FormField, required: true
  attr :label, :string, required: true
  attr :options, :list, required: true

  def select_field(assigns) do
    ~H"""
    <.ui_select
      id={"#{@field.id}_island"}
      control_id={@field.id}
      name={@field.name}
      value={@field.value}
      label={@label}
      options={@options}
      errors={errors(@field)}
    />
    """
  end

  # Only of a field that the user has used.
  defp errors(field) do
    if used_input?(field), do: Enum.map(field.errors, &translate_error/1), else: []
  end

  # endregion

  attr :field, Phoenix.HTML.FormField, required: true
  attr :label, :string, required: true
  attr :options, :list, required: true

  def combobox_field(assigns) do
    ~H"""
    <.ui_combobox
      id={"#{@field.id}_island"}
      control_id={@field.id}
      name={@field.name}
      value={@field.value}
      label={@label}
      options={@options}
      errors={errors(@field)}
    />
    """
  end

  def translate_error({message, options}) do
    Enum.reduce(options, message, fn {key, value}, text ->
      String.replace(text, "%{#{key}}", fn _ -> to_string(value) end)
    end)
  end
end
