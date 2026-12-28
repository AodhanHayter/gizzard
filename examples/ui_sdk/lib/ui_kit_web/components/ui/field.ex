defmodule UiKitWeb.UI.Field do
  @moduledoc "What the fields of HEEx forms share."

  alias UiKitWeb.CoreComponents

  @doc "The translated errors of a form's field, once the user has used it."
  def errors(%Phoenix.HTML.FormField{} = field) do
    if Phoenix.Component.used_input?(field),
      do: Enum.map(field.errors, &CoreComponents.translate_error/1),
      else: []
  end
end
