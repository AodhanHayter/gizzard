defmodule UiKitWeb.UI.Field do
  @moduledoc "What the fields of HEEx forms share."

  alias UiKitWeb.CoreComponents

  @doc "The value as the text that a control holds. A schema can have an atom or an integer."
  def value(%Phoenix.HTML.FormField{value: nil}), do: nil
  def value(%Phoenix.HTML.FormField{value: value}), do: to_string(value)

  @doc "The options with the same texts."
  def options(options),
    do: Enum.map(options, &%{value: to_string(&1.value), label: to_string(&1.label)})

  @doc "The translated errors of a form's field, once the user has used it."
  def errors(%Phoenix.HTML.FormField{} = field) do
    if Phoenix.Component.used_input?(field),
      do: Enum.map(field.errors, &CoreComponents.translate_error/1),
      else: []
  end
end
