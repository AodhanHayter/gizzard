defmodule UiKitWeb.HeexLive do
  @moduledoc "The same form in HEEx, of which two fields are islands."
  use UiKitWeb, :live_view

  alias UiKit.Booking

  def mount(_params, _session, socket) do
    {:ok,
     assign(socket,
       form: booking_form(%{}),
       plans: Booking.plans(),
       cities: Booking.cities(),
       saved: nil
     )}
  end

  def handle_event("validate", %{"booking" => params}, socket),
    do: {:noreply, assign(socket, form: booking_form(params, :validate))}

  def handle_event("save", %{"booking" => params}, socket) do
    case %Booking{} |> Booking.changeset(params) |> Ecto.Changeset.apply_action(:insert) do
      {:ok, booking} -> {:noreply, assign(socket, form: booking_form(%{}), saved: booking)}
      {:error, changeset} -> {:noreply, assign(socket, form: to_form(changeset, as: "booking"))}
    end
  end

  def render(assigns) do
    ~H"""
    <p :if={@saved} id="saved">{@saved.email}: {@saved.plan} to {@saved.city}</p>
    <%!-- region: form --%>
    <.form for={@form} id="booking" phx-change="validate" phx-submit="save" class="grid gap-4">
      <label for={@form[:email].id}>Email</label>
      <input
        id={@form[:email].id}
        name={@form[:email].name}
        value={@form[:email].value}
        type="email"
        data-slot="input"
      />
      <.select_field field={@form[:plan]} label="Plan" options={@plans} />
      <.combobox_field field={@form[:city]} label="City" options={@cities} />
      <button data-slot="button">Book</button>
    </.form>
    <%!-- endregion --%>
    """
  end

  defp booking_form(params, action \\ nil) do
    %Booking{plan: "basic"}
    |> Booking.changeset(params)
    |> Map.put(:action, action)
    |> to_form(as: "booking")
  end
end
