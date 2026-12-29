defmodule Gizzard.TestApp.ProbeLive do
  @moduledoc false
  # Two probe islands fed from the same assigns: one is passed its props by name, one by spread. The page also
  # prints the values the server holds, encoded without Gizzard, so that a test can compare the two.
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  @props ~w(currency count ratio flag mode note user items title tags)a

  def mount(params, _session, socket) do
    socket =
      assign(socket,
        form: params["form"] == "1",
        native: "",
        step: 0,
        currency: "EUR",
        count: 1,
        ratio: 1.5,
        flag: false,
        mode: :idle,
        note: nil,
        user: user(%{"id" => 1, "name" => "Ann", "address" => %{"city" => "Oslo", "zip" => nil}}),
        items: Enum.map(1..3, &row/1),
        title: "probe",
        tags: ["a"]
      )

    {:ok, spread(socket)}
  end

  # One message per operation, so that each one is rendered and patched on its own.
  def handle_event("ops", %{"ops" => ops}, socket) do
    ops |> JSON.decode!() |> Enum.each(&send(self(), {:op, &1}))
    {:noreply, socket}
  end

  def handle_event("change", %{"native" => native}, socket),
    do: {:noreply, assign(socket, native: native)}

  def handle_info({:op, op}, socket),
    do: {:noreply, socket |> apply_op(op) |> update(:step, &(&1 + 1)) |> spread()}

  def render(assigns) do
    ~H"""
    <span id="pid">{inspect(self())}</span>
    <pre id="truth" hidden>{JSON.encode!(truth(assigns))}</pre>
    <button id="op" phx-click="ops">op</button>
    <.dynamic_tag
      tag_name={if @form, do: "form", else: "div"}
      id="around"
      phx-change={@form && "change"}
    >
      <input id="native" name="native" value={@native} autocomplete="off" />
      <.probe
        id="named"
        class={"probe step-#{rem(@step, 3)}"}
        currency={@currency}
        count={@count}
        ratio={@ratio}
        flag={@flag}
        mode={@mode}
        note={@note}
        user={@user}
        items={@items}
        open_items={open(@items)}
        title={@title}
        tags={@tags}
      />
      <.probe id="spread" {@spread} />
    </.dynamic_tag>
    """
  end

  defp spread(socket) do
    props = Map.take(socket.assigns, @props)
    assign(socket, spread: Map.put(props, :open_items, open(props.items)))
  end

  # The computed prop: the rows with something left.
  defp open(items), do: Enum.filter(items, &(&1.qty > 0))

  defp row(n) when is_integer(n),
    do: row(%{"id" => "r#{n}", "name" => "item #{n}", "qty" => n, "tags" => []})

  # `secret` is declared nowhere, so it must never reach the browser.
  defp row(%{"id" => id, "name" => name, "qty" => qty, "tags" => tags}),
    do: %{id: id, name: name, qty: qty, tags: tags, secret: "SECRET"}

  defp user(nil), do: nil

  defp user(%{"id" => id, "name" => name, "address" => %{"city" => city, "zip" => zip}}),
    do: %{id: id, name: name, address: %{city: city, zip: zip}, password: "SECRET"}

  defp truth(assigns) do
    row = &Map.take(&1, [:id, :name, :qty, :tags])

    props =
      assigns
      |> Map.take(@props)
      |> Map.merge(%{
        items: Enum.map(assigns.items, row),
        open_items: Enum.map(open(assigns.items), &Map.take(&1, [:id, :name])),
        user: assigns.user && Map.take(assigns.user, [:id, :name, :address])
      })

    %{step: assigns.step, props: props}
  end

  defp apply_op(socket, ["noop"]), do: socket
  defp apply_op(_socket, ["crash"]), do: raise("crash on purpose")

  defp apply_op(socket, ["sleep", ms]) do
    Process.sleep(ms)
    socket
  end

  defp apply_op(socket, ["set", "mode", mode]),
    do: assign(socket, mode: String.to_existing_atom(mode))

  # JSON has one number type, and a whole float arrives as an integer.
  defp apply_op(socket, ["set", "ratio", ratio]), do: assign(socket, ratio: ratio / 1)

  defp apply_op(socket, ["set", prop, value])
       when prop in ~w(currency count flag note title tags),
       do: assign(socket, String.to_existing_atom(prop), value)

  defp apply_op(socket, ["user", user]), do: assign(socket, user: user(user))

  defp apply_op(socket, ["city", city]),
    do: update(socket, :user, &(&1 && put_in(&1.address.city, city)))

  defp apply_op(socket, ["add", at, row]),
    do: update(socket, :items, &List.insert_at(&1, at, row(row)))

  defp apply_op(socket, ["remove", id]),
    do: update(socket, :items, fn items -> Enum.reject(items, &(&1.id == id)) end)

  defp apply_op(socket, ["patch", id, fields]) do
    fields = Map.new(fields, fn {key, value} -> {String.to_existing_atom(key), value} end)

    update(socket, :items, fn items ->
      Enum.map(items, &if(&1.id == id, do: Map.merge(&1, fields), else: &1))
    end)
  end

  defp apply_op(socket, ["order", ids]) do
    update(socket, :items, fn items ->
      by_id = Map.new(items, &{&1.id, &1})
      Enum.map(ids, &Map.fetch!(by_id, &1))
    end)
  end

  defp apply_op(socket, ["items", rows]), do: assign(socket, items: Enum.map(rows, &row/1))
end
