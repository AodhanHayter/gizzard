# Ash

An Ash resource may be used bare as a type, and sends its public attributes, or as
`{Resource, [:field, rel: [:field]]}` for a list of them. Private attributes never leave the server, and a field
that a field policy hides arrives as `null`. Encoding never loads data: a field that was not loaded raises, and
says what to load.

Gizzard needs Ash 3.33.10 and AshPhoenix 2.3.27, or later. Ash before 3.24 gives a forbidden field of an embedded
resource its real value, and an older AshPhoenix mixes up the rows of a list that are moved or removed.

> #### Use Ash 3.43.0 or later if you can {: .warning}
>
> Before Ash 3.43.0, the records that `Ash.update_many` returns can hold a field that a policy hides
> (CVE-2026-155842). If you put those records in a prop, Gizzard sends the field to the browser. Older versions have
> other advisories too: `mix hex.audit` lists those that concern your application.

## Forms with AshPhoenix

The [signup island](forms-and-uploads.md) takes an `AshPhoenix.Form` as it takes a changeset:

<!-- code: examples/demo/lib/demo/events.ex#resources -->
```elixir
defmodule Demo.Events do
  @moduledoc "The Ash domain of the example, kept in memory."
  use Ash.Domain, validate_config_inclusion?: false

  resources do
    resource(Demo.Events.Rsvp)
  end
end

defmodule Demo.Events.Guest do
  @moduledoc "A guest of an RSVP."
  use Ash.Resource, data_layer: :embedded

  attributes do
    attribute(:name, :string, public?: true, allow_nil?: false)
  end
end

defmodule Demo.Events.Rsvp do
  @moduledoc "An RSVP, with its guests."
  use Ash.Resource, domain: Demo.Events, data_layer: Ash.DataLayer.Ets

  actions do
    create :create do
      accept([:email, :guests])
      argument(:password, :string, sensitive?: true)
    end
  end

  attributes do
    uuid_primary_key(:id)
    attribute(:email, :string, public?: true, allow_nil?: false)
    attribute(:guests, {:array, Demo.Events.Guest}, public?: true, default: [])
  end
end
```
<!-- /code -->

<!-- code: examples/demo/lib/demo_web/live/rsvp_live.ex#live -->
```elixir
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
```
<!-- /code -->

`forms: [auto?: true]` gives the nested forms.

- **Load the relationships that the shape names.** AshPhoenix gives no nested forms for one that was not loaded, and
  a submit through `manage_relationship(type: :direct_control)` would delete every record that the list did not
  show. Gizzard raises `Gizzard.EncodeError` instead, which names the relationship. It raises the same for an
  attribute that was not selected.
- **A field that a field policy hides from the actor is unavailable**, and so is a hidden nested form or list. Its
  value is not sent, its control is disabled and empty, and a submit leaves the stored value as it is. To hide the
  control, ask `form.field("salary").available()`.
- After a save, read the record again as the actor: Ash returns it from the action without the field policies of
  its embedded resources.
- **Give an embedded resource a public primary key** (`uuid_primary_key :id, public?: true`) when it has attributes
  that the shape does not name, or a write-only field. Without one, AshPhoenix builds each row again from what was
  submitted.
- Do not declare a stored attribute `{:write_only, type}`: left empty, it submits empty. Take an argument instead.

## Pages and other values

An Ash offset or keyset page is `{:page, t}`, with its results and counts, and without the query or the actor that
the page holds. A `%Ash.CiString{}` is sent as a string and a union as `{type, value}`.
