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
end
