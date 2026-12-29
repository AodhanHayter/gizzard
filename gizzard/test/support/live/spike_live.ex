defmodule Gizzard.TestApp.SpikeControlsLive do
  @moduledoc false
  # What the form design stands on, without any code of Gizzard: controls inside an ignored element, joined to a
  # LiveView `<form>` outside it by their `form` attribute. Every event is logged as it arrived.
  use Phoenix.LiveView

  def mount(_params, _session, socket),
    do: {:ok, assign(socket, log: [], mount: System.unique_integer([:positive]))}

  def handle_event("validate", params, socket),
    do: {:noreply, update(socket, :log, &(&1 ++ [["change", params]]))}

  def handle_event("save", params, socket) do
    Process.sleep(500)
    {:noreply, update(socket, :log, &(&1 ++ [["submit", params]]))}
  end

  def handle_event("crash", _params, _socket), do: raise("spike: a crash on purpose")

  def render(assigns) do
    ~H"""
    <form id="spike" phx-change="validate" phx-submit="save" hidden></form>
    <p id="mount">{@mount}</p>
    <button id="crash" phx-click="crash">crash</button>
    <pre id="log">{JSON.encode!(@log)}</pre>
    <div id="island" phx-update="ignore" phx-hook="SpikeControls">
      <input id="name" form="spike" name="f[name]" autocomplete="off" />
      <input id="slow" form="spike" name="f[slow]" phx-debounce="600" autocomplete="off" />
      <input id="other" form="spike" name="f[other]" autocomplete="off" />
      <input id="flag" type="checkbox" form="spike" name="f[flag]" value="true" />
      <input id="size-s" type="radio" form="spike" name="f[size]" value="s" />
      <input id="size-m" type="radio" form="spike" name="f[size]" value="m" />
      <select id="country" form="spike" name="f[country]">
        <option value="">-</option>
        <option value="no">Norway</option>
        <option value="ie">Ireland</option>
      </select>
      <select id="tags" form="spike" name="f[tags][]" multiple>
        <option value="a">A</option>
        <option value="b">B</option>
        <option value="c">C</option>
      </select>
      <textarea id="note" form="spike" name="f[note]"></textarea>
      <input id="count" type="number" form="spike" name="f[count]" />
      <input id="due" type="date" form="spike" name="f[due]" />
      <input id="password" type="password" form="spike" name="f[password]" autocomplete="off" />
      <button type="button" id="add">add</button>
      <button type="button" id="remove">remove</button>
      <button type="submit" id="submit" form="spike">save</button>
    </div>
    """
  end
end

defmodule Gizzard.TestApp.SpikeNestedLive do
  @moduledoc false
  # Nested lists of an Ecto changeset (`?source=ecto`) and of an AshPhoenix form (`?source=ash`), sent from
  # controls that a hook builds in an ignored element. `?delay=` slows each change down.
  use Phoenix.LiveView

  alias Gizzard.TestApp.Checkout
  alias Gizzard.TestApp.Purchase

  def mount(params, _session, socket) do
    source = params["source"] || "ecto"

    {:ok,
     assign(socket,
       source: source,
       delay: String.to_integer(params["delay"] || "0"),
       params: %{},
       form: new_form(source)
     )}
  end

  def handle_event("validate", %{"f" => params}, socket) do
    Process.sleep(socket.assigns.delay)
    {:noreply, assign(socket, params: params, form: validate(socket, params))}
  end

  def handle_event("validate", _params, socket),
    do: {:noreply, assign(socket, params: %{}, form: validate(socket, %{}))}

  defp new_form("ecto") do
    lines =
      for {name, id} <- Enum.with_index(~w(a b c), 1),
          do: %Checkout.Line{id: id, name: name, position: id - 1}

    %Checkout{id: 1, email: "a@b", address: %Checkout.Address{id: 9, city: "Oslo"}, lines: lines}
    |> Ecto.put_meta(state: :loaded)
    |> Checkout.changeset(%{})
    |> Phoenix.Component.to_form(as: "f")
  end

  defp new_form("ash") do
    lines = for name <- ~w(a b c), do: %{name: name}
    record = Ash.create!(Purchase, %{email: "a@b", address: %{city: "Oslo"}, lines: lines})

    record
    |> AshPhoenix.Form.for_update(:update, forms: [auto?: true], as: "f")
    |> Phoenix.Component.to_form()
  end

  defp validate(%{assigns: %{source: "ecto", form: form}}, params) do
    form.source.data
    |> Checkout.changeset(params)
    |> Map.put(:action, :validate)
    |> Phoenix.Component.to_form(as: "f")
  end

  defp validate(%{assigns: %{source: "ash", form: form}}, params),
    do: form.source |> AshPhoenix.Form.validate(params) |> Phoenix.Component.to_form()

  defp rows(form) do
    for row <- form.impl.to_form(form.source, form, :lines, []) do
      %{
        name: row[:name].value,
        field: row[:name].name,
        hidden: for({key, value} <- row.hidden, do: ["#{row.name}[#{key}]", to_string(value)])
      }
    end
  end

  def render(assigns) do
    assigns =
      assign(assigns,
        rows: rows(assigns.form),
        hidden: for({key, value} <- assigns.form.hidden, do: ["f[#{key}]", to_string(value)])
      )

    ~H"""
    <form id="spike" phx-change="validate" phx-submit="validate">
      <%!-- Hidden inputs inside the locked form, to see whether they keep up with the controls. --%>
      <input
        :for={row <- @rows}
        :if={row.hidden != []}
        type="hidden"
        data-companion
        name="companion[]"
        value={inspect(row.hidden)}
      />
    </form>
    <p id="server">{Enum.map_join(@rows, ",", &to_string(&1.name))}</p>
    <p id="params">{JSON.encode!(@params)}</p>
    <div
      id="island"
      phx-update="ignore"
      phx-hook="SpikeNested"
      data-source={@source}
      data-rows={JSON.encode!(@rows)}
      data-hidden={JSON.encode!(@hidden)}
    >
      <input id="email" form="spike" name="f[email]" value="a@b" autocomplete="off" />
      <div id="rows"></div>
      <button type="button" id="add">add</button>
      <button type="submit" form="spike">save</button>
    </div>
    """
  end
