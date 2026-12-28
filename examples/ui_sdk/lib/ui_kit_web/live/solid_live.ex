defmodule UiKitWeb.SolidLive do
  @moduledoc "A form whose controls an island renders."
  use UiKitWeb, :live_view

  alias UiKit.Booking

  def mount(_params, _session, socket),
    do: {:ok, assign(socket, form: booking_form(%{}), plans: Booking.plans(), saved: nil)}

  def handle_event("validate", %{"booking" => params}, socket),
    do: {:noreply, assign(socket, form: booking_form(params, :validate))}

  def handle_event("save", %{"booking" => params}, socket) do
    case %Booking{} |> Booking.changeset(params) |> Ecto.Changeset.apply_action(:insert) do
      {:ok, booking} -> {:noreply, assign(socket, form: booking_form(%{}), saved: booking)}
      {:error, changeset} -> {:noreply, assign(socket, form: to_form(changeset, as: "booking"))}
    end
  end

  # region: search
  def handle_event("search", %{"query" => query}, socket) when is_binary(query),
    do: reply_booking(socket, :search, %{cities: Booking.search_cities(query)})

  # endregion

  # region: render
  def render(assigns) do
    ~H"""
    <p :if={@saved} id="saved">{@saved.email}: {@saved.plan} to {@saved.city}</p>
    <.booking
      form={@form}
      plans={@plans}
      city={Enum.find(Booking.cities(), &(&1.value == @form[:city].value))}
      on_search="search"
      phx-change="validate"
      phx-submit="save"
    />
    """
  end

  # endregion

  defp booking_form(params, action \\ nil) do
    %Booking{plan: "basic", city: "oslo"}
    |> Booking.changeset(params)
    |> Map.put(:action, action)
    |> to_form(as: "booking")
  end
end
