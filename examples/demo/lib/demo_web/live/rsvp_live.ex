# region: live
defmodule DemoWeb.RsvpLive do
  @moduledoc "The signup island with an AshPhoenix form."
  use DemoWeb, :live_view

  def mount(_params, _session, socket) do
    socket = allow_upload(socket, :photos, accept: ~w(.jpg .png), max_entries: 3)
    {:ok, assign(socket, form: new_form(), saved: nil)}
  end

  def handle_event("validate", %{"rsvp" => params}, socket) do
    form = AshPhoenix.Form.validate(socket.assigns.form.source, params)
    {:noreply, assign(socket, form: to_form(form))}
  end

  def handle_event("save", %{"rsvp" => params}, socket) do
    case AshPhoenix.Form.submit(socket.assigns.form.source, params: params) do
      {:ok, rsvp} ->
        {:noreply, assign(socket, form: new_form(), saved: "Saved #{rsvp.email}")}

      {:error, form} ->
        {:noreply, assign(socket, form: to_form(form))}
    end
  end

  def handle_event("cancel", %{"ref" => ref}, socket) when is_binary(ref),
    do: {:noreply, cancel_upload(socket, :photos, ref)}

  def render(assigns) do
    ~H"""
    <.nav_bar current="rsvp" />
    <main class="p-4">
      <p :if={@saved} id="saved">{@saved}</p>
      <.signup
        form={@form}
        photos={@uploads.photos}
        phx-change="validate"
        phx-submit="save"
        on_cancel="cancel"
      />
    </main>
    """
  end

  # `forms: [auto?: true]` gives nested forms. Load the relationships that the shape names.
  defp new_form do
    Demo.Events.Rsvp
    |> AshPhoenix.Form.for_create(:create, forms: [auto?: true], as: "rsvp")
    |> to_form()
  end
end

# endregion
