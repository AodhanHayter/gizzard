# region: live
defmodule DemoWeb.SignupLive do
  @moduledoc "An island that renders a form of an Ecto changeset, with an upload."
  use DemoWeb, :live_view

  alias Demo.Signup

  def mount(_params, _session, socket) do
    socket = allow_upload(socket, :photos, accept: ~w(.jpg .png), max_entries: 3)
    {:ok, assign(socket, form: signup_form(%{}), saved: nil)}
  end

  # The handlers are those of a HEEx form.
  def handle_event("validate", %{"signup" => params}, socket),
    do: {:noreply, assign(socket, form: signup_form(params, :validate))}

  def handle_event("save", %{"signup" => params}, socket) do
    changeset = Signup.changeset(%Signup{}, params)

    case Ecto.Changeset.apply_action(changeset, :insert) do
      {:ok, signup} ->
        files =
          consume_uploaded_entries(socket, :photos, fn _meta, entry ->
            {:ok, entry.client_name}
          end)

        # A new form empties the island.
        {:noreply, assign(socket, form: signup_form(%{}), saved: saved(signup.email, files))}

      {:error, changeset} ->
        {:noreply, assign(socket, form: to_form(changeset, as: "signup"))}
    end
  end

  def handle_event("cancel", %{"ref" => ref}, socket) when is_binary(ref),
    do: {:noreply, cancel_upload(socket, :photos, ref)}

  def render(assigns) do
    ~H"""
    <.nav_bar current="signup" />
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

  defp saved(email, []), do: "Saved #{email}"
  defp saved(email, files), do: "Saved #{email} with #{Enum.join(files, ", ")}"

  defp signup_form(params, action \\ nil) do
    %Signup{}
    |> Signup.changeset(params)
    |> Map.put(:action, action)
    |> to_form(as: "signup")
  end
end

# endregion
