defmodule Gizzard.TestApp.CheckoutLive do
  @moduledoc false
  # The page of the forms suite, with an Ecto changeset (`?source=ecto`) or an AshPhoenix form (`?source=ash`).
  # Both start with the same two lines and hold secrets in fields that the island does not declare. Everything
  # about the server that a test asserts is in `#server`, as JSON. With `?key=`, a rejoin reads the same record, as
  # an application reads it from its database.
  #
  # What a save does depends on how the email ends:
  #   +reset    stores another email, so that a test can see the server's new form replace what was typed
  #   +crash    raises
  #   +refuse   answers without a new form, as for a payment that was refused
  #
  # A change raises when the email ends in `+boom`.
  #
  # Events that the user did not cause:
  #   poke      validates a new email and a new note
  #   fill      validates the values that the event carries
  #   insert    stores a new line in front of the others, and assigns a fresh form
  #   other     assigns a fresh form of another record
  #
  # With `?deaf=1`, a change is counted and the form is not assigned again. With `?photos=refused`, the server
  # refuses each photo when a submit asks to upload it. With `?controls=custom`, the controls are no native ones.
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands
  import Phoenix.Component, except: [to_form: 1, to_form: 2]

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
        deaf: params["deaf"] == "1",
        custom: params["controls"] == "custom",
        shown: "first",
        refused: false,
        crashes: Seed.ids({:crashes, key}, 0),
        source: source,
        record: record,
        form: new_form(source, record),
        changes: 0,
        pokes: 0,
        last: %{},
        saves: []
      )
      |> allow_upload(:photos, [
        {:accept, ~w(.png .jpg)},
        {:max_entries, 2},
        {:max_file_size, 100_000}
        | if(params["photos"] == "refused", do: [external: &refuse/2], else: [])
      ])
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

    if String.ends_with?(params["f"]["email"] || "", "+boom") do
      Seed.put({:crashes, socket.assigns.key}, socket.assigns.crashes + 1)
      raise "checkout: a crash on purpose"
    end

    if socket.assigns.deaf,
      do: {:noreply, socket},
      else: {:noreply, assign(socket, form: validate(socket.assigns, params["f"] || %{}))}
  end

  def handle_event("save", params, socket) do
    socket = assign(socket, last: seen(params))
    email = params["f"]["email"] || ""

    cond do
      String.ends_with?(email, "+crash") -> raise "checkout: a crash on purpose"
      String.ends_with?(email, "+refuse") -> {:noreply, assign(socket, refused: true)}
      true -> submit(params, socket)
    end
  end

  def handle_event("cancel_upload", %{"upload" => upload, "ref" => ref}, socket)
      when upload in ["photos", "docs"],
      do: {:noreply, cancel_upload(socket, String.to_existing_atom(upload), ref)}

  # A change that the user did not make, as a broadcast would: it names a new email and a new note.
  def handle_event("poke", _params, socket) do
    poke = socket.assigns.pokes + 1
    params = %{"email" => "poked#{poke}@b.c", "note" => "poked #{poke}"}
    {:noreply, socket |> assign(pokes: poke) |> fill(params)}
  end

  def handle_event("fill", %{"params" => params}, socket), do: {:noreply, fill(socket, params)}

  def handle_event("insert", _params, socket) do
    record = store(socket.assigns.key, with_line_in_front(socket.assigns.record))
    {:noreply, assign(socket, record: record, form: new_form(socket.assigns.source, record))}
  end

  def handle_event("other", _params, socket) do
    record = store(socket.assigns.key, other_record(socket.assigns.source))

    {:noreply,
     assign(socket,
       record: record,
       shown: "other",
       form: new_form(socket.assigns.source, record)
     )}
  end

  defp fill(socket, params) do
    params = Map.merge(socket.assigns.last["f"] || %{}, params)
    assign(socket, form: validate(socket.assigns, params))
  end

  defp submit(params, socket) do
    case save(socket.assigns, params["f"] || %{}) do
      {:ok, record} ->
        record = store(socket.assigns.key, normalised(socket.assigns.source, record))
        uploaded = Enum.flat_map([:photos, :docs], &consume(socket, &1))

        saved =
          summary(socket.assigns.source, record, params["f"])
          |> Map.merge(%{"files" => uploaded, "shown" => socket.assigns.shown})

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

  defp refuse(_entry, socket), do: {:error, %{reason: "refused"}, socket}

  defp consume(socket, name) do
    consume_uploaded_entries(socket, name, fn %{path: path}, entry ->
      {:ok, "#{name}/#{entry.client_name}:#{File.stat!(path).size}"}
    end)
  end

  # The target of the last change, and what arrived, without the secrets that the user typed.
  defp seen(params) do
    form = Map.delete(params["f"] || %{}, "password")

    form =
      if is_map(form["lines"]),
        do: Map.update!(form, "lines", &Map.new(&1, fn {i, l} -> {i, Map.delete(l, "pin")} end)),
        else: form

    %{"target" => params["_target"], "f" => form}
  end

  # What each line was submitted with: its name and the length of its pin.
  defp pins(params) do
    for {_index, line} <- Enum.sort_by(params["lines"] || %{}, &String.to_integer(elem(&1, 0))),
        do: [line["name"], String.length(line["pin"] || "")]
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

  defp new_record(source), do: record(source, 1, "a@b.c", ["apple", "pear"])
  defp other_record(source), do: record(source, 2, "other@b.c", ["plum", "fig"])

  defp with_line_in_front(%Checkout{} = record) do
    lines = [%Checkout.Line{id: 50, name: "cherry", qty: 1} | record.lines]
    %{record | lines: Enum.map(lines, &Ecto.put_meta(&1, state: :loaded))}
  end

  defp with_line_in_front(record),
    do: Ash.update!(record, %{lines: [%{name: "cherry", qty: 1} | record.lines]})

  defp record("ecto", id, email, names) do
    lines =
      for {name, position} <- Enum.with_index(names) do
        %Checkout.Line{
          id: id * 10 + position,
          name: name,
          qty: 1,
          position: position,
          internal: "SECRET-line"
        }
      end

    Ecto.put_meta(
      %Checkout{
        id: id,
        email: email,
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

  defp record("ash", _id, email, names) do
    Ash.create!(Purchase, %{
      email: email,
      count: 1,
      internal: "SECRET-internal",
      password_hash: "SECRET-hash",
      address: %{city: "Oslo", internal: "SECRET-address"},
      lines: for(name <- names, do: %{name: name, qty: 1, internal: "SECRET-line"})
    })
  end

  # With a hidden field of the application's own, which the island does not declare.
  defp to_form(source, options \\ []) do
    form = Phoenix.Component.to_form(source, options)
    %{form | hidden: form.hidden ++ [token: "SECRET-hidden"]}
  end

  defp new_form("ecto", record), do: record |> Checkout.changeset(%{}) |> to_form(as: "f")

  defp new_form("ash", record) do
    record
    |> AshPhoenix.Form.for_update(:update, forms: [auto?: true], as: "f")
    |> to_form()
  end

  defp validate(%{source: "ecto", record: record}, params) do
    record |> Checkout.changeset(params) |> Map.put(:action, :validate) |> to_form(as: "f")
  end

  defp validate(%{source: "ash", form: form}, params),
    do: form.source |> AshPhoenix.Form.validate(params) |> to_form()

  defp save(%{source: "ecto", record: record}, params) do
    changeset = Checkout.changeset(record, params)

    case Ecto.Changeset.apply_action(changeset, :update) do
      {:ok, saved} ->
        {:ok, persisted(saved)}

      {:error, changeset} ->
        {:error, to_form(changeset, as: "f")}
    end
  end

  defp save(%{source: "ash", form: form}, params) do
    case AshPhoenix.Form.submit(form.source, params: params) do
      {:ok, record} -> {:ok, record}
      {:error, form} -> {:error, to_form(form)}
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
      "parts" => Enum.map(record.lines, fn line -> Enum.map(line.parts, & &1.label) end),
      "pins" => pins(params),
      "password_length" => String.length(password(source, record, params))
    }
  end

  defp password("ecto", record, _params), do: record.password || ""
  defp password("ash", _record, params), do: params["password"] || ""

  def render(assigns) do
    ~H"""
    <button :for={event <- ~w(poke insert other)} id={event} type="button" phx-click={event}>
      {event}
    </button>
    <pre id="server">{JSON.encode!(Map.take(assigns, ~w(changes last saves refused crashes)a))}</pre>
    <.custom_checkout :if={@custom} form={@form} phx-change="validate" phx-submit="save" />
    <.checkout
      :if={not @custom}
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
