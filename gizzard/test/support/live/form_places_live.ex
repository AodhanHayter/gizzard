defmodule Gizzard.TestApp.FormPlacesLive do
  @moduledoc false
  # Three islands with a form on one page: one of the LiveView's own, and one in each of two LiveComponents, which
  # take the events and the uploads themselves. The three forms have the same name, and only their `id:` differs.
  use Phoenix.LiveView

  alias Gizzard.TestApp.ContactForm

  def mount(_params, _session, socket), do: {:ok, ContactForm.init(socket, "page")}

  def handle_event(event, params, socket),
    do: {:noreply, ContactForm.handle(event, params, socket)}

  def render(assigns) do
    ~H"""
    <ContactForm.show {assigns} target={nil} />
    <.live_component module={Gizzard.TestApp.ContactComponent} id="left" />
    <.live_component module={Gizzard.TestApp.ContactComponent} id="right" />
    """
  end
end

defmodule Gizzard.TestApp.ContactComponent do
  @moduledoc false
  use Phoenix.LiveComponent

  alias Gizzard.TestApp.ContactForm

  def update(assigns, socket), do: {:ok, ContactForm.init(socket, assigns.id)}

  def handle_event(event, params, socket),
    do: {:noreply, ContactForm.handle(event, params, socket)}

  def render(assigns) do
    ~H"""
    <div>
      <ContactForm.show {assigns} target={@myself} />
    </div>
    """
  end
end

defmodule Gizzard.TestApp.MapFormLive do
  @moduledoc false
  # A form of plain params, with a hidden field of the application's own that the island does not declare.
  use Phoenix.LiveView

  alias Gizzard.TestApp.ContactForm

  def mount(_params, _session, socket) do
    params = %{"email" => "a@b.c", "lines" => %{"0" => %{"name" => "apple"}}}

    {:ok,
     socket
     |> assign(place: "map", changes: 0, saves: [], form: map_form(params))
     |> allow_upload(:photos, accept: ~w(.png))}
  end

  def handle_event(_validate_or_save, %{"f" => params}, socket) do
    {:noreply,
     socket |> update(:changes, &(&1 + 1)) |> assign(form: map_form(params), saves: [params])}
  end

  defp map_form(params),
    do: %{to_form(params, as: "f") | hidden: [token: "SECRET-hidden", _persistent_id: "7"]}

  def render(assigns), do: ~H"<ContactForm.show {assigns} target={nil} />"
end

defmodule Gizzard.TestApp.ContactForm do
  @moduledoc false
  # What the LiveView and the LiveComponents above do alike.
  use Phoenix.Component

  import Gizzard.TestApp.Islands
  import Phoenix.LiveView

  alias Gizzard.TestApp.Checkout

  def init(socket, place) do
    lines = [%Checkout.Line{id: 1, name: "line of #{place}", position: 0}]

    record =
      Ecto.put_meta(%Checkout{id: 1, email: "#{place}@b.c", lines: lines, address: nil},
        state: :loaded
      )

    socket
    |> assign(place: place, record: record, changes: 0, saves: [])
    |> assign(form: form(record, %{}, nil, place))
    |> allow_upload(:photos, accept: ~w(.png), max_entries: 2)
  end

  def handle("validate", %{"f" => params}, socket) do
    %{record: record, place: place} = socket.assigns

    socket
    |> update(:changes, &(&1 + 1))
    |> assign(form: form(record, params, :validate, place))
  end

  def handle("validate", _params, socket), do: update(socket, :changes, &(&1 + 1))

  def handle("save", %{"f" => params}, socket) do
    %{record: record, place: place} = socket.assigns

    case record |> changeset(params) |> Ecto.Changeset.apply_action(:update) do
      {:ok, saved} ->
        files =
          consume_uploaded_entries(socket, :photos, fn %{path: path}, entry ->
            {:ok, "#{entry.client_name}:#{File.stat!(path).size}"}
          end)

        save = %{
          email: saved.email,
          names: Enum.map(saved.lines, & &1.name),
          password_length: String.length(saved.password || ""),
          files: files
        }

        socket
        |> update(:saves, &(&1 ++ [save]))
        |> assign(form: form(record, %{}, nil, place))

      {:error, changeset} ->
        assign(socket, form: to_form(changeset, as: "f", id: place))
    end
  end

  defp form(record, params, action, place) do
    record
    |> changeset(params)
    |> Map.put(:action, action)
    |> to_form(as: "f", id: place)
  end

  # Without the address, which this island's shape does not name.
  defp changeset(record, params) do
    record
    |> Ecto.Changeset.cast(params, [:email, :password])
    |> Ecto.Changeset.validate_format(:email, ~r/@/, message: "must have an @")
    |> Ecto.Changeset.cast_assoc(:lines,
      with: &Checkout.Line.changeset/3,
      sort_param: :lines_sort,
      drop_param: :lines_drop
    )
  end

  def show(assigns) do
    ~H"""
    <pre id={"server-#{@place}"}>{JSON.encode!(%{changes: @changes, saves: @saves})}</pre>
    <.contact
      id={"contact-#{@place}"}
      form={@form}
      photos={@uploads.photos}
      phx-change="validate"
      phx-submit="save"
      phx-target={@target}
    />
    """
  end
end
