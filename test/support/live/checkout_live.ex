defmodule Gizzard.TestApp.CheckoutLive do
  @moduledoc false
  # The page of the forms suite, with an Ecto changeset (`?source=ecto`) or an AshPhoenix form (`?source=ash`).
  # Both start with the same two lines and hold secrets in fields that the island does not declare. Everything
  # about the server that a test asserts is in `#server`, as JSON. With `?key=`, a rejoin reads the same record, as
  # an application reads it from its database. A save of an email that ends in `+reset` stores another one, so
  # that a test can see the server's new form replace what was typed.
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  alias Gizzard.TestApp.Checkout
  alias Gizzard.TestApp.Purchase
  alias Gizzard.TestApp.Seed

  def mount(params, _session, socket) do
    source = params["source"] || "ecto"
    key = params["key"] && "checkout-#{source}-#{params["key"]}"
    record = stored(key) || store(key, new_record(source))

    socket =
      socket
      |> assign(
        key: key,
        source: source,
        record: record,
        form: new_form(source, record),
        changes: 0,
        pokes: 0,
        last: %{},
        saves: []
      )
      |> allow_upload(:photos, accept: ~w(.png .jpg), max_entries: 2, max_file_size: 100_000)
      |> allow_upload(:docs,
        accept: ~w(.txt),
        max_entries: 3,
        max_file_size: 1_000_000,
        auto_upload: true,
        chunk_size: 10_000
      )

    {:ok, socket}
  end

  def handle_event("validate", params, socket) do
    socket = assign(socket, changes: socket.assigns.changes + 1, last: seen(params))
    {:noreply, assign(socket, form: validate(socket.assigns, params["f"] || %{}))}
  end

  def handle_event("save", params, socket) do
    socket = assign(socket, last: seen(params))

    case save(socket.assigns, params["f"] || %{}) do
      {:ok, record} ->
        record = store(socket.assigns.key, normalised(socket.assigns.source, record))
        uploaded = Enum.flat_map([:photos, :docs], &consume(socket, &1))
        saved = Map.put(summary(socket.assigns.source, record, params["f"]), "files", uploaded)

        {:noreply,
         assign(socket,
           record: record,
           form: new_form(socket.assigns.source, record),
           saves: socket.assigns.saves ++ [saved]
         )}

      {:error, form} ->
        {:noreply, assign(socket, form: form)}
    end
  end

  def handle_event("cancel_upload", %{"upload" => upload, "ref" => ref}, socket)
      when upload in ["photos", "docs"],
      do: {:noreply, cancel_upload(socket, String.to_existing_atom(upload), ref)}

  # A change that the user did not make, as a broadcast would: it names a new email and a new note.
  def handle_event("poke", _params, socket) do
    poke = socket.assigns.pokes + 1
    params = %{"email" => "poked#{poke}@b.c", "note" => "poked #{poke}"}
    params = Map.merge(socket.assigns.last["f"] || %{}, params)
    {:noreply, assign(socket, pokes: poke, form: validate(socket.assigns, params))}
  end

  defp consume(socket, name) do
    consume_uploaded_entries(socket, name, fn %{path: path}, entry ->
      {:ok, "#{name}/#{entry.client_name}:#{File.stat!(path).size}"}
    end)
  end

  # The target of the last change, and what arrived, without the secret that the user typed.
  defp seen(params) do
    %{"target" => params["_target"], "f" => Map.delete(params["f"] || %{}, "password")}
  end

  defp stored(nil), do: nil
  defp stored(key), do: Seed.ids(key, nil)

  defp store(nil, record), do: record

  defp store(key, record) do
    Seed.put(key, record)
    record
  end

  defp normalised(source, record) do
    cond do
      not String.ends_with?(record.email, "+reset") -> record
      source == "ecto" -> %{record | email: "reset@b.c"}
      true -> Ash.update!(record, %{email: "reset@b.c"})
    end
  end

  defp new_record("ecto") do
    lines =
      for {name, position} <- Enum.with_index(["apple", "pear"]) do
        %Checkout.Line{
          id: position + 1,
          name: name,
          qty: 1,
          position: position,
          internal: "SECRET-line"
        }
      end

    Ecto.put_meta(
      %Checkout{
        id: 1,
        email: "a@b.c",
        count: 1,
        tags: [],
        internal: "SECRET-internal",
        password_hash: "SECRET-hash",
        address: %Checkout.Address{id: 9, city: "Oslo", internal: "SECRET-address"},
        lines: lines
      },
      state: :loaded
    )
  end

  defp new_record("ash") do
    Ash.create!(Purchase, %{
      email: "a@b.c",
      count: 1,
      internal: "SECRET-internal",
      password_hash: "SECRET-hash",
      address: %{city: "Oslo", internal: "SECRET-address"},
      lines: [
        %{name: "apple", qty: 1, internal: "SECRET-line"},
        %{name: "pear", qty: 1, internal: "SECRET-line"}
      ]
    })
  end

  defp new_form("ecto", record),
    do: record |> Checkout.changeset(%{}) |> Phoenix.Component.to_form(as: "f")

  defp new_form("ash", record) do
    record
    |> AshPhoenix.Form.for_update(:update, forms: [auto?: true], as: "f")
    |> Phoenix.Component.to_form()
  end

  defp validate(%{source: "ecto", record: record}, params) do
    record
    |> Checkout.changeset(params)
    |> Map.put(:action, :validate)
    |> Phoenix.Component.to_form(as: "f")
  end

  defp validate(%{source: "ash", form: form}, params),
    do: form.source |> AshPhoenix.Form.validate(params) |> Phoenix.Component.to_form()

  defp save(%{source: "ecto", record: record}, params) do
    changeset = Checkout.changeset(record, params)

    case Ecto.Changeset.apply_action(changeset, :update) do
      {:ok, saved} ->
        {:ok, persisted(saved)}

      {:error, changeset} ->
        {:error, Phoenix.Component.to_form(changeset, as: "f")}
    end
  end

  defp save(%{source: "ash", form: form}, params) do
    case AshPhoenix.Form.submit(form.source, params: params) do
      {:ok, record} -> {:ok, record}
      {:error, form} -> {:error, Phoenix.Component.to_form(form)}
    end
  end

  # What a repository would do: give each new row an id.
  defp persisted(saved) do
    lines =
      for line <- saved.lines do
        line = if line.id, do: line, else: %{line | id: System.unique_integer([:positive])}
        Ecto.put_meta(line, state: :loaded)
      end

    %{saved | lines: lines}
  end

  defp summary(source, record, params) do
    address = record.address && record.address.city

    %{
      "email" => record.email,
      "note" => record.note,
      "count" => record.count,
      "due" => record.due && Date.to_iso8601(record.due),
      "express" => record.express,
      "size" => record.size,
      "country" => record.country,
      "tags" => record.tags,
      "city" => address,
      "lines" => Enum.map(record.lines, &[&1.name, &1.qty]),
      "password_length" => String.length(password(source, record, params))
    }
  end

  defp password("ecto", record, _params), do: record.password || ""
  defp password("ash", _record, params), do: params["password"] || ""

  def render(assigns) do
    ~H"""
    <button id="poke" type="button" phx-click="poke">poke</button>
    <pre id="server">{JSON.encode!(%{changes: @changes, last: @last, saves: @saves})}</pre>
    <.checkout
      form={@form}
      photos={@uploads.photos}
      docs={@uploads.docs}
      phx-change="validate"
      phx-submit="save"
      on_cancel_upload="cancel_upload"
    />
    """
  end
end