end

defmodule Gizzard.TestApp.SpikeUploadsLive do
  @moduledoc false
  # Live file inputs in a form that stands apart from what the user sees, which is an ignored element.
  use Phoenix.LiveView

  def mount(_params, _session, socket) do
    socket =
      socket
      |> assign(consumed: [], changes: [])
      |> allow_upload(:docs, accept: ~w(.txt), max_entries: 2, max_file_size: 100_000)
      |> allow_upload(:auto,
        accept: ~w(.txt),
        auto_upload: true,
        chunk_size: 10_000,
        progress: &progress/3
      )

    {:ok, assign(socket, progress: [])}
  end

  defp progress(:auto, entry, socket),
    do: {:noreply, update(socket, :progress, &(&1 ++ [entry.progress]))}

  def handle_event("validate", params, socket),
    do: {:noreply, update(socket, :changes, &(&1 ++ [params["_target"]]))}

  def handle_event("save", _params, socket) do
    consumed =
      consume_uploaded_entries(socket, :docs, fn %{path: path}, entry ->
        {:ok, "#{entry.client_name}:#{File.stat!(path).size}"}
      end)

    {:noreply, update(socket, :consumed, &(&1 ++ consumed))}
  end

  def handle_event("cancel", %{"ref" => ref}, socket),
    do: {:noreply, cancel_upload(socket, :docs, ref)}

  def render(assigns) do
    ~H"""
    <form id="spike" phx-change="validate" phx-submit="save" hidden>
      <.live_file_input upload={@uploads.docs} />
      <.live_file_input upload={@uploads.auto} />
    </form>
    <ul id="docs">
      <li :for={entry <- @uploads.docs.entries}>
        {entry.client_name} {entry.progress} {inspect(upload_errors(@uploads.docs, entry))}
        <button type="button" phx-click="cancel" phx-value-ref={entry.ref}>cancel</button>
      </li>
    </ul>
    <p id="docs-errors">{inspect(upload_errors(@uploads.docs))}</p>
    <p id="auto">{Enum.map_join(@uploads.auto.entries, ",", &"#{&1.client_name}:#{&1.progress}")}</p>
    <p id="progress">{Enum.join(@progress, ",")}</p>
    <p id="consumed">{Enum.join(@consumed, ",")}</p>
    <p id="targets">{JSON.encode!(@changes)}</p>
    <div id="island" phx-update="ignore" phx-hook="SpikeUploads" data-docs={@uploads.docs.ref}>
      <button type="button" id="pick">pick</button>
      <button type="button" id="add">add</button>
      <div id="drop"><span>drop here</span></div>
      <button type="submit" id="submit" form="spike">save</button>
    </div>
    """
  end
end
