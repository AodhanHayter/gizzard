defmodule UiKitWeb.Islands do
  @moduledoc "The islands of this application: SolidJS components in `assets/solid/`."
  use Gizzard

  @options {:list, %{value: :string, label: :string}}

  # region: booking
  @doc "A booking, whose controls are Solid components. Renders assets/solid/Booking.tsx."
  attr :form, {:form, %{email: :string, plan: :string, city: :string}}, required: true
  attr :plans, @options, required: true, key: :value
  # The city of the form, with the label that its code alone does not give.
  attr :city, {:nullable, %{value: :string, label: :string}}, required: true
  event :search, %{query: :string}, reply: %{cities: @options}
  solid :booking
  # endregion

  # region: ui_select
  @doc "A select, as one field of a HEEx form. Renders assets/solid/UiSelect.tsx."
  attr :name, :string, required: true
  attr :value, :string
  attr :control_id, :string, required: true
  attr :label, :string, required: true
  attr :options, @options, required: true, key: :value
  attr :errors, {:list, :string}, required: true
  solid :ui_select
  # endregion

  @doc "A select with a search field, as one field of a HEEx form. Renders assets/solid/UiCombobox.tsx."
  attr :name, :string, required: true
  attr :value, :string
  attr :control_id, :string, required: true
  attr :label, :string, required: true
  attr :options, @options, required: true, key: :value
  attr :errors, {:list, :string}, required: true
  solid :ui_combobox

  # region: ui_dialog
  @doc "A dialog around HEEx, which the server opens. Renders assets/solid/UiDialog.tsx."
  attr :open, :boolean, required: true
  attr :title, :string, required: true
  event :close, %{}
  slot :inner_block, required: true
  solid :ui_dialog
  # endregion
end
